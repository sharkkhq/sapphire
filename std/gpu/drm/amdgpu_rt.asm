// std/gpu/drm/amdgpu_rt.asm — Layer 2: Freestanding Linux DRM/AMDGPU Runtime (Dual-Arch sysv_x64 + aapcs64)
// Dependencies: Layer 0 (abi/linux, abi/drm, gpu/types), Layer 1 (mem), Layer 2 (os/linux).
// Zero libc, zero libdrm, zero hidden heap allocations, 0 bytes emitted on import, pin-safe.
// Drives AMD RDNA GPUs directly via /dev/dri/renderD* ioctls (INFO, CTX, GEM, VA, CS, WAIT_CS).
// All routines are contract-verified by sapphire check --target sysv_x64,aapcs64.

module_version 1, 0, 0

import "../../abi/linux.asm" as sys
import "../../abi/drm.asm" as drm
import "../../mem.hydro" as mem
import "../../os/linux.asm" as linux
import "../types.asm" as gt

// Caller-owned AMDGPU DRM device state (160 bytes)
struct AmdgpuDevice
	fd:            i64              // +0   DRM render node fd (-1 if closed)
	ctx_id:        u32              // +8   AMDGPU context handle
	device_id:     u32              // +12  PCI device ID (e.g. 0x73df Navi 22)
	family:        u32              // +16  AMDGPU_FAMILY_*
	cu_count:      u32              // +20  active CU count
	wave_size:     u32              // +24  hardware wavefront size (32 on RDNA2)
	gpu_freq_khz:  u32              // +28  GPU counter frequency in kHz
	max_clock_khz: u64              // +32  max engine clock in kHz
	vram_bytes:    u64              // +40  total VRAM bytes
	va_base:       u64              // +48  lowest usable GPU VA
	va_cursor:     u64              // +56  bump GPU VA cursor (64 KiB aligned)
	va_max:        u64              // +64  upper bound GPU VA
	va_align:      u32              // +72  min GPU VA alignment (>= 4096)
	gfx_rings:     u32              // +76  available GFX ring bitmask
	compute_rings: u32              // +80  available COMPUTE ring bitmask
	gfx_major:     u32              // +84  GFX IP major version (10 for RDNA2)
	gfx_minor:     u32              // +88  GFX IP minor version (3 for GFX10.3)
	ib_align:      u32              // +92  compute/gfx IB start alignment
	last_seq:      u64              // +96  latest submitted CS sequence handle
	info:          gt.GpuDeviceInfo // +104..151 (48 B)
	dma_rings:     u32              // +152 available SDMA ring bitmask (AMDGPU_HW_IP_DMA)
	vcn_dec_rings: u16              // +156 VCN ring masks fit in the former padding
	vcn_enc_rings: u16              // +158
end
assert AmdgpuDevice.SIZE == 160
assert AmdgpuDevice.va_base == 48
assert AmdgpuDevice.info == 104
assert AmdgpuDevice.dma_rings == 152
assert AmdgpuDevice.vcn_dec_rings == 156
assert AmdgpuDevice.vcn_enc_rings == 158

if_abi linux

	// ============================================================================
	// Machine-Checkable Contracts (Portable Linux sysv_x64 & aapcs64)
	// ============================================================================

	contract open_path
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 768
		stack_net 0
	end

	contract open_auto
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 1280
		stack_net 0
	end

	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract bo_alloc
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract bo_free
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	contract submit_ib
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	contract wait_cs
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract query_timestamp
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract bo_export_dmabuf
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract submit_ib_bo
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 240
		stack_net 0
	end

	contract poll_cs
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract ctx_query_state2
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract recreate_ctx
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// open_path(arg0=AmdgpuDevice* dev, arg1=const char* path) -> ret0=GPU_OK / -err
	open_path:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, path @ abi.s1, fd @ abi.s2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ver: drm.DrmVersion, drv_name: u8[16], info_req: drm.DrmAmdgpuInfo, dev_info: drm.DrmAmdgpuInfoDevice, mem_info: drm.DrmAmdgpuMemoryInfo, ip_info: drm.DrmAmdgpuInfoHwIp, ctx_req: drm.DrmAmdgpuCtxIn), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				path := a1

				// Zero device struct and mark fd = -1
				a0 := dev
				a1 = AmdgpuDevice.SIZE
				invoke mem.zero
				t0 = -1
				mem64[dev + AmdgpuDevice.fd] = t0

				// openat(AT_FDCWD, path, O_RDWR | O_CLOEXEC, 0)
				a0 = sys.AT_FDCWD
				a1 := path
				movi @a2:32, sys.O_RDWR | sys.O_CLOEXEC
				a3 = 0
				invoke linux.openat
				if res <s 0 then
					res = gt.GPU_ERR_NO_DEVICE
					goto .done
				end
				fd := res
				mem64[dev + AmdgpuDevice.fd] = fd

				// Verify DRM driver name is "amdgpu"
				addr_stack @a0, frame.ver
				a1 = drm.DrmVersion.SIZE
				invoke mem.zero
				addr_stack @a0, frame.drv_name
				a1 = 16
				invoke mem.zero
				addr_stack @t0, frame.drv_name
				mem64[stack + frame.ver + drm.DrmVersion.name] = t0
				t0 = 15
				mem64[stack + frame.ver + drm.DrmVersion.name_len] = t0
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_VERSION
				addr_stack @a2, frame.ver
				invoke linux.ioctl
				if res <s 0 then
					goto .fail_close
				end
				t0 = mem64[stack + frame.ver + drm.DrmVersion.name_len]
				if t0 ~= 6 then
					goto .fail_close
				end
				t0:32 = mem32[stack + frame.drv_name]
				movi @t1:32, 0x67646d61     // "amdg"
				if t0:32 ~= t1:32 then
					goto .fail_close
				end
				t0:32 = mem16[stack + frame.drv_name + 4]
				movi @t1:32, 0x7570         // "pu"
				if t0:32 ~= t1:32 then
					goto .fail_close
				end

				// Query AMDGPU_INFO_DEV_INFO
				addr_stack @a0, frame.dev_info
				a1 = drm.DrmAmdgpuInfoDevice.SIZE
				invoke mem.zero
				addr_stack @a0, frame.info_req
				a1 = drm.DrmAmdgpuInfo.SIZE
				invoke mem.zero
				addr_stack @t0, frame.dev_info
				mem64[stack + frame.info_req + drm.DrmAmdgpuInfo.return_pointer] = t0
				t0:32 = drm.DrmAmdgpuInfoDevice.SIZE
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.return_size] = t0:32
				t0:32 = drm.AMDGPU_INFO_DEV_INFO
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.query] = t0:32
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_INFO
				addr_stack @a2, frame.info_req
				invoke linux.ioctl
				if res <s 0 then
					goto .fail_close
				end

				// Extract device capabilities from dev_info
				t0:32 = mem32[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.device_id]
				mem32[dev + AmdgpuDevice.device_id] = t0:32
				t0:32 = mem32[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.family]
				mem32[dev + AmdgpuDevice.family] = t0:32
				t0:32 = mem32[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.cu_active_number]
				mem32[dev + AmdgpuDevice.cu_count] = t0:32
				t0:32 = mem32[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.wave_front_size]
				mem32[dev + AmdgpuDevice.wave_size] = t0:32
				t0:32 = mem32[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.gpu_counter_freq]
				mem32[dev + AmdgpuDevice.gpu_freq_khz] = t0:32
				t0 = mem64[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.max_engine_clock]
				mem64[dev + AmdgpuDevice.max_clock_khz] = t0
				t0:32 = mem32[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.virtual_address_alignment]
				movi @t1:32, 4096
				if t0:32 <u t1:32 then
					t0:32 = t1:32
				end
				mem32[dev + AmdgpuDevice.va_align] = t0:32

				// Choose safe starting GPU VA >= max(virtual_address_offset, 0x10000000), 2 MiB aligned
				t0 = mem64[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.virtual_address_offset]
				movi @t1, 0x10000000
				if t0 <u t1 then
					t0 := t1
				end
				movi @t1, 0x1fffff
				t0 += t1
				movi @t1, ~0x1fffff
				t0 &= t1
				mem64[dev + AmdgpuDevice.va_base] = t0
				mem64[dev + AmdgpuDevice.va_cursor] = t0
				t0 = mem64[stack + frame.dev_info + drm.DrmAmdgpuInfoDevice.virtual_address_max]
				mem64[dev + AmdgpuDevice.va_max] = t0

				// Query AMDGPU_INFO_MEMORY (total VRAM)
				addr_stack @a0, frame.mem_info
				a1 = drm.DrmAmdgpuMemoryInfo.SIZE
				invoke mem.zero
				addr_stack @a0, frame.info_req
				a1 = drm.DrmAmdgpuInfo.SIZE
				invoke mem.zero
				addr_stack @t0, frame.mem_info
				mem64[stack + frame.info_req + drm.DrmAmdgpuInfo.return_pointer] = t0
				t0:32 = drm.DrmAmdgpuMemoryInfo.SIZE
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.return_size] = t0:32
				t0:32 = drm.AMDGPU_INFO_MEMORY
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.query] = t0:32
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_INFO
				addr_stack @a2, frame.info_req
				invoke linux.ioctl
				if res >=s 0 then
					t0 = mem64[stack + frame.mem_info + drm.DrmAmdgpuMemoryInfo.vram + drm.DrmAmdgpuHeapInfo.total_heap_size]
					mem64[dev + AmdgpuDevice.vram_bytes] = t0
				end

				// Query AMDGPU_INFO_HW_IP_INFO (GFX)
				addr_stack @a0, frame.ip_info
				a1 = drm.DrmAmdgpuInfoHwIp.SIZE
				invoke mem.zero
				addr_stack @a0, frame.info_req
				a1 = drm.DrmAmdgpuInfo.SIZE
				invoke mem.zero
				addr_stack @t0, frame.ip_info
				mem64[stack + frame.info_req + drm.DrmAmdgpuInfo.return_pointer] = t0
				t0:32 = drm.DrmAmdgpuInfoHwIp.SIZE
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.return_size] = t0:32
				t0:32 = drm.AMDGPU_INFO_HW_IP_INFO
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.query] = t0:32
				t0:32 = drm.AMDGPU_HW_IP_GFX
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param0] = t0:32
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_INFO
				addr_stack @a2, frame.info_req
				invoke linux.ioctl
				if res >=s 0 then
					t0:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.available_rings]
					mem32[dev + AmdgpuDevice.gfx_rings] = t0:32
					// Legacy HW_IP reports 10.0 even on 10.3. Prefer discovery's major.minor.revision.
					t0:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.ip_discovery_version]
					if t0:32 ~= 0 then
						t0:32 >>= 8
						t1 = t0
						t0:32 >>= 8
						t1:32 &= 255
					else
						t0:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.hw_ip_version_major]
						t1:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.hw_ip_version_minor]
					end
					mem32[dev + AmdgpuDevice.gfx_major] = t0:32
					mem32[dev + AmdgpuDevice.gfx_minor] = t1:32
					t0:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.ib_start_alignment]
					mem32[dev + AmdgpuDevice.ib_align] = t0:32
				end

				// Query AMDGPU_INFO_HW_IP_INFO (COMPUTE)
				addr_stack @a0, frame.ip_info
				a1 = drm.DrmAmdgpuInfoHwIp.SIZE
				invoke mem.zero
				addr_stack @a0, frame.info_req
				a1 = drm.DrmAmdgpuInfo.SIZE
				invoke mem.zero
				addr_stack @t0, frame.ip_info
				mem64[stack + frame.info_req + drm.DrmAmdgpuInfo.return_pointer] = t0
				t0:32 = drm.DrmAmdgpuInfoHwIp.SIZE
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.return_size] = t0:32
				t0:32 = drm.AMDGPU_INFO_HW_IP_INFO
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.query] = t0:32
				t0:32 = drm.AMDGPU_HW_IP_COMPUTE
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param0] = t0:32
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_INFO
				addr_stack @a2, frame.info_req
				invoke linux.ioctl
				if res >=s 0 then
					t0:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.available_rings]
					mem32[dev + AmdgpuDevice.compute_rings] = t0:32
				end

				// Query AMDGPU_INFO_HW_IP_INFO (DMA / SDMA)
				addr_stack @a0, frame.ip_info
				a1 = drm.DrmAmdgpuInfoHwIp.SIZE
				invoke mem.zero
				addr_stack @a0, frame.info_req
				a1 = drm.DrmAmdgpuInfo.SIZE
				invoke mem.zero
				addr_stack @t0, frame.ip_info
				mem64[stack + frame.info_req + drm.DrmAmdgpuInfo.return_pointer] = t0
				t0:32 = drm.DrmAmdgpuInfoHwIp.SIZE
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.return_size] = t0:32
				t0:32 = drm.AMDGPU_INFO_HW_IP_INFO
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.query] = t0:32
				t0:32 = drm.AMDGPU_HW_IP_DMA
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param0] = t0:32
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_INFO
				addr_stack @a2, frame.info_req
				invoke linux.ioctl
				if res >=s 0 then
					t0:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.available_rings]
					mem32[dev + AmdgpuDevice.dma_rings] = t0:32
				end

				// INFO is input-only. Reuse the request; absent IPs keep their zero masks.
				t0:32 = drm.AMDGPU_HW_IP_VCN_DEC
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param0] = t0:32
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_INFO
				addr_stack @a2, frame.info_req
				invoke linux.ioctl
				if res >=s 0 then
					t0:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.available_rings]
					mem16[dev + AmdgpuDevice.vcn_dec_rings] = t0
				end
				t0:32 = drm.AMDGPU_HW_IP_VCN_ENC
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param0] = t0:32
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_INFO
				addr_stack @a2, frame.info_req
				invoke linux.ioctl
				if res >=s 0 then
					t0:32 = mem32[stack + frame.ip_info + drm.DrmAmdgpuInfoHwIp.available_rings]
					mem16[dev + AmdgpuDevice.vcn_enc_rings] = t0
				end

				// Allocate AMDGPU context with LOW priority (-512) so heavy bare-metal compute/3D workloads
				// never starve the desktop compositor (0% throughput penalty when idle; fallback to NORMAL=0).
				addr_stack @a0, frame.ctx_req
				a1 = drm.DrmAmdgpuCtxIn.SIZE
				invoke mem.zero
				t0:32 = drm.AMDGPU_CTX_OP_ALLOC_CTX
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.op] = t0:32
				movi @t0:32, drm.AMDGPU_CTX_PRIORITY_LOW
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority] = t0:32
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_CTX
				addr_stack @a2, frame.ctx_req
				invoke linux.ioctl
				if res <s 0 then
					addr_stack @a0, frame.ctx_req
					a1 = drm.DrmAmdgpuCtxIn.SIZE
					invoke mem.zero
					t0:32 = drm.AMDGPU_CTX_OP_ALLOC_CTX
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.op] = t0:32
					a0 := fd
					movi @a1:32, drm.DRM_IOCTL_AMDGPU_CTX
					addr_stack @a2, frame.ctx_req
					invoke linux.ioctl
					if res <s 0 then
						goto .fail_close
					end
				end
				t0:32 = mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxAllocOut.ctx_id]
				mem32[dev + AmdgpuDevice.ctx_id] = t0:32

				// Populate backend-agnostic GpuDeviceInfo
				t0:32 = gt.GPU_BACKEND_AMD_DRM
				mem32[dev + AmdgpuDevice.info + gt.GpuDeviceInfo.backend_id] = t0:32
				movi @t0:32, 0x1002
				mem32[dev + AmdgpuDevice.info + gt.GpuDeviceInfo.vendor_id] = t0:32
				t0:32 = mem32[dev + AmdgpuDevice.device_id]
				mem32[dev + AmdgpuDevice.info + gt.GpuDeviceInfo.device_id] = t0:32
				t0 = mem64[dev + AmdgpuDevice.vram_bytes]
				mem64[dev + AmdgpuDevice.info + gt.GpuDeviceInfo.vram_bytes] = t0
				t0:32 = mem32[dev + AmdgpuDevice.gpu_freq_khz]
				t1 = 1000
				t0 *= t1
				mem64[dev + AmdgpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz] = t0
				t0:32 = 1024
				mem32[dev + AmdgpuDevice.info + gt.GpuDeviceInfo.max_wg_size] = t0:32
				t0:32 = 256
				mem32[dev + AmdgpuDevice.info + gt.GpuDeviceInfo.min_buf_align] = t0:32
				mem32[dev + AmdgpuDevice.info + gt.GpuDeviceInfo.shader_align] = t0:32

				res = gt.GPU_OK
				goto .done

				.fail_close:
				a0 := fd
				invoke linux.close
				t0 = -1
				mem64[dev + AmdgpuDevice.fd] = t0
				res = gt.GPU_ERR_NO_DEVICE
				.done:
			end
			ret
		end

	// open_auto(arg0=AmdgpuDevice* dev) -> ret0=GPU_OK / -err
	// Scans /dev/dri/renderD128 .. /dev/dri/renderD135 and selects the AMDGPU with
	// the highest (vram_bytes, cu_count) (preferring discrete RDNA over iGPU).
	// Always initializes dev->fd = -1 on failure so amdgpu.close(dev) never closes fd 0 (stdin).
	open_auto:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let dev @ abi.s0, best_idx @ abi.s1, best_cu @ abi.s2, idx @ abi.s3, best_vram @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(probe: AmdgpuDevice, path_buf: u8[32]), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				t0 = -1
				mem64[dev + AmdgpuDevice.fd] = t0
				best_idx = -1
				best_cu = 0
				best_vram = 0
				idx = 0

				// Build "/dev/dri/renderD128\0" in path_buf (20 bytes)
				movi @t0:32, 0x7665642f     // "/dev"
				mem32[stack + frame.path_buf + 0] = t0:32
				movi @t0:32, 0x6972642f     // "/dri"
				mem32[stack + frame.path_buf + 4] = t0:32
				movi @t0:32, 0x6e65722f     // "/ren"
				mem32[stack + frame.path_buf + 8] = t0:32
				movi @t0:32, 0x44726564     // "derD"
				mem32[stack + frame.path_buf + 12] = t0:32
				movi @t0:32, 0x00383231     // "128\0"
				mem32[stack + frame.path_buf + 16] = t0:32

				while idx:32 <u 8 do
					t0:32 = idx:32
					t0:32 += 128
					if t0:32 >=u 130 then
						t1:32 = '3'
						mem8[stack + frame.path_buf + 17] = t1:32
						t0:32 -= 130
						t0:32 += '0'
						mem8[stack + frame.path_buf + 18] = t0:32
					else
						t1:32 = '2'
						mem8[stack + frame.path_buf + 17] = t1:32
						t0:32 -= 120
						t0:32 += '0'
						mem8[stack + frame.path_buf + 18] = t0:32
					end
					addr_stack @a0, frame.probe
					addr_stack @a1, frame.path_buf
					invoke open_path
					if res == 0 then
						t0 = mem64[stack + frame.probe + AmdgpuDevice.vram_bytes]
						t1 = -1
						if best_idx:32 == t1:32 then
							best_idx:32 = idx:32
							best_vram = t0
							t1:32 = mem32[stack + frame.probe + AmdgpuDevice.cu_count]
							best_cu:32 = t1:32
						elseif t0 >u best_vram then
							best_idx:32 = idx:32
							best_vram = t0
							t1:32 = mem32[stack + frame.probe + AmdgpuDevice.cu_count]
							best_cu:32 = t1:32
						elseif t0 == best_vram then
							t1:32 = mem32[stack + frame.probe + AmdgpuDevice.cu_count]
							if t1:32 >u best_cu:32 then
								best_idx:32 = idx:32
								best_cu:32 = t1:32
							end
						end
						addr_stack @a0, frame.probe
						invoke close
					end
					idx:32 += 1
				end

				t1 = -1
				if best_idx:32 == t1:32 then
					res = gt.GPU_ERR_NO_DEVICE
					goto .done
				end
				// Re-open the winning render node directly into caller's dev
				t0:32 = best_idx:32
				t0:32 += 128
				if t0:32 >=u 130 then
					t1:32 = '3'
					mem8[stack + frame.path_buf + 17] = t1:32
					t0:32 -= 130
					t0:32 += '0'
					mem8[stack + frame.path_buf + 18] = t0:32
				else
					t1:32 = '2'
					mem8[stack + frame.path_buf + 17] = t1:32
					t0:32 -= 120
					t0:32 += '0'
					mem8[stack + frame.path_buf + 18] = t0:32
				end
				a0 := dev
				addr_stack @a1, frame.path_buf
				invoke open_path
				.done:
			end
			ret
		end

	// close(arg0=AmdgpuDevice* dev) -> ret0=GPU_OK / GPU_ERR_INVALID
	close:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(ctx_req: drm.DrmAmdgpuCtxIn), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				t0 = mem64[dev + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_OK
					goto .done
				end

				// Free AMDGPU context if allocated
				t0:32 = mem32[dev + AmdgpuDevice.ctx_id]
				if t0:32 ~= 0 then
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id] = t0:32
					t0:32 = drm.AMDGPU_CTX_OP_FREE_CTX
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.op] = t0:32
					t0:32 = 0
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags] = t0:32
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority] = t0:32
					a0 = mem64[dev + AmdgpuDevice.fd]
					movi @a1:32, drm.DRM_IOCTL_AMDGPU_CTX
					addr_stack @a2, frame.ctx_req
					invoke linux.ioctl
					t0:32 = 0
					mem32[dev + AmdgpuDevice.ctx_id] = t0:32
				end
				a0 = mem64[dev + AmdgpuDevice.fd]
				invoke linux.close
				t0 = -1
				mem64[dev + AmdgpuDevice.fd] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// bo_alloc(arg0=AmdgpuDevice* dev, arg1=size, arg2=flags, arg3=GpuSlab* out) -> ret0=GPU_OK / -err
	// Allocates a VM_ALWAYS_VALID GPU BO (GTT host-visible by default, or VRAM if GPU_MEM_DEVICE_LOCAL only),
	// maps it into CPU space (when HOST_VISIBLE) and into the device 48-bit GPU VA space.
	bo_alloc:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let dev @ abi.s0, sz @ abi.s1, handle @ abi.s2, out @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(gem_cr: drm.DrmAmdgpuGemCreateIn, gem_mm: drm.DrmAmdgpuGemMmapIn, gem_va: drm.DrmAmdgpuGemVa, gem_cl: drm.DrmGemClose, bo_flags: u32), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a3 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				out := a3
				mem32[stack + frame.bo_flags] = a2:32
				t0 = mem64[dev + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				// Align size up to 4 KiB (overflow-safe)
				sz := a1
				movi @t0, 4095
				sz += t0
				if sz <u a1 then
					res = gt.GPU_ERR_OOM
					goto .done
				end
				movi @t0, ~4095
				sz &= t0

				// Populate GEM_CREATE
				mem64[stack + frame.gem_cr + drm.DrmAmdgpuGemCreateIn.bo_size] = sz
				t0 = 4096
				mem64[stack + frame.gem_cr + drm.DrmAmdgpuGemCreateIn.alignment] = t0
				// Place GPU_MEM_SHADER_CODE and GPU_MEM_DEVICE_LOCAL into local GDDR6 VRAM (with CPU BAR
				// access when HOST_VISIBLE is also set, and GTT fallback if BAR is full) so shader I-cache
				// fetches & render targets execute at local VRAM bandwidth instead of PCIe GTT!
				// Omit VM_ALWAYS_VALID when GPU_MEM_EXPORTABLE so PRIME_HANDLE_TO_FD can export DMA-BUF.
				a0 = drm.AMDGPU_GEM_DOMAIN_GTT
				a1 = drm.AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
				t0:32 = mem32[stack + frame.bo_flags]
				t1:32 = t0:32
				t1:32 &= gt.GPU_MEM_EXPORTABLE
				if t1:32 == 0 then
					t1:32 = t0:32
					t1:32 &= gt.GPU_MEM_SHADER_CODE
					if t1:32 ~= 0 then
						a0 = drm.AMDGPU_GEM_DOMAIN_VRAM | drm.AMDGPU_GEM_DOMAIN_GTT
						a1 = drm.AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
					else
						t1:32 = t0:32
						t1:32 &= gt.GPU_MEM_DEVICE_LOCAL
						if t1:32 ~= 0 then
							t1:32 = t0:32
							t1:32 &= gt.GPU_MEM_HOST_VISIBLE
							if t1:32 ~= 0 then
								a0 = drm.AMDGPU_GEM_DOMAIN_VRAM | drm.AMDGPU_GEM_DOMAIN_GTT
								a1 = drm.AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
							else
								a0 = drm.AMDGPU_GEM_DOMAIN_VRAM
								a1 = drm.AMDGPU_GEM_CREATE_NO_CPU_ACCESS | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
							end
						end
					end
				end
				t1:32 = t0:32
				t1:32 &= gt.GPU_MEM_EXPORTABLE
				if t1:32 ~= 0 then
					movi @t1, ~drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
					a1 &= t1
				end
				mem64[stack + frame.gem_cr + drm.DrmAmdgpuGemCreateIn.domains] = a0
				mem64[stack + frame.gem_cr + drm.DrmAmdgpuGemCreateIn.domain_flags] = a1

				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_GEM_CREATE
				addr_stack @a2, frame.gem_cr
				invoke linux.ioctl
				if res <s 0 then
					res = gt.GPU_ERR_IO
					goto .done
				end
				handle:32 = mem32[stack + frame.gem_cr + drm.DrmAmdgpuGemCreateOut.handle]

				// Optional CPU mmap (always mapped unless purely device-local without HOST_VISIBLE)
				t0 = 0
				mem64[out + gt.GpuSlab.cpu_va] = t0
				t0:32 = mem32[stack + frame.bo_flags]
				t1:32 = t0:32
				t1:32 &= gt.GPU_MEM_HOST_VISIBLE
				if t1:32 ~= 0 then
					goto .do_mmap
				end
				t1:32 = t0:32
				t1:32 &= gt.GPU_MEM_DEVICE_LOCAL
				if t1:32 ~= 0 then
					goto .skip_mmap
				end
				.do_mmap:
				mem32[stack + frame.gem_mm + drm.DrmAmdgpuGemMmapIn.handle] = handle:32
				t0:32 = 0
				mem32[stack + frame.gem_mm + drm.DrmAmdgpuGemMmapIn._pad] = t0:32
				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_GEM_MMAP
				addr_stack @a2, frame.gem_mm
				invoke linux.ioctl
				if res <s 0 then
					goto .fail_close_gem
				end
				a5 = mem64[stack + frame.gem_mm + drm.DrmAmdgpuGemMmapOut.addr_ptr]
				a0 = 0
				a1 := sz
				a2 = sys.PROT_READ | sys.PROT_WRITE
				a3 = sys.MAP_SHARED
				a4 = mem64[dev + AmdgpuDevice.fd]
				invoke linux.mmap
				movi @t0, -4096
				if res >=u t0 then
					goto .fail_close_gem
				end
				mem64[out + gt.GpuSlab.cpu_va] = res
				.skip_mmap:

				// Reserve 64 KiB-aligned GPU VA range from dev.va_cursor
				t0 = mem64[dev + AmdgpuDevice.va_cursor]
				t1 := t0
				movi @a0, 0xffff
				t0 += a0
				if t0 <u t1 then
					goto .fail_unmap_cpu
				end
				movi @a0, ~0xffff
				t0 &= a0
				t1 := t0
				t1 += sz
				if t1 <u t0 then
					goto .fail_unmap_cpu
				end
				a0 = mem64[dev + AmdgpuDevice.va_max]
				if t1 >u a0 then
					goto .fail_unmap_cpu
				end
				mem64[out + gt.GpuSlab.gpu_va] = t0

				// Zero and populate DrmAmdgpuGemVa
				addr_stack @a0, frame.gem_va
				a1 = drm.DrmAmdgpuGemVa.SIZE
				invoke mem.zero
				mem32[stack + frame.gem_va + drm.DrmAmdgpuGemVa.handle] = handle:32
				t0:32 = drm.AMDGPU_VA_OP_MAP
				mem32[stack + frame.gem_va + drm.DrmAmdgpuGemVa.operation] = t0:32
				t0:32 = drm.AMDGPU_VM_PAGE_READABLE | drm.AMDGPU_VM_PAGE_WRITEABLE | drm.AMDGPU_VM_PAGE_EXECUTABLE
				mem32[stack + frame.gem_va + drm.DrmAmdgpuGemVa.flags] = t0:32
				t0 = mem64[out + gt.GpuSlab.gpu_va]
				mem64[stack + frame.gem_va + drm.DrmAmdgpuGemVa.va_address] = t0
				mem64[stack + frame.gem_va + drm.DrmAmdgpuGemVa.map_size] = sz
				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_GEM_VA
				addr_stack @a2, frame.gem_va
				invoke linux.ioctl
				if res <s 0 then
					goto .fail_unmap_cpu
				end

				// Advance VA cursor (+ 64 KiB unmapped guard gap so no BO overrun can touch an adjacent IB!)
				t0 = mem64[out + gt.GpuSlab.gpu_va]
				t0 += sz
				movi @t1, 0x10000
				t0 += t1
				mem64[dev + AmdgpuDevice.va_cursor] = t0
				mem64[out + gt.GpuSlab.size] = sz
				mem32[out + gt.GpuSlab.handle] = handle:32
				t0 = 0
				mem32[out + gt.GpuSlab.resource] = t0:32
				t1:32 = mem32[stack + frame.bo_flags]
				mem32[out + gt.GpuSlab.flags] = t1:32
				t1:32 = gt.GPU_BACKEND_AMD_DRM
				mem32[out + gt.GpuSlab.backend_tag] = t1:32
				mem64[out + gt.GpuSlab._pad0] = t0
				res = gt.GPU_OK
				goto .done

				.fail_unmap_cpu:
				a0 = mem64[out + gt.GpuSlab.cpu_va]
				if a0 ~= 0 then
					a1 := sz
					invoke linux.munmap
					t0 = 0
					mem64[out + gt.GpuSlab.cpu_va] = t0
				end
				.fail_close_gem:
				mem32[stack + frame.gem_cl + drm.DrmGemClose.handle] = handle:32
				t0:32 = 0
				mem32[stack + frame.gem_cl + drm.DrmGemClose.pad] = t0:32
				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_GEM_CLOSE
				addr_stack @a2, frame.gem_cl
				invoke linux.ioctl
				t0 = 0
				mem64[out + gt.GpuSlab.gpu_va] = t0
				res = gt.GPU_ERR_IO
				.done:
			end
			ret
		end

	// bo_free(arg0=AmdgpuDevice* dev, arg1=GpuSlab* slab) -> ret0=GPU_OK / GPU_ERR_INVALID
	bo_free:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, slab @ abi.s1, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(gem_va: drm.DrmAmdgpuGemVa, gem_cl: drm.DrmGemClose), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				slab := a1
				t0 = mem64[dev + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				// Unmap GPU VA if mapped
				t0:32 = mem32[slab + gt.GpuSlab.handle]
				if t0:32 ~= 0 then
					t0 = mem64[slab + gt.GpuSlab.gpu_va]
					if t0 ~= 0 then
						addr_stack @a0, frame.gem_va
						a1 = drm.DrmAmdgpuGemVa.SIZE
						invoke mem.zero
						t0:32 = mem32[slab + gt.GpuSlab.handle]
						mem32[stack + frame.gem_va + drm.DrmAmdgpuGemVa.handle] = t0:32
						t0:32 = drm.AMDGPU_VA_OP_UNMAP
						mem32[stack + frame.gem_va + drm.DrmAmdgpuGemVa.operation] = t0:32
						t0 = mem64[slab + gt.GpuSlab.gpu_va]
						mem64[stack + frame.gem_va + drm.DrmAmdgpuGemVa.va_address] = t0
						t0 = mem64[slab + gt.GpuSlab.size]
						mem64[stack + frame.gem_va + drm.DrmAmdgpuGemVa.map_size] = t0
						a0 = mem64[dev + AmdgpuDevice.fd]
						movi @a1:32, drm.DRM_IOCTL_AMDGPU_GEM_VA
						addr_stack @a2, frame.gem_va
						invoke linux.ioctl
					end
				end

				a0 = mem64[slab + gt.GpuSlab.cpu_va]
				if a0 ~= 0 then
					a1 = mem64[slab + gt.GpuSlab.size]
					invoke linux.munmap
				end

				t0:32 = mem32[slab + gt.GpuSlab.handle]
				if t0:32 ~= 0 then
					mem32[stack + frame.gem_cl + drm.DrmGemClose.handle] = t0:32
					t0:32 = 0
					mem32[stack + frame.gem_cl + drm.DrmGemClose.pad] = t0:32
					a0 = mem64[dev + AmdgpuDevice.fd]
					movi @a1:32, drm.DRM_IOCTL_GEM_CLOSE
					addr_stack @a2, frame.gem_cl
					invoke linux.ioctl
				end

				a0 := slab
				a1 = gt.GpuSlab.SIZE
				invoke mem.zero
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// submit_ib(arg0=dev, arg1=ip_type, arg2=ring, arg3=ib_gpu_va, arg4=ib_bytes, arg5=u64* out_seq) -> ret0=GPU_OK / -err
	submit_ib:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let dev @ abi.s0, out_seq @ abi.s1, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(ib_chunk: drm.DrmAmdgpuCsChunkIb, chunk: drm.DrmAmdgpuCsChunk, chunk_ptr: u64, cs_req: drm.DrmAmdgpuCsIn), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a3 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a4:32 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = a4:32
				t0:32 &= 3
				if t0:32 ~= 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				out_seq := a5
				t0 = mem64[dev + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				// Populate DrmAmdgpuCsChunkIb (32 bytes = 8 dwords)
				t0:32 = 0
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb._pad] = t0:32
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.flags] = t0:32
				mem64[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.va_start] = a3
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ib_bytes] = a4:32
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ip_type] = a1:32
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ip_instance] = t0:32
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ring] = a2:32

				// Populate DrmAmdgpuCsChunk
				t0:32 = drm.AMDGPU_CHUNK_ID_IB
				mem32[stack + frame.chunk + drm.DrmAmdgpuCsChunk.chunk_id] = t0:32
				t0:32 = drm.DrmAmdgpuCsChunkIb.SIZE >> 2
				mem32[stack + frame.chunk + drm.DrmAmdgpuCsChunk.length_dw] = t0:32
				addr_stack @t0, frame.ib_chunk
				mem64[stack + frame.chunk + drm.DrmAmdgpuCsChunk.chunk_data] = t0

				// Pointer array chunks[0] = &chunk
				addr_stack @t0, frame.chunk
				mem64[stack + frame.chunk_ptr] = t0

				// Populate DrmAmdgpuCsIn (bo_list_handle = 0; BOs use VM_ALWAYS_VALID)
				t0:32 = mem32[dev + AmdgpuDevice.ctx_id]
				mem32[stack + frame.cs_req + drm.DrmAmdgpuCsIn.ctx_id] = t0:32
				t0:32 = 0
				mem32[stack + frame.cs_req + drm.DrmAmdgpuCsIn.bo_list_handle] = t0:32
				mem32[stack + frame.cs_req + drm.DrmAmdgpuCsIn.flags] = t0:32
				t0:32 = 1
				mem32[stack + frame.cs_req + drm.DrmAmdgpuCsIn.num_chunks] = t0:32
				addr_stack @t0, frame.chunk_ptr
				mem64[stack + frame.cs_req + drm.DrmAmdgpuCsIn.chunks] = t0

				// Flush CPU writes before notifying kernel CS (retry on transient -EINTR / -EAGAIN)
				if_arch x86_64
					sfence
				elseif_arch aarch64
					dsb sy
				end
				.cs_retry:
				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_CS
				addr_stack @a2, frame.cs_req
				invoke linux.ioctl
				t0 = -sys.EINTR
				if res == t0 then
					goto .cs_retry
				end
				t0 = -sys.EAGAIN
				if res == t0 then
					goto .cs_retry
				end
				if res <s 0 then
					res = gt.GPU_ERR_IO
					goto .done
				end

				t0 = mem64[stack + frame.cs_req + drm.DrmAmdgpuCsOut.handle]
				mem64[dev + AmdgpuDevice.last_seq] = t0
				if out_seq ~= 0 then
					mem64[out_seq] = t0
				end
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// wait_cs(arg0=dev, arg1=ip_type, arg2=ring, arg3=seq, arg4=timeout_ns) -> ret0=GPU_OK / GPU_ERR_TIMEOUT / -err
	wait_cs:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let fd @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(wait_req: drm.DrmAmdgpuWaitCsIn), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				fd = mem64[a0 + AmdgpuDevice.fd]
				if fd <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				mem64[stack + frame.wait_req + drm.DrmAmdgpuWaitCsIn.handle] = a3
				mem64[stack + frame.wait_req + drm.DrmAmdgpuWaitCsIn.timeout] = a4
				mem32[stack + frame.wait_req + drm.DrmAmdgpuWaitCsIn.ip_type] = a1:32
				t0:32 = 0
				mem32[stack + frame.wait_req + drm.DrmAmdgpuWaitCsIn.ip_instance] = t0:32
				mem32[stack + frame.wait_req + drm.DrmAmdgpuWaitCsIn.ring] = a2:32
				t0:32 = mem32[a0 + AmdgpuDevice.ctx_id]
				mem32[stack + frame.wait_req + drm.DrmAmdgpuWaitCsIn.ctx_id] = t0:32

				.wait_retry:
				a0 := fd
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_WAIT_CS
				addr_stack @a2, frame.wait_req
				invoke linux.ioctl
				t0 = -sys.EINTR
				if res == t0 then
					goto .wait_retry
				end
				t0 = -sys.EAGAIN
				if res == t0 then
					goto .wait_retry
				end
				if res <s 0 then
					res = gt.GPU_ERR_IO
					goto .done
				end
				t0 = mem64[stack + frame.wait_req + drm.DrmAmdgpuWaitCsOut.status]
				if t0 ~= 0 then
					res = gt.GPU_ERR_TIMEOUT
					goto .done
				end
				if_arch x86_64
					lfence
				elseif_arch aarch64
					dsb sy
				end
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// query_timestamp(arg0=dev, arg1=u64* out_ts) -> ret0=GPU_OK / -err
	query_timestamp:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, locals(info_req: drm.DrmAmdgpuInfo), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0 = mem64[a0 + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				mem64[stack + frame.info_req + drm.DrmAmdgpuInfo.return_pointer] = a1
				t0:32 = 8
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.return_size] = t0:32
				t0:32 = drm.AMDGPU_INFO_TIMESTAMP
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.query] = t0:32
				t0:32 = 0
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param0] = t0:32
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param1] = t0:32
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param2] = t0:32
				mem32[stack + frame.info_req + drm.DrmAmdgpuInfo.param3] = t0:32
				a0 = mem64[a0 + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_INFO
				addr_stack @a2, frame.info_req
				invoke linux.ioctl
				if res <s 0 then
					res = gt.GPU_ERR_IO
					goto .done
				end
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// bo_export_dmabuf(arg0=AmdgpuDevice*, arg1=GpuSlab*) -> ret0=dmabuf_fd (>=0) or -err
	// Exports an exportable (GPU_MEM_EXPORTABLE) GEM handle as a Linux PRIME DMA-BUF fd.
	bo_export_dmabuf:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, locals(pr: drm.DrmPrimeHandle), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0 = mem64[a0 + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[a1 + gt.GpuSlab.handle]
				if t0:32 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				mem32[stack + frame.pr + drm.DrmPrimeHandle.handle] = t0:32
				movi @t0:32, drm.DRM_CLOEXEC | drm.DRM_RDWR
				mem32[stack + frame.pr + drm.DrmPrimeHandle.flags] = t0:32
				t0:32 = -1
				mem32[stack + frame.pr + drm.DrmPrimeHandle.fd] = t0:32
				a0 = mem64[a0 + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_PRIME_HANDLE_TO_FD
				addr_stack @a2, frame.pr
				invoke linux.ioctl
				if res <s 0 then
					res = gt.GPU_ERR_IO
					goto .done
				end
				t0:32 = mem32[stack + frame.pr + drm.DrmPrimeHandle.fd]
				res = sext32(t0)
				.done:
			end
			ret
		end

	// submit_ib_bo(arg0=dev, arg1=ip_type, arg2=ib_gpu_va, arg3=ib_bytes, arg4=shared_bo_handle, arg5=u64* out_seq) -> ret0=GPU_OK/-err
	// Submits IB on ring 0 and attaches shared_bo_handle via AMDGPU_CHUNK_ID_BO_HANDLES (when arg4 != 0),
	// validating the shared DMA-BUF BO and attaching the kernel implicit sync fence for zero-copy Wayland scanout!
	submit_ib_bo:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let dev @ abi.s0, out_seq @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(ib_chunk: drm.DrmAmdgpuCsChunkIb, bo_ent: drm.DrmAmdgpuBoListEntry, bo_list: drm.DrmAmdgpuBoListIn, chunks: drm.DrmAmdgpuCsChunk[2], cptrs: u64[2], cs_req: drm.DrmAmdgpuCsIn), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a2 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a3:32 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = a3:32
				t0:32 &= 3
				if t0:32 ~= 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				out_seq := a5
				t0 = mem64[dev + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				t0:32 = 0
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb._pad] = t0:32
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.flags] = t0:32
				mem64[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.va_start] = a2
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ib_bytes] = a3:32
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ip_type] = a1:32
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ip_instance] = t0:32
				mem32[stack + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ring] = t0:32

				t0:32 = drm.AMDGPU_CHUNK_ID_IB
				mem32[stack + frame.chunks + 0 + drm.DrmAmdgpuCsChunk.chunk_id] = t0:32
				t0:32 = drm.DrmAmdgpuCsChunkIb.SIZE >> 2
				mem32[stack + frame.chunks + 0 + drm.DrmAmdgpuCsChunk.length_dw] = t0:32
				addr_stack @t0, frame.ib_chunk
				mem64[stack + frame.chunks + 0 + drm.DrmAmdgpuCsChunk.chunk_data] = t0
				addr_stack @t0, frame.chunks
				mem64[stack + frame.cptrs + 0] = t0

				t1:32 = 1                   // num_chunks = 1
				if a4:32 ~= 0 then
					// Optional chunk[1]: AMDGPU_CHUNK_ID_BO_HANDLES with 1 shared BO handle
					mem32[stack + frame.bo_ent + drm.DrmAmdgpuBoListEntry.bo_handle] = a4:32
					t0:32 = 0
					mem32[stack + frame.bo_ent + drm.DrmAmdgpuBoListEntry.bo_priority] = t0:32
					mem32[stack + frame.bo_list + drm.DrmAmdgpuBoListIn.operation] = t0:32
					mem32[stack + frame.bo_list + drm.DrmAmdgpuBoListIn.list_handle] = t0:32
					t0:32 = 1
					mem32[stack + frame.bo_list + drm.DrmAmdgpuBoListIn.bo_number] = t0:32
					t0:32 = drm.DrmAmdgpuBoListEntry.SIZE
					mem32[stack + frame.bo_list + drm.DrmAmdgpuBoListIn.bo_info_size] = t0:32
					addr_stack @t0, frame.bo_ent
					mem64[stack + frame.bo_list + drm.DrmAmdgpuBoListIn.bo_info_ptr] = t0

					t0:32 = drm.AMDGPU_CHUNK_ID_BO_HANDLES
					mem32[stack + frame.chunks + 16 + drm.DrmAmdgpuCsChunk.chunk_id] = t0:32
					t0:32 = drm.DrmAmdgpuBoListIn.SIZE >> 2
					mem32[stack + frame.chunks + 16 + drm.DrmAmdgpuCsChunk.length_dw] = t0:32
					addr_stack @t0, frame.bo_list
					mem64[stack + frame.chunks + 16 + drm.DrmAmdgpuCsChunk.chunk_data] = t0
					addr_stack @t0, frame.chunks
					t0 += 16
					mem64[stack + frame.cptrs + 8] = t0
					t1:32 = 2
				end

				t0:32 = mem32[dev + AmdgpuDevice.ctx_id]
				mem32[stack + frame.cs_req + drm.DrmAmdgpuCsIn.ctx_id] = t0:32
				t0:32 = 0
				mem32[stack + frame.cs_req + drm.DrmAmdgpuCsIn.bo_list_handle] = t0:32
				mem32[stack + frame.cs_req + drm.DrmAmdgpuCsIn.num_chunks] = t1:32
				mem32[stack + frame.cs_req + drm.DrmAmdgpuCsIn.flags] = t0:32
				addr_stack @t0, frame.cptrs
				mem64[stack + frame.cs_req + drm.DrmAmdgpuCsIn.chunks] = t0

				if_arch x86_64
					sfence
				elseif_arch aarch64
					dsb sy
				end
				.cs_bo_retry:
				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_CS
				addr_stack @a2, frame.cs_req
				invoke linux.ioctl
				t0 = -sys.EINTR
				if res == t0 then
					goto .cs_bo_retry
				end
				t0 = -sys.EAGAIN
				if res == t0 then
					goto .cs_bo_retry
				end
				if res <s 0 then
					res = gt.GPU_ERR_IO
					goto .done
				end

				t0 = mem64[stack + frame.cs_req + drm.DrmAmdgpuCsOut.handle]
				mem64[dev + AmdgpuDevice.last_seq] = t0
				if out_seq ~= 0 then
					mem64[out_seq] = t0
				end
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// poll_cs(arg0=dev, arg1=ip_type, arg2=ring, arg3=seq) -> ret0=GPU_OK (done) / GPU_ERR_TIMEOUT (busy) / -err
	poll_cs:
		do
			let a4 @ abi.arg4
			a4 = 0                      // timeout = 0 (non-blocking)
			tail_invoke wait_cs
		end

	// ctx_query_state2(arg0=AmdgpuDevice*, arg1=u64* out_flags) -> ret0=GPU_OK / -err
	// Queries AMDGPU context reset/VRAM-loss/RAS state via AMDGPU_CTX_OP_QUERY_STATE2,
	// falling back to AMDGPU_CTX_OP_QUERY_STATE (op=3) on -EINVAL.
	ctx_query_state2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, out_fl @ abi.s1, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(ctx_req: drm.DrmAmdgpuCtxIn), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0 = mem64[a0 + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[a0 + AmdgpuDevice.ctx_id]
				if t0:32 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				out_fl := a1

				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id] = t0:32
				t0:32 = drm.AMDGPU_CTX_OP_QUERY_STATE2
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.op] = t0:32
				t0:32 = 0
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags] = t0:32
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority] = t0:32
				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_CTX
				addr_stack @a2, frame.ctx_req
				invoke linux.ioctl
				if res >=s 0 then
					t0 = mem64[stack + frame.ctx_req + drm.DrmAmdgpuCtxStateOut.flags]
					mem64[out_fl] = t0
					res = gt.GPU_OK
					goto .done
				end
				t0 = -sys.EINVAL
				if res ~= t0 then
					res = gt.GPU_ERR_IO
					goto .done
				end

				// Fallback to legacy AMDGPU_CTX_OP_QUERY_STATE (op=3)
				t0:32 = mem32[dev + AmdgpuDevice.ctx_id]
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id] = t0:32
				t0:32 = drm.AMDGPU_CTX_OP_QUERY_STATE
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.op] = t0:32
				t0:32 = 0
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags] = t0:32
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority] = t0:32
				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_CTX
				addr_stack @a2, frame.ctx_req
				invoke linux.ioctl
				if res <s 0 then
					res = gt.GPU_ERR_IO
					goto .done
				end
				t0:32 = mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxStateOut.reset_status]
				if t0:32 ~= 0 then
					t0 = drm.AMDGPU_CTX_QUERY2_FLAGS_RESET
				else
					t0 = 0
				end
				mem64[out_fl] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// recreate_ctx(arg0=AmdgpuDevice*) -> ret0=GPU_OK / -err
	// Frees old AMDGPU context (ignoring errors), allocates a fresh context on existing fd, resets last_seq=0.
	recreate_ctx:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(ctx_req: drm.DrmAmdgpuCtxIn), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0 = mem64[a0 + AmdgpuDevice.fd]
				if t0 <s 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0

				// Free old ctx_id if present (ignore errors from faulted/reset context)
				t0:32 = mem32[dev + AmdgpuDevice.ctx_id]
				if t0:32 ~= 0 then
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id] = t0:32
					t0:32 = drm.AMDGPU_CTX_OP_FREE_CTX
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.op] = t0:32
					t0:32 = 0
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags] = t0:32
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority] = t0:32
					a0 = mem64[dev + AmdgpuDevice.fd]
					movi @a1:32, drm.DRM_IOCTL_AMDGPU_CTX
					addr_stack @a2, frame.ctx_req
					invoke linux.ioctl
					t0:32 = 0
					mem32[dev + AmdgpuDevice.ctx_id] = t0:32
				end

				t0:32 = drm.AMDGPU_CTX_OP_ALLOC_CTX
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.op] = t0:32
				t0:32 = 0
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags] = t0:32
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id] = t0:32
				movi @t0:32, drm.AMDGPU_CTX_PRIORITY_LOW
				mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority] = t0:32
				a0 = mem64[dev + AmdgpuDevice.fd]
				movi @a1:32, drm.DRM_IOCTL_AMDGPU_CTX
				addr_stack @a2, frame.ctx_req
				invoke linux.ioctl
				if res <s 0 then
					t0:32 = drm.AMDGPU_CTX_OP_ALLOC_CTX
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.op] = t0:32
					t0:32 = 0
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags] = t0:32
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id] = t0:32
					t0:32 = drm.AMDGPU_CTX_PRIORITY_NORMAL
					mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority] = t0:32
					a0 = mem64[dev + AmdgpuDevice.fd]
					movi @a1:32, drm.DRM_IOCTL_AMDGPU_CTX
					addr_stack @a2, frame.ctx_req
					invoke linux.ioctl
					if res <s 0 then
						res = gt.GPU_ERR_IO
						goto .done
					end
				end

				t0:32 = mem32[stack + frame.ctx_req + drm.DrmAmdgpuCtxAllocOut.ctx_id]
				mem32[dev + AmdgpuDevice.ctx_id] = t0:32
				t0 = 0
				mem64[dev + AmdgpuDevice.last_seq] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	end
end
