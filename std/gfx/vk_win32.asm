// std/gfx/vk_win32.asm — Layer 2: Composable Vulkan Win32 Runtime & PE32+ Imports (AArch64)
// Dependencies: std/gfx/vulkan.asm, std/gfx/vk_rt.asm
// Zero USER32/KERNEL32 hard dependencies. Zero hidden mutable globals (caller owns VkCtx).
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit vkrt.text, emit vkw.text
//   IAT    -> emit vkw.iat
//   IDT    -> emit vkw.idt
//   .rdata -> emit vkw.rdata

if_arch aarch64

import "vulkan.asm" as vk
import "vk_rt.asm" as vkrt

// Caller-owned Vulkan runtime context (912 bytes; includes swapchain arrays & mem_props)
struct VkCtx
    instance:      u64
    surface:       u64
    phys_dev:      u64
    gfx_fam:       u64
    device:        u64
    queue:         u64
    sc_format:     u64
    sc_colorspace: u64
    sc_usage:      u64
    swapchain:     u64
    sc_img_cnt:    u64
    depth_img:     u64
    depth_mem:     u64
    depth_view:    u64
    render_pass:   u64
    pipe_layout:   u64
    pipeline:      u64
    cmd_pool:      u64
    cmd_buf:       u64
    sem_avail:     u64
    sem_done:      u64
    fence:         u64
    width:         u32
    height:        u32
    _pad0:         u64
end
assert VkCtx.SIZE == 192
VKCTX_SC_IMGS_OFF  = 192        // u64[8] (64B)
VKCTX_SC_VIEWS_OFF = 256        // u64[8] (64B)
VKCTX_SC_FBS_OFF   = 320        // u64[8] (64B)
VKCTX_MEM_PROPS_OFF = 384       // VkPhysicalDeviceMemoryProperties (528B)
VKCTX_TOTAL_SIZE   = 912

region text, align=16

align 4
_vkw_zero:
    cbz x1, .zr
.zl:
    strb wzr, [x0], 1
    subs x1, x1, 1
    b.ne .zl
.zr:
    ret

// vk_init_core(x0=VkCtx* [912B], x1=hinst, x2=hwnd, w3=width, w4=height) -> w0=VkResult
// Creates VkInstance, Win32 Surface, picks HW PhysicalDevice + Graphics Queue, creates
// VkDevice, Swapchain + ImageViews, D32 Depth Buffer, RenderPass, Framebuffers, CmdPool/Buf & Sync.
align 4
vk_init_core:
    stp x29, x30, [sp, -448]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x29, sp

    mov x19, x0                 // VkCtx*
    mov x25, x1                 // hinst
    mov x26, x2                 // hwnd
    mov w23, w3                 // width
    mov w24, w4                 // height

    mov x0, x19
    mov x1, VKCTX_TOTAL_SIZE
    bl _vkw_zero
    str w23, [x19, VkCtx.width]
    str w24, [x19, VkCtx.height]

    // 1. VkInstance (VK_KHR_surface + VK_KHR_win32_surface)
    add x0, sp, 80
    mov x1, vk.VkApplicationInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_APPLICATION_INFO
    str w9, [sp, 80 + vk.VkApplicationInfo.s_type]
    adrp x9, s_vk_app
    add x9, x9, s_vk_app & 0xFFF
    str x9, [sp, 80 + vk.VkApplicationInfo.p_app_name]
    str x9, [sp, 80 + vk.VkApplicationInfo.p_engine_name]
    movz w9, (vk.VK_API_VERSION_1_0 >> 16), lsl 16
    str w9, [sp, 80 + vk.VkApplicationInfo.api_version]

    adrp x9, s_vk_ext_surf
    add x9, x9, s_vk_ext_surf & 0xFFF
    str x9, [sp, 128]
    adrp x9, s_vk_ext_win32
    add x9, x9, s_vk_ext_win32 & 0xFFF
    str x9, [sp, 136]

    add x0, sp, 144
    mov x1, vk.VkInstanceCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_INSTANCE_CREATE_INFO
    str w9, [sp, 144 + vk.VkInstanceCreateInfo.s_type]
    add x9, sp, 80
    str x9, [sp, 144 + vk.VkInstanceCreateInfo.p_app_info]
    mov w9, 2
    str w9, [sp, 144 + vk.VkInstanceCreateInfo.enabled_exts]
    add x9, sp, 128
    str x9, [sp, 144 + vk.VkInstanceCreateInfo.pp_ext_names]

    add x0, sp, 144
    mov x1, 0
    add x2, x19, VkCtx.instance
    adrp x8, iat_vkCreateInstance
    add x8, x8, iat_vkCreateInstance & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    // 2. Win32 Surface
    add x0, sp, 80
    mov x1, vk.VkWin32SurfaceCreateInfoKHR.SIZE
    bl _vkw_zero
    movz w9, (vk.VK_STYPE_WIN32_SURFACE_CREATE_INFO_KHR & 0xFFFF)
    movk w9, ((vk.VK_STYPE_WIN32_SURFACE_CREATE_INFO_KHR >> 16) & 0xFFFF), lsl 16
    str w9,  [sp, 80 + vk.VkWin32SurfaceCreateInfoKHR.s_type]
    str x25, [sp, 80 + vk.VkWin32SurfaceCreateInfoKHR.hinstance]
    str x26, [sp, 80 + vk.VkWin32SurfaceCreateInfoKHR.hwnd]

    ldr x0, [x19, VkCtx.instance]
    add x1, sp, 80
    mov x2, 0
    add x3, x19, VkCtx.surface
    adrp x8, iat_vkCreateWin32SurfaceKHR
    add x8, x8, iat_vkCreateWin32SurfaceKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    // 3. Physical Device & Memory Properties & Graphics Queue Family
    mov w9, 8
    str w9, [sp, 80]
    ldr x0, [x19, VkCtx.instance]
    add x1, sp, 80
    add x2, sp, 96
    adrp x8, iat_vkEnumeratePhysicalDevices
    add x8, x8, iat_vkEnumeratePhysicalDevices & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr w9, [sp, 80]
    cbnz w9, .vi_has_pd
    mov w0, -3
    b .vi_ret
.vi_has_pd:
    ldr x9, [sp, 96]
    str x9, [x19, VkCtx.phys_dev]

    mov x0, x9
    add x1, x19, VKCTX_MEM_PROPS_OFF
    adrp x8, iat_vkGetPhysicalDeviceMemoryProperties
    add x8, x8, iat_vkGetPhysicalDeviceMemoryProperties & 0xFFF
    ldr x8, [x8]
    blr x8

    mov w9, 8
    str w9, [sp, 80]
    ldr x0, [x19, VkCtx.phys_dev]
    add x1, sp, 80
    add x2, sp, 96
    adrp x8, iat_vkGetPhysicalDeviceQueueFamilyProperties
    add x8, x8, iat_vkGetPhysicalDeviceQueueFamilyProperties & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr w20, [sp, 80]
    mov w21, 0
    add x22, sp, 96
.vi_qf:
    cmp w21, w20
    b.lo .vi_qf_chk
    mov w0, -3
    b .vi_ret
.vi_qf_chk:
    ldr w9, [x22, vk.VkQueueFamilyProperties.queue_flags]
    tst w9, vk.VK_QUEUE_GRAPHICS_BIT
    b.ne .vi_qf_ok
    add x22, x22, vk.VkQueueFamilyProperties.SIZE
    add w21, w21, 1
    b .vi_qf
.vi_qf_ok:
    str x21, [x19, VkCtx.gfx_fam]

    // 4. Logical Device & Graphics Queue
    movz w9, 0x3F80, lsl 16
    str w9, [sp, 80]
    add x0, sp, 96
    mov x1, vk.VkDeviceQueueCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_DEVICE_QUEUE_CREATE_INFO
    str w9,  [sp, 96 + vk.VkDeviceQueueCreateInfo.s_type]
    str w21, [sp, 96 + vk.VkDeviceQueueCreateInfo.queue_family]
    mov w9, 1
    str w9,  [sp, 96 + vk.VkDeviceQueueCreateInfo.queue_count]
    add x9, sp, 80
    str x9,  [sp, 96 + vk.VkDeviceQueueCreateInfo.p_priorities]

    adrp x9, s_vk_ext_sc
    add x9, x9, s_vk_ext_sc & 0xFFF
    str x9, [sp, 144]

    add x0, sp, 160
    mov x1, vk.VkDeviceCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_DEVICE_CREATE_INFO
    str w9, [sp, 160 + vk.VkDeviceCreateInfo.s_type]
    mov w9, 1
    str w9, [sp, 160 + vk.VkDeviceCreateInfo.queue_ci_count]
    add x9, sp, 96
    str x9, [sp, 160 + vk.VkDeviceCreateInfo.p_queue_cis]
    mov w9, 1
    str w9, [sp, 160 + vk.VkDeviceCreateInfo.enabled_exts]
    add x9, sp, 144
    str x9, [sp, 160 + vk.VkDeviceCreateInfo.pp_ext_names]

    ldr x0, [x19, VkCtx.phys_dev]
    add x1, sp, 160
    mov x2, 0
    add x3, x19, VkCtx.device
    adrp x8, iat_vkCreateDevice
    add x8, x8, iat_vkCreateDevice & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    ldr x0, [x19, VkCtx.device]
    ldr w1, [x19, VkCtx.gfx_fam]
    mov w2, 0
    add x3, x19, VkCtx.queue
    adrp x8, iat_vkGetDeviceQueue
    add x8, x8, iat_vkGetDeviceQueue & 0xFFF
    ldr x8, [x8]
    blr x8

    // 5. Surface Caps, Format & Swapchain
    ldr x0, [x19, VkCtx.phys_dev]
    ldr x1, [x19, VkCtx.surface]
    add x2, sp, 80
    adrp x8, iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
    add x8, x8, iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    ldr w22, [sp, 80 + 0]       // minImageCount
    cmp w22, 2
    b.ge .vi_sc_c
    mov w22, 2
.vi_sc_c:
    ldr w25, [sp, 80 + 40]      // currentTransform
    ldr w9,  [sp, 80 + 48]      // supportedUsageFlags
    mov w10, vk.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
    tst w9, vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT
    b.eq .vi_no_ts
    orr w10, w10, vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT
.vi_no_ts:
    str x10, [x19, VkCtx.sc_usage]

    mov w9, 16
    str w9, [sp, 144]
    ldr x0, [x19, VkCtx.phys_dev]
    ldr x1, [x19, VkCtx.surface]
    add x2, sp, 144
    add x3, sp, 160             // 16 * 8 = 128B (sp+160..287)
    adrp x8, iat_vkGetPhysicalDeviceSurfaceFormatsKHR
    add x8, x8, iat_vkGetPhysicalDeviceSurfaceFormatsKHR & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr w20, [sp, 160]          // default format
    ldr w21, [sp, 164]          // default colorSpace
    ldr w26, [sp, 144]          // count
    mov w9, 0
    add x10, sp, 160
.vi_fmt:
    cmp w9, w26
    b.hs .vi_fmt_ok
    ldr w11, [x10, 0]
    ldr w12, [x10, 4]
    cbnz w12, .vi_fmt_nx
    cmp w11, vk.VK_FORMAT_B8G8R8A8_UNORM
    b.eq .vi_fmt_hit
    cmp w11, vk.VK_FORMAT_R8G8B8A8_UNORM
    b.eq .vi_fmt_hit
.vi_fmt_nx:
    add x10, x10, 8
    add w9, w9, 1
    b .vi_fmt
.vi_fmt_hit:
    mov w20, w11
    mov w21, w12
.vi_fmt_ok:
    str x20, [x19, VkCtx.sc_format]
    str x21, [x19, VkCtx.sc_colorspace]

    add x0, sp, 304
    mov x1, vk.VkSwapchainCreateInfoKHR.SIZE
    bl _vkw_zero
    movz w9, (vk.VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR & 0xFFFF)
    movk w9, ((vk.VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR >> 16) & 0xFFFF), lsl 16
    str w9,  [sp, 304 + vk.VkSwapchainCreateInfoKHR.s_type]
    ldr x9,  [x19, VkCtx.surface]
    str x9,  [sp, 304 + vk.VkSwapchainCreateInfoKHR.surface]
    str w22, [sp, 304 + vk.VkSwapchainCreateInfoKHR.min_image_count]
    str w20, [sp, 304 + vk.VkSwapchainCreateInfoKHR.image_format]
    str w21, [sp, 304 + vk.VkSwapchainCreateInfoKHR.image_color_space]
    str w23, [sp, 304 + vk.VkSwapchainCreateInfoKHR.extent_w]
    str w24, [sp, 304 + vk.VkSwapchainCreateInfoKHR.extent_h]
    mov w9, 1
    str w9,  [sp, 304 + vk.VkSwapchainCreateInfoKHR.image_array_layers]
    ldr w9,  [x19, VkCtx.sc_usage]
    str w9,  [sp, 304 + vk.VkSwapchainCreateInfoKHR.image_usage]
    str w25, [sp, 304 + vk.VkSwapchainCreateInfoKHR.pre_transform]
    mov w9, vk.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
    str w9,  [sp, 304 + vk.VkSwapchainCreateInfoKHR.composite_alpha]
    mov w9, vk.VK_PRESENT_MODE_FIFO_KHR
    str w9,  [sp, 304 + vk.VkSwapchainCreateInfoKHR.present_mode]
    mov w9, 1
    str w9,  [sp, 304 + vk.VkSwapchainCreateInfoKHR.clipped]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 304
    mov x2, 0
    add x3, x19, VkCtx.swapchain
    adrp x8, iat_vkCreateSwapchainKHR
    add x8, x8, iat_vkCreateSwapchainKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    mov w9, 8
    str w9, [sp, 80]
    ldr x0, [x19, VkCtx.device]
    ldr x1, [x19, VkCtx.swapchain]
    add x2, sp, 80
    add x3, x19, VKCTX_SC_IMGS_OFF
    adrp x8, iat_vkGetSwapchainImagesKHR
    add x8, x8, iat_vkGetSwapchainImagesKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr w20, [sp, 80]
    str x20, [x19, VkCtx.sc_img_cnt]

    mov w21, 0
.vi_scv:
    cmp w21, w20
    b.hs .vi_depth
    add x0, sp, 80
    mov x1, vk.VkImageViewCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.s_type]
    add x10, x19, VKCTX_SC_IMGS_OFF
    ldr x9, [x10, x21, lsl 3]
    str x9, [sp, 80 + vk.VkImageViewCreateInfo.image]
    mov w9, vk.VK_IMAGE_VIEW_TYPE_2D
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.view_type]
    ldr w9, [x19, VkCtx.sc_format]
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.format]
    mov w9, vk.VK_IMAGE_ASPECT_COLOR_BIT
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.aspect_mask]
    mov w9, 1
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.level_count]
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.layer_count]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 80
    mov x2, 0
    add x3, x19, VKCTX_SC_VIEWS_OFF
    add x3, x3, x21, lsl 3
    adrp x8, iat_vkCreateImageView
    add x8, x8, iat_vkCreateImageView & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret
    add w21, w21, 1
    b .vi_scv

    // 6. D32_SFLOAT Depth Buffer
.vi_depth:
    add x0, sp, 80
    mov x1, vk.VkImageCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_IMAGE_CREATE_INFO
    str w9,  [sp, 80 + vk.VkImageCreateInfo.s_type]
    mov w9, vk.VK_IMAGE_TYPE_2D
    str w9,  [sp, 80 + vk.VkImageCreateInfo.image_type]
    mov w9, vk.VK_FORMAT_D32_SFLOAT
    str w9,  [sp, 80 + vk.VkImageCreateInfo.format]
    str w23, [sp, 80 + vk.VkImageCreateInfo.extent_w]
    str w24, [sp, 80 + vk.VkImageCreateInfo.extent_h]
    mov w9, 1
    str w9,  [sp, 80 + vk.VkImageCreateInfo.extent_d]
    str w9,  [sp, 80 + vk.VkImageCreateInfo.mip_levels]
    str w9,  [sp, 80 + vk.VkImageCreateInfo.array_layers]
    str w9,  [sp, 80 + vk.VkImageCreateInfo.samples]
    mov w9, vk.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
    str w9,  [sp, 80 + vk.VkImageCreateInfo.usage]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 80
    mov x2, 0
    add x3, x19, VkCtx.depth_img
    adrp x8, iat_vkCreateImage
    add x8, x8, iat_vkCreateImage & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    ldr x0, [x19, VkCtx.device]
    ldr x1, [x19, VkCtx.depth_img]
    add x2, sp, 176
    adrp x8, iat_vkGetImageMemoryRequirements
    add x8, x8, iat_vkGetImageMemoryRequirements & 0xFFF
    ldr x8, [x8]
    blr x8

    add x0, x19, VKCTX_MEM_PROPS_OFF
    ldr w1, [sp, 176 + vk.VkMemoryRequirements.mem_type_bits]
    mov w2, vk.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT
    bl vkrt.vk_find_mem_type
    cmn w0, 1
    b.ne .vi_da
    mov w0, -13
    b .vi_ret
.vi_da:
    mov w9, vk.VK_STYPE_MEMORY_ALLOCATE_INFO
    str w9,  [sp, 208 + vk.VkMemoryAllocateInfo.s_type]
    str wzr, [sp, 208 + vk.VkMemoryAllocateInfo._pad0]
    str xzr, [sp, 208 + vk.VkMemoryAllocateInfo.p_next]
    ldr x10, [sp, 176 + vk.VkMemoryRequirements.size]
    str x10, [sp, 208 + vk.VkMemoryAllocateInfo.alloc_size]
    str w0,  [sp, 208 + vk.VkMemoryAllocateInfo.mem_type_index]
    str wzr, [sp, 208 + vk.VkMemoryAllocateInfo._pad1]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 208
    mov x2, 0
    add x3, x19, VkCtx.depth_mem
    adrp x8, iat_vkAllocateMemory
    add x8, x8, iat_vkAllocateMemory & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    ldr x0, [x19, VkCtx.device]
    ldr x1, [x19, VkCtx.depth_img]
    ldr x2, [x19, VkCtx.depth_mem]
    mov x3, 0
    adrp x8, iat_vkBindImageMemory
    add x8, x8, iat_vkBindImageMemory & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    add x0, sp, 80
    mov x1, vk.VkImageViewCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.s_type]
    ldr x9, [x19, VkCtx.depth_img]
    str x9, [sp, 80 + vk.VkImageViewCreateInfo.image]
    mov w9, vk.VK_IMAGE_VIEW_TYPE_2D
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.view_type]
    mov w9, vk.VK_FORMAT_D32_SFLOAT
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.format]
    mov w9, vk.VK_IMAGE_ASPECT_DEPTH_BIT
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.aspect_mask]
    mov w9, 1
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.level_count]
    str w9, [sp, 80 + vk.VkImageViewCreateInfo.layer_count]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 80
    mov x2, 0
    add x3, x19, VkCtx.depth_view
    adrp x8, iat_vkCreateImageView
    add x8, x8, iat_vkCreateImageView & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    // 7. Render Pass & Framebuffers
    add x0, sp, 80
    mov x1, 288
    bl _vkw_zero

    ldr w9, [x19, VkCtx.sc_format]
    str w9, [sp, 80 + vk.VkAttachmentDescription.format]
    mov w9, vk.VK_SAMPLE_COUNT_1_BIT
    str w9, [sp, 80 + vk.VkAttachmentDescription.samples]
    mov w9, vk.VK_ATTACHMENT_LOAD_OP_CLEAR
    str w9, [sp, 80 + vk.VkAttachmentDescription.load_op]
    mov w9, vk.VK_ATTACHMENT_STORE_OP_STORE
    str w9, [sp, 80 + vk.VkAttachmentDescription.store_op]
    mov w9, vk.VK_ATTACHMENT_LOAD_OP_DONT_CARE
    str w9, [sp, 80 + vk.VkAttachmentDescription.stencil_load_op]
    mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
    str w9, [sp, 80 + vk.VkAttachmentDescription.stencil_store_op]
    movz w9, (vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR & 0xFFFF)
    movk w9, ((vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR >> 16) & 0xFFFF), lsl 16
    str w9, [sp, 80 + vk.VkAttachmentDescription.final_layout]

    mov w9, vk.VK_FORMAT_D32_SFLOAT
    str w9, [sp, 116 + vk.VkAttachmentDescription.format]
    mov w9, vk.VK_SAMPLE_COUNT_1_BIT
    str w9, [sp, 116 + vk.VkAttachmentDescription.samples]
    mov w9, vk.VK_ATTACHMENT_LOAD_OP_CLEAR
    str w9, [sp, 116 + vk.VkAttachmentDescription.load_op]
    mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
    str w9, [sp, 116 + vk.VkAttachmentDescription.store_op]
    mov w9, vk.VK_ATTACHMENT_LOAD_OP_DONT_CARE
    str w9, [sp, 116 + vk.VkAttachmentDescription.stencil_load_op]
    mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
    str w9, [sp, 116 + vk.VkAttachmentDescription.stencil_store_op]
    mov w9, vk.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
    str w9, [sp, 116 + vk.VkAttachmentDescription.final_layout]

    mov w9, vk.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
    str w9, [sp, 160 + vk.VkAttachmentReference.layout]
    mov w9, 1
    str w9, [sp, 168 + vk.VkAttachmentReference.attachment]
    mov w9, vk.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
    str w9, [sp, 168 + vk.VkAttachmentReference.layout]

    mov w9, 1
    str w9, [sp, 176 + vk.VkSubpassDescription.color_count]
    add x9, sp, 160
    str x9, [sp, 176 + vk.VkSubpassDescription.p_color_atts]
    add x9, sp, 168
    str x9, [sp, 176 + vk.VkSubpassDescription.p_depth_att]

    mov w9, -1
    str w9, [sp, 256 + vk.VkSubpassDependency.src_subpass]
    mov w9, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT | vk.VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT
    str w9, [sp, 256 + vk.VkSubpassDependency.src_stage_mask]
    str w9, [sp, 256 + vk.VkSubpassDependency.dst_stage_mask]
    mov w9, vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | vk.VK_ACCESS_DEPTH_STENCIL_ATT_WRITE_BIT
    str w9, [sp, 256 + vk.VkSubpassDependency.dst_access_mask]

    mov w9, vk.VK_STYPE_RENDER_PASS_CREATE_INFO
    str w9, [sp, 288 + vk.VkRenderPassCreateInfo.s_type]
    mov w9, 2
    str w9, [sp, 288 + vk.VkRenderPassCreateInfo.attachment_count]
    add x9, sp, 80
    str x9, [sp, 288 + vk.VkRenderPassCreateInfo.p_attachments]
    mov w9, 1
    str w9, [sp, 288 + vk.VkRenderPassCreateInfo.subpass_count]
    add x9, sp, 176
    str x9, [sp, 288 + vk.VkRenderPassCreateInfo.p_subpasses]
    mov w9, 1
    str w9, [sp, 288 + vk.VkRenderPassCreateInfo.dep_count]
    add x9, sp, 256
    str x9, [sp, 288 + vk.VkRenderPassCreateInfo.p_deps]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 288
    mov x2, 0
    add x3, x19, VkCtx.render_pass
    adrp x8, iat_vkCreateRenderPass
    add x8, x8, iat_vkCreateRenderPass & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    ldr w20, [x19, VkCtx.sc_img_cnt]
    mov w21, 0
.vi_fb:
    cmp w21, w20
    b.hs .vi_cmd
    add x10, x19, VKCTX_SC_VIEWS_OFF
    ldr x9, [x10, x21, lsl 3]
    str x9, [sp, 80]
    ldr x9, [x19, VkCtx.depth_view]
    str x9, [sp, 88]

    add x0, sp, 96
    mov x1, vk.VkFramebufferCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_FRAMEBUFFER_CREATE_INFO
    str w9,  [sp, 96 + vk.VkFramebufferCreateInfo.s_type]
    ldr x9,  [x19, VkCtx.render_pass]
    str x9,  [sp, 96 + vk.VkFramebufferCreateInfo.render_pass]
    mov w9, 2
    str w9,  [sp, 96 + vk.VkFramebufferCreateInfo.attachment_count]
    add x9, sp, 80
    str x9,  [sp, 96 + vk.VkFramebufferCreateInfo.p_attachments]
    str w23, [sp, 96 + vk.VkFramebufferCreateInfo.width]
    str w24, [sp, 96 + vk.VkFramebufferCreateInfo.height]
    mov w9, 1
    str w9,  [sp, 96 + vk.VkFramebufferCreateInfo.layers]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 96
    mov x2, 0
    add x3, x19, VKCTX_SC_FBS_OFF
    add x3, x3, x21, lsl 3
    adrp x8, iat_vkCreateFramebuffer
    add x8, x8, iat_vkCreateFramebuffer & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret
    add w21, w21, 1
    b .vi_fb

    // 8. Command Pool, Command Buffer, Semaphores & Signaled Fence
.vi_cmd:
    add x0, sp, 80
    mov x1, vk.VkCommandPoolCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_COMMAND_POOL_CREATE_INFO
    str w9, [sp, 80 + vk.VkCommandPoolCreateInfo.s_type]
    mov w9, vk.VK_COMMAND_POOL_CREATE_RESET_CB_BIT
    str w9, [sp, 80 + vk.VkCommandPoolCreateInfo.flags]
    ldr w9, [x19, VkCtx.gfx_fam]
    str w9, [sp, 80 + vk.VkCommandPoolCreateInfo.queue_family]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 80
    mov x2, 0
    add x3, x19, VkCtx.cmd_pool
    adrp x8, iat_vkCreateCommandPool
    add x8, x8, iat_vkCreateCommandPool & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    add x0, sp, 80
    mov x1, vk.VkCommandBufferAllocateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_COMMAND_BUFFER_ALLOCATE_INFO
    str w9, [sp, 80 + vk.VkCommandBufferAllocateInfo.s_type]
    ldr x9, [x19, VkCtx.cmd_pool]
    str x9, [sp, 80 + vk.VkCommandBufferAllocateInfo.command_pool]
    mov w9, 1
    str w9, [sp, 80 + vk.VkCommandBufferAllocateInfo.count]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 80
    add x2, x19, VkCtx.cmd_buf
    adrp x8, iat_vkAllocateCommandBuffers
    add x8, x8, iat_vkAllocateCommandBuffers & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vi_ret

    mov w9, vk.VK_STYPE_SEMAPHORE_CREATE_INFO
    str w9,  [sp, 80]
    str wzr, [sp, 84]
    str xzr, [sp, 88]
    str wzr, [sp, 96]
    str wzr, [sp, 100]
    ldr x0, [x19, VkCtx.device]
    add x1, sp, 80
    mov x2, 0
    add x3, x19, VkCtx.sem_avail
    adrp x8, iat_vkCreateSemaphore
    add x8, x8, iat_vkCreateSemaphore & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, VkCtx.device]
    add x1, sp, 80
    mov x2, 0
    add x3, x19, VkCtx.sem_done
    adrp x8, iat_vkCreateSemaphore
    add x8, x8, iat_vkCreateSemaphore & 0xFFF
    ldr x8, [x8]
    blr x8

    mov w9, vk.VK_STYPE_FENCE_CREATE_INFO
    str w9,  [sp, 80]
    str wzr, [sp, 84]
    str xzr, [sp, 88]
    mov w9, vk.VK_FENCE_CREATE_SIGNALED_BIT
    str w9,  [sp, 96]
    str wzr, [sp, 100]
    ldr x0, [x19, VkCtx.device]
    add x1, sp, 80
    mov x2, 0
    add x3, x19, VkCtx.fence
    adrp x8, iat_vkCreateFence
    add x8, x8, iat_vkCreateFence & 0xFFF
    ldr x8, [x8]
    blr x8

.vi_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 448
    ret

// vk_create_shader_module(x0=device, x1=spv_ptr, x2=spv_bytes, x3=VkShaderModule* out) -> w0=VkResult
align 4
vk_create_shader_module:
    stp x29, x30, [sp, -64]!
    mov w9, vk.VK_STYPE_SHADER_MODULE_CREATE_INFO
    str w9,  [sp, 16 + vk.VkShaderModuleCreateInfo.s_type]
    str wzr, [sp, 16 + vk.VkShaderModuleCreateInfo._pad0]
    str xzr, [sp, 16 + vk.VkShaderModuleCreateInfo.p_next]
    str wzr, [sp, 16 + vk.VkShaderModuleCreateInfo.flags]
    str wzr, [sp, 16 + vk.VkShaderModuleCreateInfo._pad1]
    str x2,  [sp, 16 + vk.VkShaderModuleCreateInfo.code_size]
    str x1,  [sp, 16 + vk.VkShaderModuleCreateInfo.p_code]
    add x1, sp, 16
    mov x2, 0
    adrp x8, iat_vkCreateShaderModule
    add x8, x8, iat_vkCreateShaderModule & 0xFFF
    ldr x8, [x8]
    blr x8
    ldp x29, x30, [sp], 64
    ret

// vk_create_pnc_pipeline(x0=VkCtx*, x1=vs_mod, x2=fs_mod, w3=vs_push_bytes) -> w0=VkResult
// Creates PipelineLayout (with vertex push constants) & GraphicsPipeline for VertexPNC (36B).
align 4
vk_create_pnc_pipeline:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x29, sp
    sub sp, sp, 1088

    mov x19, x0                 // VkCtx*
    mov x21, x1                 // vs_mod
    mov x22, x2                 // fs_mod

    // PipelineLayout with vertex push constant range
    mov w9, vk.VK_SHADER_STAGE_VERTEX_BIT
    str w9,  [sp, 0 + vk.VkPushConstantRange.stage_flags]
    str wzr, [sp, 0 + vk.VkPushConstantRange.offset]
    str w3,  [sp, 0 + vk.VkPushConstantRange.size]

    add x0, sp, 16
    mov x1, vk.VkPipelineLayoutCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_PIPELINE_LAYOUT_CREATE_INFO
    str w9, [sp, 16 + vk.VkPipelineLayoutCreateInfo.s_type]
    mov w9, 1
    str w9, [sp, 16 + vk.VkPipelineLayoutCreateInfo.push_const_count]
    mov x9, sp
    str x9, [sp, 16 + vk.VkPipelineLayoutCreateInfo.p_push_consts]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 16
    mov x2, 0
    add x3, x19, VkCtx.pipe_layout
    adrp x8, iat_vkCreatePipelineLayout
    add x8, x8, iat_vkCreatePipelineLayout & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .vp_ret

    // Zero pipeline struct block at [sp, 64..1087] (1024B)
    add x20, sp, 64
    mov x0, x20
    mov x1, 0x380
    bl _vkw_zero

    // Stage 0: Vertex
    mov w9, vk.VK_STYPE_PIPELINE_SHADER_STAGE_CI
    str w9,  [x20, 0x000 + vk.VkPipelineShaderStageCI.s_type]
    mov w9, vk.VK_SHADER_STAGE_VERTEX_BIT
    str w9,  [x20, 0x000 + vk.VkPipelineShaderStageCI.stage]
    str x21, [x20, 0x000 + vk.VkPipelineShaderStageCI.module]
    adrp x9, s_vk_main
    add x9, x9, s_vk_main & 0xFFF
    str x9,  [x20, 0x000 + vk.VkPipelineShaderStageCI.p_name]

    // Stage 1: Fragment
    mov w9, vk.VK_STYPE_PIPELINE_SHADER_STAGE_CI
    str w9,  [x20, 0x030 + vk.VkPipelineShaderStageCI.s_type]
    mov w9, vk.VK_SHADER_STAGE_FRAGMENT_BIT
    str w9,  [x20, 0x030 + vk.VkPipelineShaderStageCI.stage]
    str x22, [x20, 0x030 + vk.VkPipelineShaderStageCI.module]
    adrp x9, s_vk_main
    add x9, x9, s_vk_main & 0xFFF
    str x9,  [x20, 0x030 + vk.VkPipelineShaderStageCI.p_name]

    // Vertex binding (stride 36) & 3 attributes (pos@0, nrm@12, col@24)
    mov w9, 36
    str w9,  [x20, 0x060 + vk.VkVertexInputBindingDesc.stride]
    mov w9, vk.VK_FORMAT_R32G32B32_SFLOAT
    str w9,  [x20, 0x070 + vk.VkVertexInputAttrDesc.format]
    mov w10, 1
    str w10, [x20, 0x080 + vk.VkVertexInputAttrDesc.location]
    str w9,  [x20, 0x080 + vk.VkVertexInputAttrDesc.format]
    mov w11, 12
    str w11, [x20, 0x080 + vk.VkVertexInputAttrDesc.offset]
    mov w10, 2
    str w10, [x20, 0x090 + vk.VkVertexInputAttrDesc.location]
    str w9,  [x20, 0x090 + vk.VkVertexInputAttrDesc.format]
    mov w11, 24
    str w11, [x20, 0x090 + vk.VkVertexInputAttrDesc.offset]

    mov w9, vk.VK_STYPE_PIPELINE_VERTEX_INPUT_STATE_CI
    str w9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.s_type]
    mov w9, 1
    str w9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.binding_count]
    add x9, x20, 0x060
    str x9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.p_bindings]
    mov w9, 3
    str w9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.attr_count]
    add x9, x20, 0x070
    str x9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.p_attrs]

    mov w9, vk.VK_STYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CI
    str w9, [x20, 0x0D0 + vk.VkPipelineInputAssemblyCI.s_type]
    mov w9, vk.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
    str w9, [x20, 0x0D0 + vk.VkPipelineInputAssemblyCI.topology]

    // Viewport & Scissor from VkCtx.width/height
    ldr w9,  [x19, VkCtx.width]
    ldr w10, [x19, VkCtx.height]
    ucvtf s0, w9
    ucvtf s1, w10
    str s0,  [x20, 0x0F0 + vk.VkViewport.width]
    str s1,  [x20, 0x0F0 + vk.VkViewport.height]
    movz w11, 0x3F80, lsl 16
    str w11, [x20, 0x0F0 + vk.VkViewport.max_depth]
    str w9,  [x20, 0x108 + vk.VkRect2D.w]
    str w10, [x20, 0x108 + vk.VkRect2D.h]

    mov w9, vk.VK_STYPE_PIPELINE_VIEWPORT_STATE_CI
    str w9, [x20, 0x118 + vk.VkPipelineViewportCI.s_type]
    mov w9, 1
    str w9, [x20, 0x118 + vk.VkPipelineViewportCI.viewport_count]
    add x9, x20, 0x0F0
    str x9, [x20, 0x118 + vk.VkPipelineViewportCI.p_viewports]
    mov w9, 1
    str w9, [x20, 0x118 + vk.VkPipelineViewportCI.scissor_count]
    add x9, x20, 0x108
    str x9, [x20, 0x118 + vk.VkPipelineViewportCI.p_scissors]

    mov w9, vk.VK_STYPE_PIPELINE_RASTERIZATION_STATE_CI
    str w9,  [x20, 0x148 + vk.VkPipelineRasterizationCI.s_type]
    mov w9, vk.VK_CULL_MODE_BACK_BIT
    str w9,  [x20, 0x148 + vk.VkPipelineRasterizationCI.cull_mode]
    mov w9, vk.VK_FRONT_FACE_COUNTER_CLOCKWISE
    str w9,  [x20, 0x148 + vk.VkPipelineRasterizationCI.front_face]
    str w11, [x20, 0x148 + vk.VkPipelineRasterizationCI.line_width]

    mov w9, vk.VK_STYPE_PIPELINE_MULTISAMPLE_STATE_CI
    str w9, [x20, 0x188 + vk.VkPipelineMultisampleCI.s_type]
    mov w9, vk.VK_SAMPLE_COUNT_1_BIT
    str w9, [x20, 0x188 + vk.VkPipelineMultisampleCI.raster_samples]

    mov w9, vk.VK_STYPE_PIPELINE_DEPTH_STENCIL_STATE_CI
    str w9,  [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.s_type]
    mov w9, 1
    str w9,  [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.depth_test]
    str w9,  [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.depth_write]
    mov w9, vk.VK_COMPARE_OP_LESS
    str w9,  [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.depth_comp_op]
    str w11, [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.max_depth_b]

    mov w9, vk.VK_COLOR_COMPONENT_ALL
    str w9, [x20, 0x220 + vk.VkPipelineColorBlendAtt.color_wmask]
    mov w9, vk.VK_STYPE_PIPELINE_COLOR_BLEND_STATE_CI
    str w9, [x20, 0x240 + vk.VkPipelineColorBlendCI.s_type]
    mov w9, 1
    str w9, [x20, 0x240 + vk.VkPipelineColorBlendCI.att_count]
    add x9, x20, 0x220
    str x9, [x20, 0x240 + vk.VkPipelineColorBlendCI.p_atts]

    mov w9, vk.VK_STYPE_GRAPHICS_PIPELINE_CREATE_INFO
    str w9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.s_type]
    mov w9, 2
    str w9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.stage_count]
    str x20, [x20, 0x280 + vk.VkGraphicsPipelineCI.p_stages]
    add x9, x20, 0x0A0
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.p_vertex_input]
    add x9, x20, 0x0D0
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.p_input_assembly]
    add x9, x20, 0x118
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.p_viewport_state]
    add x9, x20, 0x148
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.p_raster_state]
    add x9, x20, 0x188
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.p_msaa_state]
    add x9, x20, 0x1B8
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.p_depth_state]
    add x9, x20, 0x240
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.p_blend_state]
    ldr x9,  [x19, VkCtx.pipe_layout]
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.layout]
    ldr x9,  [x19, VkCtx.render_pass]
    str x9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.render_pass]
    mov w9, -1
    str w9,  [x20, 0x280 + vk.VkGraphicsPipelineCI.base_pipeline_idx]

    ldr x0, [x19, VkCtx.device]
    mov x1, 0
    mov w2, 1
    add x3, x20, 0x280
    mov x4, 0
    add x5, x19, VkCtx.pipeline
    adrp x8, iat_vkCreateGraphicsPipelines
    add x8, x8, iat_vkCreateGraphicsPipelines & 0xFFF
    ldr x8, [x8]
    blr x8

.vp_ret:
    add sp, sp, 1088
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// vk_create_host_buf(x0=VkCtx*, x1=size, w2=usage, x3=&out_buf, x4=&out_mem, x5=&out_ptr) -> w0=VkResult
align 4
vk_create_host_buf:
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // VkCtx*
    mov x20, x1                 // size
    mov w24, w2                 // usage
    mov x21, x3                 // &buf
    mov x22, x4                 // &mem
    mov x23, x5                 // &ptr

    add x0, sp, 64
    mov x1, vk.VkBufferCreateInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_BUFFER_CREATE_INFO
    str w9,  [sp, 64 + vk.VkBufferCreateInfo.s_type]
    str x20, [sp, 64 + vk.VkBufferCreateInfo.size]
    str w24, [sp, 64 + vk.VkBufferCreateInfo.usage]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 64
    mov x2, 0
    mov x3, x21
    adrp x8, iat_vkCreateBuffer
    add x8, x8, iat_vkCreateBuffer & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .hb_ret

    ldr x0, [x19, VkCtx.device]
    ldr x1, [x21]
    add x2, sp, 128
    adrp x8, iat_vkGetBufferMemoryRequirements
    add x8, x8, iat_vkGetBufferMemoryRequirements & 0xFFF
    ldr x8, [x8]
    blr x8

    add x0, x19, VKCTX_MEM_PROPS_OFF
    ldr w1, [sp, 128 + vk.VkMemoryRequirements.mem_type_bits]
    mov w2, vk.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
    bl vkrt.vk_find_mem_type
    cmn w0, 1
    b.ne .hb_al
    mov w0, -13
    b .hb_ret
.hb_al:
    mov w9, vk.VK_STYPE_MEMORY_ALLOCATE_INFO
    str w9,  [sp, 152 + vk.VkMemoryAllocateInfo.s_type]
    str wzr, [sp, 152 + vk.VkMemoryAllocateInfo._pad0]
    str xzr, [sp, 152 + vk.VkMemoryAllocateInfo.p_next]
    ldr x10, [sp, 128 + vk.VkMemoryRequirements.size]
    str x10, [sp, 152 + vk.VkMemoryAllocateInfo.alloc_size]
    str w0,  [sp, 152 + vk.VkMemoryAllocateInfo.mem_type_index]
    str wzr, [sp, 152 + vk.VkMemoryAllocateInfo._pad1]

    ldr x0, [x19, VkCtx.device]
    add x1, sp, 152
    mov x2, 0
    mov x3, x22
    adrp x8, iat_vkAllocateMemory
    add x8, x8, iat_vkAllocateMemory & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .hb_ret

    ldr x0, [x19, VkCtx.device]
    ldr x1, [x21]
    ldr x2, [x22]
    mov x3, 0
    adrp x8, iat_vkBindBufferMemory
    add x8, x8, iat_vkBindBufferMemory & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .hb_ret

    ldr x0, [x19, VkCtx.device]
    ldr x1, [x22]
    mov x2, 0
    mov x3, x20
    mov w4, 0
    mov x5, x23
    adrp x8, iat_vkMapMemory
    add x8, x8, iat_vkMapMemory & 0xFFF
    ldr x8, [x8]
    blr x8

.hb_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
    ret

// vk_begin_frame(x0=VkCtx*, x1=clear_vals_32b_ptr) -> w0=swapchain_img_idx
align 4
vk_begin_frame:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // VkCtx*
    mov x20, x1                 // clear_vals

    ldr x0, [x19, VkCtx.device]
    mov w1, 1
    add x2, x19, VkCtx.fence
    mov w3, 1
    mov x4, -1
    adrp x8, iat_vkWaitForFences
    add x8, x8, iat_vkWaitForFences & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr x0, [x19, VkCtx.device]
    mov w1, 1
    add x2, x19, VkCtx.fence
    adrp x8, iat_vkResetFences
    add x8, x8, iat_vkResetFences & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr x0, [x19, VkCtx.device]
    ldr x1, [x19, VkCtx.swapchain]
    mov x2, -1
    ldr x3, [x19, VkCtx.sem_avail]
    mov x4, 0
    add x5, sp, 48
    adrp x8, iat_vkAcquireNextImageKHR
    add x8, x8, iat_vkAcquireNextImageKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr w21, [sp, 48]           // img_idx

    ldr x22, [x19, VkCtx.cmd_buf]
    mov x0, x22
    mov w1, 0
    adrp x8, iat_vkResetCommandBuffer
    add x8, x8, iat_vkResetCommandBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    add x0, sp, 64
    mov x1, vk.VkCommandBufferBeginInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_COMMAND_BUFFER_BEGIN_INFO
    str w9, [sp, 64 + vk.VkCommandBufferBeginInfo.s_type]
    mov x0, x22
    add x1, sp, 64
    adrp x8, iat_vkBeginCommandBuffer
    add x8, x8, iat_vkBeginCommandBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    add x0, sp, 64
    mov x1, vk.VkRenderPassBeginInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_STYPE_RENDER_PASS_BEGIN_INFO
    str w9,  [sp, 64 + vk.VkRenderPassBeginInfo.s_type]
    ldr x9,  [x19, VkCtx.render_pass]
    str x9,  [sp, 64 + vk.VkRenderPassBeginInfo.render_pass]
    add x10, x19, VKCTX_SC_FBS_OFF
    ldr x9,  [x10, x21, lsl 3]
    str x9,  [sp, 64 + vk.VkRenderPassBeginInfo.framebuffer]
    ldr w9,  [x19, VkCtx.width]
    str w9,  [sp, 64 + vk.VkRenderPassBeginInfo.area_w]
    ldr w9,  [x19, VkCtx.height]
    str w9,  [sp, 64 + vk.VkRenderPassBeginInfo.area_h]
    mov w9, 2
    str w9,  [sp, 64 + vk.VkRenderPassBeginInfo.clear_count]
    str x20, [sp, 64 + vk.VkRenderPassBeginInfo.p_clears]

    mov x0, x22
    add x1, sp, 64
    mov w2, vk.VK_SUBPASS_CONTENTS_INLINE
    adrp x8, iat_vkCmdBeginRenderPass
    add x8, x8, iat_vkCmdBeginRenderPass & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x22
    mov w1, vk.VK_PIPELINE_BIND_POINT_GRAPHICS
    ldr x2, [x19, VkCtx.pipeline]
    adrp x8, iat_vkCmdBindPipeline
    add x8, x8, iat_vkCmdBindPipeline & 0xFFF
    ldr x8, [x8]
    blr x8

    mov w0, w21
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret

// vk_cmd_draw_pnc(x0=VkCtx*, x1=&vb_buf, x2=ib_buf, x3=push_ptr, w4=push_bytes, w5=num_indices)
align 4
vk_cmd_draw_pnc:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // VkCtx*
    mov x20, x2                 // ib_buf
    mov x21, x3                 // push_ptr
    mov w22, w4                 // push_bytes
    mov w23, w5                 // num_indices
    ldr x24, [x19, VkCtx.cmd_buf]

    str xzr, [sp, 64]           // offset = 0
    mov x3, x1                  // &vb_buf (save before zeroing w1!)
    mov x0, x24
    mov w1, 0
    mov w2, 1
    add x4, sp, 64
    adrp x8, iat_vkCmdBindVertexBuffers
    add x8, x8, iat_vkCmdBindVertexBuffers & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x24
    mov x1, x20
    mov x2, 0
    mov w3, vk.VK_INDEX_TYPE_UINT16
    adrp x8, iat_vkCmdBindIndexBuffer
    add x8, x8, iat_vkCmdBindIndexBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x24
    ldr x1, [x19, VkCtx.pipe_layout]
    mov w2, vk.VK_SHADER_STAGE_VERTEX_BIT
    mov w3, 0
    mov w4, w22
    mov x5, x21
    adrp x8, iat_vkCmdPushConstants
    add x8, x8, iat_vkCmdPushConstants & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x24
    mov w1, w23
    mov w2, 1
    mov w3, 0
    mov w4, 0
    mov w5, 0
    adrp x8, iat_vkCmdDrawIndexed
    add x8, x8, iat_vkCmdDrawIndexed & 0xFFF
    ldr x8, [x8]
    blr x8

    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// vk_end_frame(x0=VkCtx*, w1=img_idx, x2=rb_buf_or_0)
// Ends render pass, optionally copies swapchain image -> rb_buf, submits, presents & waits fence if rb_buf != 0.
align 4
vk_end_frame:
    sub sp, sp, 320
    stp x29, x30, [sp, 272]     // keep [sp, 0..15] free for vkCmdPipelineBarrier stack args!
    stp x19, x20, [sp, 288]
    stp x21, x22, [sp, 304]
    add x29, sp, 272

    mov x19, x0                 // VkCtx*
    mov w21, w1                 // img_idx
    str w21, [sp, 48]
    mov x20, x2                 // rb_buf_or_0
    ldr x22, [x19, VkCtx.cmd_buf]

    mov x0, x22
    adrp x8, iat_vkCmdEndRenderPass
    add x8, x8, iat_vkCmdEndRenderPass & 0xFFF
    ldr x8, [x8]
    blr x8

    cbz x20, .vef_endcb

    // Barrier 1: PRESENT_SRC_KHR -> TRANSFER_SRC_OPTIMAL
    add x10, x19, VKCTX_SC_IMGS_OFF
    ldr x1, [x10, x21, lsl 3]
    add x0, sp, 128
    mov w2, vk.VK_IMAGE_ASPECT_COLOR_BIT
    movz w3, (vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR & 0xFFFF)
    movk w3, ((vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR >> 16) & 0xFFFF), lsl 16
    mov w4, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
    mov w5, vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
    mov w6, vk.VK_ACCESS_TRANSFER_READ_BIT
    bl vkrt.vk_fill_img_barrier

    mov x9, 1
    str x9, [sp, 0]
    add x9, sp, 128
    str x9, [sp, 8]
    mov x0, x22
    mov w1, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT
    mov w2, vk.VK_PIPELINE_STAGE_TRANSFER_BIT
    mov w3, 0
    mov w4, 0
    mov x5, 0
    mov w6, 0
    mov x7, 0
    adrp x8, iat_vkCmdPipelineBarrier
    add x8, x8, iat_vkCmdPipelineBarrier & 0xFFF
    ldr x8, [x8]
    blr x8

    add x0, sp, 208
    ldr w1, [x19, VkCtx.width]
    ldr w2, [x19, VkCtx.height]
    bl vkrt.vk_fill_buf_img_copy

    add x10, x19, VKCTX_SC_IMGS_OFF
    ldr x1, [x10, x21, lsl 3]
    mov x0, x22
    mov w2, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
    mov x3, x20
    mov w4, 1
    add x5, sp, 208
    adrp x8, iat_vkCmdCopyImageToBuffer
    add x8, x8, iat_vkCmdCopyImageToBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    // Barrier 2: TRANSFER_SRC_OPTIMAL -> PRESENT_SRC_KHR
    add x10, x19, VKCTX_SC_IMGS_OFF
    ldr x1, [x10, x21, lsl 3]
    add x0, sp, 128
    mov w2, vk.VK_IMAGE_ASPECT_COLOR_BIT
    mov w3, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
    movz w4, (vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR & 0xFFFF)
    movk w4, ((vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR >> 16) & 0xFFFF), lsl 16
    mov w5, vk.VK_ACCESS_TRANSFER_READ_BIT
    mov w6, 0
    bl vkrt.vk_fill_img_barrier

    mov x9, 1
    str x9, [sp, 0]
    add x9, sp, 128
    str x9, [sp, 8]
    mov x0, x22
    mov w1, vk.VK_PIPELINE_STAGE_TRANSFER_BIT
    mov w2, vk.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT
    mov w3, 0
    mov w4, 0
    mov x5, 0
    mov w6, 0
    mov x7, 0
    adrp x8, iat_vkCmdPipelineBarrier
    add x8, x8, iat_vkCmdPipelineBarrier & 0xFFF
    ldr x8, [x8]
    blr x8

.vef_endcb:
    mov x0, x22
    adrp x8, iat_vkEndCommandBuffer
    add x8, x8, iat_vkEndCommandBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    add x0, sp, 64
    mov x1, vk.VkSubmitInfo.SIZE
    bl _vkw_zero
    mov w9, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT
    str w9, [sp, 52]
    mov w9, vk.VK_STYPE_SUBMIT_INFO
    str w9, [sp, 64 + vk.VkSubmitInfo.s_type]
    mov w9, 1
    str w9, [sp, 64 + vk.VkSubmitInfo.wait_sem_count]
    add x9, x19, VkCtx.sem_avail
    str x9, [sp, 64 + vk.VkSubmitInfo.p_wait_sems]
    add x9, sp, 52
    str x9, [sp, 64 + vk.VkSubmitInfo.p_wait_stages]
    mov w9, 1
    str w9, [sp, 64 + vk.VkSubmitInfo.cmd_buf_count]
    add x9, x19, VkCtx.cmd_buf
    str x9, [sp, 64 + vk.VkSubmitInfo.p_cmd_bufs]
    mov w9, 1
    str w9, [sp, 64 + vk.VkSubmitInfo.sig_sem_count]
    add x9, x19, VkCtx.sem_done
    str x9, [sp, 64 + vk.VkSubmitInfo.p_sig_sems]

    ldr x0, [x19, VkCtx.queue]
    mov w1, 1
    add x2, sp, 64
    ldr x3, [x19, VkCtx.fence]
    adrp x8, iat_vkQueueSubmit
    add x8, x8, iat_vkQueueSubmit & 0xFFF
    ldr x8, [x8]
    blr x8

    add x0, sp, 144
    mov x1, vk.VkPresentInfoKHR.SIZE
    bl _vkw_zero
    movz w9, (vk.VK_STYPE_PRESENT_INFO_KHR & 0xFFFF)
    movk w9, ((vk.VK_STYPE_PRESENT_INFO_KHR >> 16) & 0xFFFF), lsl 16
    str w9, [sp, 144 + vk.VkPresentInfoKHR.s_type]
    mov w9, 1
    str w9, [sp, 144 + vk.VkPresentInfoKHR.wait_sem_count]
    add x9, x19, VkCtx.sem_done
    str x9, [sp, 144 + vk.VkPresentInfoKHR.p_wait_sems]
    mov w9, 1
    str w9, [sp, 144 + vk.VkPresentInfoKHR.swapchain_count]
    add x9, x19, VkCtx.swapchain
    str x9, [sp, 144 + vk.VkPresentInfoKHR.p_swapchains]
    add x9, sp, 48
    str x9, [sp, 144 + vk.VkPresentInfoKHR.p_image_indices]

    ldr x0, [x19, VkCtx.queue]
    add x1, sp, 144
    adrp x8, iat_vkQueuePresentKHR
    add x8, x8, iat_vkQueuePresentKHR & 0xFFF
    ldr x8, [x8]
    blr x8

    cbz x20, .vef_ret
    ldr x0, [x19, VkCtx.device]
    mov w1, 1
    add x2, x19, VkCtx.fence
    mov w3, 1
    mov x4, -1
    adrp x8, iat_vkWaitForFences
    add x8, x8, iat_vkWaitForFences & 0xFFF
    ldr x8, [x8]
    blr x8

.vef_ret:
    ldp x21, x22, [sp, 304]
    ldp x19, x20, [sp, 288]
    ldp x29, x30, [sp, 272]
    add sp, sp, 320
    ret

// vk_shutdown(x0 = VkCtx*)
align 4
vk_shutdown:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    ldr x0, [x19, VkCtx.device]
    adrp x8, iat_vkDeviceWaitIdle
    add x8, x8, iat_vkDeviceWaitIdle & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, VkCtx.device]
    ldr x1, [x19, VkCtx.swapchain]
    mov x2, 0
    adrp x8, iat_vkDestroySwapchainKHR
    add x8, x8, iat_vkDestroySwapchainKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, VkCtx.device]
    mov x1, 0
    adrp x8, iat_vkDestroyDevice
    add x8, x8, iat_vkDestroyDevice & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, VkCtx.instance]
    ldr x1, [x19, VkCtx.surface]
    mov x2, 0
    adrp x8, iat_vkDestroySurfaceKHR
    add x8, x8, iat_vkDestroySurfaceKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, VkCtx.instance]
    mov x1, 0
    adrp x8, iat_vkDestroyInstance
    add x8, x8, iat_vkDestroyInstance & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

end

// ---- Composable PE32+ Import Regions for vulkan-1.dll ----
region iat, align=8
iat_vk_start:
iat_vkCreateInstance:                         qword hn_vkCreateInstance
iat_vkEnumeratePhysicalDevices:               qword hn_vkEnumeratePhysicalDevices
iat_vkGetPhysicalDeviceQueueFamilyProperties: qword hn_vkGetPhysicalDeviceQueueFamilyProperties
iat_vkGetPhysicalDeviceMemoryProperties:      qword hn_vkGetPhysicalDeviceMemoryProperties
iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR:qword hn_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
iat_vkGetPhysicalDeviceSurfaceFormatsKHR:     qword hn_vkGetPhysicalDeviceSurfaceFormatsKHR
iat_vkCreateWin32SurfaceKHR:                  qword hn_vkCreateWin32SurfaceKHR
iat_vkCreateDevice:                           qword hn_vkCreateDevice
iat_vkGetDeviceQueue:                         qword hn_vkGetDeviceQueue
iat_vkCreateSwapchainKHR:                     qword hn_vkCreateSwapchainKHR
iat_vkGetSwapchainImagesKHR:                  qword hn_vkGetSwapchainImagesKHR
iat_vkAcquireNextImageKHR:                    qword hn_vkAcquireNextImageKHR
iat_vkQueuePresentKHR:                        qword hn_vkQueuePresentKHR
iat_vkCreateShaderModule:                     qword hn_vkCreateShaderModule
iat_vkCreateImage:                            qword hn_vkCreateImage
iat_vkGetImageMemoryRequirements:             qword hn_vkGetImageMemoryRequirements
iat_vkAllocateMemory:                         qword hn_vkAllocateMemory
iat_vkBindImageMemory:                        qword hn_vkBindImageMemory
iat_vkCreateImageView:                        qword hn_vkCreateImageView
iat_vkCreateBuffer:                           qword hn_vkCreateBuffer
iat_vkGetBufferMemoryRequirements:            qword hn_vkGetBufferMemoryRequirements
iat_vkBindBufferMemory:                       qword hn_vkBindBufferMemory
iat_vkMapMemory:                              qword hn_vkMapMemory
iat_vkCreateRenderPass:                       qword hn_vkCreateRenderPass
iat_vkCreateFramebuffer:                      qword hn_vkCreateFramebuffer
iat_vkCreatePipelineLayout:                   qword hn_vkCreatePipelineLayout
iat_vkCreateGraphicsPipelines:                qword hn_vkCreateGraphicsPipelines
iat_vkCreateCommandPool:                      qword hn_vkCreateCommandPool
iat_vkAllocateCommandBuffers:                 qword hn_vkAllocateCommandBuffers
iat_vkCreateSemaphore:                        qword hn_vkCreateSemaphore
iat_vkCreateFence:                            qword hn_vkCreateFence
iat_vkWaitForFences:                          qword hn_vkWaitForFences
iat_vkResetFences:                            qword hn_vkResetFences
iat_vkResetCommandBuffer:                     qword hn_vkResetCommandBuffer
iat_vkBeginCommandBuffer:                     qword hn_vkBeginCommandBuffer
iat_vkEndCommandBuffer:                       qword hn_vkEndCommandBuffer
iat_vkCmdBeginRenderPass:                     qword hn_vkCmdBeginRenderPass
iat_vkCmdEndRenderPass:                       qword hn_vkCmdEndRenderPass
iat_vkCmdBindPipeline:                        qword hn_vkCmdBindPipeline
iat_vkCmdBindVertexBuffers:                   qword hn_vkCmdBindVertexBuffers
iat_vkCmdBindIndexBuffer:                     qword hn_vkCmdBindIndexBuffer
iat_vkCmdPushConstants:                       qword hn_vkCmdPushConstants
iat_vkCmdDrawIndexed:                         qword hn_vkCmdDrawIndexed
iat_vkCmdPipelineBarrier:                     qword hn_vkCmdPipelineBarrier
iat_vkCmdCopyImageToBuffer:                   qword hn_vkCmdCopyImageToBuffer
iat_vkQueueSubmit:                            qword hn_vkQueueSubmit
iat_vkDeviceWaitIdle:                         qword hn_vkDeviceWaitIdle
iat_vkDestroySwapchainKHR:                    qword hn_vkDestroySwapchainKHR
iat_vkDestroyDevice:                          qword hn_vkDestroyDevice
iat_vkDestroySurfaceKHR:                      qword hn_vkDestroySurfaceKHR
iat_vkDestroyInstance:                        qword hn_vkDestroyInstance
                                              qword 0
end

region idt, align=4
    dword ilt_vk, 0, 0, dll_vk, iat_vk_start
end

region rdata, align=8
align 8
ilt_vk:
    qword hn_vkCreateInstance, hn_vkEnumeratePhysicalDevices
    qword hn_vkGetPhysicalDeviceQueueFamilyProperties, hn_vkGetPhysicalDeviceMemoryProperties
    qword hn_vkGetPhysicalDeviceSurfaceCapabilitiesKHR, hn_vkGetPhysicalDeviceSurfaceFormatsKHR
    qword hn_vkCreateWin32SurfaceKHR, hn_vkCreateDevice, hn_vkGetDeviceQueue
    qword hn_vkCreateSwapchainKHR, hn_vkGetSwapchainImagesKHR
    qword hn_vkAcquireNextImageKHR, hn_vkQueuePresentKHR
    qword hn_vkCreateShaderModule, hn_vkCreateImage, hn_vkGetImageMemoryRequirements
    qword hn_vkAllocateMemory, hn_vkBindImageMemory, hn_vkCreateImageView
    qword hn_vkCreateBuffer, hn_vkGetBufferMemoryRequirements, hn_vkBindBufferMemory
    qword hn_vkMapMemory, hn_vkCreateRenderPass, hn_vkCreateFramebuffer
    qword hn_vkCreatePipelineLayout, hn_vkCreateGraphicsPipelines
    qword hn_vkCreateCommandPool, hn_vkAllocateCommandBuffers
    qword hn_vkCreateSemaphore, hn_vkCreateFence, hn_vkWaitForFences, hn_vkResetFences
    qword hn_vkResetCommandBuffer, hn_vkBeginCommandBuffer, hn_vkEndCommandBuffer
    qword hn_vkCmdBeginRenderPass, hn_vkCmdEndRenderPass, hn_vkCmdBindPipeline
    qword hn_vkCmdBindVertexBuffers, hn_vkCmdBindIndexBuffer, hn_vkCmdPushConstants
    qword hn_vkCmdDrawIndexed, hn_vkCmdPipelineBarrier, hn_vkCmdCopyImageToBuffer
    qword hn_vkQueueSubmit, hn_vkDeviceWaitIdle
    qword hn_vkDestroySwapchainKHR, hn_vkDestroyDevice
    qword hn_vkDestroySurfaceKHR, hn_vkDestroyInstance, 0

dll_vk:         byte "vulkan-1.dll", 0
s_vk_app:       byte "KyogreVulkan", 0
s_vk_main:      byte "main", 0
s_vk_ext_surf:  byte "VK_KHR_surface", 0
s_vk_ext_win32: byte "VK_KHR_win32_surface", 0
s_vk_ext_sc:    byte "VK_KHR_swapchain", 0

align 2
hn_vkCreateInstance:                          word 0
    byte "vkCreateInstance", 0
align 2
hn_vkEnumeratePhysicalDevices:                word 0
    byte "vkEnumeratePhysicalDevices", 0
align 2
hn_vkGetPhysicalDeviceQueueFamilyProperties:  word 0
    byte "vkGetPhysicalDeviceQueueFamilyProperties", 0
align 2
hn_vkGetPhysicalDeviceMemoryProperties:       word 0
    byte "vkGetPhysicalDeviceMemoryProperties", 0
align 2
hn_vkGetPhysicalDeviceSurfaceCapabilitiesKHR: word 0
    byte "vkGetPhysicalDeviceSurfaceCapabilitiesKHR", 0
align 2
hn_vkGetPhysicalDeviceSurfaceFormatsKHR:      word 0
    byte "vkGetPhysicalDeviceSurfaceFormatsKHR", 0
align 2
hn_vkCreateWin32SurfaceKHR:                   word 0
    byte "vkCreateWin32SurfaceKHR", 0
align 2
hn_vkCreateDevice:                            word 0
    byte "vkCreateDevice", 0
align 2
hn_vkGetDeviceQueue:                          word 0
    byte "vkGetDeviceQueue", 0
align 2
hn_vkCreateSwapchainKHR:                      word 0
    byte "vkCreateSwapchainKHR", 0
align 2
hn_vkGetSwapchainImagesKHR:                   word 0
    byte "vkGetSwapchainImagesKHR", 0
align 2
hn_vkAcquireNextImageKHR:                     word 0
    byte "vkAcquireNextImageKHR", 0
align 2
hn_vkQueuePresentKHR:                         word 0
    byte "vkQueuePresentKHR", 0
align 2
hn_vkCreateShaderModule:                      word 0
    byte "vkCreateShaderModule", 0
align 2
hn_vkCreateImage:                             word 0
    byte "vkCreateImage", 0
align 2
hn_vkGetImageMemoryRequirements:              word 0
    byte "vkGetImageMemoryRequirements", 0
align 2
hn_vkAllocateMemory:                          word 0
    byte "vkAllocateMemory", 0
align 2
hn_vkBindImageMemory:                         word 0
    byte "vkBindImageMemory", 0
align 2
hn_vkCreateImageView:                         word 0
    byte "vkCreateImageView", 0
align 2
hn_vkCreateBuffer:                            word 0
    byte "vkCreateBuffer", 0
align 2
hn_vkGetBufferMemoryRequirements:             word 0
    byte "vkGetBufferMemoryRequirements", 0
align 2
hn_vkBindBufferMemory:                        word 0
    byte "vkBindBufferMemory", 0
align 2
hn_vkMapMemory:                               word 0
    byte "vkMapMemory", 0
align 2
hn_vkCreateRenderPass:                        word 0
    byte "vkCreateRenderPass", 0
align 2
hn_vkCreateFramebuffer:                       word 0
    byte "vkCreateFramebuffer", 0
align 2
hn_vkCreatePipelineLayout:                    word 0
    byte "vkCreatePipelineLayout", 0
align 2
hn_vkCreateGraphicsPipelines:                 word 0
    byte "vkCreateGraphicsPipelines", 0
align 2
hn_vkCreateCommandPool:                       word 0
    byte "vkCreateCommandPool", 0
align 2
hn_vkAllocateCommandBuffers:                  word 0
    byte "vkAllocateCommandBuffers", 0
align 2
hn_vkCreateSemaphore:                         word 0
    byte "vkCreateSemaphore", 0
align 2
hn_vkCreateFence:                             word 0
    byte "vkCreateFence", 0
align 2
hn_vkWaitForFences:                           word 0
    byte "vkWaitForFences", 0
align 2
hn_vkResetFences:                             word 0
    byte "vkResetFences", 0
align 2
hn_vkResetCommandBuffer:                      word 0
    byte "vkResetCommandBuffer", 0
align 2
hn_vkBeginCommandBuffer:                      word 0
    byte "vkBeginCommandBuffer", 0
align 2
hn_vkEndCommandBuffer:                        word 0
    byte "vkEndCommandBuffer", 0
align 2
hn_vkCmdBeginRenderPass:                      word 0
    byte "vkCmdBeginRenderPass", 0
align 2
hn_vkCmdEndRenderPass:                        word 0
    byte "vkCmdEndRenderPass", 0
align 2
hn_vkCmdBindPipeline:                         word 0
    byte "vkCmdBindPipeline", 0
align 2
hn_vkCmdBindVertexBuffers:                    word 0
    byte "vkCmdBindVertexBuffers", 0
align 2
hn_vkCmdBindIndexBuffer:                      word 0
    byte "vkCmdBindIndexBuffer", 0
align 2
hn_vkCmdPushConstants:                        word 0
    byte "vkCmdPushConstants", 0
align 2
hn_vkCmdDrawIndexed:                          word 0
    byte "vkCmdDrawIndexed", 0
align 2
hn_vkCmdPipelineBarrier:                      word 0
    byte "vkCmdPipelineBarrier", 0
align 2
hn_vkCmdCopyImageToBuffer:                    word 0
    byte "vkCmdCopyImageToBuffer", 0
align 2
hn_vkQueueSubmit:                             word 0
    byte "vkQueueSubmit", 0
align 2
hn_vkDeviceWaitIdle:                          word 0
    byte "vkDeviceWaitIdle", 0
align 2
hn_vkDestroySwapchainKHR:                     word 0
    byte "vkDestroySwapchainKHR", 0
align 2
hn_vkDestroyDevice:                           word 0
    byte "vkDestroyDevice", 0
align 2
hn_vkDestroySurfaceKHR:                       word 0
    byte "vkDestroySurfaceKHR", 0
align 2
hn_vkDestroyInstance:                         word 0
    byte "vkDestroyInstance", 0
end

end
