// std/gpu/drm/amdgpu_rt.asm — Layer 2: Freestanding Linux DRM/AMDGPU Runtime (x86-64)
// Dependencies: Layer 0 (abi/linux, abi/drm, gpu/types), Layer 1 (mem), Layer 2 (os/linux).
// Zero libc, zero libdrm, zero hidden heap allocations, 0 bytes emitted on import.
// Drives AMD RDNA GPUs directly via /dev/dri/renderD* ioctls (INFO, CTX, GEM, VA, CS, WAIT_CS).
// All routines are contract-verified by sapphire advise --contracts.

module_version 1, 0, 0

import "../../abi/linux.asm" as sys
import "../../abi/drm.asm" as drm
import "../../mem.asm" as mem
import "../../os/linux.asm" as linux
import "../types.asm" as gt

if_arch x86
	bits 64
end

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
	_pad0:         u64              // +152..159
end
assert AmdgpuDevice.SIZE == 160
assert AmdgpuDevice.va_base == 48
assert AmdgpuDevice.info == 104

if_arch x86_64

	// ============================================================================
	// Machine-Checkable Contracts (x86-64 SysV AMD64)
	// ============================================================================

	contract open_path
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 768
		stack_net 0
	end

	contract open_auto
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1280
		stack_net 0
	end

	contract close
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r11, flags
		stack_max 48
		stack_net 0
	end

	contract bo_alloc
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 176
		stack_net 0
	end

	contract bo_free
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end

	contract submit_ib
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 160
		stack_net 0
	end

	contract wait_cs
		inputs    rdi, rsi, rdx, rcx, r8
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract query_timestamp
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r11, flags
		stack_max 64
		stack_net 0
	end

	contract bo_export_dmabuf
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r11, flags
		stack_max 48
		stack_net 0
	end

	contract submit_ib_bo
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 224
		stack_net 0
	end

	contract poll_cs
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 80
		stack_net 0
	end

	contract ctx_query_state2
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r11, flags
		stack_max 64
		stack_net 0
	end

	contract recreate_ctx
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r11, flags
		stack_max 64
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// open_path(rdi=AmdgpuDevice* dev, rsi=const char* path) -> rax=GPU_OK / -err
	open_path:
		frame save rbx, r12, r13, locals(ver: drm.DrmVersion, drv_name: u8[16], info_req: drm.DrmAmdgpuInfo, dev_info: drm.DrmAmdgpuInfoDevice, mem_info: drm.DrmAmdgpuMemoryInfo, ip_info: drm.DrmAmdgpuInfoHwIp, ctx_req: drm.DrmAmdgpuCtxIn), align 16
			test rdi, rdi
			jz .err_inv
			test rsi, rsi
			jz .err_inv
			mov rbx, rdi                // rbx = dev
			mov r12, rsi                // r12 = path

			// Zero device struct and mark fd = -1
			mov rdi, rbx
			mov esi, AmdgpuDevice.SIZE
			call mem.zero
			mov rax, -1
			mov [rbx + AmdgpuDevice.fd], rax

			// openat(AT_FDCWD, path, O_RDWR | O_CLOEXEC, 0)
			mov rdi, sys.AT_FDCWD
			mov rsi, r12
			mov edx, sys.O_RDWR | sys.O_CLOEXEC
			xor ecx, ecx
			call linux.openat
			test rax, rax
			js .err_nodev
			mov r13, rax                // r13 = fd
			mov [rbx + AmdgpuDevice.fd], r13

			// Verify DRM driver name is "amdgpu"
			lea rdi, [rsp + frame.ver]
			mov esi, drm.DrmVersion.SIZE
			call mem.zero
			lea rdi, [rsp + frame.drv_name]
			mov esi, 16
			call mem.zero
			lea rax, [rsp + frame.drv_name]
			mov [rsp + frame.ver + drm.DrmVersion.name], rax
			mov eax, 15
			mov [rsp + frame.ver + drm.DrmVersion.name_len], rax
			mov rdi, r13
			mov esi, drm.DRM_IOCTL_VERSION
			lea rdx, [rsp + frame.ver]
			call linux.ioctl
			test rax, rax
			js .fail_close
			cmp qword [rsp + frame.ver + drm.DrmVersion.name_len], 6
			jne .fail_close
			cmp dword [rsp + frame.drv_name], 0x67646d61   // "amdg"
			jne .fail_close
			cmp word [rsp + frame.drv_name + 4], 0x7570    // "pu"
			jne .fail_close

			// Query AMDGPU_INFO_DEV_INFO
			lea rdi, [rsp + frame.dev_info]
			mov esi, drm.DrmAmdgpuInfoDevice.SIZE
			call mem.zero
			lea rdi, [rsp + frame.info_req]
			mov esi, drm.DrmAmdgpuInfo.SIZE
			call mem.zero
			lea rax, [rsp + frame.dev_info]
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_pointer], rax
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_size], drm.DrmAmdgpuInfoDevice.SIZE
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.query], drm.AMDGPU_INFO_DEV_INFO
			mov rdi, r13
			mov esi, drm.DRM_IOCTL_AMDGPU_INFO
			lea rdx, [rsp + frame.info_req]
			call linux.ioctl
			test rax, rax
			js .fail_close

			// Extract device capabilities from dev_info
			mov eax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.device_id]
			mov [rbx + AmdgpuDevice.device_id], eax
			mov eax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.family]
			mov [rbx + AmdgpuDevice.family], eax
			mov eax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.cu_active_number]
			mov [rbx + AmdgpuDevice.cu_count], eax
			mov eax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.wave_front_size]
			mov [rbx + AmdgpuDevice.wave_size], eax
			mov eax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.gpu_counter_freq]
			mov [rbx + AmdgpuDevice.gpu_freq_khz], eax
			mov rax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.max_engine_clock]
			mov [rbx + AmdgpuDevice.max_clock_khz], rax
			mov eax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.virtual_address_alignment]
			cmp eax, 4096
			jae .va_al_ok
			mov eax, 4096
		.va_al_ok:
			mov [rbx + AmdgpuDevice.va_align], eax

			// Choose safe starting GPU VA >= max(virtual_address_offset, 0x10000000), 2 MiB aligned
			mov rax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.virtual_address_offset]
			mov ecx, 0x10000000
			cmp rax, rcx
			jae .va_base_ok
			mov rax, rcx
		.va_base_ok:
			add rax, 0x1fffff
			and rax, ~0x1fffff
			mov [rbx + AmdgpuDevice.va_base], rax
			mov [rbx + AmdgpuDevice.va_cursor], rax
			mov rax, [rsp + frame.dev_info + drm.DrmAmdgpuInfoDevice.virtual_address_max]
			mov [rbx + AmdgpuDevice.va_max], rax

			// Query AMDGPU_INFO_MEMORY (total VRAM)
			lea rdi, [rsp + frame.mem_info]
			mov esi, drm.DrmAmdgpuMemoryInfo.SIZE
			call mem.zero
			lea rdi, [rsp + frame.info_req]
			mov esi, drm.DrmAmdgpuInfo.SIZE
			call mem.zero
			lea rax, [rsp + frame.mem_info]
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_pointer], rax
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_size], drm.DrmAmdgpuMemoryInfo.SIZE
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.query], drm.AMDGPU_INFO_MEMORY
			mov rdi, r13
			mov esi, drm.DRM_IOCTL_AMDGPU_INFO
			lea rdx, [rsp + frame.info_req]
			call linux.ioctl
			test rax, rax
			js .skip_mem
			mov rax, [rsp + frame.mem_info + drm.DrmAmdgpuMemoryInfo.vram + drm.DrmAmdgpuHeapInfo.total_heap_size]
			mov [rbx + AmdgpuDevice.vram_bytes], rax
		.skip_mem:

			// Query AMDGPU_INFO_HW_IP_INFO (GFX)
			lea rdi, [rsp + frame.ip_info]
			mov esi, drm.DrmAmdgpuInfoHwIp.SIZE
			call mem.zero
			lea rdi, [rsp + frame.info_req]
			mov esi, drm.DrmAmdgpuInfo.SIZE
			call mem.zero
			lea rax, [rsp + frame.ip_info]
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_pointer], rax
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_size], drm.DrmAmdgpuInfoHwIp.SIZE
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.query], drm.AMDGPU_INFO_HW_IP_INFO
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.param0], drm.AMDGPU_HW_IP_GFX
			mov rdi, r13
			mov esi, drm.DRM_IOCTL_AMDGPU_INFO
			lea rdx, [rsp + frame.info_req]
			call linux.ioctl
			test rax, rax
			js .skip_gfx_ip
			mov eax, [rsp + frame.ip_info + drm.DrmAmdgpuInfoHwIp.available_rings]
			mov [rbx + AmdgpuDevice.gfx_rings], eax
			mov eax, [rsp + frame.ip_info + drm.DrmAmdgpuInfoHwIp.hw_ip_version_major]
			mov [rbx + AmdgpuDevice.gfx_major], eax
			mov eax, [rsp + frame.ip_info + drm.DrmAmdgpuInfoHwIp.hw_ip_version_minor]
			mov [rbx + AmdgpuDevice.gfx_minor], eax
			mov eax, [rsp + frame.ip_info + drm.DrmAmdgpuInfoHwIp.ib_start_alignment]
			mov [rbx + AmdgpuDevice.ib_align], eax
		.skip_gfx_ip:

			// Query AMDGPU_INFO_HW_IP_INFO (COMPUTE)
			lea rdi, [rsp + frame.ip_info]
			mov esi, drm.DrmAmdgpuInfoHwIp.SIZE
			call mem.zero
			lea rdi, [rsp + frame.info_req]
			mov esi, drm.DrmAmdgpuInfo.SIZE
			call mem.zero
			lea rax, [rsp + frame.ip_info]
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_pointer], rax
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_size], drm.DrmAmdgpuInfoHwIp.SIZE
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.query], drm.AMDGPU_INFO_HW_IP_INFO
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.param0], drm.AMDGPU_HW_IP_COMPUTE
			mov rdi, r13
			mov esi, drm.DRM_IOCTL_AMDGPU_INFO
			lea rdx, [rsp + frame.info_req]
			call linux.ioctl
			test rax, rax
			js .skip_comp_ip
			mov eax, [rsp + frame.ip_info + drm.DrmAmdgpuInfoHwIp.available_rings]
			mov [rbx + AmdgpuDevice.compute_rings], eax
		.skip_comp_ip:

			// Allocate AMDGPU context with LOW priority (-512) so heavy bare-metal compute/3D workloads
			// never starve the desktop compositor (0% throughput penalty when idle; fallback to NORMAL=0).
			lea rdi, [rsp + frame.ctx_req]
			mov esi, drm.DrmAmdgpuCtxIn.SIZE
			call mem.zero
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_ALLOC_CTX
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority], drm.AMDGPU_CTX_PRIORITY_LOW
			mov rdi, r13
			mov esi, drm.DRM_IOCTL_AMDGPU_CTX
			lea rdx, [rsp + frame.ctx_req]
			call linux.ioctl
			test rax, rax
			jns .ctx_ok
			lea rdi, [rsp + frame.ctx_req]
			mov esi, drm.DrmAmdgpuCtxIn.SIZE
			call mem.zero
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_ALLOC_CTX
			mov rdi, r13
			mov esi, drm.DRM_IOCTL_AMDGPU_CTX
			lea rdx, [rsp + frame.ctx_req]
			call linux.ioctl
			test rax, rax
			js .fail_close
		.ctx_ok:
			mov eax, [rsp + frame.ctx_req + drm.DrmAmdgpuCtxAllocOut.ctx_id]
			mov [rbx + AmdgpuDevice.ctx_id], eax

			// Populate backend-agnostic GpuDeviceInfo
			mov dword [rbx + AmdgpuDevice.info + gt.GpuDeviceInfo.backend_id], gt.GPU_BACKEND_AMD_DRM
			mov dword [rbx + AmdgpuDevice.info + gt.GpuDeviceInfo.vendor_id], 0x1002
			mov eax, [rbx + AmdgpuDevice.device_id]
			mov [rbx + AmdgpuDevice.info + gt.GpuDeviceInfo.device_id], eax
			mov rax, [rbx + AmdgpuDevice.vram_bytes]
			mov [rbx + AmdgpuDevice.info + gt.GpuDeviceInfo.vram_bytes], rax
			mov eax, [rbx + AmdgpuDevice.gpu_freq_khz]
			imul rax, rax, 1000
			mov [rbx + AmdgpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz], rax
			mov dword [rbx + AmdgpuDevice.info + gt.GpuDeviceInfo.max_wg_size], 1024
			mov dword [rbx + AmdgpuDevice.info + gt.GpuDeviceInfo.min_buf_align], 256
			mov dword [rbx + AmdgpuDevice.info + gt.GpuDeviceInfo.shader_align], 256

			xor eax, eax
			jmp .done

		.fail_close:
			mov rdi, r13
			call linux.close
			mov rax, -1
			mov [rbx + AmdgpuDevice.fd], rax
			mov rax, gt.GPU_ERR_NO_DEVICE
			jmp .done
		.err_nodev:
			mov rax, gt.GPU_ERR_NO_DEVICE
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// open_auto(rdi=AmdgpuDevice* dev) -> rax=GPU_OK / -err
		// Scans /dev/dri/renderD128 .. /dev/dri/renderD135 and selects the AMDGPU with
		// the highest active CU count (automatically preferring discrete RDNA over iGPU).
	open_auto:
		frame save rbx, r12, r13, r14, locals(probe: AmdgpuDevice, path_buf: u8[32]), align 16
			test rdi, rdi
			jz .err_inv
			mov rbx, rdi                // out dev
			mov r12d, -1                // best_idx (-1 = none)
			xor r13d, r13d              // best_cu = 0
			xor r14d, r14d              // idx = 0..7 -> renderD128..135

			// Build "/dev/dri/renderD128\0" in path_buf (20 bytes)
			mov dword [rsp + frame.path_buf + 0],  0x7665642f   // "/dev"
			mov dword [rsp + frame.path_buf + 4],  0x6972642f   // "/dri"
			mov dword [rsp + frame.path_buf + 8],  0x6e65722f   // "/ren"
			mov dword [rsp + frame.path_buf + 12], 0x44726564   // "derD"
			mov dword [rsp + frame.path_buf + 16], 0x00383231   // "128\0"

		.scan:
			cmp r14d, 8
			jae .pick
			// Write 3-digit decimal (128 + idx) into path_buf[16..18]
			lea eax, [r14d + 128]
			cmp eax, 130
			jb .d12x
			mov byte [rsp + frame.path_buf + 17], '3'
			sub eax, 130
			add eax, '0'
			mov [rsp + frame.path_buf + 18], al
			jmp .do_probe
		.d12x:
			mov byte [rsp + frame.path_buf + 17], '2'
			sub eax, 120
			add eax, '0'
			mov [rsp + frame.path_buf + 18], al
		.do_probe:
			lea rdi, [rsp + frame.probe]
			lea rsi, [rsp + frame.path_buf]
			call open_path
			test rax, rax
			jnz .next
			mov eax, [rsp + frame.probe + AmdgpuDevice.cu_count]
			cmp r12d, -1
			je .take
			cmp eax, r13d
			jbe .close_probe
		.take:
			mov r12d, r14d
			mov r13d, eax
		.close_probe:
			lea rdi, [rsp + frame.probe]
			call close
		.next:
			add r14d, 1
			jmp .scan

		.pick:
			cmp r12d, -1
			je .err_nodev
			// Re-open the winning render node directly into caller's dev
			lea eax, [r12d + 128]
			cmp eax, 130
			jb .p12x
			mov byte [rsp + frame.path_buf + 17], '3'
			sub eax, 130
			add eax, '0'
			mov [rsp + frame.path_buf + 18], al
			jmp .reopen
		.p12x:
			mov byte [rsp + frame.path_buf + 17], '2'
			sub eax, 120
			add eax, '0'
			mov [rsp + frame.path_buf + 18], al
		.reopen:
			mov rdi, rbx
			lea rsi, [rsp + frame.path_buf]
			call open_path
			jmp .done

		.err_nodev:
			mov rax, gt.GPU_ERR_NO_DEVICE
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// close(rdi=AmdgpuDevice* dev) -> rax=GPU_OK / GPU_ERR_INVALID
	close:
		frame save rbx, locals(ctx_req: drm.DrmAmdgpuCtxIn), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov rdi, [rbx + AmdgpuDevice.fd]
			test rdi, rdi
			js .already_closed

			// Free AMDGPU context if allocated
			mov eax, [rbx + AmdgpuDevice.ctx_id]
			test eax, eax
			jz .do_close
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_FREE_CTX
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags], 0
			mov [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id], eax
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority], 0
			mov esi, drm.DRM_IOCTL_AMDGPU_CTX
			lea rdx, [rsp + frame.ctx_req]
			call linux.ioctl
			mov dword [rbx + AmdgpuDevice.ctx_id], 0
		.do_close:
			mov rdi, [rbx + AmdgpuDevice.fd]
			call linux.close
			mov rax, -1
			mov [rbx + AmdgpuDevice.fd], rax
		.already_closed:
			xor eax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// bo_alloc(rdi=AmdgpuDevice* dev, rsi=size, edx=flags, rcx=GpuSlab* out) -> rax=GPU_OK / -err
		// Allocates a VM_ALWAYS_VALID GPU BO (GTT host-visible by default, or VRAM if GPU_MEM_DEVICE_LOCAL only),
		// maps it into CPU space (when HOST_VISIBLE) and into the device 48-bit GPU VA space.
	bo_alloc:
		frame save rbx, r12, r13, r14, locals(gem_cr: drm.DrmAmdgpuGemCreateIn, gem_mm: drm.DrmAmdgpuGemMmapIn, gem_va: drm.DrmAmdgpuGemVa, gem_cl: drm.DrmGemClose, bo_flags: u32), align 16
			test rdi, rdi
			jz .err_inv
			test rcx, rcx
			jz .err_inv
			test rsi, rsi
			jz .err_inv
			mov rbx, rdi                // dev
			mov r14, rcx                // out GpuSlab*
			mov [rsp + frame.bo_flags], edx // flags
			cmp qword [rbx + AmdgpuDevice.fd], 0
			jl .err_inv

			// Align size up to 4 KiB (overflow-safe)
			mov r12, rsi
			add r12, 4095
			jc .err_oom
			and r12, ~4095

			// Populate GEM_CREATE
			mov [rsp + frame.gem_cr + drm.DrmAmdgpuGemCreateIn.bo_size], r12
			mov qword [rsp + frame.gem_cr + drm.DrmAmdgpuGemCreateIn.alignment], 4096
			// Place GPU_MEM_SHADER_CODE and GPU_MEM_DEVICE_LOCAL into local GDDR6 VRAM (with CPU BAR
			// access when HOST_VISIBLE is also set, and GTT fallback if BAR is full) so shader I-cache
			// fetches & render targets execute at local VRAM bandwidth instead of PCIe GTT!
			// Omit VM_ALWAYS_VALID when GPU_MEM_EXPORTABLE so PRIME_HANDLE_TO_FD can export DMA-BUF.
			mov eax, drm.AMDGPU_GEM_DOMAIN_GTT
			mov ecx, drm.AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
			test dword [rsp + frame.bo_flags], gt.GPU_MEM_EXPORTABLE
			jnz .chk_export
			test dword [rsp + frame.bo_flags], gt.GPU_MEM_SHADER_CODE
			jnz .vram_cpu
			test dword [rsp + frame.bo_flags], gt.GPU_MEM_DEVICE_LOCAL
			jz .chk_export
			test dword [rsp + frame.bo_flags], gt.GPU_MEM_HOST_VISIBLE
			jnz .vram_cpu
			mov eax, drm.AMDGPU_GEM_DOMAIN_VRAM
			mov ecx, drm.AMDGPU_GEM_CREATE_NO_CPU_ACCESS | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
			jmp .dom_set
		.vram_cpu:
			mov eax, drm.AMDGPU_GEM_DOMAIN_VRAM | drm.AMDGPU_GEM_DOMAIN_GTT
			mov ecx, drm.AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED | drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
		.chk_export:
			test dword [rsp + frame.bo_flags], gt.GPU_MEM_EXPORTABLE
			jz .dom_set
			and ecx, ~drm.AMDGPU_GEM_CREATE_VM_ALWAYS_VALID
		.dom_set:
			mov [rsp + frame.gem_cr + drm.DrmAmdgpuGemCreateIn.domains], rax
			mov [rsp + frame.gem_cr + drm.DrmAmdgpuGemCreateIn.domain_flags], rcx

			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_GEM_CREATE
			lea rdx, [rsp + frame.gem_cr]
			call linux.ioctl
			test rax, rax
			js .err_io
			mov r13d, [rsp + frame.gem_cr + drm.DrmAmdgpuGemCreateOut.handle]

			// Optional CPU mmap (always mapped unless purely device-local without HOST_VISIBLE)
			xor eax, eax
			mov [r14 + gt.GpuSlab.cpu_va], rax
			test dword [rsp + frame.bo_flags], gt.GPU_MEM_HOST_VISIBLE
			jnz .do_mmap
			test dword [rsp + frame.bo_flags], gt.GPU_MEM_DEVICE_LOCAL
			jnz .skip_mmap
		.do_mmap:
			mov [rsp + frame.gem_mm + drm.DrmAmdgpuGemMmapIn.handle], r13d
			mov dword [rsp + frame.gem_mm + drm.DrmAmdgpuGemMmapIn._pad], 0
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_GEM_MMAP
			lea rdx, [rsp + frame.gem_mm]
			call linux.ioctl
			test rax, rax
			js .fail_close_gem
			mov r9, [rsp + frame.gem_mm + drm.DrmAmdgpuGemMmapOut.addr_ptr]
			xor edi, edi
			mov rsi, r12
			mov edx, sys.PROT_READ | sys.PROT_WRITE
			mov ecx, sys.MAP_SHARED
			mov r8, [rbx + AmdgpuDevice.fd]
			call linux.mmap
			cmp rax, -4096
			jae .fail_close_gem
			mov [r14 + gt.GpuSlab.cpu_va], rax
		.skip_mmap:

			// Reserve 64 KiB-aligned GPU VA range from dev.va_cursor
			mov rax, [rbx + AmdgpuDevice.va_cursor]
			add rax, 0xffff
			jc .fail_unmap_cpu
			and rax, ~0xffff
			mov rcx, rax
			add rcx, r12
			jc .fail_unmap_cpu
			cmp rcx, [rbx + AmdgpuDevice.va_max]
			ja .fail_unmap_cpu
			mov [r14 + gt.GpuSlab.gpu_va], rax

			// Zero and populate DrmAmdgpuGemVa
			lea rdi, [rsp + frame.gem_va]
			mov esi, drm.DrmAmdgpuGemVa.SIZE
			call mem.zero
			mov [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.handle], r13d
			mov dword [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.operation], drm.AMDGPU_VA_OP_MAP
			mov dword [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.flags], drm.AMDGPU_VM_PAGE_READABLE | drm.AMDGPU_VM_PAGE_WRITEABLE | drm.AMDGPU_VM_PAGE_EXECUTABLE
			mov rax, [r14 + gt.GpuSlab.gpu_va]
			mov [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.va_address], rax
			mov [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.map_size], r12
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_GEM_VA
			lea rdx, [rsp + frame.gem_va]
			call linux.ioctl
			test rax, rax
			js .fail_unmap_cpu

			// Advance VA cursor (+ 64 KiB unmapped guard gap so no BO overrun can touch an adjacent IB!)
			mov rax, [r14 + gt.GpuSlab.gpu_va]
			add rax, r12
			add rax, 0x10000
			mov [rbx + AmdgpuDevice.va_cursor], rax
			mov [r14 + gt.GpuSlab.size], r12
			mov [r14 + gt.GpuSlab.handle], r13d
			xor eax, eax
			mov [r14 + gt.GpuSlab.resource], eax
			mov edx, [rsp + frame.bo_flags]
			mov [r14 + gt.GpuSlab.flags], edx
			mov dword [r14 + gt.GpuSlab.backend_tag], gt.GPU_BACKEND_AMD_DRM
			mov [r14 + gt.GpuSlab._pad0], rax
			jmp .done

		.fail_unmap_cpu:
			mov rdi, [r14 + gt.GpuSlab.cpu_va]
			test rdi, rdi
			jz .fail_close_gem
			mov rsi, r12
			call linux.munmap
			xor eax, eax
			mov [r14 + gt.GpuSlab.cpu_va], rax
		.fail_close_gem:
			mov [rsp + frame.gem_cl + drm.DrmGemClose.handle], r13d
			mov dword [rsp + frame.gem_cl + drm.DrmGemClose.pad], 0
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_GEM_CLOSE
			lea rdx, [rsp + frame.gem_cl]
			call linux.ioctl
			xor eax, eax
			mov [r14 + gt.GpuSlab.gpu_va], rax
		.err_io:
			mov rax, gt.GPU_ERR_IO
			jmp .done
		.err_oom:
			mov rax, gt.GPU_ERR_OOM
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// bo_free(rdi=AmdgpuDevice* dev, rsi=GpuSlab* slab) -> rax=GPU_OK / GPU_ERR_INVALID
	bo_free:
		frame save rbx, r12, locals(gem_va: drm.DrmAmdgpuGemVa, gem_cl: drm.DrmGemClose), align 16
			test rdi, rdi
			jz .bad
			test rsi, rsi
			jz .bad
			mov rbx, rdi
			mov r12, rsi
			cmp qword [rbx + AmdgpuDevice.fd], 0
			jl .bad

			// Unmap GPU VA if mapped
			mov eax, [r12 + gt.GpuSlab.handle]
			test eax, eax
			jz .unmap_cpu
			cmp qword [r12 + gt.GpuSlab.gpu_va], 0
			je .unmap_cpu
			lea rdi, [rsp + frame.gem_va]
			mov esi, drm.DrmAmdgpuGemVa.SIZE
			call mem.zero
			mov eax, [r12 + gt.GpuSlab.handle]
			mov [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.handle], eax
			mov dword [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.operation], drm.AMDGPU_VA_OP_UNMAP
			mov rax, [r12 + gt.GpuSlab.gpu_va]
			mov [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.va_address], rax
			mov rax, [r12 + gt.GpuSlab.size]
			mov [rsp + frame.gem_va + drm.DrmAmdgpuGemVa.map_size], rax
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_GEM_VA
			lea rdx, [rsp + frame.gem_va]
			call linux.ioctl

		.unmap_cpu:
			mov rdi, [r12 + gt.GpuSlab.cpu_va]
			test rdi, rdi
			jz .close_gem
			mov rsi, [r12 + gt.GpuSlab.size]
			call linux.munmap

		.close_gem:
			mov eax, [r12 + gt.GpuSlab.handle]
			test eax, eax
			jz .zero_out
			mov [rsp + frame.gem_cl + drm.DrmGemClose.handle], eax
			mov dword [rsp + frame.gem_cl + drm.DrmGemClose.pad], 0
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_GEM_CLOSE
			lea rdx, [rsp + frame.gem_cl]
			call linux.ioctl

		.zero_out:
			mov rdi, r12
			mov esi, gt.GpuSlab.SIZE
			call mem.zero
			xor eax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// submit_ib(rdi=dev, esi=ip_type, edx=ring, rcx=ib_gpu_va, r8d=ib_bytes, r9=u64* out_seq) -> rax=GPU_OK / -err
	submit_ib:
		frame save rbx, r12, locals(ib_chunk: drm.DrmAmdgpuCsChunkIb, chunk: drm.DrmAmdgpuCsChunk, chunk_ptr: u64, cs_req: drm.DrmAmdgpuCsIn), align 16
			test rdi, rdi
			jz .err_inv
			test rcx, rcx
			jz .err_inv
			test r8d, r8d
			jz .err_inv
			test r8d, 3
			jnz .err_inv
			mov rbx, rdi                // dev
			mov r12, r9                 // out_seq (nullable)
			cmp qword [rbx + AmdgpuDevice.fd], 0
			jl .err_inv

			// Populate DrmAmdgpuCsChunkIb (32 bytes = 8 dwords)
			xor eax, eax
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb._pad], eax
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.flags], eax
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.va_start], rcx
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ib_bytes], r8d
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ip_type], esi
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ip_instance], eax
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ring], edx

			// Populate DrmAmdgpuCsChunk
			mov dword [rsp + frame.chunk + drm.DrmAmdgpuCsChunk.chunk_id], drm.AMDGPU_CHUNK_ID_IB
			mov dword [rsp + frame.chunk + drm.DrmAmdgpuCsChunk.length_dw], drm.DrmAmdgpuCsChunkIb.SIZE >> 2
			lea rax, [rsp + frame.ib_chunk]
			mov [rsp + frame.chunk + drm.DrmAmdgpuCsChunk.chunk_data], rax

			// Pointer array chunks[0] = &chunk
			lea rax, [rsp + frame.chunk]
			mov [rsp + frame.chunk_ptr], rax

			// Populate DrmAmdgpuCsIn (bo_list_handle = 0; BOs use VM_ALWAYS_VALID)
			mov eax, [rbx + AmdgpuDevice.ctx_id]
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.ctx_id], eax
			xor eax, eax
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.bo_list_handle], eax
			mov dword [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.num_chunks], 1
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.flags], eax
			lea rax, [rsp + frame.chunk_ptr]
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.chunks], rax

			// Flush CPU writes before notifying kernel CS (retry on transient -EINTR / -EAGAIN)
			sfence
		.cs_retry:
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_CS
			lea rdx, [rsp + frame.cs_req]
			call linux.ioctl
			cmp rax, -sys.EINTR
			je .cs_retry
			cmp rax, -sys.EAGAIN
			je .cs_retry
			test rax, rax
			js .err_io

			mov rax, [rsp + frame.cs_req + drm.DrmAmdgpuCsOut.handle]
			mov [rbx + AmdgpuDevice.last_seq], rax
			test r12, r12
			jz .ok
			mov [r12], rax
		.ok:
			xor eax, eax
			jmp .done
		.err_io:
			mov rax, gt.GPU_ERR_IO
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// wait_cs(rdi=dev, esi=ip_type, edx=ring, rcx=seq, r8=timeout_ns) -> rax=GPU_OK / GPU_ERR_TIMEOUT / -err
	wait_cs:
		frame save locals(wait_req: drm.DrmAmdgpuWaitCsIn), align 16
			test rdi, rdi
			jz .err_inv
			cmp qword [rdi + AmdgpuDevice.fd], 0
			jl .err_inv
			mov [rsp + frame.wait_req + drm.DrmAmdgpuWaitCsIn.handle], rcx
			mov [rsp + frame.wait_req + drm.DrmAmdgpuWaitCsIn.timeout], r8
			mov [rsp + frame.wait_req + drm.DrmAmdgpuWaitCsIn.ip_type], esi
			mov dword [rsp + frame.wait_req + drm.DrmAmdgpuWaitCsIn.ip_instance], 0
			mov [rsp + frame.wait_req + drm.DrmAmdgpuWaitCsIn.ring], edx
			mov eax, [rdi + AmdgpuDevice.ctx_id]
			mov [rsp + frame.wait_req + drm.DrmAmdgpuWaitCsIn.ctx_id], eax

			mov rax, [rdi + AmdgpuDevice.fd]
			mov r9, rax
		.wait_retry:
			mov rdi, r9
			mov esi, drm.DRM_IOCTL_AMDGPU_WAIT_CS
			lea rdx, [rsp + frame.wait_req]
			call linux.ioctl
			cmp rax, -sys.EINTR
			je .wait_retry
			cmp rax, -sys.EAGAIN
			je .wait_retry
			test rax, rax
			js .err_io
			cmp qword [rsp + frame.wait_req + drm.DrmAmdgpuWaitCsOut.status], 0
			jne .err_to
			lfence
			xor eax, eax
			jmp .done
		.err_to:
			mov rax, gt.GPU_ERR_TIMEOUT
			jmp .done
		.err_io:
			mov rax, gt.GPU_ERR_IO
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// query_timestamp(rdi=dev, rsi=u64* out_ts) -> rax=GPU_OK / -err
	query_timestamp:
		frame save locals(info_req: drm.DrmAmdgpuInfo), align 16
			test rdi, rdi
			jz .err_inv
			test rsi, rsi
			jz .err_inv
			cmp qword [rdi + AmdgpuDevice.fd], 0
			jl .err_inv
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_pointer], rsi
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.return_size], 8
			mov dword [rsp + frame.info_req + drm.DrmAmdgpuInfo.query], drm.AMDGPU_INFO_TIMESTAMP
			xor eax, eax
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.param0], eax
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.param1], eax
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.param2], eax
			mov [rsp + frame.info_req + drm.DrmAmdgpuInfo.param3], eax
			mov rdi, [rdi + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_INFO
			lea rdx, [rsp + frame.info_req]
			call linux.ioctl
			test rax, rax
			js .err_io
			xor eax, eax
			jmp .done
		.err_io:
			mov rax, gt.GPU_ERR_IO
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// bo_export_dmabuf(rdi=AmdgpuDevice*, rsi=GpuSlab*) -> rax=dmabuf_fd (>=0) or -err
		// Exports an exportable (GPU_MEM_EXPORTABLE) GEM handle as a Linux PRIME DMA-BUF fd.
	bo_export_dmabuf:
		frame locals(pr: drm.DrmPrimeHandle), align 16
			test rdi, rdi
			jz .err_inv
			test rsi, rsi
			jz .err_inv
			cmp qword [rdi + AmdgpuDevice.fd], 0
			jl .err_inv
			mov eax, [rsi + gt.GpuSlab.handle]
			test eax, eax
			jz .err_inv
			mov [rsp + frame.pr + drm.DrmPrimeHandle.handle], eax
			mov dword [rsp + frame.pr + drm.DrmPrimeHandle.flags], drm.DRM_CLOEXEC | drm.DRM_RDWR
			mov dword [rsp + frame.pr + drm.DrmPrimeHandle.fd], -1
			mov rdi, [rdi + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_PRIME_HANDLE_TO_FD
			lea rdx, [rsp + frame.pr]
			call linux.ioctl
			test rax, rax
			js .err_io
			movsxd rax, dword [rsp + frame.pr + drm.DrmPrimeHandle.fd]
			jmp .done
		.err_io:
			mov rax, gt.GPU_ERR_IO
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// submit_ib_bo(rdi=dev, esi=ip_type, rdx=ib_gpu_va, ecx=ib_bytes, r8d=shared_bo_handle, r9=u64* out_seq) -> rax=GPU_OK/-err
		// Submits IB on ring 0 and attaches shared_bo_handle via AMDGPU_CHUNK_ID_BO_HANDLES (when r8d != 0),
		// validating the shared DMA-BUF BO and attaching the kernel implicit sync fence for zero-copy Wayland scanout!
	submit_ib_bo:
		frame save rbx, r12, locals(ib_chunk: drm.DrmAmdgpuCsChunkIb, bo_ent: drm.DrmAmdgpuBoListEntry, bo_list: drm.DrmAmdgpuBoListIn, chunks: drm.DrmAmdgpuCsChunk[2], cptrs: u64[2], cs_req: drm.DrmAmdgpuCsIn), align 16
			test rdi, rdi
			jz .err_inv
			test rdx, rdx
			jz .err_inv
			test ecx, ecx
			jz .err_inv
			test ecx, 3
			jnz .err_inv
			mov rbx, rdi
			mov r12, r9
			cmp qword [rbx + AmdgpuDevice.fd], 0
			jl .err_inv

			xor eax, eax
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb._pad], eax
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.flags], eax
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.va_start], rdx
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ib_bytes], ecx
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ip_type], esi
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ip_instance], eax
			mov [rsp + frame.ib_chunk + drm.DrmAmdgpuCsChunkIb.ring], eax

			mov dword [rsp + frame.chunks + 0 + drm.DrmAmdgpuCsChunk.chunk_id], drm.AMDGPU_CHUNK_ID_IB
			mov dword [rsp + frame.chunks + 0 + drm.DrmAmdgpuCsChunk.length_dw], drm.DrmAmdgpuCsChunkIb.SIZE >> 2
			lea rax, [rsp + frame.ib_chunk]
			mov [rsp + frame.chunks + 0 + drm.DrmAmdgpuCsChunk.chunk_data], rax
			lea rax, [rsp + frame.chunks + 0]
			mov [rsp + frame.cptrs + 0], rax

			mov r10d, 1                 // num_chunks = 1
			test r8d, r8d
			jz .do_cs

			// Optional chunk[1]: AMDGPU_CHUNK_ID_BO_HANDLES with 1 shared BO handle
			mov [rsp + frame.bo_ent + drm.DrmAmdgpuBoListEntry.bo_handle], r8d
			mov dword [rsp + frame.bo_ent + drm.DrmAmdgpuBoListEntry.bo_priority], 0
			xor eax, eax
			mov [rsp + frame.bo_list + drm.DrmAmdgpuBoListIn.operation], eax
			mov [rsp + frame.bo_list + drm.DrmAmdgpuBoListIn.list_handle], eax
			mov dword [rsp + frame.bo_list + drm.DrmAmdgpuBoListIn.bo_number], 1
			mov dword [rsp + frame.bo_list + drm.DrmAmdgpuBoListIn.bo_info_size], drm.DrmAmdgpuBoListEntry.SIZE
			lea rax, [rsp + frame.bo_ent]
			mov [rsp + frame.bo_list + drm.DrmAmdgpuBoListIn.bo_info_ptr], rax

			mov dword [rsp + frame.chunks + 16 + drm.DrmAmdgpuCsChunk.chunk_id], drm.AMDGPU_CHUNK_ID_BO_HANDLES
			mov dword [rsp + frame.chunks + 16 + drm.DrmAmdgpuCsChunk.length_dw], drm.DrmAmdgpuBoListIn.SIZE >> 2
			lea rax, [rsp + frame.bo_list]
			mov [rsp + frame.chunks + 16 + drm.DrmAmdgpuCsChunk.chunk_data], rax
			lea rax, [rsp + frame.chunks + 16]
			mov [rsp + frame.cptrs + 8], rax
			mov r10d, 2

		.do_cs:
			mov eax, [rbx + AmdgpuDevice.ctx_id]
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.ctx_id], eax
			xor eax, eax
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.bo_list_handle], eax
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.num_chunks], r10d
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.flags], eax
			lea rax, [rsp + frame.cptrs]
			mov [rsp + frame.cs_req + drm.DrmAmdgpuCsIn.chunks], rax

			sfence
		.cs_bo_retry:
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_CS
			lea rdx, [rsp + frame.cs_req]
			call linux.ioctl
			cmp rax, -sys.EINTR
			je .cs_bo_retry
			cmp rax, -sys.EAGAIN
			je .cs_bo_retry
			test rax, rax
			js .err_io

			mov rax, [rsp + frame.cs_req + drm.DrmAmdgpuCsOut.handle]
			mov [rbx + AmdgpuDevice.last_seq], rax
			test r12, r12
			jz .ok
			mov [r12], rax
		.ok:
			xor eax, eax
			jmp .done
		.err_io:
			mov rax, gt.GPU_ERR_IO
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// poll_cs(rdi=dev, esi=ip_type, edx=ring, rcx=seq) -> rax=GPU_OK (done) / GPU_ERR_TIMEOUT (busy) / -err
	poll_cs:
		xor r8d, r8d                    // timeout = 0 (non-blocking)
		jmp wait_cs

		// ctx_query_state2(rdi=AmdgpuDevice*, rsi=u64* out_flags) -> rax=GPU_OK / -err
		// Queries AMDGPU context reset/VRAM-loss/RAS state via AMDGPU_CTX_OP_QUERY_STATE2,
		// falling back to AMDGPU_CTX_OP_QUERY_STATE (op=3) on -EINVAL.
	ctx_query_state2:
		frame save rbx, r12, locals(ctx_req: drm.DrmAmdgpuCtxIn), align 16
			test rdi, rdi
			jz .err_inv
			test rsi, rsi
			jz .err_inv
			cmp qword [rdi + AmdgpuDevice.fd], 0
			jl .err_inv
			mov eax, [rdi + AmdgpuDevice.ctx_id]
			test eax, eax
			jz .err_inv
			mov rbx, rdi
			mov r12, rsi

			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_QUERY_STATE2
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags], 0
			mov [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id], eax
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority], 0
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_CTX
			lea rdx, [rsp + frame.ctx_req]
			call linux.ioctl
			test rax, rax
			jns .ok_q2
			cmp rax, -sys.EINVAL
			jne .err_io

			// Fallback to legacy AMDGPU_CTX_OP_QUERY_STATE (op=3)
			mov eax, [rbx + AmdgpuDevice.ctx_id]
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_QUERY_STATE
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags], 0
			mov [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id], eax
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority], 0
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_CTX
			lea rdx, [rsp + frame.ctx_req]
			call linux.ioctl
			test rax, rax
			js .err_io
			xor ecx, ecx
			mov eax, [rsp + frame.ctx_req + drm.DrmAmdgpuCtxStateOut.reset_status]
			test eax, eax
			jz .store_q1
			mov ecx, drm.AMDGPU_CTX_QUERY2_FLAGS_RESET
		.store_q1:
			mov [r12], rcx
			xor eax, eax
			jmp .done

		.ok_q2:
			mov rax, [rsp + frame.ctx_req + drm.DrmAmdgpuCtxStateOut.flags]
			mov [r12], rax
			xor eax, eax
			jmp .done
		.err_io:
			mov rax, gt.GPU_ERR_IO
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// recreate_ctx(rdi=AmdgpuDevice*) -> rax=GPU_OK / -err
		// Frees old AMDGPU context (ignoring errors), allocates a fresh context on existing fd, resets last_seq=0.
	recreate_ctx:
		frame save rbx, locals(ctx_req: drm.DrmAmdgpuCtxIn), align 16
			test rdi, rdi
			jz .err_inv
			cmp qword [rdi + AmdgpuDevice.fd], 0
			jl .err_inv
			mov rbx, rdi

			// Free old ctx_id if present (ignore errors from faulted/reset context)
			mov eax, [rbx + AmdgpuDevice.ctx_id]
			test eax, eax
			jz .alloc_new
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_FREE_CTX
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags], 0
			mov [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id], eax
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority], 0
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_CTX
			lea rdx, [rsp + frame.ctx_req]
			call linux.ioctl
			mov dword [rbx + AmdgpuDevice.ctx_id], 0

		.alloc_new:
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_ALLOC_CTX
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags], 0
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id], 0
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority], drm.AMDGPU_CTX_PRIORITY_LOW
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_CTX
			lea rdx, [rsp + frame.ctx_req]
			call linux.ioctl
			test rax, rax
			jns .ctx_ok

			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.op], drm.AMDGPU_CTX_OP_ALLOC_CTX
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.flags], 0
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.ctx_id], 0
			mov dword [rsp + frame.ctx_req + drm.DrmAmdgpuCtxIn.priority], drm.AMDGPU_CTX_PRIORITY_NORMAL
			mov rdi, [rbx + AmdgpuDevice.fd]
			mov esi, drm.DRM_IOCTL_AMDGPU_CTX
			lea rdx, [rsp + frame.ctx_req]
			call linux.ioctl
			test rax, rax
			js .err_io

		.ctx_ok:
			mov eax, [rsp + frame.ctx_req + drm.DrmAmdgpuCtxAllocOut.ctx_id]
			mov [rbx + AmdgpuDevice.ctx_id], eax
			mov qword [rbx + AmdgpuDevice.last_seq], 0
			xor eax, eax
			jmp .done
		.err_io:
			mov rax, gt.GPU_ERR_IO
			jmp .done
		.err_inv:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

	end
end
