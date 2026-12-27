// std/gpu/vk/win32.asm — Layer 2: Composable Vulkan Win32 Runtime & PE32+ Imports (win64_a64 & win64_x64)
// Dependencies: std/abi/vulkan.asm, std/gpu/vk/rt.asm
// Zero USER32/KERNEL32 hard dependencies. Zero hidden mutable globals (caller owns VkCtx).
// Emits 0 bytes on import. Pin-safe (never touches r15/x28). Caller emits regions explicitly:
//   .text  -> emit vkrt.text, emit vkw.text
//   IAT    -> emit vkw.iat
//   IDT    -> emit vkw.idt
//   .rdata -> emit vkw.rdata

module_version 1, 0, 0

import "std/abi/vulkan.asm" as vk
import "std/gpu/vk/rt.hydro" as vkrt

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
VKCTX_SC_IMGS_OFF   = 192       // u64[8] (64B)
VKCTX_SC_VIEWS_OFF  = 256       // u64[8] (64B)
VKCTX_SC_FBS_OFF    = 320       // u64[8] (64B)
VKCTX_MEM_PROPS_OFF = 384       // VkPhysicalDeviceMemoryProperties (528B)
VKCTX_TOTAL_SIZE    = 912

// Caller-owned host-visible staging readback buffer (32 bytes)
struct VkStagingBuf
	buf:  u64
	mem:  u64
	ptr:  u64
	size: u64
end
assert VkStagingBuf.SIZE == 32

// Compact descriptor for win64_x64 init (32 bytes, <= 4 GP args)
struct VkWin32InitDesc
	hinst:  u64
	hwnd:   u64
	width:  u32
	height: u32
	_pad0:  u64
end
assert VkWin32InitDesc.SIZE == 32

// Compact descriptor for win64_x64 draw_pnc (40 bytes, <= 4 GP args)
struct VkDrawPncDesc
	vb_buf_ptr:  u64
	ib_buf:      u64
	push_ptr:    u64
	push_bytes:  u32
	num_indices: u32
	_pad0:       u64
end
assert VkDrawPncDesc.SIZE == 40

if_arch x86_64
	contract cb_vk
		callback
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract _vkw_zero
			inputs    abi.arg0, abi.arg1
			clobbers  abi.arg0, abi.arg1, flags
			stack_max 0
			stack_net 0
		end

		contract init
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 1024
			stack_net 0
		end

		contract resize
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 512
			stack_net 0
		end

		contract create_staging_readback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 384
			stack_net 0
		end

		contract create_shader_module
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 128
			stack_net 0
		end

		contract create_pnc_pipeline
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 1152
			stack_net 0
		end

		contract create_host_buffer
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 256
			stack_net 0
		end

		contract begin_frame
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 256
			stack_net 0
		end

		contract draw_pnc
			inputs    abi.arg0, abi.arg1
			clobbers  abi.volatile, flags
			stack_max 160
			stack_net 0
		end

		contract end_frame
			inputs    abi.arg0, abi.arg1, abi.arg2
			clobbers  abi.volatile, flags
			stack_max 448
			stack_net 0
		end

		contract shutdown
			inputs    abi.arg0
			clobbers  abi.volatile, flags
			stack_max 96
			stack_net 0
		end
	end

	if_arch aarch64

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

			// init(x0=VkCtx* [912B], x1=hinst, x2=hwnd, w3=width, w4=height) -> w0=VkResult
			// Creates VkInstance, Win32 Surface, picks HW PhysicalDevice + Graphics Queue, creates
			// VkDevice, Swapchain + ImageViews, D32 Depth Buffer, RenderPass, Framebuffers, CmdPool/Buf & Sync.
			align 4
		init:
			frame save x29, x30, x19..x26, locals(buf: u8[368]) align 16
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
				add x0, sp, frame.buf
				mov x1, vk.VkApplicationInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_APPLICATION_INFO
				str w9, [sp, frame.buf + vk.VkApplicationInfo.s_type]
				addr x9, s_vk_app
				str x9, [sp, frame.buf + vk.VkApplicationInfo.p_app_name]
				str x9, [sp, frame.buf + vk.VkApplicationInfo.p_engine_name]
				movi w9, vk.VK_API_VERSION_1_0
				str w9, [sp, frame.buf + vk.VkApplicationInfo.api_version]

				addr x9, s_vk_ext_surf
				str x9, [sp, frame.buf + 48]
				addr x9, s_vk_ext_win32
				str x9, [sp, frame.buf + 56]

				add x0, sp, frame.buf + 64
				mov x1, vk.VkInstanceCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_INSTANCE_CREATE_INFO
				str w9, [sp, frame.buf + 64 + vk.VkInstanceCreateInfo.s_type]
				add x9, sp, frame.buf
				str x9, [sp, frame.buf + 64 + vk.VkInstanceCreateInfo.p_app_info]
				mov w9, 2
				str w9, [sp, frame.buf + 64 + vk.VkInstanceCreateInfo.enabled_exts]
				add x9, sp, frame.buf + 48
				str x9, [sp, frame.buf + 64 + vk.VkInstanceCreateInfo.pp_ext_names]

				add x0, sp, frame.buf + 64
				mov x1, 0
				add x2, x19, VkCtx.instance
				call [iat_vkCreateInstance] using x8
				cbnz w0, .vi_ret

				// 2. Win32 Surface
				add x0, sp, frame.buf
				mov x1, vk.VkWin32SurfaceCreateInfoKHR.SIZE
				bl _vkw_zero
				movi w9, vk.VK_STYPE_WIN32_SURFACE_CREATE_INFO_KHR
				str w9,  [sp, frame.buf + vk.VkWin32SurfaceCreateInfoKHR.s_type]
				str x25, [sp, frame.buf + vk.VkWin32SurfaceCreateInfoKHR.hinstance]
				str x26, [sp, frame.buf + vk.VkWin32SurfaceCreateInfoKHR.hwnd]

				ldr x0, [x19, VkCtx.instance]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.surface
				call [iat_vkCreateWin32SurfaceKHR] using x8
				cbnz w0, .vi_ret

				// 3. Physical Device & Memory Properties & Graphics Queue Family
				mov w9, 8
				str w9, [sp, frame.buf]
				ldr x0, [x19, VkCtx.instance]
				add x1, sp, frame.buf
				add x2, sp, frame.buf + 16
				call [iat_vkEnumeratePhysicalDevices] using x8
				ldr w9, [sp, frame.buf]
				cbnz w9, .vi_has_pd
				mov w0, -3
				b .vi_ret
			.vi_has_pd:
				ldr x9, [sp, frame.buf + 16]
				str x9, [x19, VkCtx.phys_dev]

				mov x0, x9
				add x1, x19, VKCTX_MEM_PROPS_OFF
				call [iat_vkGetPhysicalDeviceMemoryProperties] using x8

				mov w9, 8
				str w9, [sp, frame.buf]
				ldr x0, [x19, VkCtx.phys_dev]
				add x1, sp, frame.buf
				add x2, sp, frame.buf + 16
				call [iat_vkGetPhysicalDeviceQueueFamilyProperties] using x8

				ldr w20, [sp, frame.buf]
				mov w21, 0
				add x22, sp, frame.buf + 16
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
				movi w9, 0x3F800000
				str w9, [sp, frame.buf]
				add x0, sp, frame.buf + 16
				mov x1, vk.VkDeviceQueueCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_DEVICE_QUEUE_CREATE_INFO
				str w9,  [sp, frame.buf + 16 + vk.VkDeviceQueueCreateInfo.s_type]
				str w21, [sp, frame.buf + 16 + vk.VkDeviceQueueCreateInfo.queue_family]
				mov w9, 1
				str w9,  [sp, frame.buf + 16 + vk.VkDeviceQueueCreateInfo.queue_count]
				add x9, sp, frame.buf
				str x9,  [sp, frame.buf + 16 + vk.VkDeviceQueueCreateInfo.p_priorities]

				addr x9, s_vk_ext_sc
				str x9, [sp, frame.buf + 64]

				add x0, sp, frame.buf + 80
				mov x1, vk.VkDeviceCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_DEVICE_CREATE_INFO
				str w9, [sp, frame.buf + 80 + vk.VkDeviceCreateInfo.s_type]
				mov w9, 1
				str w9, [sp, frame.buf + 80 + vk.VkDeviceCreateInfo.queue_ci_count]
				add x9, sp, frame.buf + 16
				str x9, [sp, frame.buf + 80 + vk.VkDeviceCreateInfo.p_queue_cis]
				mov w9, 1
				str w9, [sp, frame.buf + 80 + vk.VkDeviceCreateInfo.enabled_exts]
				add x9, sp, frame.buf + 64
				str x9, [sp, frame.buf + 80 + vk.VkDeviceCreateInfo.pp_ext_names]

				ldr x0, [x19, VkCtx.phys_dev]
				add x1, sp, frame.buf + 80
				mov x2, 0
				add x3, x19, VkCtx.device
				call [iat_vkCreateDevice] using x8
				cbnz w0, .vi_ret

				ldr x0, [x19, VkCtx.device]
				ldr w1, [x19, VkCtx.gfx_fam]
				mov w2, 0
				add x3, x19, VkCtx.queue
				call [iat_vkGetDeviceQueue] using x8

				// 5. Surface Caps, Format & Swapchain
				ldr x0, [x19, VkCtx.phys_dev]
				ldr x1, [x19, VkCtx.surface]
				add x2, sp, frame.buf
				call [iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR] using x8
				cbnz w0, .vi_ret

				ldr w22, [sp, frame.buf + 0]        // minImageCount
				cmp w22, 2
				b.ge .vi_sc_c
				mov w22, 2
			.vi_sc_c:
				ldr w25, [sp, frame.buf + 40]       // currentTransform
				ldr w9,  [sp, frame.buf + 48]       // supportedUsageFlags
				mov w10, vk.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
				tst w9, vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT
				b.eq .vi_no_ts
				orr w10, w10, vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT
			.vi_no_ts:
				str x10, [x19, VkCtx.sc_usage]

				mov w9, 16
				str w9, [sp, frame.buf + 64]
				ldr x0, [x19, VkCtx.phys_dev]
				ldr x1, [x19, VkCtx.surface]
				add x2, sp, frame.buf + 64
				add x3, sp, frame.buf + 80          // 16 * 8 = 128B (buf+80..207)
				call [iat_vkGetPhysicalDeviceSurfaceFormatsKHR] using x8

				ldr w20, [sp, frame.buf + 80]       // default format
				ldr w21, [sp, frame.buf + 84]       // default colorSpace
				ldr w26, [sp, frame.buf + 64]       // count
				mov w9, 0
				add x10, sp, frame.buf + 80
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

				add x0, sp, frame.buf + 224
				mov x1, vk.VkSwapchainCreateInfoKHR.SIZE
				bl _vkw_zero
				movi w9, vk.VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR
				str w9,  [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.s_type]
				ldr x9,  [x19, VkCtx.surface]
				str x9,  [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.surface]
				str w22, [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.min_image_count]
				str w20, [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.image_format]
				str w21, [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.image_color_space]
				str w23, [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.extent_w]
				str w24, [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.extent_h]
				mov w9, 1
				str w9,  [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.image_array_layers]
				ldr w9,  [x19, VkCtx.sc_usage]
				str w9,  [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.image_usage]
				str w25, [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.pre_transform]
				mov w9, vk.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
				str w9,  [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.composite_alpha]
				mov w9, vk.VK_PRESENT_MODE_FIFO_KHR
				str w9,  [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.present_mode]
				mov w9, 1
				str w9,  [sp, frame.buf + 224 + vk.VkSwapchainCreateInfoKHR.clipped]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf + 224
				mov x2, 0
				add x3, x19, VkCtx.swapchain
				call [iat_vkCreateSwapchainKHR] using x8
				cbnz w0, .vi_ret

				mov w9, 8
				str w9, [sp, frame.buf]
				ldr x0, [x19, VkCtx.device]
				ldr x1, [x19, VkCtx.swapchain]
				add x2, sp, frame.buf
				add x3, x19, VKCTX_SC_IMGS_OFF
				call [iat_vkGetSwapchainImagesKHR] using x8
				ldr w20, [sp, frame.buf]
				str x20, [x19, VkCtx.sc_img_cnt]

				mov w21, 0
			.vi_scv:
				cmp w21, w20
				b.hs .vi_depth
				add x0, sp, frame.buf
				mov x1, vk.VkImageViewCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.s_type]
				add x10, x19, VKCTX_SC_IMGS_OFF
				ldr x9, [x10, x21, lsl 3]
				str x9, [sp, frame.buf + vk.VkImageViewCreateInfo.image]
				mov w9, vk.VK_IMAGE_VIEW_TYPE_2D
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.view_type]
				ldr w9, [x19, VkCtx.sc_format]
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.format]
				mov w9, vk.VK_IMAGE_ASPECT_COLOR_BIT
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.aspect_mask]
				mov w9, 1
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.level_count]
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.layer_count]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VKCTX_SC_VIEWS_OFF
				add x3, x3, x21, lsl 3
				call [iat_vkCreateImageView] using x8
				cbnz w0, .vi_ret
				add w21, w21, 1
				b .vi_scv

				// 6. D32_SFLOAT Depth Buffer
			.vi_depth:
				add x0, sp, frame.buf
				mov x1, vk.VkImageCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_IMAGE_CREATE_INFO
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.s_type]
				mov w9, vk.VK_IMAGE_TYPE_2D
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.image_type]
				mov w9, vk.VK_FORMAT_D32_SFLOAT
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.format]
				str w23, [sp, frame.buf + vk.VkImageCreateInfo.extent_w]
				str w24, [sp, frame.buf + vk.VkImageCreateInfo.extent_h]
				mov w9, 1
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.extent_d]
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.mip_levels]
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.array_layers]
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.samples]
				mov w9, vk.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.usage]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.depth_img
				call [iat_vkCreateImage] using x8
				cbnz w0, .vi_ret

				ldr x0, [x19, VkCtx.device]
				ldr x1, [x19, VkCtx.depth_img]
				add x2, sp, frame.buf + 96
				call [iat_vkGetImageMemoryRequirements] using x8

				add x0, x19, VKCTX_MEM_PROPS_OFF
				ldr w1, [sp, frame.buf + 96 + vk.VkMemoryRequirements.mem_type_bits]
				mov w2, vk.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT
				bl vkrt.find_memory_type
				cmp w0, -1
				b.ne .vi_da
				mov w0, -13
				b .vi_ret
			.vi_da:
				mov w9, vk.VK_STYPE_MEMORY_ALLOCATE_INFO
				str w9,  [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo.s_type]
				str wzr, [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo._pad0]
				str xzr, [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo.p_next]
				ldr x10, [sp, frame.buf + 96 + vk.VkMemoryRequirements.size]
				str x10, [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo.alloc_size]
				str w0,  [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo.mem_type_index]
				str wzr, [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo._pad1]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf + 128
				mov x2, 0
				add x3, x19, VkCtx.depth_mem
				call [iat_vkAllocateMemory] using x8
				cbnz w0, .vi_ret

				ldr x0, [x19, VkCtx.device]
				ldr x1, [x19, VkCtx.depth_img]
				ldr x2, [x19, VkCtx.depth_mem]
				mov x3, 0
				call [iat_vkBindImageMemory] using x8
				cbnz w0, .vi_ret

				add x0, sp, frame.buf
				mov x1, vk.VkImageViewCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.s_type]
				ldr x9, [x19, VkCtx.depth_img]
				str x9, [sp, frame.buf + vk.VkImageViewCreateInfo.image]
				mov w9, vk.VK_IMAGE_VIEW_TYPE_2D
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.view_type]
				mov w9, vk.VK_FORMAT_D32_SFLOAT
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.format]
				mov w9, vk.VK_IMAGE_ASPECT_DEPTH_BIT
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.aspect_mask]
				mov w9, 1
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.level_count]
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.layer_count]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.depth_view
				call [iat_vkCreateImageView] using x8
				cbnz w0, .vi_ret

				// 7. Render Pass & Framebuffers
				add x0, sp, frame.buf
				mov x1, 288
				bl _vkw_zero

				ldr w9, [x19, VkCtx.sc_format]
				str w9, [sp, frame.buf + vk.VkAttachmentDescription.format]
				mov w9, vk.VK_SAMPLE_COUNT_1_BIT
				str w9, [sp, frame.buf + vk.VkAttachmentDescription.samples]
				mov w9, vk.VK_ATTACHMENT_LOAD_OP_CLEAR
				str w9, [sp, frame.buf + vk.VkAttachmentDescription.load_op]
				mov w9, vk.VK_ATTACHMENT_STORE_OP_STORE
				str w9, [sp, frame.buf + vk.VkAttachmentDescription.store_op]
				mov w9, vk.VK_ATTACHMENT_LOAD_OP_DONT_CARE
				str w9, [sp, frame.buf + vk.VkAttachmentDescription.stencil_load_op]
				mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
				str w9, [sp, frame.buf + vk.VkAttachmentDescription.stencil_store_op]
				movi w9, vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
				str w9, [sp, frame.buf + vk.VkAttachmentDescription.final_layout]

				mov w9, vk.VK_FORMAT_D32_SFLOAT
				str w9, [sp, frame.buf + 36 + vk.VkAttachmentDescription.format]
				mov w9, vk.VK_SAMPLE_COUNT_1_BIT
				str w9, [sp, frame.buf + 36 + vk.VkAttachmentDescription.samples]
				mov w9, vk.VK_ATTACHMENT_LOAD_OP_CLEAR
				str w9, [sp, frame.buf + 36 + vk.VkAttachmentDescription.load_op]
				mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
				str w9, [sp, frame.buf + 36 + vk.VkAttachmentDescription.store_op]
				mov w9, vk.VK_ATTACHMENT_LOAD_OP_DONT_CARE
				str w9, [sp, frame.buf + 36 + vk.VkAttachmentDescription.stencil_load_op]
				mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
				str w9, [sp, frame.buf + 36 + vk.VkAttachmentDescription.stencil_store_op]
				mov w9, vk.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
				str w9, [sp, frame.buf + 36 + vk.VkAttachmentDescription.final_layout]

				mov w9, vk.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
				str w9, [sp, frame.buf + 80 + vk.VkAttachmentReference.layout]
				mov w9, 1
				str w9, [sp, frame.buf + 88 + vk.VkAttachmentReference.attachment]
				mov w9, vk.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
				str w9, [sp, frame.buf + 88 + vk.VkAttachmentReference.layout]

				mov w9, 1
				str w9, [sp, frame.buf + 96 + vk.VkSubpassDescription.color_count]
				add x9, sp, frame.buf + 80
				str x9, [sp, frame.buf + 96 + vk.VkSubpassDescription.p_color_atts]
				add x9, sp, frame.buf + 88
				str x9, [sp, frame.buf + 96 + vk.VkSubpassDescription.p_depth_att]

				mov w9, -1
				str w9, [sp, frame.buf + 176 + vk.VkSubpassDependency.src_subpass]
				mov w9, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT | vk.VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT
				str w9, [sp, frame.buf + 176 + vk.VkSubpassDependency.src_stage_mask]
				str w9, [sp, frame.buf + 176 + vk.VkSubpassDependency.dst_stage_mask]
				mov w9, vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | vk.VK_ACCESS_DEPTH_STENCIL_ATT_WRITE_BIT
				str w9, [sp, frame.buf + 176 + vk.VkSubpassDependency.dst_access_mask]

				mov w9, vk.VK_STYPE_RENDER_PASS_CREATE_INFO
				str w9, [sp, frame.buf + 208 + vk.VkRenderPassCreateInfo.s_type]
				mov w9, 2
				str w9, [sp, frame.buf + 208 + vk.VkRenderPassCreateInfo.attachment_count]
				add x9, sp, frame.buf
				str x9, [sp, frame.buf + 208 + vk.VkRenderPassCreateInfo.p_attachments]
				mov w9, 1
				str w9, [sp, frame.buf + 208 + vk.VkRenderPassCreateInfo.subpass_count]
				add x9, sp, frame.buf + 96
				str x9, [sp, frame.buf + 208 + vk.VkRenderPassCreateInfo.p_subpasses]
				mov w9, 1
				str w9, [sp, frame.buf + 208 + vk.VkRenderPassCreateInfo.dep_count]
				add x9, sp, frame.buf + 176
				str x9, [sp, frame.buf + 208 + vk.VkRenderPassCreateInfo.p_deps]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf + 208
				mov x2, 0
				add x3, x19, VkCtx.render_pass
				call [iat_vkCreateRenderPass] using x8
				cbnz w0, .vi_ret

				ldr w20, [x19, VkCtx.sc_img_cnt]
				mov w21, 0
			.vi_fb:
				cmp w21, w20
				b.hs .vi_cmd
				add x10, x19, VKCTX_SC_VIEWS_OFF
				ldr x9, [x10, x21, lsl 3]
				str x9, [sp, frame.buf]
				ldr x9, [x19, VkCtx.depth_view]
				str x9, [sp, frame.buf + 8]

				add x0, sp, frame.buf + 16
				mov x1, vk.VkFramebufferCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_FRAMEBUFFER_CREATE_INFO
				str w9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.s_type]
				ldr x9,  [x19, VkCtx.render_pass]
				str x9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.render_pass]
				mov w9, 2
				str w9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.attachment_count]
				add x9, sp, frame.buf
				str x9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.p_attachments]
				str w23, [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.width]
				str w24, [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.height]
				mov w9, 1
				str w9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.layers]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf + 16
				mov x2, 0
				add x3, x19, VKCTX_SC_FBS_OFF
				add x3, x3, x21, lsl 3
				call [iat_vkCreateFramebuffer] using x8
				cbnz w0, .vi_ret
				add w21, w21, 1
				b .vi_fb

				// 8. Command Pool, Command Buffer, Semaphores & Signaled Fence
			.vi_cmd:
				add x0, sp, frame.buf
				mov x1, vk.VkCommandPoolCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_COMMAND_POOL_CREATE_INFO
				str w9, [sp, frame.buf + vk.VkCommandPoolCreateInfo.s_type]
				mov w9, vk.VK_COMMAND_POOL_CREATE_RESET_CB_BIT
				str w9, [sp, frame.buf + vk.VkCommandPoolCreateInfo.flags]
				ldr w9, [x19, VkCtx.gfx_fam]
				str w9, [sp, frame.buf + vk.VkCommandPoolCreateInfo.queue_family]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.cmd_pool
				call [iat_vkCreateCommandPool] using x8
				cbnz w0, .vi_ret

				add x0, sp, frame.buf
				mov x1, vk.VkCommandBufferAllocateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_COMMAND_BUFFER_ALLOCATE_INFO
				str w9, [sp, frame.buf + vk.VkCommandBufferAllocateInfo.s_type]
				ldr x9, [x19, VkCtx.cmd_pool]
				str x9, [sp, frame.buf + vk.VkCommandBufferAllocateInfo.command_pool]
				mov w9, 1
				str w9, [sp, frame.buf + vk.VkCommandBufferAllocateInfo.count]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				add x2, x19, VkCtx.cmd_buf
				call [iat_vkAllocateCommandBuffers] using x8
				cbnz w0, .vi_ret

				mov w9, vk.VK_STYPE_SEMAPHORE_CREATE_INFO
				str w9,  [sp, frame.buf + 0]
				str wzr, [sp, frame.buf + 4]
				str xzr, [sp, frame.buf + 8]
				str wzr, [sp, frame.buf + 16]
				str wzr, [sp, frame.buf + 20]
				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.sem_avail
				call [iat_vkCreateSemaphore] using x8
				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.sem_done
				call [iat_vkCreateSemaphore] using x8

				mov w9, vk.VK_STYPE_FENCE_CREATE_INFO
				str w9,  [sp, frame.buf + 0]
				str wzr, [sp, frame.buf + 4]
				str xzr, [sp, frame.buf + 8]
				mov w9, vk.VK_FENCE_CREATE_SIGNALED_BIT
				str w9,  [sp, frame.buf + 16]
				str wzr, [sp, frame.buf + 20]
				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.fence
				call [iat_vkCreateFence] using x8
			.vi_ret:
			end
			ret

			// create_shader_module(x0=device, x1=spv_ptr, x2=spv_bytes, x3=VkShaderModule* out) -> w0=VkResult
			align 4
		create_shader_module:
			frame save x29, x30, locals(smci: vk.VkShaderModuleCreateInfo) align 16
				mov w9, vk.VK_STYPE_SHADER_MODULE_CREATE_INFO
				str w9,  [sp, frame.smci + vk.VkShaderModuleCreateInfo.s_type]
				str wzr, [sp, frame.smci + vk.VkShaderModuleCreateInfo._pad0]
				str xzr, [sp, frame.smci + vk.VkShaderModuleCreateInfo.p_next]
				str wzr, [sp, frame.smci + vk.VkShaderModuleCreateInfo.flags]
				str wzr, [sp, frame.smci + vk.VkShaderModuleCreateInfo._pad1]
				str x2,  [sp, frame.smci + vk.VkShaderModuleCreateInfo.code_size]
				str x1,  [sp, frame.smci + vk.VkShaderModuleCreateInfo.p_code]
				add x1, sp, frame.smci
				mov x2, 0
				call [iat_vkCreateShaderModule] using x8
			end
			ret

			// create_pnc_pipeline(x0=VkCtx*, x1=vs_mod, x2=fs_mod, w3=vs_push_bytes) -> w0=VkResult
			// Creates PipelineLayout (with vertex push constants) & GraphicsPipeline for VertexPNC (36B).
			align 4
		create_pnc_pipeline:
			frame save x29, x30, x19..x22, locals(pcr: u8[16], plci: u8[48], pipe: u8[0x380]) align 16
				mov x19, x0                 // VkCtx*
				mov x21, x1                 // vs_mod
				mov x22, x2                 // fs_mod

				// PipelineLayout with vertex push constant range
				mov w9, vk.VK_SHADER_STAGE_VERTEX_BIT
				str w9,  [sp, frame.pcr + vk.VkPushConstantRange.stage_flags]
				str wzr, [sp, frame.pcr + vk.VkPushConstantRange.offset]
				str w3,  [sp, frame.pcr + vk.VkPushConstantRange.size]

				add x0, sp, frame.plci
				mov x1, vk.VkPipelineLayoutCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_PIPELINE_LAYOUT_CREATE_INFO
				str w9, [sp, frame.plci + vk.VkPipelineLayoutCreateInfo.s_type]
				mov w9, 1
				str w9, [sp, frame.plci + vk.VkPipelineLayoutCreateInfo.push_const_count]
				add x9, sp, frame.pcr
				str x9, [sp, frame.plci + vk.VkPipelineLayoutCreateInfo.p_push_consts]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.plci
				mov x2, 0
				add x3, x19, VkCtx.pipe_layout
				call [iat_vkCreatePipelineLayout] using x8
				cbnz w0, .vp_ret

				// Zero pipeline struct block (896B)
				add x20, sp, frame.pipe
				mov x0, x20
				mov x1, 0x380
				bl _vkw_zero

				// Stage 0: Vertex
				mov w9, vk.VK_STYPE_PIPELINE_SHADER_STAGE_CI
				str w9,  [x20, 0x000 + vk.VkPipelineShaderStageCI.s_type]
				mov w9, vk.VK_SHADER_STAGE_VERTEX_BIT
				str w9,  [x20, 0x000 + vk.VkPipelineShaderStageCI.stage]
				str x21, [x20, 0x000 + vk.VkPipelineShaderStageCI.module]
				addr x9, s_vk_main
				str x9,  [x20, 0x000 + vk.VkPipelineShaderStageCI.p_name]

				// Stage 1: Fragment
				mov w9, vk.VK_STYPE_PIPELINE_SHADER_STAGE_CI
				str w9,  [x20, 0x030 + vk.VkPipelineShaderStageCI.s_type]
				mov w9, vk.VK_SHADER_STAGE_FRAGMENT_BIT
				str w9,  [x20, 0x030 + vk.VkPipelineShaderStageCI.stage]
				str x22, [x20, 0x030 + vk.VkPipelineShaderStageCI.module]
				addr x9, s_vk_main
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
				movi w11, 0x3F800000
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
				call [iat_vkCreateGraphicsPipelines] using x8
			.vp_ret:
			end
			ret

			// create_host_buffer(x0=VkCtx*, x1=size, w2=usage, x3=&out_buf, x4=&out_mem, x5=&out_ptr) -> w0=VkResult
			align 4
		create_host_buffer:
			frame save x29, x30, x19..x24, locals(bci: u8[64], req: vk.VkMemoryRequirements, mai: vk.VkMemoryAllocateInfo) align 16
				mov x19, x0                 // VkCtx*
				mov x20, x1                 // size
				mov w24, w2                 // usage
				mov x21, x3                 // &buf
				mov x22, x4                 // &mem
				mov x23, x5                 // &ptr

				add x0, sp, frame.bci
				mov x1, vk.VkBufferCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_BUFFER_CREATE_INFO
				str w9,  [sp, frame.bci + vk.VkBufferCreateInfo.s_type]
				str x20, [sp, frame.bci + vk.VkBufferCreateInfo.size]
				str w24, [sp, frame.bci + vk.VkBufferCreateInfo.usage]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.bci
				mov x2, 0
				mov x3, x21
				call [iat_vkCreateBuffer] using x8
				cbnz w0, .hb_ret

				ldr x0, [x19, VkCtx.device]
				ldr x1, [x21]
				add x2, sp, frame.req
				call [iat_vkGetBufferMemoryRequirements] using x8

				add x0, x19, VKCTX_MEM_PROPS_OFF
				ldr w1, [sp, frame.req + vk.VkMemoryRequirements.mem_type_bits]
				mov w2, vk.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
				bl vkrt.find_memory_type
				cmp w0, -1
				b.ne .hb_al
				mov w0, -13
				b .hb_ret
			.hb_al:
				mov w9, vk.VK_STYPE_MEMORY_ALLOCATE_INFO
				str w9,  [sp, frame.mai + vk.VkMemoryAllocateInfo.s_type]
				str wzr, [sp, frame.mai + vk.VkMemoryAllocateInfo._pad0]
				str xzr, [sp, frame.mai + vk.VkMemoryAllocateInfo.p_next]
				ldr x10, [sp, frame.req + vk.VkMemoryRequirements.size]
				str x10, [sp, frame.mai + vk.VkMemoryAllocateInfo.alloc_size]
				str w0,  [sp, frame.mai + vk.VkMemoryAllocateInfo.mem_type_index]
				str wzr, [sp, frame.mai + vk.VkMemoryAllocateInfo._pad1]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.mai
				mov x2, 0
				mov x3, x22
				call [iat_vkAllocateMemory] using x8
				cbnz w0, .hb_ret

				ldr x0, [x19, VkCtx.device]
				ldr x1, [x21]
				ldr x2, [x22]
				mov x3, 0
				call [iat_vkBindBufferMemory] using x8
				cbnz w0, .hb_ret

				ldr x0, [x19, VkCtx.device]
				ldr x1, [x22]
				mov x2, 0
				mov x3, x20
				mov w4, 0
				mov x5, x23
				call [iat_vkMapMemory] using x8
			.hb_ret:
			end
			ret

			// begin_frame(x0=VkCtx*, x1=clear_vals_32b_ptr) -> w0=swapchain_img_idx
			align 4
		begin_frame:
			frame save x29, x30, x19..x22, locals(img_idx: u32, _p0: u32, bi: u8[80]) align 16
				mov x19, x0                 // VkCtx*
				mov x20, x1                 // clear_vals

				ldr x0, [x19, VkCtx.device]
				mov w1, 1
				add x2, x19, VkCtx.fence
				mov w3, 1
				mov x4, -1
				call [iat_vkWaitForFences] using x8

				ldr x0, [x19, VkCtx.device]
				mov w1, 1
				add x2, x19, VkCtx.fence
				call [iat_vkResetFences] using x8

				ldr x0, [x19, VkCtx.device]
				ldr x1, [x19, VkCtx.swapchain]
				mov x2, -1
				ldr x3, [x19, VkCtx.sem_avail]
				mov x4, 0
				add x5, sp, frame.img_idx
				call [iat_vkAcquireNextImageKHR] using x8
				ldr w21, [sp, frame.img_idx]

				ldr x22, [x19, VkCtx.cmd_buf]
				mov x0, x22
				mov w1, 0
				call [iat_vkResetCommandBuffer] using x8

				add x0, sp, frame.bi
				mov x1, vk.VkCommandBufferBeginInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_COMMAND_BUFFER_BEGIN_INFO
				str w9, [sp, frame.bi + vk.VkCommandBufferBeginInfo.s_type]
				mov x0, x22
				add x1, sp, frame.bi
				call [iat_vkBeginCommandBuffer] using x8

				add x0, sp, frame.bi
				mov x1, vk.VkRenderPassBeginInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_RENDER_PASS_BEGIN_INFO
				str w9,  [sp, frame.bi + vk.VkRenderPassBeginInfo.s_type]
				ldr x9,  [x19, VkCtx.render_pass]
				str x9,  [sp, frame.bi + vk.VkRenderPassBeginInfo.render_pass]
				add x10, x19, VKCTX_SC_FBS_OFF
				ldr x9,  [x10, x21, lsl 3]
				str x9,  [sp, frame.bi + vk.VkRenderPassBeginInfo.framebuffer]
				ldr w9,  [x19, VkCtx.width]
				str w9,  [sp, frame.bi + vk.VkRenderPassBeginInfo.area_w]
				ldr w9,  [x19, VkCtx.height]
				str w9,  [sp, frame.bi + vk.VkRenderPassBeginInfo.area_h]
				mov w9, 2
				str w9,  [sp, frame.bi + vk.VkRenderPassBeginInfo.clear_count]
				str x20, [sp, frame.bi + vk.VkRenderPassBeginInfo.p_clears]

				mov x0, x22
				add x1, sp, frame.bi
				mov w2, vk.VK_SUBPASS_CONTENTS_INLINE
				call [iat_vkCmdBeginRenderPass] using x8

				mov x0, x22
				mov w1, vk.VK_PIPELINE_BIND_POINT_GRAPHICS
				ldr x2, [x19, VkCtx.pipeline]
				call [iat_vkCmdBindPipeline] using x8

				mov w0, w21
			end
			ret

			// draw_pnc(x0=VkCtx*, x1=&vb_buf, x2=ib_buf, x3=push_ptr, w4=push_bytes, w5=num_indices)
			align 4
		draw_pnc:
			frame save x29, x30, x19..x24, locals(vb_off: u64) align 16
				mov x19, x0                 // VkCtx*
				mov x20, x2                 // ib_buf
				mov x21, x3                 // push_ptr
				mov w22, w4                 // push_bytes
				mov w23, w5                 // num_indices
				ldr x24, [x19, VkCtx.cmd_buf]

				str xzr, [sp, frame.vb_off]
				mov x3, x1                  // &vb_buf (save before zeroing w1!)
				mov x0, x24
				mov w1, 0
				mov w2, 1
				add x4, sp, frame.vb_off
				call [iat_vkCmdBindVertexBuffers] using x8

				mov x0, x24
				mov x1, x20
				mov x2, 0
				mov w3, vk.VK_INDEX_TYPE_UINT16
				call [iat_vkCmdBindIndexBuffer] using x8

				mov x0, x24
				ldr x1, [x19, VkCtx.pipe_layout]
				mov w2, vk.VK_SHADER_STAGE_VERTEX_BIT
				mov w3, 0
				mov w4, w22
				mov x5, x21
				call [iat_vkCmdPushConstants] using x8

				mov x0, x24
				mov w1, w23
				mov w2, 1
				mov w3, 0
				mov w4, 0
				mov w5, 0
				call [iat_vkCmdDrawIndexed] using x8
			end
			ret

			// end_frame(x0=VkCtx*, w1=img_idx, x2=rb_buf_or_0)
			// Ends render pass, optionally copies swapchain image -> rb_buf, submits, presents & waits fence if rb_buf != 0.
			align 4
		end_frame:
			frame save x29, x30, x19..x22, outargs 16, locals(img_idx: u32, wait_stage: u32, submit: u8[80], barrier: u8[80], copy: u8[64], bdesc: vkrt.VkImageBarrierDesc) align 16
				mov x19, x0                 // VkCtx*
				mov w21, w1                 // img_idx
				str w21, [sp, frame.img_idx]
				mov x20, x2                 // rb_buf_or_0
				ldr x22, [x19, VkCtx.cmd_buf]

				mov x0, x22
				call [iat_vkCmdEndRenderPass] using x8

				cbz x20, .vef_endcb

				// Barrier 1: PRESENT_SRC_KHR -> TRANSFER_SRC_OPTIMAL
				add x10, x19, VKCTX_SC_IMGS_OFF
				ldr x9, [x10, x21, lsl 3]
				str x9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.image]
				mov w9, vk.VK_IMAGE_ASPECT_COLOR_BIT
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.aspect_mask]
				movi w9, vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.old_layout]
				mov w9, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.new_layout]
				mov w9, vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.src_access]
				mov w9, vk.VK_ACCESS_TRANSFER_READ_BIT
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.dst_access]
				add x0, sp, frame.barrier
				add x1, sp, frame.bdesc
				bl vkrt.fill_image_barrier

				mov x9, 1
				str x9, [sp, 0]
				add x9, sp, frame.barrier
				str x9, [sp, 8]
				mov x0, x22
				mov w1, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT
				mov w2, vk.VK_PIPELINE_STAGE_TRANSFER_BIT
				mov w3, 0
				mov w4, 0
				mov x5, 0
				mov w6, 0
				mov x7, 0
				call [iat_vkCmdPipelineBarrier] using x8

				add x0, sp, frame.copy
				ldr w1, [x19, VkCtx.width]
				ldr w2, [x19, VkCtx.height]
				bl vkrt.fill_buffer_image_copy

				add x10, x19, VKCTX_SC_IMGS_OFF
				ldr x1, [x10, x21, lsl 3]
				mov x0, x22
				mov w2, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
				mov x3, x20
				mov w4, 1
				add x5, sp, frame.copy
				call [iat_vkCmdCopyImageToBuffer] using x8

				// Barrier 2: TRANSFER_SRC_OPTIMAL -> PRESENT_SRC_KHR
				add x10, x19, VKCTX_SC_IMGS_OFF
				ldr x9, [x10, x21, lsl 3]
				str x9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.image]
				mov w9, vk.VK_IMAGE_ASPECT_COLOR_BIT
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.aspect_mask]
				mov w9, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.old_layout]
				movi w9, vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.new_layout]
				mov w9, vk.VK_ACCESS_TRANSFER_READ_BIT
				str w9, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.src_access]
				str wzr, [sp, frame.bdesc + vkrt.VkImageBarrierDesc.dst_access]
				add x0, sp, frame.barrier
				add x1, sp, frame.bdesc
				bl vkrt.fill_image_barrier

				mov x9, 1
				str x9, [sp, 0]
				add x9, sp, frame.barrier
				str x9, [sp, 8]
				mov x0, x22
				mov w1, vk.VK_PIPELINE_STAGE_TRANSFER_BIT
				mov w2, vk.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT
				mov w3, 0
				mov w4, 0
				mov x5, 0
				mov w6, 0
				mov x7, 0
				call [iat_vkCmdPipelineBarrier] using x8

			.vef_endcb:
				mov x0, x22
				call [iat_vkEndCommandBuffer] using x8

				add x0, sp, frame.submit
				mov x1, vk.VkSubmitInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT
				str w9, [sp, frame.wait_stage]
				mov w9, vk.VK_STYPE_SUBMIT_INFO
				str w9, [sp, frame.submit + vk.VkSubmitInfo.s_type]
				mov w9, 1
				str w9, [sp, frame.submit + vk.VkSubmitInfo.wait_sem_count]
				add x9, x19, VkCtx.sem_avail
				str x9, [sp, frame.submit + vk.VkSubmitInfo.p_wait_sems]
				add x9, sp, frame.wait_stage
				str x9, [sp, frame.submit + vk.VkSubmitInfo.p_wait_stages]
				mov w9, 1
				str w9, [sp, frame.submit + vk.VkSubmitInfo.cmd_buf_count]
				add x9, x19, VkCtx.cmd_buf
				str x9, [sp, frame.submit + vk.VkSubmitInfo.p_cmd_bufs]
				mov w9, 1
				str w9, [sp, frame.submit + vk.VkSubmitInfo.sig_sem_count]
				add x9, x19, VkCtx.sem_done
				str x9, [sp, frame.submit + vk.VkSubmitInfo.p_sig_sems]

				ldr x0, [x19, VkCtx.queue]
				mov w1, 1
				add x2, sp, frame.submit
				ldr x3, [x19, VkCtx.fence]
				call [iat_vkQueueSubmit] using x8

				add x0, sp, frame.barrier
				mov x1, vk.VkPresentInfoKHR.SIZE
				bl _vkw_zero
				movi w9, vk.VK_STYPE_PRESENT_INFO_KHR
				str w9, [sp, frame.barrier + vk.VkPresentInfoKHR.s_type]
				mov w9, 1
				str w9, [sp, frame.barrier + vk.VkPresentInfoKHR.wait_sem_count]
				add x9, x19, VkCtx.sem_done
				str x9, [sp, frame.barrier + vk.VkPresentInfoKHR.p_wait_sems]
				mov w9, 1
				str w9, [sp, frame.barrier + vk.VkPresentInfoKHR.swapchain_count]
				add x9, x19, VkCtx.swapchain
				str x9, [sp, frame.barrier + vk.VkPresentInfoKHR.p_swapchains]
				add x9, sp, frame.img_idx
				str x9, [sp, frame.barrier + vk.VkPresentInfoKHR.p_image_indices]

				ldr x0, [x19, VkCtx.queue]
				add x1, sp, frame.barrier
				call [iat_vkQueuePresentKHR] using x8

				cbz x20, .vef_ret
				ldr x0, [x19, VkCtx.device]
				mov w1, 1
				add x2, x19, VkCtx.fence
				mov w3, 1
				mov x4, -1
				call [iat_vkWaitForFences] using x8
			.vef_ret:
			end
			ret

			// resize(x0=VkCtx*, w1=new_width, w2=new_height) -> w0=VkResult
			// Waits idle, destroys old framebuffers/views/depth/swapchain, and recreates them at (new_width, new_height).
			align 4
		resize:
			frame save x29, x30, x19..x25, locals(buf: u8[368], old_sc: u64) align 16
				mov x19, x0                 // VkCtx*
				mov w23, w1                 // new_width
				mov w24, w2                 // new_height
				cbz w23, .vr_bad
				cbz w24, .vr_bad

				ldr x0, [x19, VkCtx.device]
				call [iat_vkDeviceWaitIdle] using x8

				// Destroy old framebuffers & swapchain image views
				ldr w20, [x19, VkCtx.sc_img_cnt]
				mov w21, 0
			.vr_dfb:
				cmp w21, w20
				b.hs .vr_ddepth
				ldr x0, [x19, VkCtx.device]
				add x10, x19, VKCTX_SC_FBS_OFF
				ldr x1, [x10, x21, lsl 3]
				cbz x1, .vr_dv
				mov x2, 0
				call [iat_vkDestroyFramebuffer] using x8
			.vr_dv:
				ldr x0, [x19, VkCtx.device]
				add x10, x19, VKCTX_SC_VIEWS_OFF
				ldr x1, [x10, x21, lsl 3]
				cbz x1, .vr_dnx
				mov x2, 0
				call [iat_vkDestroyImageView] using x8
			.vr_dnx:
				add w21, w21, 1
				b .vr_dfb

			.vr_ddepth:
				ldr x1, [x19, VkCtx.depth_view]
				cbz x1, .vr_ddi
				ldr x0, [x19, VkCtx.device]
				mov x2, 0
				call [iat_vkDestroyImageView] using x8
			.vr_ddi:
				ldr x1, [x19, VkCtx.depth_img]
				cbz x1, .vr_ddm
				ldr x0, [x19, VkCtx.device]
				mov x2, 0
				call [iat_vkDestroyImage] using x8
			.vr_ddm:
				ldr x1, [x19, VkCtx.depth_mem]
				cbz x1, .vr_caps
				ldr x0, [x19, VkCtx.device]
				mov x2, 0
				call [iat_vkFreeMemory] using x8

			.vr_caps:
				ldr x9, [x19, VkCtx.swapchain]
				str x9, [sp, frame.old_sc]
				str w23, [x19, VkCtx.width]
				str w24, [x19, VkCtx.height]

				ldr x0, [x19, VkCtx.phys_dev]
				ldr x1, [x19, VkCtx.surface]
				add x2, sp, frame.buf
				call [iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR] using x8
				cbnz w0, .vr_ret
				ldr w22, [sp, frame.buf + 0]
				cmp w22, 2
				b.ge .vr_mc
				mov w22, 2
			.vr_mc:
				ldr w25, [sp, frame.buf + 40]

				add x0, sp, frame.buf + 128
				mov x1, vk.VkSwapchainCreateInfoKHR.SIZE
				bl _vkw_zero
				movi w9, vk.VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR
				str w9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.s_type]
				ldr x9,  [x19, VkCtx.surface]
				str x9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.surface]
				str w22, [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.min_image_count]
				ldr w9,  [x19, VkCtx.sc_format]
				str w9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.image_format]
				ldr w9,  [x19, VkCtx.sc_colorspace]
				str w9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.image_color_space]
				str w23, [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.extent_w]
				str w24, [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.extent_h]
				mov w9, 1
				str w9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.image_array_layers]
				ldr w9,  [x19, VkCtx.sc_usage]
				str w9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.image_usage]
				str w25, [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.pre_transform]
				mov w9, vk.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
				str w9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.composite_alpha]
				mov w9, vk.VK_PRESENT_MODE_FIFO_KHR
				str w9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.present_mode]
				mov w9, 1
				str w9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.clipped]
				ldr x9,  [sp, frame.old_sc]
				str x9,  [sp, frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.old_swapchain]

				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf + 128
				mov x2, 0
				add x3, x19, VkCtx.swapchain
				call [iat_vkCreateSwapchainKHR] using x8
				cbnz w0, .vr_ret

				ldr x1, [sp, frame.old_sc]
				cbz x1, .vr_imgs
				ldr x0, [x19, VkCtx.device]
				mov x2, 0
				call [iat_vkDestroySwapchainKHR] using x8

			.vr_imgs:
				mov w9, 8
				str w9, [sp, frame.buf]
				ldr x0, [x19, VkCtx.device]
				ldr x1, [x19, VkCtx.swapchain]
				add x2, sp, frame.buf
				add x3, x19, VKCTX_SC_IMGS_OFF
				call [iat_vkGetSwapchainImagesKHR] using x8
				ldr w20, [sp, frame.buf]
				str x20, [x19, VkCtx.sc_img_cnt]

				mov w21, 0
			.vr_scv:
				cmp w21, w20
				b.hs .vr_depth
				add x0, sp, frame.buf
				mov x1, vk.VkImageViewCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.s_type]
				add x10, x19, VKCTX_SC_IMGS_OFF
				ldr x9, [x10, x21, lsl 3]
				str x9, [sp, frame.buf + vk.VkImageViewCreateInfo.image]
				mov w9, vk.VK_IMAGE_VIEW_TYPE_2D
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.view_type]
				ldr w9, [x19, VkCtx.sc_format]
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.format]
				mov w9, vk.VK_IMAGE_ASPECT_COLOR_BIT
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.aspect_mask]
				mov w9, 1
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.level_count]
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.layer_count]
				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VKCTX_SC_VIEWS_OFF
				add x3, x3, x21, lsl 3
				call [iat_vkCreateImageView] using x8
				cbnz w0, .vr_ret
				add w21, w21, 1
				b .vr_scv

			.vr_depth:
				add x0, sp, frame.buf
				mov x1, vk.VkImageCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_IMAGE_CREATE_INFO
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.s_type]
				mov w9, vk.VK_IMAGE_TYPE_2D
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.image_type]
				mov w9, vk.VK_FORMAT_D32_SFLOAT
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.format]
				str w23, [sp, frame.buf + vk.VkImageCreateInfo.extent_w]
				str w24, [sp, frame.buf + vk.VkImageCreateInfo.extent_h]
				mov w9, 1
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.extent_d]
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.mip_levels]
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.array_layers]
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.samples]
				mov w9, vk.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
				str w9,  [sp, frame.buf + vk.VkImageCreateInfo.usage]
				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.depth_img
				call [iat_vkCreateImage] using x8
				cbnz w0, .vr_ret

				ldr x0, [x19, VkCtx.device]
				ldr x1, [x19, VkCtx.depth_img]
				add x2, sp, frame.buf + 96
				call [iat_vkGetImageMemoryRequirements] using x8
				add x0, x19, VKCTX_MEM_PROPS_OFF
				ldr w1, [sp, frame.buf + 96 + vk.VkMemoryRequirements.mem_type_bits]
				mov w2, vk.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT
				bl vkrt.find_memory_type
				cmp w0, -1
				b.ne .vr_da
				mov w0, -13
				b .vr_ret
			.vr_da:
				mov w9, vk.VK_STYPE_MEMORY_ALLOCATE_INFO
				str w9,  [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo.s_type]
				str wzr, [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo._pad0]
				str xzr, [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo.p_next]
				ldr x10, [sp, frame.buf + 96 + vk.VkMemoryRequirements.size]
				str x10, [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo.alloc_size]
				str w0,  [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo.mem_type_index]
				str wzr, [sp, frame.buf + 128 + vk.VkMemoryAllocateInfo._pad1]
				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf + 128
				mov x2, 0
				add x3, x19, VkCtx.depth_mem
				call [iat_vkAllocateMemory] using x8
				cbnz w0, .vr_ret
				ldr x0, [x19, VkCtx.device]
				ldr x1, [x19, VkCtx.depth_img]
				ldr x2, [x19, VkCtx.depth_mem]
				mov x3, 0
				call [iat_vkBindImageMemory] using x8
				cbnz w0, .vr_ret

				add x0, sp, frame.buf
				mov x1, vk.VkImageViewCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.s_type]
				ldr x9, [x19, VkCtx.depth_img]
				str x9, [sp, frame.buf + vk.VkImageViewCreateInfo.image]
				mov w9, vk.VK_IMAGE_VIEW_TYPE_2D
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.view_type]
				mov w9, vk.VK_FORMAT_D32_SFLOAT
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.format]
				mov w9, vk.VK_IMAGE_ASPECT_DEPTH_BIT
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.aspect_mask]
				mov w9, 1
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.level_count]
				str w9, [sp, frame.buf + vk.VkImageViewCreateInfo.layer_count]
				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf
				mov x2, 0
				add x3, x19, VkCtx.depth_view
				call [iat_vkCreateImageView] using x8
				cbnz w0, .vr_ret

				ldr w20, [x19, VkCtx.sc_img_cnt]
				mov w21, 0
			.vr_fb:
				cmp w21, w20
				b.hs .vr_ok
				add x10, x19, VKCTX_SC_VIEWS_OFF
				ldr x9, [x10, x21, lsl 3]
				str x9, [sp, frame.buf]
				ldr x9, [x19, VkCtx.depth_view]
				str x9, [sp, frame.buf + 8]
				add x0, sp, frame.buf + 16
				mov x1, vk.VkFramebufferCreateInfo.SIZE
				bl _vkw_zero
				mov w9, vk.VK_STYPE_FRAMEBUFFER_CREATE_INFO
				str w9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.s_type]
				ldr x9,  [x19, VkCtx.render_pass]
				str x9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.render_pass]
				mov w9, 2
				str w9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.attachment_count]
				add x9, sp, frame.buf
				str x9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.p_attachments]
				str w23, [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.width]
				str w24, [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.height]
				mov w9, 1
				str w9,  [sp, frame.buf + 16 + vk.VkFramebufferCreateInfo.layers]
				ldr x0, [x19, VkCtx.device]
				add x1, sp, frame.buf + 16
				mov x2, 0
				add x3, x19, VKCTX_SC_FBS_OFF
				add x3, x3, x21, lsl 3
				call [iat_vkCreateFramebuffer] using x8
				cbnz w0, .vr_ret
				add w21, w21, 1
				b .vr_fb
			.vr_ok:
				mov w0, 0
				b .vr_ret
			.vr_bad:
				mov w0, -1
			.vr_ret:
			end
			ret

			// create_staging_readback(x0=VkCtx*, x1=VkStagingBuf* out) -> w0=VkResult
			align 4
		create_staging_readback:
			frame save x29, x30, x19, x20 align 16
				mov x19, x0
				mov x20, x1
				ldr w9, [x19, VkCtx.width]
				ldr w10, [x19, VkCtx.height]
				umull x1, w9, w10
				lsl x1, x1, 2               // width * height * 4
				str x1, [x20, VkStagingBuf.size]
				mov w2, vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT
				add x3, x20, VkStagingBuf.buf
				add x4, x20, VkStagingBuf.mem
				add x5, x20, VkStagingBuf.ptr
				bl create_host_buffer
			end
			ret

			// shutdown(x0 = VkCtx*)
			align 4
		shutdown:
			frame save x29, x30, x19 align 16
				mov x19, x0
				ldr x0, [x19, VkCtx.device]
				call [iat_vkDeviceWaitIdle] using x8
				ldr x0, [x19, VkCtx.device]
				ldr x1, [x19, VkCtx.swapchain]
				mov x2, 0
				call [iat_vkDestroySwapchainKHR] using x8
				ldr x0, [x19, VkCtx.device]
				mov x1, 0
				call [iat_vkDestroyDevice] using x8
				ldr x0, [x19, VkCtx.instance]
				ldr x1, [x19, VkCtx.surface]
				mov x2, 0
				call [iat_vkDestroySurfaceKHR] using x8
				ldr x0, [x19, VkCtx.instance]
				mov x1, 0
				call [iat_vkDestroyInstance] using x8
			end
			ret

		end

	elseif_arch x86_64

		region text, align=16

		_vkw_zero:
			test rdx, rdx
			jz .zr
		.zl:
			mov byte [rcx], 0
			inc rcx
			dec rdx
			jnz .zl
		.zr:
			ret

			// init(rcx=VkCtx* [912B], rdx=const VkWin32InitDesc*) -> eax=VkResult
		init:
			frame save rbx, rsi, rdi, r12, r13, r14, outargs 32, locals(buf: u8[368], hinst: u64, hwnd: u64), align 16
				mov rbx, rcx                // VkCtx*
				mov rax, [rdx + VkWin32InitDesc.hinst]
				mov [rsp + frame.hinst], rax
				mov rax, [rdx + VkWin32InitDesc.hwnd]
				mov [rsp + frame.hwnd], rax
				mov r12d, [rdx + VkWin32InitDesc.width]
				mov r13d, [rdx + VkWin32InitDesc.height]

				mov rcx, rbx
				mov edx, VKCTX_TOTAL_SIZE
				call _vkw_zero
				mov [rbx + VkCtx.width], r12d
				mov [rbx + VkCtx.height], r13d

				// 1. VkInstance (VK_KHR_surface + VK_KHR_win32_surface)
				lea rcx, [rsp + frame.buf]
				mov edx, vk.VkApplicationInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + vk.VkApplicationInfo.s_type], vk.VK_STYPE_APPLICATION_INFO
				lea rax, [rel s_vk_app]
				mov [rsp + frame.buf + vk.VkApplicationInfo.p_app_name], rax
				mov [rsp + frame.buf + vk.VkApplicationInfo.p_engine_name], rax
				mov dword [rsp + frame.buf + vk.VkApplicationInfo.api_version], vk.VK_API_VERSION_1_0

				lea rax, [rel s_vk_ext_surf]
				mov [rsp + frame.buf + 48], rax
				lea rax, [rel s_vk_ext_win32]
				mov [rsp + frame.buf + 56], rax

				lea rcx, [rsp + frame.buf + 64]
				mov edx, vk.VkInstanceCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + 64 + vk.VkInstanceCreateInfo.s_type], vk.VK_STYPE_INSTANCE_CREATE_INFO
				lea rax, [rsp + frame.buf]
				mov [rsp + frame.buf + 64 + vk.VkInstanceCreateInfo.p_app_info], rax
				mov dword [rsp + frame.buf + 64 + vk.VkInstanceCreateInfo.enabled_exts], 2
				lea rax, [rsp + frame.buf + 48]
				mov [rsp + frame.buf + 64 + vk.VkInstanceCreateInfo.pp_ext_names], rax

				lea rcx, [rsp + frame.buf + 64]
				xor edx, edx
				lea r8, [rbx + VkCtx.instance]
				call [rel iat_vkCreateInstance] // advise:contract cb_vk
				test eax, eax
				jnz .vi_ret

				// 2. Win32 Surface
				lea rcx, [rsp + frame.buf]
				mov edx, vk.VkWin32SurfaceCreateInfoKHR.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + vk.VkWin32SurfaceCreateInfoKHR.s_type], vk.VK_STYPE_WIN32_SURFACE_CREATE_INFO_KHR
				mov rax, [rsp + frame.hinst]
				mov [rsp + frame.buf + vk.VkWin32SurfaceCreateInfoKHR.hinstance], rax
				mov rax, [rsp + frame.hwnd]
				mov [rsp + frame.buf + vk.VkWin32SurfaceCreateInfoKHR.hwnd], rax

				mov rcx, [rbx + VkCtx.instance]
				lea rdx, [rsp + frame.buf]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.surface]
				call [rel iat_vkCreateWin32SurfaceKHR] // advise:contract cb_vk
				test eax, eax
				jnz .vi_ret

				// 3. Physical Device, Memory Properties & Graphics Queue Family
				mov dword [rsp + frame.buf], 8
				mov rcx, [rbx + VkCtx.instance]
				lea rdx, [rsp + frame.buf]
				lea r8, [rsp + frame.buf + 16]
				call [rel iat_vkEnumeratePhysicalDevices] // advise:contract cb_vk
				cmp dword [rsp + frame.buf], 0
				jne .vi_has_pd
				mov eax, -3
				jmp .vi_ret
			.vi_has_pd:
				mov rcx, [rsp + frame.buf + 16]
				mov [rbx + VkCtx.phys_dev], rcx
				lea rdx, [rbx + VKCTX_MEM_PROPS_OFF]
				call [rel iat_vkGetPhysicalDeviceMemoryProperties] // advise:contract cb_vk

				mov dword [rsp + frame.buf], 8
				mov rcx, [rbx + VkCtx.phys_dev]
				lea rdx, [rsp + frame.buf]
				lea r8, [rsp + frame.buf + 16]
				call [rel iat_vkGetPhysicalDeviceQueueFamilyProperties] // advise:contract cb_vk

				mov esi, [rsp + frame.buf]
				xor edi, edi
				lea r14, [rsp + frame.buf + 16]
			.vi_qf:
				cmp edi, esi
				jb .vi_qf_chk
				mov eax, -3
				jmp .vi_ret
			.vi_qf_chk:
				test dword [r14 + vk.VkQueueFamilyProperties.queue_flags], vk.VK_QUEUE_GRAPHICS_BIT
				jnz .vi_qf_ok
				add r14, vk.VkQueueFamilyProperties.SIZE
				inc edi
				jmp .vi_qf
			.vi_qf_ok:
				mov [rbx + VkCtx.gfx_fam], rdi

				// 4. Logical Device & Graphics Queue
				mov dword [rsp + frame.buf], 0x3F800000
				lea rcx, [rsp + frame.buf + 16]
				mov edx, vk.VkDeviceQueueCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + 16 + vk.VkDeviceQueueCreateInfo.s_type], vk.VK_STYPE_DEVICE_QUEUE_CREATE_INFO
				mov [rsp + frame.buf + 16 + vk.VkDeviceQueueCreateInfo.queue_family], edi
				mov dword [rsp + frame.buf + 16 + vk.VkDeviceQueueCreateInfo.queue_count], 1
				lea rax, [rsp + frame.buf]
				mov [rsp + frame.buf + 16 + vk.VkDeviceQueueCreateInfo.p_priorities], rax

				lea rax, [rel s_vk_ext_sc]
				mov [rsp + frame.buf + 64], rax

				lea rcx, [rsp + frame.buf + 80]
				mov edx, vk.VkDeviceCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + 80 + vk.VkDeviceCreateInfo.s_type], vk.VK_STYPE_DEVICE_CREATE_INFO
				mov dword [rsp + frame.buf + 80 + vk.VkDeviceCreateInfo.queue_ci_count], 1
				lea rax, [rsp + frame.buf + 16]
				mov [rsp + frame.buf + 80 + vk.VkDeviceCreateInfo.p_queue_cis], rax
				mov dword [rsp + frame.buf + 80 + vk.VkDeviceCreateInfo.enabled_exts], 1
				lea rax, [rsp + frame.buf + 64]
				mov [rsp + frame.buf + 80 + vk.VkDeviceCreateInfo.pp_ext_names], rax

				mov rcx, [rbx + VkCtx.phys_dev]
				lea rdx, [rsp + frame.buf + 80]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.device]
				call [rel iat_vkCreateDevice] // advise:contract cb_vk
				test eax, eax
				jnz .vi_ret

				mov rcx, [rbx + VkCtx.device]
				mov edx, [rbx + VkCtx.gfx_fam]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.queue]
				call [rel iat_vkGetDeviceQueue] // advise:contract cb_vk

				// 5. Surface Caps, Format & Swapchain
				mov rcx, [rbx + VkCtx.phys_dev]
				mov rdx, [rbx + VkCtx.surface]
				lea r8, [rsp + frame.buf]
				call [rel iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR] // advise:contract cb_vk
				test eax, eax
				jnz .vi_ret
				mov eax, [rsp + frame.buf + 48]
				mov edx, vk.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
				test eax, vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT
				jz .vi_no_ts
				or edx, vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT
			.vi_no_ts:
				mov [rbx + VkCtx.sc_usage], rdx

				mov dword [rsp + frame.buf + 64], 16
				mov rcx, [rbx + VkCtx.phys_dev]
				mov rdx, [rbx + VkCtx.surface]
				lea r8, [rsp + frame.buf + 64]
				lea r9, [rsp + frame.buf + 80]
				call [rel iat_vkGetPhysicalDeviceSurfaceFormatsKHR] // advise:contract cb_vk
				mov esi, [rsp + frame.buf + 80]
				mov edi, [rsp + frame.buf + 84]
				mov [rbx + VkCtx.sc_format], rsi
				mov [rbx + VkCtx.sc_colorspace], rdi

				// 6. Render Pass (Color + D32 Depth)
				lea rcx, [rsp + frame.buf]
				mov edx, 288
				call _vkw_zero
				mov eax, [rbx + VkCtx.sc_format]
				mov [rsp + frame.buf + vk.VkAttachmentDescription.format], eax
				mov dword [rsp + frame.buf + vk.VkAttachmentDescription.samples], vk.VK_SAMPLE_COUNT_1_BIT
				mov dword [rsp + frame.buf + vk.VkAttachmentDescription.load_op], vk.VK_ATTACHMENT_LOAD_OP_CLEAR
				mov dword [rsp + frame.buf + vk.VkAttachmentDescription.store_op], vk.VK_ATTACHMENT_STORE_OP_STORE
				mov dword [rsp + frame.buf + vk.VkAttachmentDescription.stencil_load_op], vk.VK_ATTACHMENT_LOAD_OP_DONT_CARE
				mov dword [rsp + frame.buf + vk.VkAttachmentDescription.stencil_store_op], vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
				mov dword [rsp + frame.buf + vk.VkAttachmentDescription.final_layout], vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR

				mov dword [rsp + frame.buf + 36 + vk.VkAttachmentDescription.format], vk.VK_FORMAT_D32_SFLOAT
				mov dword [rsp + frame.buf + 36 + vk.VkAttachmentDescription.samples], vk.VK_SAMPLE_COUNT_1_BIT
				mov dword [rsp + frame.buf + 36 + vk.VkAttachmentDescription.load_op], vk.VK_ATTACHMENT_LOAD_OP_CLEAR
				mov dword [rsp + frame.buf + 36 + vk.VkAttachmentDescription.store_op], vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
				mov dword [rsp + frame.buf + 36 + vk.VkAttachmentDescription.stencil_load_op], vk.VK_ATTACHMENT_LOAD_OP_DONT_CARE
				mov dword [rsp + frame.buf + 36 + vk.VkAttachmentDescription.stencil_store_op], vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
				mov dword [rsp + frame.buf + 36 + vk.VkAttachmentDescription.final_layout], vk.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL

				mov dword [rsp + frame.buf + 80 + vk.VkAttachmentReference.layout], vk.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
				mov dword [rsp + frame.buf + 88 + vk.VkAttachmentReference.attachment], 1
				mov dword [rsp + frame.buf + 88 + vk.VkAttachmentReference.layout], vk.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL

				mov dword [rsp + frame.buf + 96 + vk.VkSubpassDescription.color_count], 1
				lea rax, [rsp + frame.buf + 80]
				mov [rsp + frame.buf + 96 + vk.VkSubpassDescription.p_color_atts], rax
				lea rax, [rsp + frame.buf + 88]
				mov [rsp + frame.buf + 96 + vk.VkSubpassDescription.p_depth_att], rax

				mov dword [rsp + frame.buf + 176 + vk.VkSubpassDependency.src_subpass], -1
				mov dword [rsp + frame.buf + 176 + vk.VkSubpassDependency.src_stage_mask], vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT | vk.VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT
				mov dword [rsp + frame.buf + 176 + vk.VkSubpassDependency.dst_stage_mask], vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT | vk.VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT
				mov dword [rsp + frame.buf + 176 + vk.VkSubpassDependency.dst_access_mask], vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | vk.VK_ACCESS_DEPTH_STENCIL_ATT_WRITE_BIT

				mov dword [rsp + frame.buf + 208 + vk.VkRenderPassCreateInfo.s_type], vk.VK_STYPE_RENDER_PASS_CREATE_INFO
				mov dword [rsp + frame.buf + 208 + vk.VkRenderPassCreateInfo.attachment_count], 2
				lea rax, [rsp + frame.buf]
				mov [rsp + frame.buf + 208 + vk.VkRenderPassCreateInfo.p_attachments], rax
				mov dword [rsp + frame.buf + 208 + vk.VkRenderPassCreateInfo.subpass_count], 1
				lea rax, [rsp + frame.buf + 96]
				mov [rsp + frame.buf + 208 + vk.VkRenderPassCreateInfo.p_subpasses], rax
				mov dword [rsp + frame.buf + 208 + vk.VkRenderPassCreateInfo.dep_count], 1
				lea rax, [rsp + frame.buf + 176]
				mov [rsp + frame.buf + 208 + vk.VkRenderPassCreateInfo.p_deps], rax

				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf + 208]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.render_pass]
				call [rel iat_vkCreateRenderPass] // advise:contract cb_vk
				test eax, eax
				jnz .vi_ret

				// 7. Create Swapchain, Views, Depth & Framebuffers via resize()
				mov rcx, rbx
				mov edx, r12d
				mov r8d, r13d
				call resize
				test eax, eax
				jnz .vi_ret

				// 8. Command Pool, Command Buffer, Semaphores & Signaled Fence
				lea rcx, [rsp + frame.buf]
				mov edx, vk.VkCommandPoolCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + vk.VkCommandPoolCreateInfo.s_type], vk.VK_STYPE_COMMAND_POOL_CREATE_INFO
				mov dword [rsp + frame.buf + vk.VkCommandPoolCreateInfo.flags], vk.VK_COMMAND_POOL_CREATE_RESET_CB_BIT
				mov eax, [rbx + VkCtx.gfx_fam]
				mov [rsp + frame.buf + vk.VkCommandPoolCreateInfo.queue_family], eax
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.cmd_pool]
				call [rel iat_vkCreateCommandPool] // advise:contract cb_vk
				test eax, eax
				jnz .vi_ret

				lea rcx, [rsp + frame.buf]
				mov edx, vk.VkCommandBufferAllocateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + vk.VkCommandBufferAllocateInfo.s_type], vk.VK_STYPE_COMMAND_BUFFER_ALLOCATE_INFO
				mov rax, [rbx + VkCtx.cmd_pool]
				mov [rsp + frame.buf + vk.VkCommandBufferAllocateInfo.command_pool], rax
				mov dword [rsp + frame.buf + vk.VkCommandBufferAllocateInfo.count], 1
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf]
				lea r8, [rbx + VkCtx.cmd_buf]
				call [rel iat_vkAllocateCommandBuffers] // advise:contract cb_vk
				test eax, eax
				jnz .vi_ret

				mov dword [rsp + frame.buf + 0], vk.VK_STYPE_SEMAPHORE_CREATE_INFO
				mov dword [rsp + frame.buf + 4], 0
				mov qword [rsp + frame.buf + 8], 0
				mov qword [rsp + frame.buf + 16], 0
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.sem_avail]
				call [rel iat_vkCreateSemaphore] // advise:contract cb_vk
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.sem_done]
				call [rel iat_vkCreateSemaphore] // advise:contract cb_vk

				mov dword [rsp + frame.buf + 0], vk.VK_STYPE_FENCE_CREATE_INFO
				mov dword [rsp + frame.buf + 16], vk.VK_FENCE_CREATE_SIGNALED_BIT
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.fence]
				call [rel iat_vkCreateFence] // advise:contract cb_vk
			.vi_ret:
			end
			ret

			// resize(rcx=VkCtx*, edx=new_width, r8d=new_height) -> eax=VkResult
		resize:
			frame save rbx, rsi, rdi, r12, r13, r14, outargs 32, locals(buf: u8[368], old_sc: u64), align 16
				mov rbx, rcx
				mov r12d, edx
				mov r13d, r8d
				test r12d, r12d
				jz .vr_bad
				test r13d, r13d
				jz .vr_bad

				mov rcx, [rbx + VkCtx.device]
				call [rel iat_vkDeviceWaitIdle] // advise:contract cb_vk

				mov esi, [rbx + VkCtx.sc_img_cnt]
				xor edi, edi
			.vr_dfb:
				cmp edi, esi
				jae .vr_ddepth
				mov rdx, [rbx + VKCTX_SC_FBS_OFF + rdi * 8]
				test rdx, rdx
				jz .vr_dv
				mov rcx, [rbx + VkCtx.device]
				xor r8d, r8d
				call [rel iat_vkDestroyFramebuffer] // advise:contract cb_vk
			.vr_dv:
				mov rdx, [rbx + VKCTX_SC_VIEWS_OFF + rdi * 8]
				test rdx, rdx
				jz .vr_dnx
				mov rcx, [rbx + VkCtx.device]
				xor r8d, r8d
				call [rel iat_vkDestroyImageView] // advise:contract cb_vk
			.vr_dnx:
				inc edi
				jmp .vr_dfb

			.vr_ddepth:
				mov rdx, [rbx + VkCtx.depth_view]
				test rdx, rdx
				jz .vr_ddi
				mov rcx, [rbx + VkCtx.device]
				xor r8d, r8d
				call [rel iat_vkDestroyImageView] // advise:contract cb_vk
			.vr_ddi:
				mov rdx, [rbx + VkCtx.depth_img]
				test rdx, rdx
				jz .vr_ddm
				mov rcx, [rbx + VkCtx.device]
				xor r8d, r8d
				call [rel iat_vkDestroyImage] // advise:contract cb_vk
			.vr_ddm:
				mov rdx, [rbx + VkCtx.depth_mem]
				test rdx, rdx
				jz .vr_caps
				mov rcx, [rbx + VkCtx.device]
				xor r8d, r8d
				call [rel iat_vkFreeMemory] // advise:contract cb_vk

			.vr_caps:
				mov rax, [rbx + VkCtx.swapchain]
				mov [rsp + frame.old_sc], rax
				mov [rbx + VkCtx.width], r12d
				mov [rbx + VkCtx.height], r13d

				mov rcx, [rbx + VkCtx.phys_dev]
				mov rdx, [rbx + VkCtx.surface]
				lea r8, [rsp + frame.buf]
				call [rel iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR] // advise:contract cb_vk
				test eax, eax
				jnz .vr_ret
				mov esi, [rsp + frame.buf + 0]
				cmp esi, 2
				jae .vr_mc
				mov esi, 2
			.vr_mc:
				mov r14d, [rsp + frame.buf + 40]

				lea rcx, [rsp + frame.buf + 128]
				mov edx, vk.VkSwapchainCreateInfoKHR.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.s_type], vk.VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR
				mov rax, [rbx + VkCtx.surface]
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.surface], rax
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.min_image_count], esi
				mov eax, [rbx + VkCtx.sc_format]
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.image_format], eax
				mov eax, [rbx + VkCtx.sc_colorspace]
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.image_color_space], eax
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.extent_w], r12d
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.extent_h], r13d
				mov dword [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.image_array_layers], 1
				mov eax, [rbx + VkCtx.sc_usage]
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.image_usage], eax
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.pre_transform], r14d
				mov dword [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.composite_alpha], vk.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
				mov dword [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.present_mode], vk.VK_PRESENT_MODE_FIFO_KHR
				mov dword [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.clipped], 1
				mov rax, [rsp + frame.old_sc]
				mov [rsp + frame.buf + 128 + vk.VkSwapchainCreateInfoKHR.old_swapchain], rax

				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf + 128]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.swapchain]
				call [rel iat_vkCreateSwapchainKHR] // advise:contract cb_vk
				test eax, eax
				jnz .vr_ret

				mov rdx, [rsp + frame.old_sc]
				test rdx, rdx
				jz .vr_imgs
				mov rcx, [rbx + VkCtx.device]
				xor r8d, r8d
				call [rel iat_vkDestroySwapchainKHR] // advise:contract cb_vk

			.vr_imgs:
				mov dword [rsp + frame.buf], 8
				mov rcx, [rbx + VkCtx.device]
				mov rdx, [rbx + VkCtx.swapchain]
				lea r8, [rsp + frame.buf]
				lea r9, [rbx + VKCTX_SC_IMGS_OFF]
				call [rel iat_vkGetSwapchainImagesKHR] // advise:contract cb_vk
				mov esi, [rsp + frame.buf]
				mov [rbx + VkCtx.sc_img_cnt], rsi

				xor edi, edi
			.vr_scv:
				cmp edi, esi
				jae .vr_depth
				lea rcx, [rsp + frame.buf]
				mov edx, vk.VkImageViewCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.s_type], vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
				mov rax, [rbx + VKCTX_SC_IMGS_OFF + rdi * 8]
				mov [rsp + frame.buf + vk.VkImageViewCreateInfo.image], rax
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.view_type], vk.VK_IMAGE_VIEW_TYPE_2D
				mov eax, [rbx + VkCtx.sc_format]
				mov [rsp + frame.buf + vk.VkImageViewCreateInfo.format], eax
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.aspect_mask], vk.VK_IMAGE_ASPECT_COLOR_BIT
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.level_count], 1
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.layer_count], 1
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf]
				xor r8d, r8d
				lea r9, [rbx + VKCTX_SC_VIEWS_OFF + rdi * 8]
				call [rel iat_vkCreateImageView] // advise:contract cb_vk
				test eax, eax
				jnz .vr_ret
				inc edi
				jmp .vr_scv

			.vr_depth:
				lea rcx, [rsp + frame.buf]
				mov edx, vk.VkImageCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + vk.VkImageCreateInfo.s_type], vk.VK_STYPE_IMAGE_CREATE_INFO
				mov dword [rsp + frame.buf + vk.VkImageCreateInfo.image_type], vk.VK_IMAGE_TYPE_2D
				mov dword [rsp + frame.buf + vk.VkImageCreateInfo.format], vk.VK_FORMAT_D32_SFLOAT
				mov [rsp + frame.buf + vk.VkImageCreateInfo.extent_w], r12d
				mov [rsp + frame.buf + vk.VkImageCreateInfo.extent_h], r13d
				mov dword [rsp + frame.buf + vk.VkImageCreateInfo.extent_d], 1
				mov dword [rsp + frame.buf + vk.VkImageCreateInfo.mip_levels], 1
				mov dword [rsp + frame.buf + vk.VkImageCreateInfo.array_layers], 1
				mov dword [rsp + frame.buf + vk.VkImageCreateInfo.samples], 1
				mov dword [rsp + frame.buf + vk.VkImageCreateInfo.usage], vk.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.depth_img]
				call [rel iat_vkCreateImage] // advise:contract cb_vk
				test eax, eax
				jnz .vr_ret

				mov rcx, [rbx + VkCtx.device]
				mov rdx, [rbx + VkCtx.depth_img]
				lea r8, [rsp + frame.buf + 96]
				call [rel iat_vkGetImageMemoryRequirements] // advise:contract cb_vk
				lea rcx, [rbx + VKCTX_MEM_PROPS_OFF]
				mov edx, [rsp + frame.buf + 96 + vk.VkMemoryRequirements.mem_type_bits]
				mov r8d, vk.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT
				call vkrt.find_memory_type
				cmp eax, -1
				jne .vr_da
				mov eax, -13
				jmp .vr_ret
			.vr_da:
				mov dword [rsp + frame.buf + 128 + vk.VkMemoryAllocateInfo.s_type], vk.VK_STYPE_MEMORY_ALLOCATE_INFO
				mov dword [rsp + frame.buf + 128 + vk.VkMemoryAllocateInfo._pad0], 0
				mov qword [rsp + frame.buf + 128 + vk.VkMemoryAllocateInfo.p_next], 0
				mov rdx, [rsp + frame.buf + 96 + vk.VkMemoryRequirements.size]
				mov [rsp + frame.buf + 128 + vk.VkMemoryAllocateInfo.alloc_size], rdx
				mov [rsp + frame.buf + 128 + vk.VkMemoryAllocateInfo.mem_type_index], eax
				mov dword [rsp + frame.buf + 128 + vk.VkMemoryAllocateInfo._pad1], 0
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf + 128]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.depth_mem]
				call [rel iat_vkAllocateMemory] // advise:contract cb_vk
				test eax, eax
				jnz .vr_ret
				mov rcx, [rbx + VkCtx.device]
				mov rdx, [rbx + VkCtx.depth_img]
				mov r8, [rbx + VkCtx.depth_mem]
				xor r9d, r9d
				call [rel iat_vkBindImageMemory] // advise:contract cb_vk
				test eax, eax
				jnz .vr_ret

				lea rcx, [rsp + frame.buf]
				mov edx, vk.VkImageViewCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.s_type], vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
				mov rax, [rbx + VkCtx.depth_img]
				mov [rsp + frame.buf + vk.VkImageViewCreateInfo.image], rax
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.view_type], vk.VK_IMAGE_VIEW_TYPE_2D
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.format], vk.VK_FORMAT_D32_SFLOAT
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.aspect_mask], vk.VK_IMAGE_ASPECT_DEPTH_BIT
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.level_count], 1
				mov dword [rsp + frame.buf + vk.VkImageViewCreateInfo.layer_count], 1
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.depth_view]
				call [rel iat_vkCreateImageView] // advise:contract cb_vk
				test eax, eax
				jnz .vr_ret

				mov esi, [rbx + VkCtx.sc_img_cnt]
				xor edi, edi
			.vr_fb:
				cmp edi, esi
				jae .vr_ok
				mov rax, [rbx + VKCTX_SC_VIEWS_OFF + rdi * 8]
				mov [rsp + frame.buf], rax
				mov rax, [rbx + VkCtx.depth_view]
				mov [rsp + frame.buf + 8], rax
				lea rcx, [rsp + frame.buf + 16]
				mov edx, vk.VkFramebufferCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.buf + 16 + vk.VkFramebufferCreateInfo.s_type], vk.VK_STYPE_FRAMEBUFFER_CREATE_INFO
				mov rax, [rbx + VkCtx.render_pass]
				mov [rsp + frame.buf + 16 + vk.VkFramebufferCreateInfo.render_pass], rax
				mov dword [rsp + frame.buf + 16 + vk.VkFramebufferCreateInfo.attachment_count], 2
				lea rax, [rsp + frame.buf]
				mov [rsp + frame.buf + 16 + vk.VkFramebufferCreateInfo.p_attachments], rax
				mov [rsp + frame.buf + 16 + vk.VkFramebufferCreateInfo.width], r12d
				mov [rsp + frame.buf + 16 + vk.VkFramebufferCreateInfo.height], r13d
				mov dword [rsp + frame.buf + 16 + vk.VkFramebufferCreateInfo.layers], 1
				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.buf + 16]
				xor r8d, r8d
				lea r9, [rbx + VKCTX_SC_FBS_OFF + rdi * 8]
				call [rel iat_vkCreateFramebuffer] // advise:contract cb_vk
				test eax, eax
				jnz .vr_ret
				inc edi
				jmp .vr_fb
			.vr_ok:
				xor eax, eax
				jmp .vr_ret
			.vr_bad:
				mov eax, -1
			.vr_ret:
			end
			ret

			// create_staging_readback(rcx=VkCtx*, rdx=VkStagingBuf* out) -> eax=VkResult
		create_staging_readback:
			frame save rbx, rsi, outargs 32, align 16
				mov rbx, rcx
				mov rsi, rdx
				mov eax, [rbx + VkCtx.width]
				mov ecx, [rbx + VkCtx.height]
				imul rax, rcx
				shl rax, 2
				mov [rsi + VkStagingBuf.size], rax
				mov rcx, rbx
				mov rdx, rax
				mov r8d, vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT
				mov r9, rsi
				call create_host_buffer
			end
			ret

			// create_shader_module(rcx=device, rdx=spv_ptr, r8=spv_bytes, r9=VkShaderModule* out) -> eax=VkResult
		create_shader_module:
			frame outargs 32, locals(smci: vk.VkShaderModuleCreateInfo), align 16
				mov dword [rsp + frame.smci + vk.VkShaderModuleCreateInfo.s_type], vk.VK_STYPE_SHADER_MODULE_CREATE_INFO
				mov dword [rsp + frame.smci + vk.VkShaderModuleCreateInfo._pad0], 0
				mov qword [rsp + frame.smci + vk.VkShaderModuleCreateInfo.p_next], 0
				mov dword [rsp + frame.smci + vk.VkShaderModuleCreateInfo.flags], 0
				mov dword [rsp + frame.smci + vk.VkShaderModuleCreateInfo._pad1], 0
				mov [rsp + frame.smci + vk.VkShaderModuleCreateInfo.code_size], r8
				mov [rsp + frame.smci + vk.VkShaderModuleCreateInfo.p_code], rdx
				lea rdx, [rsp + frame.smci]
				xor r8d, r8d
				call [rel iat_vkCreateShaderModule] // advise:contract cb_vk
			end
			ret

			// create_pnc_pipeline(rcx=VkCtx*, rdx=vs_mod, r8=fs_mod, r9d=vs_push_bytes) -> eax=VkResult
		create_pnc_pipeline:
			frame save rbx, rsi, rdi, r12, outargs 48, locals(pcr: u8[16], plci: u8[48], pipe: u8[0x380]), align 16
				mov rbx, rcx
				mov rsi, rdx
				mov rdi, r8

				mov dword [rsp + frame.pcr + vk.VkPushConstantRange.stage_flags], vk.VK_SHADER_STAGE_VERTEX_BIT
				mov dword [rsp + frame.pcr + vk.VkPushConstantRange.offset], 0
				mov [rsp + frame.pcr + vk.VkPushConstantRange.size], r9d

				lea rcx, [rsp + frame.plci]
				mov edx, vk.VkPipelineLayoutCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.plci + vk.VkPipelineLayoutCreateInfo.s_type], vk.VK_STYPE_PIPELINE_LAYOUT_CREATE_INFO
				mov dword [rsp + frame.plci + vk.VkPipelineLayoutCreateInfo.push_const_count], 1
				lea rax, [rsp + frame.pcr]
				mov [rsp + frame.plci + vk.VkPipelineLayoutCreateInfo.p_push_consts], rax

				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.plci]
				xor r8d, r8d
				lea r9, [rbx + VkCtx.pipe_layout]
				call [rel iat_vkCreatePipelineLayout] // advise:contract cb_vk
				test eax, eax
				jnz .vp_ret

				lea r12, [rsp + frame.pipe]
				mov rcx, r12
				mov edx, 0x380
				call _vkw_zero

				mov dword [r12 + 0x000 + vk.VkPipelineShaderStageCI.s_type], vk.VK_STYPE_PIPELINE_SHADER_STAGE_CI
				mov dword [r12 + 0x000 + vk.VkPipelineShaderStageCI.stage], vk.VK_SHADER_STAGE_VERTEX_BIT
				mov [r12 + 0x000 + vk.VkPipelineShaderStageCI.module], rsi
				lea rax, [rel s_vk_main]
				mov [r12 + 0x000 + vk.VkPipelineShaderStageCI.p_name], rax

				mov dword [r12 + 0x030 + vk.VkPipelineShaderStageCI.s_type], vk.VK_STYPE_PIPELINE_SHADER_STAGE_CI
				mov dword [r12 + 0x030 + vk.VkPipelineShaderStageCI.stage], vk.VK_SHADER_STAGE_FRAGMENT_BIT
				mov [r12 + 0x030 + vk.VkPipelineShaderStageCI.module], rdi
				mov [r12 + 0x030 + vk.VkPipelineShaderStageCI.p_name], rax

				mov dword [r12 + 0x060 + vk.VkVertexInputBindingDesc.stride], 36
				mov dword [r12 + 0x070 + vk.VkVertexInputAttrDesc.format], vk.VK_FORMAT_R32G32B32_SFLOAT
				mov dword [r12 + 0x080 + vk.VkVertexInputAttrDesc.location], 1
				mov dword [r12 + 0x080 + vk.VkVertexInputAttrDesc.format], vk.VK_FORMAT_R32G32B32_SFLOAT
				mov dword [r12 + 0x080 + vk.VkVertexInputAttrDesc.offset], 12
				mov dword [r12 + 0x090 + vk.VkVertexInputAttrDesc.location], 2
				mov dword [r12 + 0x090 + vk.VkVertexInputAttrDesc.format], vk.VK_FORMAT_R32G32B32_SFLOAT
				mov dword [r12 + 0x090 + vk.VkVertexInputAttrDesc.offset], 24

				mov dword [r12 + 0x0A0 + vk.VkPipelineVertexInputCI.s_type], vk.VK_STYPE_PIPELINE_VERTEX_INPUT_STATE_CI
				mov dword [r12 + 0x0A0 + vk.VkPipelineVertexInputCI.binding_count], 1
				lea rax, [r12 + 0x060]
				mov [r12 + 0x0A0 + vk.VkPipelineVertexInputCI.p_bindings], rax
				mov dword [r12 + 0x0A0 + vk.VkPipelineVertexInputCI.attr_count], 3
				lea rax, [r12 + 0x070]
				mov [r12 + 0x0A0 + vk.VkPipelineVertexInputCI.p_attrs], rax

				mov dword [r12 + 0x0D0 + vk.VkPipelineInputAssemblyCI.s_type], vk.VK_STYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CI
				mov dword [r12 + 0x0D0 + vk.VkPipelineInputAssemblyCI.topology], vk.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST

				mov eax, [rbx + VkCtx.width]
				mov edx, [rbx + VkCtx.height]
				cvtsi2ss xmm0, eax
				cvtsi2ss xmm1, edx
				movss [r12 + 0x0F0 + vk.VkViewport.width], xmm0
				movss [r12 + 0x0F0 + vk.VkViewport.height], xmm1
				mov dword [r12 + 0x0F0 + vk.VkViewport.max_depth], 0x3F800000
				mov [r12 + 0x108 + vk.VkRect2D.w], eax
				mov [r12 + 0x108 + vk.VkRect2D.h], edx

				mov dword [r12 + 0x118 + vk.VkPipelineViewportCI.s_type], vk.VK_STYPE_PIPELINE_VIEWPORT_STATE_CI
				mov dword [r12 + 0x118 + vk.VkPipelineViewportCI.viewport_count], 1
				lea rax, [r12 + 0x0F0]
				mov [r12 + 0x118 + vk.VkPipelineViewportCI.p_viewports], rax
				mov dword [r12 + 0x118 + vk.VkPipelineViewportCI.scissor_count], 1
				lea rax, [r12 + 0x108]
				mov [r12 + 0x118 + vk.VkPipelineViewportCI.p_scissors], rax

				mov dword [r12 + 0x148 + vk.VkPipelineRasterizationCI.s_type], vk.VK_STYPE_PIPELINE_RASTERIZATION_STATE_CI
				mov dword [r12 + 0x148 + vk.VkPipelineRasterizationCI.cull_mode], vk.VK_CULL_MODE_BACK_BIT
				mov dword [r12 + 0x148 + vk.VkPipelineRasterizationCI.front_face], vk.VK_FRONT_FACE_COUNTER_CLOCKWISE
				mov dword [r12 + 0x148 + vk.VkPipelineRasterizationCI.line_width], 0x3F800000

				mov dword [r12 + 0x188 + vk.VkPipelineMultisampleCI.s_type], vk.VK_STYPE_PIPELINE_MULTISAMPLE_STATE_CI
				mov dword [r12 + 0x188 + vk.VkPipelineMultisampleCI.raster_samples], vk.VK_SAMPLE_COUNT_1_BIT

				mov dword [r12 + 0x1B8 + vk.VkPipelineDepthStencilCI.s_type], vk.VK_STYPE_PIPELINE_DEPTH_STENCIL_STATE_CI
				mov dword [r12 + 0x1B8 + vk.VkPipelineDepthStencilCI.depth_test], 1
				mov dword [r12 + 0x1B8 + vk.VkPipelineDepthStencilCI.depth_write], 1
				mov dword [r12 + 0x1B8 + vk.VkPipelineDepthStencilCI.depth_comp_op], vk.VK_COMPARE_OP_LESS
				mov dword [r12 + 0x1B8 + vk.VkPipelineDepthStencilCI.max_depth_b], 0x3F800000

				mov dword [r12 + 0x220 + vk.VkPipelineColorBlendAtt.color_wmask], vk.VK_COLOR_COMPONENT_ALL
				mov dword [r12 + 0x240 + vk.VkPipelineColorBlendCI.s_type], vk.VK_STYPE_PIPELINE_COLOR_BLEND_STATE_CI
				mov dword [r12 + 0x240 + vk.VkPipelineColorBlendCI.att_count], 1
				lea rax, [r12 + 0x220]
				mov [r12 + 0x240 + vk.VkPipelineColorBlendCI.p_atts], rax

				mov dword [r12 + 0x280 + vk.VkGraphicsPipelineCI.s_type], vk.VK_STYPE_GRAPHICS_PIPELINE_CREATE_INFO
				mov dword [r12 + 0x280 + vk.VkGraphicsPipelineCI.stage_count], 2
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.p_stages], r12
				lea rax, [r12 + 0x0A0]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.p_vertex_input], rax
				lea rax, [r12 + 0x0D0]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.p_input_assembly], rax
				lea rax, [r12 + 0x118]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.p_viewport_state], rax
				lea rax, [r12 + 0x148]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.p_raster_state], rax
				lea rax, [r12 + 0x188]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.p_msaa_state], rax
				lea rax, [r12 + 0x1B8]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.p_depth_state], rax
				lea rax, [r12 + 0x240]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.p_blend_state], rax
				mov rax, [rbx + VkCtx.pipe_layout]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.layout], rax
				mov rax, [rbx + VkCtx.render_pass]
				mov [r12 + 0x280 + vk.VkGraphicsPipelineCI.render_pass], rax
				mov dword [r12 + 0x280 + vk.VkGraphicsPipelineCI.base_pipeline_idx], -1

				mov rcx, [rbx + VkCtx.device]
				xor edx, edx
				mov r8d, 1
				lea r9, [r12 + 0x280]
				mov qword [rsp + 32], 0
				lea rax, [rbx + VkCtx.pipeline]
				mov [rsp + 40], rax
				call [rel iat_vkCreateGraphicsPipelines] // advise:contract cb_vk
			.vp_ret:
			end
			ret

			// create_host_buffer(rcx=VkCtx*, rdx=size, r8d=usage, r9=VkStagingBuf* out) -> eax=VkResult
		create_host_buffer:
			frame save rbx, rsi, rdi, r12, outargs 48, locals(bci: u8[64], req: vk.VkMemoryRequirements, mai: vk.VkMemoryAllocateInfo), align 16
				mov rbx, rcx
				mov rsi, rdx
				mov r12d, r8d
				mov rdi, r9

				lea rcx, [rsp + frame.bci]
				mov edx, vk.VkBufferCreateInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.bci + vk.VkBufferCreateInfo.s_type], vk.VK_STYPE_BUFFER_CREATE_INFO
				mov [rsp + frame.bci + vk.VkBufferCreateInfo.size], rsi
				mov [rsp + frame.bci + vk.VkBufferCreateInfo.usage], r12d

				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.bci]
				xor r8d, r8d
				lea r9, [rdi + VkStagingBuf.buf]
				call [rel iat_vkCreateBuffer] // advise:contract cb_vk
				test eax, eax
				jnz .hb_ret

				mov rcx, [rbx + VkCtx.device]
				mov rdx, [rdi + VkStagingBuf.buf]
				lea r8, [rsp + frame.req]
				call [rel iat_vkGetBufferMemoryRequirements] // advise:contract cb_vk

				lea rcx, [rbx + VKCTX_MEM_PROPS_OFF]
				mov edx, [rsp + frame.req + vk.VkMemoryRequirements.mem_type_bits]
				mov r8d, vk.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
				call vkrt.find_memory_type
				cmp eax, -1
				jne .hb_al
				mov eax, -13
				jmp .hb_ret
			.hb_al:
				mov dword [rsp + frame.mai + vk.VkMemoryAllocateInfo.s_type], vk.VK_STYPE_MEMORY_ALLOCATE_INFO
				mov dword [rsp + frame.mai + vk.VkMemoryAllocateInfo._pad0], 0
				mov qword [rsp + frame.mai + vk.VkMemoryAllocateInfo.p_next], 0
				mov rdx, [rsp + frame.req + vk.VkMemoryRequirements.size]
				mov [rsp + frame.mai + vk.VkMemoryAllocateInfo.alloc_size], rdx
				mov [rsp + frame.mai + vk.VkMemoryAllocateInfo.mem_type_index], eax
				mov dword [rsp + frame.mai + vk.VkMemoryAllocateInfo._pad1], 0

				mov rcx, [rbx + VkCtx.device]
				lea rdx, [rsp + frame.mai]
				xor r8d, r8d
				lea r9, [rdi + VkStagingBuf.mem]
				call [rel iat_vkAllocateMemory] // advise:contract cb_vk
				test eax, eax
				jnz .hb_ret

				mov rcx, [rbx + VkCtx.device]
				mov rdx, [rdi + VkStagingBuf.buf]
				mov r8, [rdi + VkStagingBuf.mem]
				xor r9d, r9d
				call [rel iat_vkBindBufferMemory] // advise:contract cb_vk
				test eax, eax
				jnz .hb_ret

				mov rcx, [rbx + VkCtx.device]
				mov rdx, [rdi + VkStagingBuf.mem]
				xor r8d, r8d
				mov r9, rsi
				mov qword [rsp + 32], 0
				lea rax, [rdi + VkStagingBuf.ptr]
				mov [rsp + 40], rax
				call [rel iat_vkMapMemory] // advise:contract cb_vk
			.hb_ret:
			end
			ret

			// begin_frame(rcx=VkCtx*, rdx=clear_vals_32b_ptr) -> eax=swapchain_img_idx
		begin_frame:
			frame save rbx, rsi, rdi, r12, outargs 48, locals(img_idx: u32, _p0: u32, bi: u8[80]), align 16
				mov rbx, rcx
				mov rsi, rdx

				mov rcx, [rbx + VkCtx.device]
				mov edx, 1
				lea r8, [rbx + VkCtx.fence]
				mov r9d, 1
				mov qword [rsp + 32], -1
				call [rel iat_vkWaitForFences] // advise:contract cb_vk

				mov rcx, [rbx + VkCtx.device]
				mov edx, 1
				lea r8, [rbx + VkCtx.fence]
				call [rel iat_vkResetFences] // advise:contract cb_vk

				mov rcx, [rbx + VkCtx.device]
				mov rdx, [rbx + VkCtx.swapchain]
				mov r8, -1
				mov r9, [rbx + VkCtx.sem_avail]
				mov qword [rsp + 32], 0
				lea rax, [rsp + frame.img_idx]
				mov [rsp + 40], rax
				call [rel iat_vkAcquireNextImageKHR] // advise:contract cb_vk
				mov edi, [rsp + frame.img_idx]

				mov r12, [rbx + VkCtx.cmd_buf]
				mov rcx, r12
				xor edx, edx
				call [rel iat_vkResetCommandBuffer] // advise:contract cb_vk

				lea rcx, [rsp + frame.bi]
				mov edx, vk.VkCommandBufferBeginInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.bi + vk.VkCommandBufferBeginInfo.s_type], vk.VK_STYPE_COMMAND_BUFFER_BEGIN_INFO
				mov rcx, r12
				lea rdx, [rsp + frame.bi]
				call [rel iat_vkBeginCommandBuffer] // advise:contract cb_vk

				lea rcx, [rsp + frame.bi]
				mov edx, vk.VkRenderPassBeginInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.bi + vk.VkRenderPassBeginInfo.s_type], vk.VK_STYPE_RENDER_PASS_BEGIN_INFO
				mov rax, [rbx + VkCtx.render_pass]
				mov [rsp + frame.bi + vk.VkRenderPassBeginInfo.render_pass], rax
				mov rax, [rbx + VKCTX_SC_FBS_OFF + rdi * 8]
				mov [rsp + frame.bi + vk.VkRenderPassBeginInfo.framebuffer], rax
				mov eax, [rbx + VkCtx.width]
				mov [rsp + frame.bi + vk.VkRenderPassBeginInfo.area_w], eax
				mov eax, [rbx + VkCtx.height]
				mov [rsp + frame.bi + vk.VkRenderPassBeginInfo.area_h], eax
				mov dword [rsp + frame.bi + vk.VkRenderPassBeginInfo.clear_count], 2
				mov [rsp + frame.bi + vk.VkRenderPassBeginInfo.p_clears], rsi

				mov rcx, r12
				lea rdx, [rsp + frame.bi]
				mov r8d, vk.VK_SUBPASS_CONTENTS_INLINE
				call [rel iat_vkCmdBeginRenderPass] // advise:contract cb_vk

				mov rcx, r12
				mov edx, vk.VK_PIPELINE_BIND_POINT_GRAPHICS
				mov r8, [rbx + VkCtx.pipeline]
				call [rel iat_vkCmdBindPipeline] // advise:contract cb_vk

				mov eax, edi
			end
			ret

			// draw_pnc(rcx=VkCtx*, rdx=const VkDrawPncDesc*)
		draw_pnc:
			frame save rbx, rsi, rdi, outargs 48, locals(vb_off: u64), align 16
				mov rbx, rcx
				mov rsi, rdx
				mov rdi, [rbx + VkCtx.cmd_buf]
				mov qword [rsp + frame.vb_off], 0

				mov rcx, rdi
				xor edx, edx
				mov r8d, 1
				mov r9, [rsi + VkDrawPncDesc.vb_buf_ptr]
				lea rax, [rsp + frame.vb_off]
				mov [rsp + 32], rax
				call [rel iat_vkCmdBindVertexBuffers] // advise:contract cb_vk

				mov rcx, rdi
				mov rdx, [rsi + VkDrawPncDesc.ib_buf]
				xor r8d, r8d
				mov r9d, vk.VK_INDEX_TYPE_UINT16
				call [rel iat_vkCmdBindIndexBuffer] // advise:contract cb_vk

				mov rcx, rdi
				mov rdx, [rbx + VkCtx.pipe_layout]
				mov r8d, vk.VK_SHADER_STAGE_VERTEX_BIT
				xor r9d, r9d
				mov eax, [rsi + VkDrawPncDesc.push_bytes]
				mov [rsp + 32], rax
				mov rax, [rsi + VkDrawPncDesc.push_ptr]
				mov [rsp + 40], rax
				call [rel iat_vkCmdPushConstants] // advise:contract cb_vk

				mov rcx, rdi
				mov edx, [rsi + VkDrawPncDesc.num_indices]
				mov r8d, 1
				xor r9d, r9d
				mov qword [rsp + 32], 0
				mov qword [rsp + 40], 0
				call [rel iat_vkCmdDrawIndexed] // advise:contract cb_vk
			end
			ret

			// end_frame(rcx=VkCtx*, edx=img_idx, r8=rb_buf_or_0)
		end_frame:
			frame save rbx, rsi, rdi, r12, outargs 80, locals(img_idx: u32, wait_stage: u32, submit: u8[80], barrier: u8[80], copy: u8[64], bdesc: vkrt.VkImageBarrierDesc), align 16
				mov rbx, rcx
				mov edi, edx
				mov [rsp + frame.img_idx], edi
				mov rsi, r8
				mov r12, [rbx + VkCtx.cmd_buf]

				mov rcx, r12
				call [rel iat_vkCmdEndRenderPass] // advise:contract cb_vk

				test rsi, rsi
				jz .vef_endcb

				// Barrier 1: PRESENT_SRC_KHR -> TRANSFER_SRC_OPTIMAL
				mov rax, [rbx + VKCTX_SC_IMGS_OFF + rdi * 8]
				mov [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.image], rax
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.aspect_mask], vk.VK_IMAGE_ASPECT_COLOR_BIT
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.old_layout], vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.new_layout], vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.src_access], vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.dst_access], vk.VK_ACCESS_TRANSFER_READ_BIT
				lea rcx, [rsp + frame.barrier]
				lea rdx, [rsp + frame.bdesc]
				call vkrt.fill_image_barrier

				mov rcx, r12
				mov edx, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT
				mov r8d, vk.VK_PIPELINE_STAGE_TRANSFER_BIT
				xor r9d, r9d
				mov qword [rsp + 32], 0
				mov qword [rsp + 40], 0
				mov qword [rsp + 48], 0
				mov qword [rsp + 56], 0
				mov qword [rsp + 64], 1
				lea rax, [rsp + frame.barrier]
				mov [rsp + 72], rax
				call [rel iat_vkCmdPipelineBarrier] // advise:contract cb_vk

				lea rcx, [rsp + frame.copy]
				mov edx, [rbx + VkCtx.width]
				mov r8d, [rbx + VkCtx.height]
				call vkrt.fill_buffer_image_copy

				mov rcx, r12
				mov rdx, [rbx + VKCTX_SC_IMGS_OFF + rdi * 8]
				mov r8d, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
				mov r9, rsi
				mov qword [rsp + 32], 1
				lea rax, [rsp + frame.copy]
				mov [rsp + 40], rax
				call [rel iat_vkCmdCopyImageToBuffer] // advise:contract cb_vk

				// Barrier 2: TRANSFER_SRC_OPTIMAL -> PRESENT_SRC_KHR
				mov rax, [rbx + VKCTX_SC_IMGS_OFF + rdi * 8]
				mov [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.image], rax
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.aspect_mask], vk.VK_IMAGE_ASPECT_COLOR_BIT
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.old_layout], vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.new_layout], vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.src_access], vk.VK_ACCESS_TRANSFER_READ_BIT
				mov dword [rsp + frame.bdesc + vkrt.VkImageBarrierDesc.dst_access], 0
				lea rcx, [rsp + frame.barrier]
				lea rdx, [rsp + frame.bdesc]
				call vkrt.fill_image_barrier

				mov rcx, r12
				mov edx, vk.VK_PIPELINE_STAGE_TRANSFER_BIT
				mov r8d, vk.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT
				xor r9d, r9d
				mov qword [rsp + 32], 0
				mov qword [rsp + 40], 0
				mov qword [rsp + 48], 0
				mov qword [rsp + 56], 0
				mov qword [rsp + 64], 1
				lea rax, [rsp + frame.barrier]
				mov [rsp + 72], rax
				call [rel iat_vkCmdPipelineBarrier] // advise:contract cb_vk

			.vef_endcb:
				mov rcx, r12
				call [rel iat_vkEndCommandBuffer] // advise:contract cb_vk

				lea rcx, [rsp + frame.submit]
				mov edx, vk.VkSubmitInfo.SIZE
				call _vkw_zero
				mov dword [rsp + frame.wait_stage], vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT
				mov dword [rsp + frame.submit + vk.VkSubmitInfo.s_type], vk.VK_STYPE_SUBMIT_INFO
				mov dword [rsp + frame.submit + vk.VkSubmitInfo.wait_sem_count], 1
				lea rax, [rbx + VkCtx.sem_avail]
				mov [rsp + frame.submit + vk.VkSubmitInfo.p_wait_sems], rax
				lea rax, [rsp + frame.wait_stage]
				mov [rsp + frame.submit + vk.VkSubmitInfo.p_wait_stages], rax
				mov dword [rsp + frame.submit + vk.VkSubmitInfo.cmd_buf_count], 1
				lea rax, [rbx + VkCtx.cmd_buf]
				mov [rsp + frame.submit + vk.VkSubmitInfo.p_cmd_bufs], rax
				mov dword [rsp + frame.submit + vk.VkSubmitInfo.sig_sem_count], 1
				lea rax, [rbx + VkCtx.sem_done]
				mov [rsp + frame.submit + vk.VkSubmitInfo.p_sig_sems], rax

				mov rcx, [rbx + VkCtx.queue]
				mov edx, 1
				lea r8, [rsp + frame.submit]
				mov r9, [rbx + VkCtx.fence]
				call [rel iat_vkQueueSubmit] // advise:contract cb_vk

				lea rcx, [rsp + frame.barrier]
				mov edx, vk.VkPresentInfoKHR.SIZE
				call _vkw_zero
				mov dword [rsp + frame.barrier + vk.VkPresentInfoKHR.s_type], vk.VK_STYPE_PRESENT_INFO_KHR
				mov dword [rsp + frame.barrier + vk.VkPresentInfoKHR.wait_sem_count], 1
				lea rax, [rbx + VkCtx.sem_done]
				mov [rsp + frame.barrier + vk.VkPresentInfoKHR.p_wait_sems], rax
				mov dword [rsp + frame.barrier + vk.VkPresentInfoKHR.swapchain_count], 1
				lea rax, [rbx + VkCtx.swapchain]
				mov [rsp + frame.barrier + vk.VkPresentInfoKHR.p_swapchains], rax
				lea rax, [rsp + frame.img_idx]
				mov [rsp + frame.barrier + vk.VkPresentInfoKHR.p_image_indices], rax

				mov rcx, [rbx + VkCtx.queue]
				lea rdx, [rsp + frame.barrier]
				call [rel iat_vkQueuePresentKHR] // advise:contract cb_vk

				test rsi, rsi
				jz .vef_ret
				mov rcx, [rbx + VkCtx.device]
				mov edx, 1
				lea r8, [rbx + VkCtx.fence]
				mov r9d, 1
				mov qword [rsp + 32], -1
				call [rel iat_vkWaitForFences] // advise:contract cb_vk
			.vef_ret:
			end
			ret

			// shutdown(rcx = VkCtx*)
		shutdown:
			frame save rbx, outargs 32, align 16
				mov rbx, rcx
				mov rcx, [rbx + VkCtx.device]
				call [rel iat_vkDeviceWaitIdle] // advise:contract cb_vk
				mov rcx, [rbx + VkCtx.device]
				mov rdx, [rbx + VkCtx.swapchain]
				xor r8d, r8d
				call [rel iat_vkDestroySwapchainKHR] // advise:contract cb_vk
				mov rcx, [rbx + VkCtx.device]
				xor edx, edx
				call [rel iat_vkDestroyDevice] // advise:contract cb_vk
				mov rcx, [rbx + VkCtx.instance]
				mov rdx, [rbx + VkCtx.surface]
				xor r8d, r8d
				call [rel iat_vkDestroySurfaceKHR] // advise:contract cb_vk
				mov rcx, [rbx + VkCtx.instance]
				xor edx, edx
				call [rel iat_vkDestroyInstance] // advise:contract cb_vk
			end
			ret

		end

	end

	// ---- Composable PE32+ Import Regions for vulkan-1.dll (win64_a64 & win64_x64) ----
	dll_import vk, "vulkan-1.dll"
		vkCreateInstance
		vkEnumeratePhysicalDevices
		vkGetPhysicalDeviceQueueFamilyProperties
		vkGetPhysicalDeviceMemoryProperties
		vkGetPhysicalDeviceSurfaceCapabilitiesKHR
		vkGetPhysicalDeviceSurfaceFormatsKHR
		vkCreateWin32SurfaceKHR
		vkCreateDevice
		vkGetDeviceQueue
		vkCreateSwapchainKHR
		vkGetSwapchainImagesKHR
		vkAcquireNextImageKHR
		vkQueuePresentKHR
		vkCreateShaderModule
		vkCreateImage
		vkGetImageMemoryRequirements
		vkAllocateMemory
		vkBindImageMemory
		vkCreateImageView
		vkCreateBuffer
		vkGetBufferMemoryRequirements
		vkBindBufferMemory
		vkMapMemory
		vkCreateRenderPass
		vkCreateFramebuffer
		vkCreatePipelineLayout
		vkCreateGraphicsPipelines
		vkCreateCommandPool
		vkAllocateCommandBuffers
		vkCreateSemaphore
		vkCreateFence
		vkWaitForFences
		vkResetFences
		vkResetCommandBuffer
		vkBeginCommandBuffer
		vkEndCommandBuffer
		vkCmdBeginRenderPass
		vkCmdEndRenderPass
		vkCmdBindPipeline
		vkCmdBindVertexBuffers
		vkCmdBindIndexBuffer
		vkCmdPushConstants
		vkCmdDrawIndexed
		vkCmdPipelineBarrier
		vkCmdCopyImageToBuffer
		vkQueueSubmit
		vkDeviceWaitIdle
		vkDestroyFramebuffer
		vkDestroyImageView
		vkDestroyImage
		vkFreeMemory
		vkDestroySwapchainKHR
		vkDestroyDevice
		vkDestroySurfaceKHR
		vkDestroyInstance
	end

	region iat, align=8
		emit vk_iat
	end

	region idt, align=4
		emit vk_idt
	end

	region rdata, align=8
		emit vk_rdata
	s_vk_app:       cstr "SapphireVulkan"
	s_vk_main:      cstr "main"
	s_vk_ext_surf:  cstr "VK_KHR_surface"
	s_vk_ext_win32: cstr "VK_KHR_win32_surface"
	s_vk_ext_sc:    cstr "VK_KHR_swapchain"
	end
