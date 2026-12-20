// std/gpu/vk/linux.asm — Layer 2: Linux Vulkan WSI Surface (Wayland + Xlib) & Swapchain Resize
// Targets: `sysv_x64` & `aapcs64`.
// Dependencies: Layer 0 (std/abi/vulkan.asm).
// Zero hidden mutable globals (caller owns VkLinuxProcs & VkLinuxSwapchain).
// Emits 0 bytes on import. Pin-safe (never touches r15/x28), <= 4 GP args, // hydro: annotated.

module_version 1, 0, 0

import "std/abi/vulkan.asm" as vk

// ---- Linux Vulkan WSI Constants (Khronos Vulkan 1.0/1.1) ----
VK_STYPE_XLIB_SURFACE_CREATE_INFO_KHR    = 1000004000
VK_STYPE_WAYLAND_SURFACE_CREATE_INFO_KHR = 1000006000

VK_WSI_NONE    = 0
VK_WSI_WAYLAND = 1
VK_WSI_XLIB    = 2

VK_LINUX_MAX_SWAPCHAIN_IMAGES = 8

// ---- Linux Vulkan WSI Surface Create Info Structs (40 bytes each, LP64) ----
struct VkWaylandSurfaceCreateInfoKHR
	s_type:  u32
	_pad0:   u32
	p_next:  u64
	flags:   u32
	_pad1:   u32
	display: u64
	surface: u64
end
assert VkWaylandSurfaceCreateInfoKHR.SIZE == 40

struct VkXlibSurfaceCreateInfoKHR
	s_type: u32
	_pad0:  u32
	p_next: u64
	flags:  u32
	_pad1:  u32
	dpy:    u64
	window: u64
end
assert VkXlibSurfaceCreateInfoKHR.SIZE == 40

// ---- Caller-Provided Vulkan Function Pointer Table (80 bytes, 10 slots) ----
struct VkLinuxProcs
	create_wayland_surface: u64 // +0  vkCreateWaylandSurfaceKHR
	create_xlib_surface:    u64 // +8  vkCreateXlibSurfaceKHR
	destroy_surface:        u64 // +16 vkDestroySurfaceKHR
	get_surface_caps:       u64 // +24 vkGetPhysicalDeviceSurfaceCapabilitiesKHR
	create_swapchain:       u64 // +32 vkCreateSwapchainKHR
	destroy_swapchain:      u64 // +40 vkDestroySwapchainKHR
	get_swapchain_images:   u64 // +48 vkGetSwapchainImagesKHR
	device_wait_idle:       u64 // +56 vkDeviceWaitIdle
	destroy_image_view:     u64 // +64 vkDestroyImageView
	create_image_view:      u64 // +72 vkCreateImageView
end
assert VkLinuxProcs.SIZE == 80

// ---- Caller-Owned Linux Vulkan Swapchain Context (208 bytes) ----
struct VkLinuxSwapchain
	instance:    u64    // +0
	phys_dev:    u64    // +8
	device:      u64    // +16
	surface:     u64    // +24 VkSurfaceKHR
	swapchain:   u64    // +32 VkSwapchainKHR
	format:      u32    // +40 VkFormat (0 defaults to VK_FORMAT_B8G8R8A8_UNORM)
	color_space: u32    // +44 VkColorSpaceKHR
	usage:       u32    // +48 VkImageUsageFlags (0 defaults to COLOR_ATTACHMENT_BIT)
	wsi_kind:    u32    // +52 VK_WSI_WAYLAND / VK_WSI_XLIB
	width:       u32    // +56
	height:      u32    // +60
	image_count: u32    // +64
	_pad0:       u32    // +68
	_pad1:       u64    // +72
	images:      u64[8] // +80..143
	views:       u64[8] // +144..207
end
assert VkLinuxSwapchain.SIZE == 208
assert VkLinuxSwapchain.images == 80
assert VkLinuxSwapchain.views == 144

// ---- Typed Vulkan Callback Contracts ----
contract cb_vk_1
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract cb_vk_3
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract cb_vk_4
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// ---- Public Layer 2 Contracts (<= 4 GP args, pin-safe) ----

			// hydro: function create_wayland_surface(procs: *const VkLinuxProcs, sc: *VkLinuxSwapchain, wl_display: *u8, wl_surface: *u8): i32
			contract create_wayland_surface
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 128
				stack_net 0
			end

			// hydro: function create_xlib_surface(procs: *const VkLinuxProcs, sc: *VkLinuxSwapchain, x11_dpy: *u8, x11_window: u64): i32
			contract create_xlib_surface
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 128
				stack_net 0
			end

			// hydro: function resize(procs: *const VkLinuxProcs, sc: *VkLinuxSwapchain, new_width: u32, new_height: u32): i32
			contract resize
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 384
				stack_net 0
			end

			// hydro: function destroy(procs: *const VkLinuxProcs, sc: *VkLinuxSwapchain): i32
			contract destroy
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 128
				stack_net 0
			end

			region text, align=16

			// create_wayland_surface(arg0=VkLinuxProcs*, arg1=VkLinuxSwapchain*, arg2=wl_display, arg3=wl_surface) -> ret0=VkResult
			create_wayland_surface:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let sc @ abi.s0, fn_p @ abi.s1, t0 @ abi.t0, res @ abi.ret0
					frame save abi.s0, abi.s1, abi.lr, locals(ci: VkWaylandSurfaceCreateInfoKHR), align 16
						if a0 == 0 then
							res = -1
							goto .done
						end
						if a1 == 0 then
							res = -1
							goto .done
						end
						fn_p = mem64[a0 + VkLinuxProcs.create_wayland_surface]
						if fn_p == 0 then
							res = -1
							goto .done
						end
						sc := a1
						movi @t0, VK_STYPE_WAYLAND_SURFACE_CREATE_INFO_KHR
						mem32[stack + frame.ci + VkWaylandSurfaceCreateInfoKHR.s_type] = t0
						t0 = 0
						mem32[stack + frame.ci + VkWaylandSurfaceCreateInfoKHR._pad0] = t0
						mem64[stack + frame.ci + VkWaylandSurfaceCreateInfoKHR.p_next] = t0
						mem32[stack + frame.ci + VkWaylandSurfaceCreateInfoKHR.flags] = t0
						mem32[stack + frame.ci + VkWaylandSurfaceCreateInfoKHR._pad1] = t0
						mem64[stack + frame.ci + VkWaylandSurfaceCreateInfoKHR.display] = a2
						mem64[stack + frame.ci + VkWaylandSurfaceCreateInfoKHR.surface] = a3

						a0 = mem64[sc + VkLinuxSwapchain.instance]
						addr_stack @a1, frame.ci
						a2 = 0
						a3 := sc
						a3 = a3 + VkLinuxSwapchain.surface
						invoke_ind @fn_p // advise:contract cb_vk_4
						if res == 0 then
							t0 = VK_WSI_WAYLAND
							mem32[sc + VkLinuxSwapchain.wsi_kind] = t0
						end
						.done:
					end
					ret
				end

			// create_xlib_surface(arg0=VkLinuxProcs*, arg1=VkLinuxSwapchain*, arg2=x11_dpy, arg3=x11_window) -> ret0=VkResult
			create_xlib_surface:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let sc @ abi.s0, fn_p @ abi.s1, t0 @ abi.t0, res @ abi.ret0
					frame save abi.s0, abi.s1, abi.lr, locals(ci: VkXlibSurfaceCreateInfoKHR), align 16
						if a0 == 0 then
							res = -1
							goto .done
						end
						if a1 == 0 then
							res = -1
							goto .done
						end
						fn_p = mem64[a0 + VkLinuxProcs.create_xlib_surface]
						if fn_p == 0 then
							res = -1
							goto .done
						end
						sc := a1
						movi @t0, VK_STYPE_XLIB_SURFACE_CREATE_INFO_KHR
						mem32[stack + frame.ci + VkXlibSurfaceCreateInfoKHR.s_type] = t0
						t0 = 0
						mem32[stack + frame.ci + VkXlibSurfaceCreateInfoKHR._pad0] = t0
						mem64[stack + frame.ci + VkXlibSurfaceCreateInfoKHR.p_next] = t0
						mem32[stack + frame.ci + VkXlibSurfaceCreateInfoKHR.flags] = t0
						mem32[stack + frame.ci + VkXlibSurfaceCreateInfoKHR._pad1] = t0
						mem64[stack + frame.ci + VkXlibSurfaceCreateInfoKHR.dpy] = a2
						mem64[stack + frame.ci + VkXlibSurfaceCreateInfoKHR.window] = a3

						a0 = mem64[sc + VkLinuxSwapchain.instance]
						addr_stack @a1, frame.ci
						a2 = 0
						a3 := sc
						a3 = a3 + VkLinuxSwapchain.surface
						invoke_ind @fn_p // advise:contract cb_vk_4
						if res == 0 then
							t0 = VK_WSI_XLIB
							mem32[sc + VkLinuxSwapchain.wsi_kind] = t0
						end
						.done:
					end
					ret
				end

			// resize(arg0=VkLinuxProcs*, arg1=VkLinuxSwapchain*, arg2=new_width, arg3=new_height) -> ret0=VkResult
			resize:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let procs @ abi.s0, sc @ abi.s1, nw @ abi.s2, nh @ abi.s3, idx @ abi.s4
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(caps: u8[64], sci: vk.VkSwapchainCreateInfoKHR, ivci: vk.VkImageViewCreateInfo, old_sc: u64, img_cnt: u32, _p0: u32), align 16
						if a0 == 0 then
							res = -1
							goto .done
						end
						if a1 == 0 then
							res = -1
							goto .done
						end
						movi @t0, 0xffffffff
						nw := a2
						nw = nw & t0
						nh := a3
						nh = nh & t0
						if nw == 0 then
							res = -1
							goto .done
						end
						if nh == 0 then
							res = -1
							goto .done
						end
						procs := a0
						sc := a1
						t0 = mem64[sc + VkLinuxSwapchain.device]
						if t0 == 0 then
							res = -1
							goto .done
						end
						t0 = mem64[sc + VkLinuxSwapchain.surface]
						if t0 == 0 then
							res = -1
							goto .done
						end
						t0 = mem64[procs + VkLinuxProcs.create_swapchain]
						if t0 == 0 then
							res = -1
							goto .done
						end

						// 1. Wait for device idle if provided
						t0 = mem64[procs + VkLinuxProcs.device_wait_idle]
						if t0 ~= 0 then
							a0 = mem64[sc + VkLinuxSwapchain.device]
							invoke_ind @t0 // advise:contract cb_vk_1
						end

						// 2. Destroy old image views
						t1 = mem64[procs + VkLinuxProcs.destroy_image_view]
						if t1 ~= 0 then
							idx = 0
							t0 = mem32[sc + VkLinuxSwapchain.image_count]
							while idx <u t0 do
								a3 := sc
								a3 = a3 + VkLinuxSwapchain.views
								a1 = mem64[a3 + idx * 8]
								if a1 ~= 0 then
									a0 = mem64[sc + VkLinuxSwapchain.device]
									a2 = 0
									t1 = mem64[procs + VkLinuxProcs.destroy_image_view]
									invoke_ind @t1 // advise:contract cb_vk_3
									a3 := sc
									a3 = a3 + VkLinuxSwapchain.views
									t0 = 0
									mem64[a3 + idx * 8] = t0
								end
								idx = idx + 1
								t0 = mem32[sc + VkLinuxSwapchain.image_count]
							end
						end

						// 3. Query surface capabilities (defaults: min_image_count=2, pre_transform=1)
						t0 = 2
						mem32[stack + frame.caps + 0] = t0
						t0 = 1
						mem32[stack + frame.caps + 40] = t0
						t0 = mem64[procs + VkLinuxProcs.get_surface_caps]
						if t0 ~= 0 then
							a0 = mem64[sc + VkLinuxSwapchain.phys_dev]
							a1 = mem64[sc + VkLinuxSwapchain.surface]
							addr_stack @a2, frame.caps
							invoke_ind @t0 // advise:contract cb_vk_3
							if res ~= 0 then
								goto .done
							end
						end

						// 4. Zero & fill VkSwapchainCreateInfoKHR (104 bytes = 13 qwords)
						addr_stack @a0, frame.sci
						idx = 0
						t0 = 0
						while idx <u 13 do
							mem64[a0 + idx * 8] = t0
							idx = idx + 1
						end
						movi @t0, vk.VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.s_type] = t0
						t0 = mem64[sc + VkLinuxSwapchain.surface]
						mem64[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.surface] = t0
						t0 = mem32[stack + frame.caps + 0]
						if t0 <u 2 then
							t0 = 2
						end
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.min_image_count] = t0
						t0 = mem32[sc + VkLinuxSwapchain.format]
						if t0 == 0 then
							t0 = vk.VK_FORMAT_B8G8R8A8_UNORM
							mem32[sc + VkLinuxSwapchain.format] = t0
						end
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.image_format] = t0
						t0 = mem32[sc + VkLinuxSwapchain.color_space]
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.image_color_space] = t0
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.extent_w] = nw
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.extent_h] = nh
						t0 = 1
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.image_array_layers] = t0
						t0 = mem32[sc + VkLinuxSwapchain.usage]
						if t0 == 0 then
							t0 = vk.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
							mem32[sc + VkLinuxSwapchain.usage] = t0
						end
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.image_usage] = t0
						t0 = mem32[stack + frame.caps + 40]
						if t0 == 0 then
							t0 = 1
						end
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.pre_transform] = t0
						t0 = vk.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.composite_alpha] = t0
						t0 = vk.VK_PRESENT_MODE_FIFO_KHR
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.present_mode] = t0
						t0 = 1
						mem32[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.clipped] = t0
						t0 = mem64[sc + VkLinuxSwapchain.swapchain]
						mem64[stack + frame.old_sc] = t0
						mem64[stack + frame.sci + vk.VkSwapchainCreateInfoKHR.old_swapchain] = t0

						// 5. Create new swapchain & destroy old swapchain
						a0 = mem64[sc + VkLinuxSwapchain.device]
						addr_stack @a1, frame.sci
						a2 = 0
						a3 := sc
						a3 = a3 + VkLinuxSwapchain.swapchain
						t0 = mem64[procs + VkLinuxProcs.create_swapchain]
						invoke_ind @t0 // advise:contract cb_vk_4
						if res ~= 0 then
							goto .done
						end

						t0 = mem64[stack + frame.old_sc]
						if t0 ~= 0 then
							t1 = mem64[procs + VkLinuxProcs.destroy_swapchain]
							if t1 ~= 0 then
								a0 = mem64[sc + VkLinuxSwapchain.device]
								a1 := t0
								a2 = 0
								invoke_ind @t1 // advise:contract cb_vk_3
							end
						end

						mem32[sc + VkLinuxSwapchain.width] = nw
						mem32[sc + VkLinuxSwapchain.height] = nh

						// 6. Retrieve swapchain images & recreate VkImageViews
						t0 = mem64[procs + VkLinuxProcs.get_swapchain_images]
						if t0 ~= 0 then
							t1 = VK_LINUX_MAX_SWAPCHAIN_IMAGES
							mem32[stack + frame.img_cnt] = t1
							a0 = mem64[sc + VkLinuxSwapchain.device]
							a1 = mem64[sc + VkLinuxSwapchain.swapchain]
							addr_stack @a2, frame.img_cnt
							a3 := sc
							a3 = a3 + VkLinuxSwapchain.images
							invoke_ind @t0 // advise:contract cb_vk_4
							if res ~= 0 then
								goto .done
							end
							t0 = mem32[stack + frame.img_cnt]
							if t0 >u VK_LINUX_MAX_SWAPCHAIN_IMAGES then
								t0 = VK_LINUX_MAX_SWAPCHAIN_IMAGES
							end
							mem32[sc + VkLinuxSwapchain.image_count] = t0

							t1 = mem64[procs + VkLinuxProcs.create_image_view]
							if t1 ~= 0 then
								idx = 0
								while idx <u t0 do
									// Zero VkImageViewCreateInfo (80 bytes = 10 qwords)
									addr_stack @a2, frame.ivci
									a0 = 0
									a1 = 0
									while a0 <u 10 do
										mem64[a2 + a0 * 8] = a1
										a0 = a0 + 1
									end
									t1 = vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
									mem32[stack + frame.ivci + vk.VkImageViewCreateInfo.s_type] = t1
									a3 := sc
									a3 = a3 + VkLinuxSwapchain.images
									t1 = mem64[a3 + idx * 8]
									mem64[stack + frame.ivci + vk.VkImageViewCreateInfo.image] = t1
									t1 = vk.VK_IMAGE_VIEW_TYPE_2D
									mem32[stack + frame.ivci + vk.VkImageViewCreateInfo.view_type] = t1
									t1 = mem32[sc + VkLinuxSwapchain.format]
									mem32[stack + frame.ivci + vk.VkImageViewCreateInfo.format] = t1
									t1 = vk.VK_IMAGE_ASPECT_COLOR_BIT
									mem32[stack + frame.ivci + vk.VkImageViewCreateInfo.aspect_mask] = t1
									t1 = 1
									mem32[stack + frame.ivci + vk.VkImageViewCreateInfo.level_count] = t1
									mem32[stack + frame.ivci + vk.VkImageViewCreateInfo.layer_count] = t1

									a0 = mem64[sc + VkLinuxSwapchain.device]
									addr_stack @a1, frame.ivci
									a2 = 0
									a3 := idx
									a3 = a3 << 3
									a3 = a3 + sc
									a3 = a3 + VkLinuxSwapchain.views
									t1 = mem64[procs + VkLinuxProcs.create_image_view]
									invoke_ind @t1 // advise:contract cb_vk_4
									if res ~= 0 then
										goto .done
									end
									idx = idx + 1
									t0 = mem32[sc + VkLinuxSwapchain.image_count]
								end
							end
						end

						res = vk.VK_SUCCESS
						.done:
					end
					ret
				end

			// destroy(arg0=VkLinuxProcs*, arg1=VkLinuxSwapchain*) -> ret0=0 / -1
			destroy:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let procs @ abi.s0, sc @ abi.s1, idx @ abi.s2
					let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
					frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
						if a0 == 0 then
							res = -1
							goto .done
						end
						if a1 == 0 then
							res = -1
							goto .done
						end
						procs := a0
						sc := a1
						t0 = mem64[sc + VkLinuxSwapchain.device]
						if t0 ~= 0 then
							t1 = mem64[procs + VkLinuxProcs.device_wait_idle]
							if t1 ~= 0 then
								a0 := t0
								invoke_ind @t1 // advise:contract cb_vk_1
							end
							t1 = mem64[procs + VkLinuxProcs.destroy_image_view]
							if t1 ~= 0 then
								idx = 0
								t0 = mem32[sc + VkLinuxSwapchain.image_count]
								while idx <u t0 do
									a0 := sc
									a0 = a0 + VkLinuxSwapchain.views
									a1 = mem64[a0 + idx * 8]
									if a1 ~= 0 then
										a0 = mem64[sc + VkLinuxSwapchain.device]
										a2 = 0
										t1 = mem64[procs + VkLinuxProcs.destroy_image_view]
										invoke_ind @t1 // advise:contract cb_vk_3
										a0 := sc
										a0 = a0 + VkLinuxSwapchain.views
										t0 = 0
										mem64[a0 + idx * 8] = t0
									end
									idx = idx + 1
									t0 = mem32[sc + VkLinuxSwapchain.image_count]
								end
							end
							t0 = mem64[sc + VkLinuxSwapchain.swapchain]
							if t0 ~= 0 then
								t1 = mem64[procs + VkLinuxProcs.destroy_swapchain]
								if t1 ~= 0 then
									a0 = mem64[sc + VkLinuxSwapchain.device]
									a1 := t0
									a2 = 0
									invoke_ind @t1 // advise:contract cb_vk_3
								end
								t0 = 0
								mem64[sc + VkLinuxSwapchain.swapchain] = t0
							end
						end
						t0 = mem64[sc + VkLinuxSwapchain.surface]
						if t0 ~= 0 then
							t1 = mem64[procs + VkLinuxProcs.destroy_surface]
							if t1 ~= 0 then
								a0 = mem64[sc + VkLinuxSwapchain.instance]
								a1 := t0
								a2 = 0
								invoke_ind @t1 // advise:contract cb_vk_3
							end
							t0 = 0
							mem64[sc + VkLinuxSwapchain.surface] = t0
						end
						t0 = 0
						mem32[sc + VkLinuxSwapchain.image_count] = t0
						res = vk.VK_SUCCESS
						.done:
					end
					ret
				end

			end
