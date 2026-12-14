// std/gpu/backend/nvidia_drm.asm — Layer 2: Unified Zero-Cost NVIDIA Backend (Linux Nouveau DRM VM_BIND + EXEC)
// Dependencies: Layer 0 (abi/linux, abi/drm, gpu/types, gpu/nvidia/regs),
//               Layer 1 (mem, gpu/nvidia/cmd, gpu/nvidia/compute, gpu/nvidia/gfx).
// Zero libc, zero libdrm, zero hidden heap allocations, 0 bytes emitted on import.
// Supports Volta (SM70), Turing (SM75), Ampere (SM80/86), and Ada (SM89) continuously.
// Portable dual-arch (sysv_x64 & aapcs64), pin-safe, contract-verified.

module_version 1, 0, 0

import "../../abi/linux.asm" as sys
import "../../abi/drm.asm" as drm
import "../../mem.asm" as mem
import "../types.asm" as gt
import "../nvidia/regs.asm" as nvr
import "../nvidia/cmd.asm" as nvcmd
import "../nvidia/compute.asm" as nvcs
import "../nvidia/gfx.asm" as nvgfx

NVIDIA_VENDOR_ID   = 0x10de
NV_VA_BASE         = 0x10000000
NV_WIN_GUARD_LO    = 0xfe000000
NV_WIN_GUARD_HI    = 0x100000000
NV_DESC_SLOT_BYTES = 1024 // 256B QMD + 512B CB0 (padded to 1024B, 256B-aligned)
LINUX_ETIME        = 62

// Caller-owned unified NVIDIA GPU device state (160 bytes; zero hidden heap allocations)
struct GpuDevice
	fd:          i64              // +0   DRM render node fd (-1 if closed)
	channel:     i32              // +8   Nouveau FIFO channel ID
	syncobj:     u32              // +12  DRM timeline syncobj handle
	cls_compute: u32              // +16  hardware compute class (0xc3c0..0xc9c0)
	cls_3d:      u32              // +20  hardware 3D class (0xc397..0xc997)
	va_base:     u64              // +24  lowest usable GPU VA
	va_cursor:   u64              // +32  bump GPU VA cursor (64 KiB aligned, skips shader windows)
	chipset_id:  u32              // +40  NOUVEAU_GETPARAM_CHIPSET_ID (0x140..0x19f)
	qmd_ver:     u32              // +44  2 (Volta/Turing) or 3 (Ampere/Ada)
	fence_seq:   u64              // +48  monotonic timeline sequence
	sm_ver:      u32              // +56  70, 75, 80, 86, 89
	open_flags:  u32              // +60  1 if open, 0 if closed
	_res0:       u64[5]           // +64..103
	info:        gt.GpuDeviceInfo // +104..151 (48 B)
	_pad0:       u64              // +152..159
end
assert GpuDevice.SIZE == 160
assert GpuDevice.va_base == 24
assert GpuDevice.info == 104

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function chipset_classes(chipset_id: u32, out_cls_compute: *u32, out_cls_3d: *u32, out_qmd_ver: *u32): i64
contract chipset_classes
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function va_bump(dev: *GpuDevice, bytes: u64): u64
contract va_bump
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function dev_open_path(dev: *GpuDevice, path_cstr: *const u8): i64
contract dev_open_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 384
	stack_net 0
end

// hydro: function dev_open(dev: *GpuDevice): i64
contract dev_open
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 448
	stack_net 0
end

// hydro: function dev_close(dev: *GpuDevice): i64
contract dev_close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end

// hydro: function slab_alloc(dev: *GpuDevice, bytes: u64, flags: u32, out_slab: *u8): i64
contract slab_alloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 320
	stack_net 0
end

// hydro: function slab_free(dev: *GpuDevice, slab: *u8): i64
contract slab_free
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 256
	stack_net 0
end

// hydro: function slab_sync_host(dev: *GpuDevice, slab: *u8, offset: u64, len: u64): i64
contract slab_sync_host
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function slab_export_dmabuf(dev: *GpuDevice, slab: *u8, out_fd: *i32): i64
contract slab_export_dmabuf
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end

// hydro: function pipeline_create(out_pipe: *u8, desc: *const u8, arena: *u8): i64
contract pipeline_create
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function cmd_begin(cb: *u8, ib_buf: *const u8): i64
contract cmd_begin
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmd_dispatch(cb: *u8, disp: *const u8): i64
contract cmd_dispatch
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function cmd_barrier(cb: *u8, scope: u32): i64
contract cmd_barrier
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function cmd_write32(cb: *u8, dst_va: u64, value: u32): i64
contract cmd_write32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function cmd_write64(cb: *u8, dst_va: u64, value: u64): i64
contract cmd_write64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function cmd_timestamp(cb: *u8, dst_va: u64): i64
contract cmd_timestamp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function cmd_end(cb: *u8): i64
contract cmd_end
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function submit(dev: *GpuDevice, cb: *u8, out_fence: *u8): i64
contract submit
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 256
	stack_net 0
end

// hydro: function wait(dev: *GpuDevice, fence: *const u8, timeout_ns: u64): i64
contract wait
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 256
	stack_net 0
end

// hydro: function poll(dev: *GpuDevice, fence: *const u8): i64
contract poll
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 288
	stack_net 0
end

// hydro: function fill_ops(ops: *u8): i64
contract fill_ops
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function tex_write_desc(out_desc: *u8, tex: *const u8): i64
contract tex_write_desc
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function tex_write_desc_kepler(out_slot64: *u8, tex: *const GpuTexDesc): i64
contract tex_write_desc_kepler
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _cmd_open_stream
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

// ============================================================================
// Core Region: Chipset Table, VA Allocator, Nouveau DRM Device & Slab Lifecycle
// ============================================================================

region core, align=16

// Reserve kernel_managed region at [512 GiB .. 516 GiB) so both 40-bit Kepler/Maxwell (1 TiB)
// and 49-bit Pascal..Ada MMUs keep [256 MiB .. 512 GiB) completely UMD-owned.
	NV_VA_LIMIT       = 0x8000000000 // 512 GiB

// chipset_classes(chipset_id, out_cls_compute, out_cls_3d, out_qmd_ver) -> sm_ver (30..89) or GPU_ERR_UNSUPPORTED
chipset_classes:
	do
		let cid @ abi.arg0, ocs @ abi.arg1, o3d @ abi.arg2, oqv @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		// Kepler A (GK104/106/107): 0x0e0..0x0e9 -> SM30, 0xa0c0 / 0xa097, QMD v0.6
		if cid >=u 0x0e0 then
			if cid <u 0x0ea then
				movi @ta, nvr.CLS_KEPLER_COMPUTE_A
				movi @tb, nvr.CLS_KEPLER_3D_A
				rv = nvr.SM_KEPLER_30
				goto .cc_q06
			end
		end
		// Kepler GK20A (T124): 0x0ea..0x0ef -> SM32, 0xa0c0 / 0xa297, QMD v0.6
		if cid >=u 0x0ea then
			if cid <u 0x0f0 then
				movi @ta, nvr.CLS_KEPLER_COMPUTE_A
				movi @tb, nvr.CLS_KEPLER_3D_C
				rv = nvr.SM_KEPLER_32
				goto .cc_q06
			end
		end
		// Kepler B (GK110/GK208/GK210): 0x0f0..0x10f -> SM35, 0xa1c0 / 0xa197, QMD v1.7
		if cid >=u 0x0f0 then
			if cid <u 0x110 then
				movi @ta, nvr.CLS_KEPLER_COMPUTE_B
				movi @tb, nvr.CLS_KEPLER_3D_B
				rv = nvr.SM_KEPLER_35
				goto .cc_q17
			end
		end
		// Maxwell A (GM107/108): 0x110..0x11f -> SM50, 0xb0c0 / 0xb097, QMD v1.7
		if cid >=u 0x110 then
			if cid <u 0x120 then
				movi @ta, nvr.CLS_MAXWELL_COMPUTE_A
				movi @tb, nvr.CLS_MAXWELL_3D_A
				rv = nvr.SM_MAXWELL_50
				goto .cc_q17
			end
		end
		// Maxwell B (GM200/204/206/20B): 0x120..0x12f -> SM52, 0xb1c0 / 0xb197, QMD v1.7
		if cid >=u 0x120 then
			if cid <u 0x130 then
				movi @ta, nvr.CLS_MAXWELL_COMPUTE_B
				movi @tb, nvr.CLS_MAXWELL_3D_B
				rv = nvr.SM_MAXWELL_52
				goto .cc_q17
			end
		end
		// Pascal A (GP100/GP10B): 0x130 or 0x13b -> SM60/62, 0xc0c0 / 0xc097, QMD v2.1
		if cid == 0x130 then
			movi @ta, nvr.CLS_PASCAL_COMPUTE_A
			movi @tb, nvr.CLS_PASCAL_3D_A
			rv = nvr.SM_PASCAL_60
			goto .cc_q21
		end
		if cid == 0x13b then
			movi @ta, nvr.CLS_PASCAL_COMPUTE_A
			movi @tb, nvr.CLS_PASCAL_3D_A
			rv = nvr.SM_PASCAL_62
			goto .cc_q21
		end
		// Pascal B (GP102/104/106/107/108): 0x131..0x13f -> SM61, 0xc1c0 / 0xc197, QMD v2.1
		if cid >=u 0x131 then
			if cid <u 0x140 then
				movi @ta, nvr.CLS_PASCAL_COMPUTE_B
				movi @tb, nvr.CLS_PASCAL_3D_B
				rv = nvr.SM_PASCAL_61
				goto .cc_q21
			end
		end
		// Volta: 0x140..0x15f -> SM70, 0xc3c0 / 0xc397, QMD v2.2
		if cid >=u 0x140 then
			if cid <u 0x160 then
				movi @ta, nvr.CLS_VOLTA_COMPUTE_A
				movi @tb, nvr.CLS_VOLTA_3D_A
				rv = nvr.SM_VOLTA
				goto .cc_q22
			end
		end
		// Turing: 0x160..0x16f -> SM75, 0xc5c0 / 0xc597, QMD v2.2
		if cid >=u 0x160 then
			if cid <u 0x170 then
				movi @ta, nvr.CLS_TURING_COMPUTE_A
				movi @tb, nvr.CLS_TURING_3D_A
				rv = nvr.SM_TURING
				goto .cc_q22
			end
		end
		// Ampere GA100: 0x170 -> SM80, 0xc6c0 / 0xc697, QMD v3.0
		if cid == 0x170 then
			movi @ta, nvr.CLS_AMPERE_COMPUTE_A
			movi @tb, nvr.CLS_AMPERE_3D_A
			rv = nvr.SM_AMPERE_80
			goto .cc_q30
		end
		// Ampere GA102..GA107: 0x171..0x17f -> SM86, 0xc7c0 / 0xc797, QMD v3.0
		if cid >=u 0x171 then
			if cid <u 0x180 then
				movi @ta, nvr.CLS_AMPERE_COMPUTE_B
				movi @tb, nvr.CLS_AMPERE_3D_B
				rv = nvr.SM_AMPERE_86
				goto .cc_q30
			end
		end
		// Ada AD102..AD107: 0x190..0x19f -> SM89, 0xc9c0 / 0xc997, QMD v3.0
		if cid >=u 0x190 then
			if cid <u 0x1a0 then
				movi @ta, nvr.CLS_ADA_COMPUTE_A
				movi @tb, nvr.CLS_ADA_3D_A
				rv = nvr.SM_ADA
				goto .cc_q30
			end
		end
		rv = gt.GPU_ERR_UNSUPPORTED
		ret
		.cc_q06:
		if ocs ~= 0 then
			mem32[ocs] = ta
		end
		ta = nvr.QMD_VER_06
		goto .cc_fin
		.cc_q17:
		if ocs ~= 0 then
			mem32[ocs] = ta
		end
		ta = nvr.QMD_VER_17
		goto .cc_fin
		.cc_q21:
		if ocs ~= 0 then
			mem32[ocs] = ta
		end
		ta = nvr.QMD_VER_21
		goto .cc_fin
		.cc_q22:
		if ocs ~= 0 then
			mem32[ocs] = ta
		end
		ta = nvr.QMD_VER_22
		goto .cc_fin
		.cc_q30:
		if ocs ~= 0 then
			mem32[ocs] = ta
		end
		ta = nvr.QMD_VER_30
		.cc_fin:
		if o3d ~= 0 then
			mem32[o3d] = tb
		end
		if oqv ~= 0 then
			mem32[oqv] = ta
		end
		ret
	end

// va_bump(dev, bytes) -> aligned GPU VA (64 KiB aligned; skips reserved shader windows [0xfe00_0000, 0x1_0000_0000))
va_bump:
	do
		let a0 @ abi.arg0, bytes @ abi.arg1
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.s0, align 16
			let dev @ abi.s0
			if a0 == 0 then
				rv = 0
				goto .vb_ret
			end
			dev := a0
			// Round size up to 64 KiB
			ta := bytes
			movi @tb, 0xffff
			ta = ta + tb
			movi @tb, 0xffffffffffff0000
			ta = ta & tb
			if ta == 0 then
				movi @ta, 0x10000
			end
			tb = mem64[dev + GpuDevice.va_cursor]
			if tb == 0 then
				movi @tb, NV_VA_BASE
			end
			// Skip [NV_WIN_GUARD_LO, NV_WIN_GUARD_HI) if [tb, tb + ta) overlaps it
			movi @rv, NV_WIN_GUARD_HI
			if tb <u rv then
				movi @rv, NV_WIN_GUARD_LO
				if tb >=u rv then
					movi @tb, NV_WIN_GUARD_HI
				else
					rv = rv - tb
					if ta >u rv then
						movi @tb, NV_WIN_GUARD_HI
					end
				end
			end
			// Guard against exceeding 40-bit safe NV_VA_LIMIT (512 GiB)
			ta = ta + tb
			movi @rv, NV_VA_LIMIT
			if ta >u rv then
				rv = 0
				goto .vb_ret
			end
			rv := tb
			mem64[dev + GpuDevice.va_cursor] = ta
			.vb_ret:
		end
		ret
	end

dev_open_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, locals(gp: u8[16], vmi: u8[16], ch: u8[88], so: u8[8]), align 16
			let dev @ abi.s0, fd @ abi.s1
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .dop_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .dop_ret
			end
			dev := a0
			// Zero GpuDevice
			ta = 0
			tb = 0
			while ta <u GpuDevice.SIZE do
				mem64[dev + ta] = tb
				ta = ta + 8
			end
			ta = -1
			mem64[dev + GpuDevice.fd] = ta

			// openat(AT_FDCWD, path, O_RDWR | O_CLOEXEC, 0)
			a0 = sys.AT_FDCWD
			// a1 already path_cstr
			movi @a2, sys.O_RDWR | sys.O_CLOEXEC
			a3 = 0
			sys_trap sys.SYS_OPENAT
			if rv <s 0 then
				rv = gt.GPU_ERR_NO_DEVICE
				goto .dop_ret
			end
			fd := rv
			mem64[dev + GpuDevice.fd] = fd

			// 1. Query CHIPSET_ID via NOUVEAU_GETPARAM
			addr_stack @a2, frame.gp
			ta = drm.NOUVEAU_GETPARAM_CHIPSET_ID
			mem64[a2 + drm.DrmNouveauGetParam.param] = ta
			ta = 0
			mem64[a2 + drm.DrmNouveauGetParam.value] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_NOUVEAU_GETPARAM
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				goto .dop_fail_close
			end
			addr_stack @ta, frame.gp
			ta = mem64[ta + drm.DrmNouveauGetParam.value]
			mem32[dev + GpuDevice.chipset_id] = ta
			a0 := ta
			a1 := dev
			a1 = a1 + GpuDevice.cls_compute
			a2 := dev
			a2 = a2 + GpuDevice.cls_3d
			a3 := dev
			a3 = a3 + GpuDevice.qmd_ver
			invoke chipset_classes
			if rv <s 0 then
				goto .dop_fail_close
			end
			mem32[dev + GpuDevice.sm_ver] = rv

			// 2. DRM_IOCTL_NOUVEAU_VM_INIT MUST be called before any GEM_NEW or CHANNEL_ALLOC!
			// Reserve kernel_managed region at 512 GiB (40-bit safe on Kepler/Maxwell AND 49-bit safe on Pascal..Ada).
			addr_stack @a2, frame.vmi
			movi @ta, NV_VA_LIMIT   // 512 GiB
			mem64[a2 + drm.DrmNouveauVmInit.kernel_managed_addr] = ta
			movi @ta, 0x100000000   // 4 GiB
			mem64[a2 + drm.DrmNouveauVmInit.kernel_managed_size] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_NOUVEAU_VM_INIT
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				goto .dop_fail_close
			end

			// 3. Allocate GR/Compute FIFO channel
			addr_stack @a2, frame.ch
			ta = 0
			tb = 0
			while ta <u drm.DrmNouveauChannelAlloc.SIZE do
				mem64[a2 + ta] = tb
				ta = ta + 8
			end
			ta = drm.NOUVEAU_FIFO_ENGINE_GR
			mem32[a2 + drm.DrmNouveauChannelAlloc.tt_ctxdma_handle] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_NOUVEAU_CHANNEL_ALLOC
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				goto .dop_fail_close
			end
			addr_stack @ta, frame.ch
			ta = mem32[ta + drm.DrmNouveauChannelAlloc.channel]
			mem32[dev + GpuDevice.channel] = ta

			// 4. Create timeline syncobj
			addr_stack @a2, frame.so
			ta = 0
			mem64[a2] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_SYNCOBJ_CREATE
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				goto .dop_fail_close
			end
			addr_stack @ta, frame.so
			ta = mem32[ta + drm.DrmSyncobjCreate.handle]
			mem32[dev + GpuDevice.syncobj] = ta

			// 5. Populate VA allocator & GpuDeviceInfo
			movi @ta, NV_VA_BASE
			mem64[dev + GpuDevice.va_base] = ta
			mem64[dev + GpuDevice.va_cursor] = ta
			ta = 1
			mem32[dev + GpuDevice.open_flags] = ta
			ta = gt.GPU_BACKEND_NVIDIA_DRM
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.backend_id] = ta
			ta = NVIDIA_VENDOR_ID
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.vendor_id] = ta
			ta = mem32[dev + GpuDevice.chipset_id]
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.device_id] = ta
			ta = 1024
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size] = ta
			ta = 256
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align] = ta
			ta = nvr.SHADER_ALIGN
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.shader_align] = ta
			rv = 0
			goto .dop_ret

			.dop_fail_close:
			a0 := fd
			sys_trap sys.SYS_CLOSE
			ta = -1
			mem64[dev + GpuDevice.fd] = ta
			rv = gt.GPU_ERR_NO_DEVICE
			.dop_ret:
		end
		ret
	end

dev_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			let dev @ abi.s0
			dev := a0
			addr.near @a1, _str_render128
			invoke dev_open_path
			if rv == 0 then
				goto .do_ret
			end
			a0 := dev
			addr.near @a1, _str_render129
			invoke dev_open_path
			.do_ret:
		end
		ret
	end

dev_close:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, abi.s0, locals(cf: u8[8], so: u8[8]), align 16
			let dev @ abi.s0
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .dc_ret
			end
			dev := a0
			ta = mem32[dev + GpuDevice.open_flags]
			if ta == 0 then
				rv = 0
				goto .dc_ret
			end
			// Destroy syncobj
			ta = mem32[dev + GpuDevice.syncobj]
			if ta ~= 0 then
				addr_stack @a2, frame.so
				mem32[a2 + drm.DrmSyncobjDestroy.handle] = ta
				ta = 0
				mem32[a2 + drm.DrmSyncobjDestroy.pad] = ta
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_SYNCOBJ_DESTROY
				sys_trap sys.SYS_IOCTL
			end
			// Free FIFO channel
			addr_stack @a2, frame.cf
			ta = mem32[dev + GpuDevice.channel]
			mem32[a2 + drm.DrmNouveauChannelFree.channel] = ta
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_NOUVEAU_CHANNEL_FREE
			sys_trap sys.SYS_IOCTL
			// Close fd
			a0 = mem64[dev + GpuDevice.fd]
			if a0 >=s 0 then
				sys_trap sys.SYS_CLOSE
			end
			ta = -1
			mem64[dev + GpuDevice.fd] = ta
			ta = 0
			mem32[dev + GpuDevice.open_flags] = ta
			rv = 0
			.dc_ret:
		end
		ret
	end

// slab_alloc(dev, bytes, flags, out_slab) -> i64
// Allocates a Nouveau GEM BO, maps it via synchronous VM_BIND, and mmap()s CPU VA if host-visible.
slab_alloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(gn: u8[48], vb: u8[40], vbo: u8[40]), align 16
			let dev @ abi.s0, bytes @ abi.s1, flg @ abi.s2, out @ abi.s3
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sa_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sa_ret
			end
			if a3 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sa_ret
			end
			dev := a0
			// Round bytes up to 4096
			bytes := a1
			movi @ta, 0xfff
			bytes = bytes + ta
			movi @ta, 0xfffffffffffff000
			bytes = bytes & ta
			flg := a2
			out := a3

			// 1. DRM_IOCTL_NOUVEAU_GEM_NEW
			addr_stack @a2, frame.gn
			ta = 0
			tb = 0
			while ta <u drm.DrmNouveauGemNew.SIZE do
				mem64[a2 + ta] = tb
				ta = ta + 8
			end
			mem64[a2 + drm.DrmNouveauGemInfo.size] = bytes
			// Prefer GART|MAPPABLE|COHERENT for host-visible, VRAM|MAPPABLE for device-local
			ta := flg
			ta = ta & gt.GPU_MEM_HOST_VISIBLE
			if ta ~= 0 then
				ta = drm.NOUVEAU_GEM_DOMAIN_GART | drm.NOUVEAU_GEM_DOMAIN_MAPPABLE | drm.NOUVEAU_GEM_DOMAIN_COHERENT
			else
				ta = drm.NOUVEAU_GEM_DOMAIN_VRAM | drm.NOUVEAU_GEM_DOMAIN_MAPPABLE
			end
			mem32[a2 + drm.DrmNouveauGemInfo.domain] = ta
			movi @ta, 0x10000
			mem32[a2 + drm.DrmNouveauGemNew.align] = ta
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_NOUVEAU_GEM_NEW
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_OOM
				goto .sa_ret
			end

			// 2. Allocate non-overlapping GPU VA & synchronous VM_BIND MAP
			a0 := dev
			a1 := bytes
			invoke va_bump
			if rv == 0 then
				rv = gt.GPU_ERR_OOM
				goto .sa_ret
			end
			mem64[out + gt.GpuSlab.gpu_va] = rv
			mem64[out + gt.GpuSlab.size] = bytes
			// Pack dev.cls_compute into upper 16 bits of slab.flags (W^X-safe propagation to GpuBuffer/GpuCmdBuf)
			ta = mem32[dev + GpuDevice.cls_compute]
			ta = ta << 16
			tb := flg
			tb = tb & 0xffff
			ta = ta | tb
			mem32[out + gt.GpuSlab.flags] = ta
			ta = gt.GPU_BACKEND_NVIDIA_DRM
			mem32[out + gt.GpuSlab.backend_tag] = ta
			addr_stack @ta, frame.gn
			tb = mem32[ta + drm.DrmNouveauGemInfo.handle]
			mem32[out + gt.GpuSlab.handle] = tb
			ta = 0
			mem32[out + gt.GpuSlab.resource] = ta
			mem64[out + gt.GpuSlab.cpu_va] = ta

			addr_stack @a2, frame.vbo
			ta = drm.DRM_NOUVEAU_VM_BIND_OP_MAP
			mem32[a2 + drm.DrmNouveauVmBindOp.op] = ta
			ta = 0
			mem32[a2 + drm.DrmNouveauVmBindOp.flags] = ta
			mem32[a2 + drm.DrmNouveauVmBindOp.pad] = ta
			mem64[a2 + drm.DrmNouveauVmBindOp.bo_offset] = ta
			ta = mem32[out + gt.GpuSlab.handle]
			mem32[a2 + drm.DrmNouveauVmBindOp.handle] = ta
			ta = mem64[out + gt.GpuSlab.gpu_va]
			mem64[a2 + drm.DrmNouveauVmBindOp.addr] = ta
			mem64[a2 + drm.DrmNouveauVmBindOp.range] = bytes

			addr_stack @ta, frame.vb
			tb = 1
			mem32[ta + drm.DrmNouveauVmBind.op_count] = tb
			tb = 0
			mem32[ta + drm.DrmNouveauVmBind.flags] = tb
			mem32[ta + drm.DrmNouveauVmBind.wait_count] = tb
			mem32[ta + drm.DrmNouveauVmBind.sig_count] = tb
			mem64[ta + drm.DrmNouveauVmBind.wait_ptr] = tb
			mem64[ta + drm.DrmNouveauVmBind.sig_ptr] = tb
			mem64[ta + drm.DrmNouveauVmBind.op_ptr] = a2

			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_NOUVEAU_VM_BIND
			a2 := ta
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .sa_ret
			end

			// 3. mmap() CPU view using map_handle from GEM_NEW
			addr_stack @ta, frame.gn
			a5 = mem64[ta + drm.DrmNouveauGemInfo.map_handle]
			a0 = 0
			a1 := bytes
			a2 = sys.PROT_READ | sys.PROT_WRITE
			a3 = sys.MAP_SHARED
			a4 = mem64[dev + GpuDevice.fd]
			sys_trap sys.SYS_MMAP
			if rv <s 0 then
				rv = gt.GPU_ERR_OOM
				goto .sa_ret
			end
			mem64[out + gt.GpuSlab.cpu_va] = rv
			rv = 0
			.sa_ret:
		end
		ret
	end

slab_free:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, locals(vb: u8[40], vbo: u8[40], gc: u8[8]), align 16
			let dev @ abi.s0, slab @ abi.s1
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sf_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sf_ret
			end
			dev := a0
			slab := a1
			// 1. munmap CPU VA
			a0 = mem64[slab + gt.GpuSlab.cpu_va]
			a1 = mem64[slab + gt.GpuSlab.size]
			if a0 ~= 0 then
				sys_trap sys.SYS_MUNMAP
			end
			// 2. Synchronous VM_BIND UNMAP
			addr_stack @a2, frame.vbo
			ta = drm.DRM_NOUVEAU_VM_BIND_OP_UNMAP
			mem32[a2 + drm.DrmNouveauVmBindOp.op] = ta
			ta = 0
			mem32[a2 + drm.DrmNouveauVmBindOp.flags] = ta
			mem32[a2 + drm.DrmNouveauVmBindOp.handle] = ta
			mem32[a2 + drm.DrmNouveauVmBindOp.pad] = ta
			mem64[a2 + drm.DrmNouveauVmBindOp.bo_offset] = ta
			ta = mem64[slab + gt.GpuSlab.gpu_va]
			mem64[a2 + drm.DrmNouveauVmBindOp.addr] = ta
			ta = mem64[slab + gt.GpuSlab.size]
			mem64[a2 + drm.DrmNouveauVmBindOp.range] = ta
			addr_stack @ta, frame.vb
			tb = 1
			mem32[ta + drm.DrmNouveauVmBind.op_count] = tb
			tb = 0
			mem32[ta + drm.DrmNouveauVmBind.flags] = tb
			mem32[ta + drm.DrmNouveauVmBind.wait_count] = tb
			mem32[ta + drm.DrmNouveauVmBind.sig_count] = tb
			mem64[ta + drm.DrmNouveauVmBind.wait_ptr] = tb
			mem64[ta + drm.DrmNouveauVmBind.sig_ptr] = tb
			mem64[ta + drm.DrmNouveauVmBind.op_ptr] = a2
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_NOUVEAU_VM_BIND
			a2 := ta
			sys_trap sys.SYS_IOCTL
			// 3. GEM_CLOSE
			addr_stack @a2, frame.gc
			ta = mem32[slab + gt.GpuSlab.handle]
			mem32[a2 + drm.DrmGemClose.handle] = ta
			ta = 0
			mem32[a2 + drm.DrmGemClose.pad] = ta
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_GEM_CLOSE
			sys_trap sys.SYS_IOCTL
			// Clear slab
			ta = 0
			mem64[slab + gt.GpuSlab.cpu_va] = ta
			mem64[slab + gt.GpuSlab.gpu_va] = ta
			mem32[slab + gt.GpuSlab.handle] = ta
			rv = 0
			.sf_ret:
		end
		ret
	end

slab_sync_host:
	do
		let rv @ abi.ret0
		rv = 0
		ret
	end

slab_export_dmabuf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, abi.s0, locals(ph: u8[16]), align 16
			let out_fd @ abi.s0
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sed_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sed_ret
			end
			if a2 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sed_ret
			end
			out_fd := a2
			addr_stack @a2, frame.ph
			ta = mem32[a1 + gt.GpuSlab.handle]
			mem32[a2 + drm.DrmPrimeHandle.handle] = ta
			movi @ta, drm.DRM_CLOEXEC | drm.DRM_RDWR
			mem32[a2 + drm.DrmPrimeHandle.flags] = ta
			ta = -1
			mem32[a2 + drm.DrmPrimeHandle.fd] = ta
			a0 = mem64[a0 + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_PRIME_HANDLE_TO_FD
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .sed_ret
			end
			addr_stack @ta, frame.ph
			ta = mem32[ta + drm.DrmPrimeHandle.fd]
			mem32[out_fd] = ta
			rv = 0
			.sed_ret:
		end
		ret
	end

_str_render128: byte "/dev/dri/renderD128", 0
_str_render129: byte "/dev/dri/renderD129", 0

end

// ============================================================================
// Compute Region: Pipelines, Dual-Ended Pushbuffer/QMD/CB0 Recording & Sync
// ============================================================================

region compute, align=16

// pipeline_create(out_pipe: *GpuPipeline, desc: *GpuShaderDesc, arena: *GpuArena) -> i64
pipeline_create:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let pipe @ abi.s0, desc @ abi.s1, arena @ abi.s2
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .pc_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .pc_ret
			end
			if a2 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .pc_ret
			end
			pipe := a0
			desc := a1
			arena := a2
			ta = mem64[desc + gt.GpuShaderDesc.code_bytes]
			if ta == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .pc_ret
			end
			// Align arena cursor up to 128B (SHADER_ALIGN)
			tb = mem64[arena + gt.GpuArena.cursor]
			tb = tb + (nvr.SHADER_ALIGN - 1)
			tb = tb & 0xffffffffffffff80
			a0 := tb
			a0 = a0 + ta
			a1 = mem64[arena + gt.GpuArena.size]
			if a0 >u a1 then
				rv = gt.GPU_ERR_OOM
				goto .pc_ret
			end
			mem64[arena + gt.GpuArena.cursor] = a0
			a1 = mem64[arena + gt.GpuArena.high_water]
			if a0 >u a1 then
				mem64[arena + gt.GpuArena.high_water] = a0
			end
			// Fill pipe.code_buf (GpuBuffer)
			a0 = mem64[arena + gt.GpuArena.slab_gpu_va]
			a0 = a0 + tb
			mem64[pipe + gt.GpuBuffer.gpu_va] = a0
			a0 = mem64[arena + gt.GpuArena.slab_cpu_va]
			a0 = a0 + tb
			mem64[pipe + gt.GpuBuffer.cpu_va] = a0
			mem64[pipe + gt.GpuBuffer.size] = ta
			mem64[pipe + gt.GpuBuffer.offset] = tb
			a1 = gt.GPU_MEM_SHADER_CODE
			mem32[pipe + gt.GpuBuffer.flags] = a1
			// Copy shader machine code into GPU arena
			a1 = mem64[desc + gt.GpuShaderDesc.code_ptr]
			a2 := ta
			invoke mem.copy
			// Copy metadata into GpuPipeline[40..88)
			ta = mem64[desc + gt.GpuShaderDesc.code_bytes]
			mem64[pipe + gt.GpuPipeline.code_bytes] = ta
			ta = mem32[desc + gt.GpuShaderDesc.instr_units]
			mem32[pipe + gt.GpuPipeline.instr_units] = ta
			ta = mem32[desc + gt.GpuShaderDesc.full_regs]
			mem32[pipe + gt.GpuPipeline.full_regs] = ta
			ta = mem32[desc + gt.GpuShaderDesc.const_vec4s]
			mem32[pipe + gt.GpuPipeline.const_vec4s] = ta
			ta = mem32[desc + gt.GpuShaderDesc.buf_cbase]
			mem32[pipe + gt.GpuPipeline.buf_cbase] = ta
			ta = mem32[desc + gt.GpuShaderDesc.user_cbase]
			mem32[pipe + gt.GpuPipeline.user_cbase] = ta
			ta = mem32[desc + gt.GpuShaderDesc.branchstack]
			mem32[pipe + gt.GpuPipeline.branchstack] = ta
			ta = mem32[desc + gt.GpuShaderDesc.local_x]
			mem32[pipe + gt.GpuPipeline.local_x] = ta
			ta = mem32[desc + gt.GpuShaderDesc.local_y]
			mem32[pipe + gt.GpuPipeline.local_y] = ta
			ta = mem32[desc + gt.GpuShaderDesc.local_z]
			mem32[pipe + gt.GpuPipeline.local_z] = ta
			ta = mem32[desc + gt.GpuShaderDesc.num_bufs]
			mem32[pipe + gt.GpuPipeline.num_bufs] = ta
			rv = 0
			.pc_ret:
		end
		ret
	end

// cmd_begin(cb: *GpuCmdBuf, ib_buf: *GpuBuffer) -> i64
cmd_begin:
	do
		let cb @ abi.arg0, ib @ abi.arg1
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if cb == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if ib == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		ta = mem64[ib + gt.GpuBuffer.size]
		movi @tb, NV_DESC_SLOT_BYTES
		if ta <u tb then
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		ta = mem64[ib + gt.GpuBuffer.gpu_va]
		mem64[cb + gt.GpuCmdBuf.ib_gpu_va] = ta
		ta = mem64[ib + gt.GpuBuffer.cpu_va]
		mem64[cb + gt.GpuCmdBuf.ib_cpu_va] = ta
		ta = mem64[ib + gt.GpuBuffer.size]
		mem64[cb + gt.GpuCmdBuf.ib_cap_bytes] = ta
		ta = 0
		mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
		mem32[cb + gt.GpuCmdBuf.dispatch_count] = ta
		mem32[cb + gt.GpuCmdBuf.err] = ta
		// Extract propagated cls_compute from ib.flags[31:16] (0 if offline buffer without slab_alloc)
		ta = mem32[ib + gt.GpuBuffer.flags]
		ta = ta >> 16
		mem32[cb + gt.GpuCmdBuf.flags] = ta
		rv = 0
		ret
	end

// cmd_dispatch(cb: *GpuCmdBuf, disp: *GpuDispatch) -> i64
// Carves 1024B QMD+CB0 descriptor slot from top of ib_buf (256B aligned), packs QMD v3.0 & CB0,
// emits init_windows (on first dispatch) + SEND_PCAS_A + SEND_SIGNALING_PCAS2_B!
cmd_dispatch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pst: u8[24], qd: u8[96]), align 16
			let cb @ abi.s0, disp @ abi.s1, slot_off @ abi.s2, pipe @ abi.s3, cls @ abi.s4
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cd_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cd_ret
			end
			cb := a0
			disp := a1
			ta = mem32[cb + gt.GpuCmdBuf.err]
			if ta ~= 0 then
				rv = sext32(ta)
				goto .cd_ret
			end
			pipe = mem64[disp + gt.GpuDispatch.pipeline_ptr]
			if pipe == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cd_ret
			end

			// Carve 1024-byte QMD+CB0 slot from top of ib_buf (256B-aligned)
			ta = mem32[cb + gt.GpuCmdBuf.dispatch_count]
			ta = ta + 1
			ta = ta << 10 // (dispatch_count + 1) * 1024
			tb = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			tb = tb & 0xffffffffffffff00 // 256B align cap down
			if ta >u tb then
				ta = gt.GPU_ERR_OVERFLOW
				mem32[cb + gt.GpuCmdBuf.err] = ta
				rv = gt.GPU_ERR_OVERFLOW
				goto .cd_ret
			end
			slot_off := tb
			slot_off = slot_off - ta
			// Ensure pushbuffer cursor + 80 bytes does not collide with slot_off
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			ta = ta + 80
			if ta >u slot_off then
				ta = gt.GPU_ERR_OVERFLOW
				mem32[cb + gt.GpuCmdBuf.err] = ta
				rv = gt.GPU_ERR_OVERFLOW
				goto .cd_ret
			end

			// Resolve compute class from cb.flags[15:0] (device cls_compute), falling back to pipeline SM tag
			cls = mem32[cb + gt.GpuCmdBuf.flags]
			cls = cls & 0xffff
			if cls == 0 then
				ta = mem32[pipe + gt.GpuPipeline.branchstack]
				ta = ta >> 24
				if ta == nvr.SM_KEPLER_30 then
					movi @cls, nvr.CLS_KEPLER_COMPUTE_A
				elseif ta >=u 32 then
					if ta <=u 37 then
						movi @cls, nvr.CLS_KEPLER_COMPUTE_B
					elseif ta <=u 53 then
						movi @cls, nvr.CLS_MAXWELL_COMPUTE_B
					elseif ta <=u 62 then
						movi @cls, nvr.CLS_PASCAL_COMPUTE_B
					elseif ta <=u 75 then
						movi @cls, nvr.CLS_VOLTA_COMPUTE_A
					else
						movi @cls, nvr.CLS_AMPERE_COMPUTE_B
					end
				else
					movi @cls, nvr.CLS_AMPERE_COMPUTE_B
				end
			end

			// 1. Pack 512-byte CB0 at slot_off + 256
			a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			a0 = a0 + slot_off
			a0 = a0 + 256
			a1 := disp
			a1 = a1 + gt.GpuDispatch.buf_va
			a2 = mem32[pipe + gt.GpuPipeline.num_bufs]
			a3 := disp
			a3 = a3 + gt.GpuDispatch.uniforms
			a4 = mem32[disp + gt.GpuDispatch.num_uniforms]
			invoke nvcs.pack_cb0
			if rv ~= 0 then
				goto .cd_ret
			end

			// 2. Pack 256-byte QMD v3.0 at slot_off + 0
			addr_stack @a1, frame.qd
			ta = 0
			tb = 0
			while ta <u nvcs.ComputeDesc.SIZE do
				mem64[a1 + ta] = tb
				ta = ta + 8
			end
			ta = mem64[pipe + gt.GpuBuffer.gpu_va]
			mem64[a1 + nvcs.ComputeDesc.prog_va] = ta
			ta = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
			ta = ta + slot_off
			ta = ta + 256
			mem64[a1 + nvcs.ComputeDesc.cb0_va] = ta
			ta = mem32[disp + gt.GpuDispatch.grid_x]
			mem32[a1 + nvcs.ComputeDesc.grid_x] = ta
			ta = mem32[disp + gt.GpuDispatch.grid_y]
			mem32[a1 + nvcs.ComputeDesc.grid_y] = ta
			ta = mem32[disp + gt.GpuDispatch.grid_z]
			mem32[a1 + nvcs.ComputeDesc.grid_z] = ta
			ta = mem32[pipe + gt.GpuPipeline.local_x]
			mem32[a1 + nvcs.ComputeDesc.block_x] = ta
			ta = mem32[pipe + gt.GpuPipeline.local_y]
			mem32[a1 + nvcs.ComputeDesc.block_y] = ta
			ta = mem32[pipe + gt.GpuPipeline.local_z]
			mem32[a1 + nvcs.ComputeDesc.block_z] = ta
			ta = mem32[pipe + gt.GpuPipeline.full_regs]
			mem32[a1 + nvcs.ComputeDesc.reg_count] = ta
			// Extract used_barrier (bit 0) & shared_bytes (bits [23:8] << 4) from pipe.branchstack
			ta = mem32[pipe + gt.GpuPipeline.branchstack]
			tb := ta
			tb = tb & 1
			mem32[a1 + nvcs.ComputeDesc.barrier_count] = tb
			ta = ta >> 8
			ta = ta & 0xffff
			ta = ta << 4
			mem32[a1 + nvcs.ComputeDesc.shared_bytes] = ta
			ta = nvr.CB0_SIZE
			mem32[a1 + nvcs.ComputeDesc.cb0_bytes] = ta
			// Derive QMD version dynamically from compute class
			movi @tb, nvr.CLS_KEPLER_COMPUTE_A
			if cls == tb then
				ta = nvr.QMD_VER_06
			else
				movi @tb, nvr.CLS_PASCAL_COMPUTE_A
				if cls <u tb then
					ta = nvr.QMD_VER_17
				else
					movi @tb, nvr.CLS_VOLTA_COMPUTE_A
					if cls <u tb then
						ta = nvr.QMD_VER_21
					else
						movi @tb, nvr.CLS_AMPERE_COMPUTE_A
						if cls <u tb then
							ta = nvr.QMD_VER_22
						else
							ta = nvr.QMD_VER_30
						end
					end
				end
			end
			mem32[a1 + nvcs.ComputeDesc.qmd_ver] = ta
			ta = nvcs.QMD_FLAG_INV_CACHES
			mem32[a1 + nvcs.ComputeDesc.flags] = ta
			a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			a0 = a0 + slot_off
			invoke nvcs.pack_qmd
			if rv ~= 0 then
				goto .cd_ret
			end

			// 3. Emit compute pushbuffer methods into [cursor_bytes .. slot_off)
			addr_stack @a0, frame.pst
			a1 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			a1 = a1 + ta
			a2 := slot_off
			a2 = a2 - ta
			invoke nvcmd.init
			if rv ~= 0 then
				goto .cd_ret
			end
			// First compute command emits SET_OBJECT + shared/local windows (tracked in cb.flags bit 31)
			ta = mem32[cb + gt.GpuCmdBuf.flags]
			movi @tb, 0x80000000
			tb = tb & ta
			if tb == 0 then
				addr_stack @a0, frame.pst
				a1 = nvr.Subchannel.COMPUTE
				a2 := cls
				invoke nvcs.emit_init_windows
				if rv ~= 0 then
					goto .cd_ret
				end
				ta = mem32[cb + gt.GpuCmdBuf.flags]
				movi @tb, 0x80000000
				ta = ta | tb
				mem32[cb + gt.GpuCmdBuf.flags] = ta
			end
			// Pre-Volta (< 0xc3c0): emit SET_PROGRAM_REGION_A/B = (prog_va >> 32, 0) per dispatch
			movi @tb, nvr.CLS_VOLTA_COMPUTE_A
			if cls <u tb then
				addr_stack @a0, frame.pst
				a1 = nvr.Subchannel.COMPUTE
				a2 = mem64[pipe + gt.GpuBuffer.gpu_va]
				invoke nvcs.emit_program_region
				if rv ~= 0 then
					goto .cd_ret
				end
			end
			addr_stack @a0, frame.pst
			a1 = nvr.Subchannel.COMPUTE
			a2 := cls
			a3 = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
			a3 = a3 + slot_off
			invoke nvcs.emit_dispatch
			if rv ~= 0 then
				goto .cd_ret
			end
			// Advance cursor_bytes & dispatch_count
			addr_stack @a0, frame.pst
			invoke nvcmd.bytes_used
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			ta = ta + rv
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			ta = mem32[cb + gt.GpuCmdBuf.dispatch_count]
			ta = ta + 1
			mem32[cb + gt.GpuCmdBuf.dispatch_count] = ta
			rv = 0
			.cd_ret:
		end
		ret
	end

// _cmd_open_stream(cb, pst) -> 0 ok / <0 sticky err
// Checks sticky cb.err, caps stream below carved QMD/CB0 slots, and initializes COMPUTE subchannel if needed.
_cmd_open_stream:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			let cb @ abi.s0, pst @ abi.s1
			cb := a0
			pst := a1
			ta = mem32[cb + gt.GpuCmdBuf.err]
			if ta ~= 0 then
				rv = sext32(ta)
				goto .cos_ret
			end
			// Limit = (ib_cap_bytes & ~0xff) - (dispatch_count << 10)
			tb = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			tb = tb & 0xffffffffffffff00
			ta = mem32[cb + gt.GpuCmdBuf.dispatch_count]
			ta = ta << 10
			if ta >=u tb then
				ta = gt.GPU_ERR_OVERFLOW
				mem32[cb + gt.GpuCmdBuf.err] = ta
				rv = gt.GPU_ERR_OVERFLOW
				goto .cos_ret
			end
			tb = tb - ta
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			if ta >=u tb then
				ta = gt.GPU_ERR_OVERFLOW
				mem32[cb + gt.GpuCmdBuf.err] = ta
				rv = gt.GPU_ERR_OVERFLOW
				goto .cos_ret
			end
			a0 := pst
			a1 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			a1 = a1 + ta
			a2 := tb
			a2 = a2 - ta
			invoke nvcmd.init
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cos_ret
			end
			// Bind COMPUTE subchannel on first compute command if not yet bound
			ta = mem32[cb + gt.GpuCmdBuf.flags]
			movi @tb, 0x80000000
			tb = tb & ta
			if tb == 0 then
				a2 := ta
				a2 = a2 & 0xffff
				if a2 == 0 then
					movi @a2, nvr.CLS_AMPERE_COMPUTE_B
				end
				a0 := pst
				a1 = nvr.Subchannel.COMPUTE
				invoke nvcs.emit_init_windows
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cos_ret
				end
				ta = mem32[cb + gt.GpuCmdBuf.flags]
				movi @tb, 0x80000000
				ta = ta | tb
				mem32[cb + gt.GpuCmdBuf.flags] = ta
			end
			rv = 0
			.cos_ret:
		end
		ret
	end

cmd_barrier:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, abi.s0, locals(pst: u8[24]), align 16
			let cb @ abi.s0
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cb_ret
			end
			cb := a0
			addr_stack @a1, frame.pst
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .cb_ret
			end
			addr_stack @a0, frame.pst
			a1 = nvr.Subchannel.COMPUTE
			invoke nvcs.emit_barrier
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cb_ret
			end
			addr_stack @a0, frame.pst
			invoke nvcmd.bytes_used
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			ta = ta + rv
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = 0
			.cb_ret:
		end
		ret
	end

cmd_write32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pst: u8[24]), align 16
			let cb @ abi.s0, va @ abi.s1, val @ abi.s2
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cw32_ret
			end
			cb := a0
			va := a1
			val := a2
			addr_stack @a1, frame.pst
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .cw32_ret
			end
			addr_stack @a0, frame.pst
			a1 = nvr.Subchannel.COMPUTE
			a2 := va
			a3 := val
			invoke nvcs.emit_write32
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cw32_ret
			end
			addr_stack @a0, frame.pst
			invoke nvcmd.bytes_used
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			ta = ta + rv
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = 0
			.cw32_ret:
		end
		ret
	end

cmd_write64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pst: u8[24]), align 16
			let cb @ abi.s0, va @ abi.s1, val @ abi.s2
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cw64_ret
			end
			cb := a0
			va := a1
			val := a2
			addr_stack @a1, frame.pst
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .cw64_ret
			end
			addr_stack @a0, frame.pst
			a1 = nvr.Subchannel.COMPUTE
			a2 = mem32[cb + gt.GpuCmdBuf.flags]
			a2 = a2 & 0xffff
			if a2 == 0 then
				movi @a2, nvr.CLS_AMPERE_COMPUTE_B
			end
			a3 := va
			a4 := val
			invoke nvcs.emit_write64
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cw64_ret
			end
			addr_stack @a0, frame.pst
			invoke nvcmd.bytes_used
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			ta = ta + rv
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = 0
			.cw64_ret:
		end
		ret
	end

cmd_timestamp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, locals(pst: u8[24]), align 16
			let cb @ abi.s0, va @ abi.s1
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ct_ret
			end
			cb := a0
			va := a1
			addr_stack @a1, frame.pst
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .ct_ret
			end
			addr_stack @a0, frame.pst
			a1 = nvr.Subchannel.COMPUTE
			a2 := va
			invoke nvcs.emit_timestamp
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .ct_ret
			end
			addr_stack @a0, frame.pst
			invoke nvcmd.bytes_used
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			ta = ta + rv
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = 0
			.ct_ret:
		end
		ret
	end

cmd_end:
	do
		let cb @ abi.arg0, ta @ abi.t0, rv @ abi.ret0
		if cb == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		ta = mem32[cb + gt.GpuCmdBuf.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		rv = 0
		ret
	end

// submit(dev: *GpuDevice, cb: *GpuCmdBuf, out_fence: *GpuFence) -> i64
submit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ex: u8[40], push: u8[16], sig: u8[16]), align 16
			let dev @ abi.s0, cb @ abi.s1, outf @ abi.s2
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sub_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sub_ret
			end
			dev := a0
			cb := a1
			outf := a2
			ta = mem32[cb + gt.GpuCmdBuf.err]
			if ta ~= 0 then
				rv = sext32(ta)
				goto .sub_ret
			end

			// Increment timeline fence value
			ta = mem64[dev + GpuDevice.fence_seq]
			ta = ta + 1
			mem64[dev + GpuDevice.fence_seq] = ta

			// Fill drm_nouveau_exec_push (16 B)
			addr_stack @a2, frame.push
			tb = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
			mem64[a2 + drm.DrmNouveauExecPush.va] = tb
			tb = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			mem32[a2 + drm.DrmNouveauExecPush.va_len] = tb
			tb = 0
			mem32[a2 + drm.DrmNouveauExecPush.flags] = tb

			// Fill drm_nouveau_sync signal entry (16 B)
			addr_stack @tb, frame.sig
			a0 = drm.DRM_NOUVEAU_SYNC_TIMELINE_SYNCOBJ
			mem32[tb + drm.DrmNouveauSync.flags] = a0
			a0 = mem32[dev + GpuDevice.syncobj]
			mem32[tb + drm.DrmNouveauSync.handle] = a0
			mem64[tb + drm.DrmNouveauSync.timeline_value] = ta

			// Fill drm_nouveau_exec (40 B)
			addr_stack @a0, frame.ex
			a1 = mem32[dev + GpuDevice.channel]
			mem32[a0 + drm.DrmNouveauExec.channel] = a1
			a1 = 1
			mem32[a0 + drm.DrmNouveauExec.push_count] = a1
			mem32[a0 + drm.DrmNouveauExec.sig_count] = a1
			a1 = 0
			mem32[a0 + drm.DrmNouveauExec.wait_count] = a1
			mem64[a0 + drm.DrmNouveauExec.wait_ptr] = a1
			mem64[a0 + drm.DrmNouveauExec.sig_ptr] = tb
			mem64[a0 + drm.DrmNouveauExec.push_ptr] = a2

			a2 := a0
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_NOUVEAU_EXEC
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .sub_ret
			end

			if outf ~= 0 then
				ta = mem64[dev + GpuDevice.fence_seq]
				mem64[outf + gt.GpuFence.value] = ta
				ta = 0
				mem64[outf + gt.GpuFence.fence_cpu_va] = ta
				ta = mem32[dev + GpuDevice.syncobj]
				mem32[outf + gt.GpuFence.sync_obj] = ta
				ta = gt.GPU_BACKEND_NVIDIA_DRM
				mem32[outf + gt.GpuFence.backend_tag] = ta
			end
			rv = 0
			.sub_ret:
		end
		ret
	end

// wait(dev, fence, timeout_ns) -> 0 or GPU_ERR_TIMEOUT / GPU_ERR_IO / GPU_ERR_LOST
wait:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, abi.s0, locals(tw: u8[48], hdl: u8[8], pt: u8[8], ex: u8[40]), align 16
			let dev @ abi.s0
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .w_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .w_ret
			end
			dev := a0
			addr_stack @ta, frame.hdl
			a0 = mem32[a1 + gt.GpuFence.sync_obj]
			mem32[ta] = a0
			addr_stack @a0, frame.pt
			a1 = mem64[a1 + gt.GpuFence.value]
			mem64[a0] = a1

			addr_stack @a1, frame.tw
			mem64[a1 + drm.DrmSyncobjTimelineWait.handles] = ta
			mem64[a1 + drm.DrmSyncobjTimelineWait.points] = a0
			mem64[a1 + drm.DrmSyncobjTimelineWait.timeout_nsec] = a2
			ta = 1
			mem32[a1 + drm.DrmSyncobjTimelineWait.count_handles] = ta
			ta = drm.DRM_SYNCOBJ_WAIT_FLAGS_WAIT_FOR_SUBMIT
			mem32[a1 + drm.DrmSyncobjTimelineWait.flags] = ta
			ta = 0
			mem32[a1 + drm.DrmSyncobjTimelineWait.first_signaled] = ta
			mem32[a1 + drm.DrmSyncobjTimelineWait.pad] = ta
			mem64[a1 + drm.DrmSyncobjTimelineWait.deadline_nsec] = ta

			a2 := a1
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				movi @ta, -LINUX_ETIME
				if rv == ta then
					rv = gt.GPU_ERR_TIMEOUT
				else
					rv = gt.GPU_ERR_IO
				end
				goto .w_ret
			end
			// Empty EXEC (push_count=0) surfaces any async Nouveau channel fault (-EIO)
			addr_stack @a2, frame.ex
			ta = 0
			mem64[a2] = ta
			mem64[a2 + 8] = ta
			mem64[a2 + 16] = ta
			mem64[a2 + 24] = ta
			mem64[a2 + 32] = ta
			ta = mem32[dev + GpuDevice.channel]
			mem32[a2 + drm.DrmNouveauExec.channel] = ta
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_NOUVEAU_EXEC
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_LOST
				goto .w_ret
			end
			rv = 0
			.w_ret:
		end
		ret
	end

// poll(dev, fence) -> 1 if signaled, 0 if pending, < 0 on error
poll:
	do
		let a2 @ abi.arg2, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, align 16
			a2 = 0
			invoke wait
			if rv == 0 then
				rv = 1
			else
				movi @ta, gt.GPU_ERR_TIMEOUT
				if rv == ta then
					rv = 0
				end
			end
		end
		ret
	end

// fill_ops(ops: *GpuBackendOps) -> 0 or GPU_ERR_INVALID
fill_ops:
	do
		let ops @ abi.arg0, ta @ abi.t0, rv @ abi.ret0
		if ops == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		addr.near @ta, dev_open
		mem64[ops + gt.GpuBackendOps.fn_dev_open] = ta
		addr.near @ta, dev_close
		mem64[ops + gt.GpuBackendOps.fn_dev_close] = ta
		addr.near @ta, slab_alloc
		mem64[ops + gt.GpuBackendOps.fn_slab_alloc] = ta
		addr.near @ta, slab_free
		mem64[ops + gt.GpuBackendOps.fn_slab_free] = ta
		addr.near @ta, slab_sync_host
		mem64[ops + gt.GpuBackendOps.fn_slab_sync_host] = ta
		addr.near @ta, pipeline_create
		mem64[ops + gt.GpuBackendOps.fn_pipeline_create] = ta
		addr.near @ta, cmd_begin
		mem64[ops + gt.GpuBackendOps.fn_cmd_begin] = ta
		addr.near @ta, cmd_dispatch
		mem64[ops + gt.GpuBackendOps.fn_cmd_dispatch] = ta
		addr.near @ta, cmd_barrier
		mem64[ops + gt.GpuBackendOps.fn_cmd_barrier] = ta
		addr.near @ta, cmd_write32
		mem64[ops + gt.GpuBackendOps.fn_cmd_write32] = ta
		addr.near @ta, cmd_write64
		mem64[ops + gt.GpuBackendOps.fn_cmd_write64] = ta
		addr.near @ta, cmd_timestamp
		mem64[ops + gt.GpuBackendOps.fn_cmd_timestamp] = ta
		addr.near @ta, cmd_end
		mem64[ops + gt.GpuBackendOps.fn_cmd_end] = ta
		addr.near @ta, submit
		mem64[ops + gt.GpuBackendOps.fn_submit] = ta
		addr.near @ta, wait
		mem64[ops + gt.GpuBackendOps.fn_wait] = ta
		addr.near @ta, poll
		mem64[ops + gt.GpuBackendOps.fn_poll] = ta
		rv = 0
		ret
	end

end

// ============================================================================
// Graphics Region: TIC + TSC Descriptor Helper (64B slot = 32B TIC + 32B TSC)
// ============================================================================

region gfx, align=16

// tex_write_desc(out_slot64, tex: *GpuTexDesc) -> i64
tex_write_desc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			let out @ abi.s0, td @ abi.s1
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .twd_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .twd_ret
			end
			out := a0
			td := a1
			// Pack 32B TIC at out+0
			a0 := out
			a1 = mem64[td + gt.GpuTexDesc.gpu_va]
			a2 = mem32[td + gt.GpuTexDesc.width]
			a3 = mem32[td + gt.GpuTexDesc.height]
			a4 = mem32[td + gt.GpuTexDesc.pitch]
			invoke nvgfx.pack_tic_2d_pitch
			if rv ~= 0 then
				goto .twd_ret
			end
			// Pack 32B TSC at out+32
			a0 := out
			a0 = a0 + 32
			a1 = mem32[td + gt.GpuTexDesc.filter]
			a2 = mem32[td + gt.GpuTexDesc.wrap]
			invoke nvgfx.pack_tsc_2d
			.twd_ret:
		end
		ret
	end

// tex_write_desc_kepler(out_slot64, tex: *GpuTexDesc) -> i64
// Packs Kepler TIC v1 (NVA097_TEXHEADV2) + TSC (64B slot).
tex_write_desc_kepler:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			let out @ abi.s0, td @ abi.s1
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .twdk_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .twdk_ret
			end
			out := a0
			td := a1
			a0 := out
			a1 = mem64[td + gt.GpuTexDesc.gpu_va]
			a2 = mem32[td + gt.GpuTexDesc.width]
			a3 = mem32[td + gt.GpuTexDesc.height]
			a4 = mem32[td + gt.GpuTexDesc.pitch]
			invoke nvgfx.pack_tic_2d_pitch_kepler
			if rv ~= 0 then
				goto .twdk_ret
			end
			a0 := out
			a0 = a0 + 32
			a1 = mem32[td + gt.GpuTexDesc.filter]
			a2 = mem32[td + gt.GpuTexDesc.wrap]
			invoke nvgfx.pack_tsc_2d
			.twdk_ret:
		end
		ret
	end

end
