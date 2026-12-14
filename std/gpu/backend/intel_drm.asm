// std/gpu/backend/intel_drm.asm — Layer 2: Unified Zero-Cost Intel GPU Backend (Linux DRM i915 + Xe)
// Dependencies: Layer 0 (abi/linux, abi/drm, gpu/types, gpu/intel/mi_regs),
//               Layer 1 (mem, gpu/intel/cmd, gpu/intel/compute, gpu/intel/gfx).
// Zero libc, zero libdrm, zero hidden heap allocations, 0 bytes emitted on import.
// Supports Gen8 (BDW), Gen9 (SKL..CML), Gen11 (ICL..JSL), Gen12.0 (TGL..RPL/DG1),
// Gen12.5/12.7 (DG2/MTL/ARL), Xe2 (LNL/BMG), and Xe3 (PTL/WCL/NVL-U).
// Portable dual-arch (sysv_x64 & aapcs64), pin-safe, contract-verified.

module_version 1, 0, 0

import "../../abi/linux.asm" as sys
import "../../abi/drm.asm" as drm
import "../../mem.asm" as mem
import "../types.asm" as gt
import "../intel/mi_regs.asm" as mi
import "../intel/cmd.asm" as icmd
import "../intel/compute.asm" as ics
import "../intel/gfx.asm" as igfx

DRV_NONE           = 0
DRV_I915           = 1
DRV_XE             = 2
INTEL_VENDOR_ID    = 0x8086
INTEL_VA_BASE      = 0x10000000
INTEL_VA_LIMIT     = 0x0001000000000000 // 48-bit full PPGTT
INTEL_SHADER_ALIGN = 64
I915_MAX_BOS       = 32
LINUX_ETIME        = 62

// Caller-owned unified Intel GPU device state (800 bytes; zero hidden heap allocations)
struct GpuDevice
	fd:                i64              // +0   DRM render node fd (-1 if closed)
	driver_kind:       u32              // +8   DRV_NONE / DRV_I915 / DRV_XE
	gen:               u32              // +12  mi.IntelGen.* (80..300)
	device_id:         u32              // +16  PCI device ID
	open_flags:        u32              // +20  1 if open, 0 if closed
	has_vram:          u32              // +24  1 if discrete VRAM (DG1/DG2/BMG)
	has_llc:           u32              // +28  1 if LLC coherent
	pat_index:         u32              // +32  Xe coherent VM_BIND PAT index
	mocs_wb:           u32              // +36  platform WB MOCS index
	sysmem_region_bit: u32              // +40  Xe sysmem placement bitmask
	vram_region_bit:   u32              // +44  Xe VRAM placement bitmask (0 if none)
	min_align:         u32              // +48  minimum BO/VA alignment (>= 4096)
	i915_ctx_id:       u32              // +52  i915 GEM context ID
	xe_vm_id:          u32              // +56  Xe VM handle
	xe_compute_q:      u32              // +60  Xe compute exec_queue handle
	xe_render_q:       u32              // +64  Xe render/3D exec_queue handle
	xe_bind_syncobj:   u32              // +68  Xe VM_BIND syncobj handle
	va_base:           u64              // +72  lowest usable GPU VA
	va_cursor:         u64              // +80  bump GPU VA cursor (64 KiB aligned)
	va_limit:          u64              // +88  PPGTT VA ceiling
	fence_seq:         u64              // +96  monotonic fence sequence
	i915_bo_count:     u32              // +104 active i915 softpin BO count (0..32)
	xe_exec_syncobj:   u32              // +108 Xe device-owned timeline exec syncobj handle
	i915_bo_handles:   u32[32]          // +112..239 (128 B)
	i915_bo_vas:       u64[32]          // +240..495 (256 B)
	i915_bo_sizes:     u64[32]          // +496..751 (256 B)
	info:              gt.GpuDeviceInfo // +752..799 (48 B)
end
assert GpuDevice.SIZE == 800
assert GpuDevice.va_base == 72
assert GpuDevice.xe_exec_syncobj == 108
assert GpuDevice.i915_bo_handles == 112
assert GpuDevice.i915_bo_vas == 240
assert GpuDevice.i915_bo_sizes == 496
assert GpuDevice.info == 752

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function classify_pci_id(pci_id: u32, out_has_vram: *u32, out_has_llc: *u32): i64
contract classify_pci_id
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function va_bump(dev: *GpuDevice, bytes: u64): u64
contract va_bump
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _xe_query
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end

contract _open_xe
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 2560
	stack_net 0
end

contract _open_i915
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 192
	stack_net 0
end

// hydro: function device_open_path(dev: *GpuDevice, path_cstr: *const u8): i64
contract device_open_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 2752
	stack_net 0
end

// hydro: function device_open(dev: *GpuDevice): i64
contract device_open
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 2816
	stack_net 0
end

// hydro: function device_close(dev: *GpuDevice): i64
contract device_close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end

// hydro: function bo_alloc(dev: *GpuDevice, bytes: u64, flags: u32, out_slab: *u8): i64
contract bo_alloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 512
	stack_net 0
end

// hydro: function bo_free(dev: *GpuDevice, slab: *u8): i64
contract bo_free
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 384
	stack_net 0
end

// hydro: function slab_sync_host(dev: *GpuDevice, slab: *u8, offset: u64, len: u64): i64
contract slab_sync_host
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  flags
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

// hydro: function cmd_begin(cb: *u8, ib_buf: *const u8): i64
contract cmd_begin
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _cmd_open_stream
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmd_end(cb: *u8): i64
contract cmd_end
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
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

// hydro: function cmd_dispatch(cb: *u8, disp: *const u8): i64
contract cmd_dispatch
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function cmd_barrier(cb: *u8, scope: u32): i64
contract cmd_barrier
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function cmd_write32(cb: *u8, dst_va: u64, value: u32): i64
contract cmd_write32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function cmd_write64(cb: *u8, dst_va: u64, value: u64): i64
contract cmd_write64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function cmd_timestamp(cb: *u8, dst_va: u64): i64
contract cmd_timestamp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function submit_queue(dev: *GpuDevice, cb: *u8, queue_id: u32, shared_bo: u32, out_fence: *u8): i64
contract submit_queue
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 2176
	stack_net 0
end

// hydro: function submit(dev: *GpuDevice, cb: *u8, out_fence: *u8): i64
contract submit
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 2176
	stack_net 0
end

// hydro: function wait(dev: *GpuDevice, fence: *const u8, timeout_ns: i64): i64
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
	stack_max 320
	stack_net 0
end

// hydro: function dispatch_sync(dev: *GpuDevice, cb: *u8, out_fence: *u8): i64
contract dispatch_sync
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 2304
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

// hydro: function tex_write_desc(out_slot64: *u8, tex: *const u8): i64
contract tex_write_desc
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function cmd_begin_pass(cb: *u8, pass: *const u8): i64
contract cmd_begin_pass
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function cmd_end_pass(cb: *u8): i64
contract cmd_end_pass
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Zero-Byte Canonical Aliases (Unified std/gpu/backend Parity)
// ============================================================================

alias dev_open      = device_open
alias dev_open_path = device_open_path
alias dev_close     = device_close
alias slab_alloc    = bo_alloc
alias slab_free     = bo_free
alias wait_fence    = wait
alias poll_fence    = poll

// ============================================================================
// Core Region: PCI ID Table, VA Allocator, Dual i915/Xe DRM Lifecycle & BOs
// ============================================================================

region core, align=16

// Pure table-driven PCI ID classifier (exact Mesa iris_pci_ids.h ranges).
// Table entry (8B): hword lo, hi, gen, flags (bit0 = has_vram, bit1 = has_llc).
// Returns mi.IntelGen.* (80..300) or GPU_ERR_UNSUPPORTED (-8).
classify_pci_id:
	do
		let id @ abi.arg0, ov @ abi.arg1, ol @ abi.arg2, tbl @ abi.arg3, cnt @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		movi @ta, 0xffffffff
		id = id & ta
		addr.near @tbl, _pci_id_table
		cnt = 27
		while cnt >u 0 do
			ta = mem16[tbl]
			if id >=u ta then
				tb = mem16[tbl + 2]
				if id <=u tb then
					rv = mem16[tbl + 4]
					ta = mem16[tbl + 6]
					tb := ta
					tb = tb & 1
					if ov ~= 0 then
						mem32[ov] = tb
					end
					ta = ta >> 1
					ta = ta & 1
					if ol ~= 0 then
						mem32[ol] = ta
					end
					ret
				end
			end
			tbl = tbl + 8
			cnt = cnt - 1
		end
		rv = gt.GPU_ERR_UNSUPPORTED
		ret
	end

// 27 entries x 8B: (lo, hi, gen, flags: bit0=vram, bit1=llc)
_pci_id_table:
	// Gen8 Broadwell (vram=0, llc=1)
	word 0x1602, 0x162e, mi.IntelGen.GEN8, 2
	// Gen9 SKL/KBL/CFL/CML (vram=0, llc=1)
	word 0x1902, 0x193d, mi.IntelGen.GEN9, 2
	word 0x5902, 0x593b, mi.IntelGen.GEN9, 2
	word 0x87c0, 0x87c0, mi.IntelGen.GEN9, 2
	word 0x87ca, 0x87ca, mi.IntelGen.GEN9, 2
	word 0x3e90, 0x3ea9, mi.IntelGen.GEN9, 2
	word 0x9b21, 0x9bf6, mi.IntelGen.GEN9, 2
	// Gen9 BXT/GLK Atom (vram=0, llc=0)
	word 0x0a84, 0x0a84, mi.IntelGen.GEN9, 0
	word 0x1a84, 0x1a85, mi.IntelGen.GEN9, 0
	word 0x5a84, 0x5a85, mi.IntelGen.GEN9, 0
	word 0x3184, 0x3185, mi.IntelGen.GEN9, 0
	// Gen11 ICL (vram=0, llc=1) & EHL/JSL (vram=0, llc=0)
	word 0x8a50, 0x8a71, mi.IntelGen.GEN11, 2
	word 0x4541, 0x4571, mi.IntelGen.GEN11, 0
	word 0x4e51, 0x4e71, mi.IntelGen.GEN11, 0
	// Gen12.0 TGL/RKL/ADL/RPL (vram=0, llc=1) & DG1 (vram=1, llc=0)
	word 0x9a40, 0x9af8, mi.IntelGen.GEN12, 2
	word 0x4c8a, 0x4c9a, mi.IntelGen.GEN12, 2
	word 0x4626, 0x46d4, mi.IntelGen.GEN12, 2
	word 0xa720, 0xa7ad, mi.IntelGen.GEN12, 2
	word 0x4905, 0x4909, mi.IntelGen.GEN12, 1
	// Gen12.5 DG2 Arc Alchemist / ATS-M (vram=1, llc=0)
	word 0x5690, 0x56c2, mi.IntelGen.GEN125, 1
	// Gen12.7 MTL / ARL (vram=0, llc=1)
	word 0x7d40, 0x7dd5, mi.IntelGen.GEN127, 2
	word 0xb640, 0xb640, mi.IntelGen.GEN127, 2
	// Xe2 LNL (vram=0, llc=1) & BMG Arc Battlemage (vram=1, llc=0)
	word 0x6420, 0x64b0, mi.IntelGen.XE2, 2
	word 0xe202, 0xe223, mi.IntelGen.XE2, 1
	// Xe3 PTL / WCL / NVL-U (vram=0, llc=1)
	word 0xb080, 0xb0b0, mi.IntelGen.XE3, 2
	word 0xfd80, 0xfd81, mi.IntelGen.XE3, 2
	word 0xd740, 0xd745, mi.IntelGen.XE3, 2

	// GPU VA bump allocator aligned to max(64 KiB, dev.min_align) and guarded against va_limit.
va_bump:
	do
		let dev @ abi.arg0, bytes @ abi.arg1, lim @ abi.arg2, aln @ abi.arg3
		let cur @ abi.t0, tmp @ abi.t1, rv @ abi.ret0
		if dev == 0 then
			rv = 0
			ret
		end
		lim = mem64[dev + GpuDevice.va_limit]
		if lim == 0 then
			movi @lim, INTEL_VA_LIMIT
		end
		aln = mem32[dev + GpuDevice.min_align]
		movi @tmp, 0x10000
		if aln <u tmp then
			aln := tmp
		end
		if bytes == 0 then
			bytes := aln
		else
			tmp := aln
			tmp = tmp - 1
			cur = -1
			cur = cur ^ tmp
			if bytes >u cur then
				rv = 0
				ret
			end
			bytes = bytes + tmp
			bytes = bytes & cur
		end
		cur = mem64[dev + GpuDevice.va_cursor]
		if cur == 0 then
			movi @cur, INTEL_VA_BASE
		end
		if cur >=u lim then
			rv = 0
			ret
		end
		tmp := lim
		tmp = tmp - cur
		if bytes >u tmp then
			rv = 0
			ret
		end
		tmp := cur
		cur = cur + bytes
		mem64[dev + GpuDevice.va_cursor] = cur
		rv := tmp
		ret
	end

// Two-pass DRM_IOCTL_XE_DEVICE_QUERY helper (query size with data=0, validate <= buf_cap, fetch).
_xe_query:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let fd @ abi.s0, qid @ abi.s1, buf @ abi.s2, cap @ abi.s3
		let ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(dq: drm.DrmXeDeviceQuery), align 16
			fd := a0
			qid := a1
			buf := a2
			cap := a3
			addr_stack @a0, frame.dq
			a1 = drm.DrmXeDeviceQuery.SIZE
			invoke mem.zero
			mem32[stack + frame.dq + drm.DrmXeDeviceQuery.query] = qid
			a0 := fd
			movi @a1, drm.DRM_IOCTL_XE_DEVICE_QUERY
			addr_stack @a2, frame.dq
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .xq_ret
			end
			ta = mem32[stack + frame.dq + drm.DrmXeDeviceQuery.size]
			if ta == 0 then
				rv = gt.GPU_ERR_IO
				goto .xq_ret
			end
			if ta >u cap then
				rv = gt.GPU_ERR_OVERFLOW
				goto .xq_ret
			end
			a0 := buf
			a1 := ta
			invoke mem.zero
			mem64[stack + frame.dq + drm.DrmXeDeviceQuery.data] = buf
			a0 := fd
			movi @a1, drm.DRM_IOCTL_XE_DEVICE_QUERY
			addr_stack @a2, frame.dq
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .xq_ret
			end
			rv = gt.GPU_OK
			.xq_ret:
		end
		ret
	end

// Internal Xe KMD device initialization (dev.fd already open & verified as "xe").
_open_xe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, fd @ abi.s1, idx @ abi.s2, cnt @ abi.s3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(vmc: drm.DrmXeVmCreate, eqc: drm.DrmXeExecQueueCreate, c_eci: drm.DrmXeEngineClassInstance, r_eci: drm.DrmXeEngineClassInstance, so: drm.DrmSyncobjCreate, qbuf: u8[2048]), align 16
			dev := a0
			fd = mem64[dev + GpuDevice.fd]
			ta = DRV_XE
			mem32[dev + GpuDevice.driver_kind] = ta
			ta = 4096
			mem32[dev + GpuDevice.min_align] = ta
			ta = 1
			mem32[dev + GpuDevice.sysmem_region_bit] = ta
			ta = 0
			mem32[dev + GpuDevice.vram_region_bit] = ta
			movi @ta, INTEL_VA_LIMIT
			mem64[dev + GpuDevice.va_limit] = ta

			// 1. Query CONFIG (PCI device_id, HAS_VRAM, MIN_ALIGNMENT, VA_BITS)
			a0 := fd
			a1 = drm.XeDeviceQuery.CONFIG
			addr_stack @a2, frame.qbuf
			movi @a3, 2048
			invoke _xe_query
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .ox_ret
			end
			ta = mem32[stack + frame.qbuf + drm.DrmXeQueryConfig.num_params]
			if ta >u drm.XeConfigParam.REV_AND_DEVICE_ID then
				tb = mem64[stack + frame.qbuf + 8]
				tb = tb & 0xffff
				mem32[dev + GpuDevice.device_id] = tb
			end
			if ta >u drm.XeConfigParam.FLAGS then
				tb = mem64[stack + frame.qbuf + 16]
				tb = tb & drm.XE_QUERY_CONFIG_FLAG_HAS_VRAM
				if tb ~= 0 then
					tb = 1
					mem32[dev + GpuDevice.has_vram] = tb
				end
			end
			if ta >u drm.XeConfigParam.MIN_ALIGNMENT then
				tb = mem64[stack + frame.qbuf + 24]
				movi @a0, 4096
				if tb >=u a0 then
					mem32[dev + GpuDevice.min_align] = tb
				end
			end
			if ta >u drm.XeConfigParam.VA_BITS then
				tb = mem64[stack + frame.qbuf + 32]
				if tb >=u 32 then
					if tb <=u 57 then
						a0 = 1
						while tb >u 0 do
							a0 = a0 << 1
							tb = tb - 1
						end
						mem64[dev + GpuDevice.va_limit] = a0
					end
				end
			end

			// Classify PCI ID first (GT_LIST ip_ver_major fallback if unknown)
			a0 = mem32[dev + GpuDevice.device_id]
			a1 := dev
			a1 = a1 + GpuDevice.has_vram
			a2 := dev
			a2 = a2 + GpuDevice.has_llc
			invoke classify_pci_id
			if rv >s 0 then
				mem32[dev + GpuDevice.gen] = rv
			end

			// 2. Query GT_LIST (scan for XE_GT_TYPE_MAIN: reference_clock + ip_ver_major/minor fallback)
			a0 := fd
			a1 = drm.XeDeviceQuery.GT_LIST
			addr_stack @a2, frame.qbuf
			movi @a3, 2048
			invoke _xe_query
			if rv >=s 0 then
				cnt = mem32[stack + frame.qbuf + drm.DrmXeQueryGtList.num_gt]
				if cnt >u 21 then
					cnt = 21
				end
				if cnt >u 0 then
					addr_stack @a1, frame.qbuf
					a1 = a1 + 8
					a0 := a1
					idx = 0
					while idx <u cnt do
						ta = mem16[a1 + drm.DrmXeGt.type]
						if ta == drm.XE_GT_TYPE_MAIN then
							a0 := a1
							break
						end
						a1 = a1 + drm.DrmXeGt.SIZE
						idx = idx + 1
					end
					ta = mem32[a0 + drm.DrmXeGt.reference_clock]
					mem64[dev + GpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz] = ta
					ta = mem32[dev + GpuDevice.gen]
					if ta == 0 then
						ta = mem16[a0 + drm.DrmXeGt.ip_ver_major]
						tb = mem16[a0 + drm.DrmXeGt.ip_ver_minor]
						if ta >=u 30 then
							ta = mi.IntelGen.XE3
						elseif ta >=u 20 then
							ta = mi.IntelGen.XE2
						elseif ta == 12 then
							if tb >=u 70 then
								ta = mi.IntelGen.GEN127
							elseif tb >=u 50 then
								ta = mi.IntelGen.GEN125
							else
								ta = mi.IntelGen.GEN12
							end
						else
							ta = 0
						end
						mem32[dev + GpuDevice.gen] = ta
					end
				end
			end
			ta = mem32[dev + GpuDevice.gen]
			if ta == 0 then
				rv = gt.GPU_ERR_UNSUPPORTED
				goto .ox_ret
			end

			// 3. Query MEM_REGIONS (sysmem_region_bit, vram_region_bit, min_align, vram_bytes)
			a0 := fd
			a1 = drm.XeDeviceQuery.MEM_REGIONS
			addr_stack @a2, frame.qbuf
			movi @a3, 2048
			invoke _xe_query
			if rv >=s 0 then
				cnt = mem32[stack + frame.qbuf + drm.DrmXeQueryMemRegions.num_mem_regions]
				if cnt >u 23 then
					cnt = 23
				end
				idx = 0
				addr_stack @a0, frame.qbuf
				a0 = a0 + 8
				while idx <u cnt do
					ta = mem16[a0 + drm.DrmXeMemRegion.mem_class]
					tb = mem16[a0 + drm.DrmXeMemRegion.instance]
					a1 = 1
					while tb >u 0 do
						a1 = a1 << 1
						tb = tb - 1
					end
					if ta == drm.XE_MEM_REGION_CLASS_SYSMEM then
						mem32[dev + GpuDevice.sysmem_region_bit] = a1
					elseif ta == drm.XE_MEM_REGION_CLASS_VRAM then
						mem32[dev + GpuDevice.vram_region_bit] = a1
						ta = 1
						mem32[dev + GpuDevice.has_vram] = ta
						ta = mem64[a0 + drm.DrmXeMemRegion.total_size]
						tb = mem64[dev + GpuDevice.info + gt.GpuDeviceInfo.vram_bytes]
						tb = tb + ta
						mem64[dev + GpuDevice.info + gt.GpuDeviceInfo.vram_bytes] = tb
					end
					ta = mem32[a0 + drm.DrmXeMemRegion.min_page_size]
					tb = mem32[dev + GpuDevice.min_align]
					if ta >u tb then
						mem32[dev + GpuDevice.min_align] = ta
					end
					a0 = a0 + drm.DrmXeMemRegion.SIZE
					idx = idx + 1
				end
			end

			// 4. Query ENGINES (find real COMPUTE & RENDER DrmXeEngineClassInstance)
			addr_stack @a0, frame.c_eci
			ta = 0
			mem64[a0] = ta
			ta = drm.XeEngineClass.COMPUTE
			mem16[a0 + drm.DrmXeEngineClassInstance.engine_class] = ta
			addr_stack @a0, frame.r_eci
			ta = 0
			mem64[a0] = ta
			ta = drm.XeEngineClass.RENDER
			mem16[a0 + drm.DrmXeEngineClassInstance.engine_class] = ta

			a0 := fd
			a1 = drm.XeDeviceQuery.ENGINES
			addr_stack @a2, frame.qbuf
			movi @a3, 2048
			invoke _xe_query
			if rv >=s 0 then
				cnt = mem32[stack + frame.qbuf + drm.DrmXeQueryEngines.num_engines]
				if cnt >u 63 then
					cnt = 63
				end
				idx = 0
				a1 = 0 // bit0 = found compute, bit1 = found render
				addr_stack @a0, frame.qbuf
				a0 = a0 + 8
				while idx <u cnt do
					ta = mem16[a0 + drm.DrmXeEngineClassInstance.engine_class]
					if ta == drm.XeEngineClass.COMPUTE then
						tb := a1
						tb = tb & 1
						if tb == 0 then
							tb = mem64[a0]
							mem64[stack + frame.c_eci] = tb
							a1 = a1 | 1
						end
					elseif ta == drm.XeEngineClass.RENDER then
						tb := a1
						tb = tb & 2
						if tb == 0 then
							tb = mem64[a0]
							mem64[stack + frame.r_eci] = tb
							a1 = a1 | 2
						end
					end
					a0 = a0 + drm.DrmXeEngine.SIZE
					idx = idx + 1
				end
				// Fallback: if no dedicated CCS engine, use RENDER for compute
				tb := a1
				tb = tb & 1
				if tb == 0 then
					tb = mem64[stack + frame.r_eci]
					mem64[stack + frame.c_eci] = tb
				end
			end

			// 5. Create Short-Running VM (XE_VM_FLAG_SCRATCH_PAGE)
			addr_stack @a0, frame.vmc
			a1 = drm.DrmXeVmCreate.SIZE
			invoke mem.zero
			ta = drm.XE_VM_FLAG_SCRATCH_PAGE
			mem32[stack + frame.vmc + drm.DrmXeVmCreate.flags] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_XE_VM_CREATE
			addr_stack @a2, frame.vmc
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .ox_ret
			end
			ta = mem32[stack + frame.vmc + drm.DrmXeVmCreate.vm_id]
			mem32[dev + GpuDevice.xe_vm_id] = ta

			// 6. Create Compute Exec Queue
			addr_stack @a0, frame.eqc
			a1 = drm.DrmXeExecQueueCreate.SIZE
			invoke mem.zero
			ta = 1
			mem16[stack + frame.eqc + drm.DrmXeExecQueueCreate.width] = ta
			mem16[stack + frame.eqc + drm.DrmXeExecQueueCreate.num_placements] = ta
			ta = mem32[dev + GpuDevice.xe_vm_id]
			mem32[stack + frame.eqc + drm.DrmXeExecQueueCreate.vm_id] = ta
			addr_stack @ta, frame.c_eci
			mem64[stack + frame.eqc + drm.DrmXeExecQueueCreate.instances] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_CREATE
			addr_stack @a2, frame.eqc
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .ox_ret
			end
			ta = mem32[stack + frame.eqc + drm.DrmXeExecQueueCreate.exec_queue_id]
			mem32[dev + GpuDevice.xe_compute_q] = ta

			// 7. Create Render Exec Queue
			addr_stack @a0, frame.eqc
			a1 = drm.DrmXeExecQueueCreate.SIZE
			invoke mem.zero
			ta = 1
			mem16[stack + frame.eqc + drm.DrmXeExecQueueCreate.width] = ta
			mem16[stack + frame.eqc + drm.DrmXeExecQueueCreate.num_placements] = ta
			ta = mem32[dev + GpuDevice.xe_vm_id]
			mem32[stack + frame.eqc + drm.DrmXeExecQueueCreate.vm_id] = ta
			addr_stack @ta, frame.r_eci
			mem64[stack + frame.eqc + drm.DrmXeExecQueueCreate.instances] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_CREATE
			addr_stack @a2, frame.eqc
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .ox_ret
			end
			ta = mem32[stack + frame.eqc + drm.DrmXeExecQueueCreate.exec_queue_id]
			mem32[dev + GpuDevice.xe_render_q] = ta

			// 8. Create xe_bind_syncobj (pre-signaled) & device-owned timeline xe_exec_syncobj
			ta = 0
			mem32[stack + frame.so + drm.DrmSyncobjCreate.handle] = ta
			ta = drm.DRM_SYNCOBJ_CREATE_SIGNALED
			mem32[stack + frame.so + drm.DrmSyncobjCreate.flags] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_SYNCOBJ_CREATE
			addr_stack @a2, frame.so
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .ox_ret
			end
			ta = mem32[stack + frame.so + drm.DrmSyncobjCreate.handle]
			mem32[dev + GpuDevice.xe_bind_syncobj] = ta

			ta = 0
			mem32[stack + frame.so + drm.DrmSyncobjCreate.handle] = ta
			mem32[stack + frame.so + drm.DrmSyncobjCreate.flags] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_SYNCOBJ_CREATE
			addr_stack @a2, frame.so
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .ox_ret
			end
			ta = mem32[stack + frame.so + drm.DrmSyncobjCreate.handle]
			mem32[dev + GpuDevice.xe_exec_syncobj] = ta

			// 9. Populate PAT, MOCS, VA allocator & GpuDeviceInfo
			a0 = mem32[dev + GpuDevice.gen]
			invoke ics.pat_for_gen
			mem32[dev + GpuDevice.pat_index] = rv
			a0 = mem32[dev + GpuDevice.gen]
			invoke ics.mocs_for_gen
			mem32[dev + GpuDevice.mocs_wb] = rv

			movi @ta, INTEL_VA_BASE
			mem64[dev + GpuDevice.va_base] = ta
			mem64[dev + GpuDevice.va_cursor] = ta
			ta = 1
			mem32[dev + GpuDevice.open_flags] = ta
			ta = gt.GPU_BACKEND_INTEL_DRM
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.backend_id] = ta
			ta = INTEL_VENDOR_ID
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.vendor_id] = ta
			ta = mem32[dev + GpuDevice.device_id]
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.device_id] = ta
			ta = 1024
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size] = ta
			ta = 64
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align] = ta
			ta = INTEL_SHADER_ALIGN
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.shader_align] = ta
			rv = gt.GPU_OK
			.ox_ret:
		end
		ret
	end

// Internal i915 KMD device initialization (dev.fd already open & verified as "i915").
_open_i915:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, fd @ abi.s1
		let ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(gp: drm.DrmI915Getparam, val: i32, ctx: drm.DrmI915GemContextCreate), align 16
			dev := a0
			fd = mem64[dev + GpuDevice.fd]
			ta = DRV_I915
			mem32[dev + GpuDevice.driver_kind] = ta
			ta = 4096
			mem32[dev + GpuDevice.min_align] = ta

			// 1. Query I915_PARAM_CHIPSET_ID
			ta = drm.I915_PARAM_CHIPSET_ID
			mem32[stack + frame.gp + drm.DrmI915Getparam.param] = ta
			ta = 0
			mem32[stack + frame.gp + drm.DrmI915Getparam.pad] = ta
			mem32[stack + frame.val] = ta
			addr_stack @ta, frame.val
			mem64[stack + frame.gp + drm.DrmI915Getparam.value] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_I915_GETPARAM
			addr_stack @a2, frame.gp
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .oi_ret
			end
			ta = mem32[stack + frame.val]
			mem32[dev + GpuDevice.device_id] = ta

			// Classify PCI ID (rejects Gen4..Gen7.5)
			a0 := ta
			a1 := dev
			a1 = a1 + GpuDevice.has_vram
			a2 := dev
			a2 = a2 + GpuDevice.has_llc
			invoke classify_pci_id
			if rv <s 0 then
				goto .oi_ret
			end
			mem32[dev + GpuDevice.gen] = rv

			// 2. Require softpin (I915_PARAM_HAS_EXEC_SOFTPIN)
			ta = drm.I915_PARAM_HAS_EXEC_SOFTPIN
			mem32[stack + frame.gp + drm.DrmI915Getparam.param] = ta
			ta = 0
			mem32[stack + frame.val] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_I915_GETPARAM
			addr_stack @a2, frame.gp
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_UNSUPPORTED
				goto .oi_ret
			end
			ta = mem32[stack + frame.val]
			if ta == 0 then
				rv = gt.GPU_ERR_UNSUPPORTED
				goto .oi_ret
			end

			// 3. Require 48-bit full PPGTT (I915_PARAM_HAS_ALIASING_PPGTT >= 3)
			ta = drm.I915_PARAM_HAS_ALIASING_PPGTT
			mem32[stack + frame.gp + drm.DrmI915Getparam.param] = ta
			ta = 0
			mem32[stack + frame.val] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_I915_GETPARAM
			addr_stack @a2, frame.gp
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_UNSUPPORTED
				goto .oi_ret
			end
			ta = mem32[stack + frame.val]
			if ta <s 3 then
				rv = gt.GPU_ERR_UNSUPPORTED
				goto .oi_ret
			end

			// 4. Query CS_TIMESTAMP_FREQUENCY (best-effort)
			ta = drm.I915_PARAM_CS_TIMESTAMP_FREQUENCY
			mem32[stack + frame.gp + drm.DrmI915Getparam.param] = ta
			ta = 0
			mem32[stack + frame.val] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_I915_GETPARAM
			addr_stack @a2, frame.gp
			sys_trap sys.SYS_IOCTL
			if rv >=s 0 then
				ta = mem32[stack + frame.val]
				mem64[dev + GpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz] = ta
			end

			// 5. Create GEM context
			ta = 0
			mem64[stack + frame.ctx] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_I915_GEM_CONTEXT_CREATE
			addr_stack @a2, frame.ctx
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .oi_ret
			end
			ta = mem32[stack + frame.ctx + drm.DrmI915GemContextCreate.ctx_id]
			mem32[dev + GpuDevice.i915_ctx_id] = ta

			// 6. Populate MOCS, VA allocator & GpuDeviceInfo
			a0 = mem32[dev + GpuDevice.gen]
			invoke ics.mocs_for_gen
			mem32[dev + GpuDevice.mocs_wb] = rv

			movi @ta, INTEL_VA_BASE
			mem64[dev + GpuDevice.va_base] = ta
			mem64[dev + GpuDevice.va_cursor] = ta
			movi @ta, INTEL_VA_LIMIT
			mem64[dev + GpuDevice.va_limit] = ta
			ta = 1
			mem32[dev + GpuDevice.open_flags] = ta
			ta = gt.GPU_BACKEND_INTEL_DRM
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.backend_id] = ta
			ta = INTEL_VENDOR_ID
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.vendor_id] = ta
			ta = mem32[dev + GpuDevice.device_id]
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.device_id] = ta
			ta = 1024
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size] = ta
			ta = 64
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align] = ta
			ta = INTEL_SHADER_ALIGN
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.shader_align] = ta
			rv = gt.GPU_OK
			.oi_ret:
		end
		ret
	end

device_open_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, fd @ abi.s1, path @ abi.s2
		let ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ver: drm.DrmVersion, name_buf: u8[16]), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .dop_ret
			end
			dev := a0
			path := a1
			if path == 0 then
				addr.near @path, _str_render_paths
			end

			// Zero GpuDevice & mark fd closed
			a0 := dev
			a1 = GpuDevice.SIZE
			invoke mem.zero
			ta = -1
			mem64[dev + GpuDevice.fd] = ta

			// openat(AT_FDCWD, path, O_RDWR | O_CLOEXEC, 0)
			a0 = sys.AT_FDCWD
			a1 := path
			movi @a2, sys.O_RDWR | sys.O_CLOEXEC
			a3 = 0
			sys_trap sys.SYS_OPENAT
			if rv <s 0 then
				rv = gt.GPU_ERR_NO_DEVICE
				goto .dop_ret
			end
			fd := rv
			mem64[dev + GpuDevice.fd] = fd

			// Query DRM_IOCTL_VERSION to dispatch "xe" vs "i915"
			addr_stack @a0, frame.ver
			a1 = drm.DrmVersion.SIZE
			invoke mem.zero
			addr_stack @a0, frame.name_buf
			a1 = 16
			invoke mem.zero
			ta = 15
			mem64[stack + frame.ver + drm.DrmVersion.name_len] = ta
			addr_stack @ta, frame.name_buf
			mem64[stack + frame.ver + drm.DrmVersion.name] = ta
			a0 := fd
			movi @a1, drm.DRM_IOCTL_VERSION
			addr_stack @a2, frame.ver
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_NO_DEVICE
				goto .dop_fail_close
			end

			// Check "xe"
			ta = mem8[stack + frame.name_buf]
			if ta == 0x78 then
				ta = mem8[stack + frame.name_buf + 1]
				if ta == 0x65 then
					ta = mem8[stack + frame.name_buf + 2]
					if ta == 0 then
						a0 := dev
						invoke _open_xe
						if rv <s 0 then
							goto .dop_fail_close
						end
						goto .dop_ret
					end
				end
			end

			// Check "i915"
			ta = mem8[stack + frame.name_buf]
			if ta == 0x69 then
				ta = mem8[stack + frame.name_buf + 1]
				if ta == 0x39 then
					ta = mem8[stack + frame.name_buf + 2]
					if ta == 0x31 then
						ta = mem8[stack + frame.name_buf + 3]
						if ta == 0x35 then
							ta = mem8[stack + frame.name_buf + 4]
							if ta == 0 then
								a0 := dev
								invoke _open_i915
								if rv <s 0 then
									goto .dop_fail_close
								end
								goto .dop_ret
							end
						end
					end
				end
			end

			rv = gt.GPU_ERR_NO_DEVICE
			.dop_fail_close:
			a0 := dev
			invoke device_close
			rv = gt.GPU_ERR_NO_DEVICE
			.dop_ret:
		end
		ret
	end

// Scans /dev/dri/renderD128..135 for the first supported Intel (xe or i915) render node.
device_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let dev @ abi.s0, idx @ abi.s1, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .do_ret
			end
			dev := a0
			idx = 0
			while idx <u 8 do
				a0 := dev
				addr.near @a1, _str_render_paths
				ta := idx
				ta = ta << 2
				a1 = a1 + ta
				ta = ta << 2
				a1 = a1 + ta
				invoke device_open_path
				if rv == 0 then
					goto .do_ret
				end
				idx = idx + 1
			end
			rv = gt.GPU_ERR_NO_DEVICE
			.do_ret:
		end
		ret
	end

device_close:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, fd @ abi.s1, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(qd: drm.DrmXeExecQueueDestroy, vd: drm.DrmXeVmDestroy, so: drm.DrmSyncobjDestroy, cd: drm.DrmI915GemContextDestroy), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .dc_ret
			end
			dev := a0
			fd = mem64[dev + GpuDevice.fd]
			if fd <s 0 then
				ta = 0
				mem32[dev + GpuDevice.open_flags] = ta
				rv = gt.GPU_OK
				goto .dc_ret
			end
			ta = mem32[dev + GpuDevice.driver_kind]
			if ta == DRV_XE then
				ta = mem32[dev + GpuDevice.xe_exec_syncobj]
				if ta ~= 0 then
					mem32[stack + frame.so + drm.DrmSyncobjDestroy.handle] = ta
					ta = 0
					mem32[stack + frame.so + drm.DrmSyncobjDestroy.pad] = ta
					a0 := fd
					movi @a1, drm.DRM_IOCTL_SYNCOBJ_DESTROY
					addr_stack @a2, frame.so
					sys_trap sys.SYS_IOCTL
				end
				ta = mem32[dev + GpuDevice.xe_bind_syncobj]
				if ta ~= 0 then
					mem32[stack + frame.so + drm.DrmSyncobjDestroy.handle] = ta
					ta = 0
					mem32[stack + frame.so + drm.DrmSyncobjDestroy.pad] = ta
					a0 := fd
					movi @a1, drm.DRM_IOCTL_SYNCOBJ_DESTROY
					addr_stack @a2, frame.so
					sys_trap sys.SYS_IOCTL
				end
				ta = mem32[dev + GpuDevice.xe_render_q]
				if ta ~= 0 then
					addr_stack @a0, frame.qd
					a1 = drm.DrmXeExecQueueDestroy.SIZE
					invoke mem.zero
					ta = mem32[dev + GpuDevice.xe_render_q]
					mem32[stack + frame.qd + drm.DrmXeExecQueueDestroy.exec_queue_id] = ta
					a0 := fd
					movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_DESTROY
					addr_stack @a2, frame.qd
					sys_trap sys.SYS_IOCTL
				end
				ta = mem32[dev + GpuDevice.xe_compute_q]
				if ta ~= 0 then
					addr_stack @a0, frame.qd
					a1 = drm.DrmXeExecQueueDestroy.SIZE
					invoke mem.zero
					ta = mem32[dev + GpuDevice.xe_compute_q]
					mem32[stack + frame.qd + drm.DrmXeExecQueueDestroy.exec_queue_id] = ta
					a0 := fd
					movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_DESTROY
					addr_stack @a2, frame.qd
					sys_trap sys.SYS_IOCTL
				end
				ta = mem32[dev + GpuDevice.xe_vm_id]
				if ta ~= 0 then
					addr_stack @a0, frame.vd
					a1 = drm.DrmXeVmDestroy.SIZE
					invoke mem.zero
					ta = mem32[dev + GpuDevice.xe_vm_id]
					mem32[stack + frame.vd + drm.DrmXeVmDestroy.vm_id] = ta
					a0 := fd
					movi @a1, drm.DRM_IOCTL_XE_VM_DESTROY
					addr_stack @a2, frame.vd
					sys_trap sys.SYS_IOCTL
				end
			elseif ta == DRV_I915 then
				ta = mem32[dev + GpuDevice.i915_ctx_id]
				if ta ~= 0 then
					mem32[stack + frame.cd + drm.DrmI915GemContextDestroy.ctx_id] = ta
					ta = 0
					mem32[stack + frame.cd + drm.DrmI915GemContextDestroy.pad] = ta
					a0 := fd
					movi @a1, drm.DRM_IOCTL_I915_GEM_CONTEXT_DESTROY
					addr_stack @a2, frame.cd
					sys_trap sys.SYS_IOCTL
				end
			end
			a0 := fd
			sys_trap sys.SYS_CLOSE
			ta = -1
			mem64[dev + GpuDevice.fd] = ta
			ta = 0
			mem32[dev + GpuDevice.open_flags] = ta
			mem32[dev + GpuDevice.xe_vm_id] = ta
			mem32[dev + GpuDevice.xe_compute_q] = ta
			mem32[dev + GpuDevice.xe_render_q] = ta
			mem32[dev + GpuDevice.xe_bind_syncobj] = ta
			mem32[dev + GpuDevice.xe_exec_syncobj] = ta
			mem32[dev + GpuDevice.i915_ctx_id] = ta
			rv = gt.GPU_OK
			.dc_ret:
		end
		ret
	end

// Allocates a GPU+CPU mapped GEM BO on either Xe (VM_BIND) or i915 (softpin table).
// Encodes (dev.gen << 16) into out_slab.flags for hardware-gen propagation to GpuCmdBuf.
bo_alloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let dev @ abi.s0, bytes @ abi.s1, flg @ abi.s2, out @ abi.s3, va @ abi.s4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(xgc: drm.DrmXeGemCreate, xmo: drm.DrmXeGemMmapOffset, xvb: drm.DrmXeVmBind, xsy: drm.DrmXeSync, igc: drm.DrmI915GemCreate, imo: drm.DrmI915GemMmapOffset, img: drm.DrmI915GemMmapGtt, gc: drm.DrmGemClose, err_code: i64), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ba_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ba_ret
			end
			if a3 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ba_ret
			end
			dev := a0
			flg := a2
			out := a3

			// Align bytes up to dev.min_align (>= 4096)
			ta = mem32[dev + GpuDevice.min_align]
			movi @tb, 4096
			if ta <u tb then
				ta := tb
			end
			tb := ta
			tb = tb - 1
			bytes := a1
			bytes = bytes + tb
			ta = -1
			tb = tb ^ ta
			bytes = bytes & tb

			// Allocate PPGTT VA
			a0 := dev
			a1 := bytes
			invoke va_bump
			if rv == 0 then
				rv = gt.GPU_ERR_OOM
				goto .ba_ret
			end
			va := rv

			// Pre-fill common GpuSlab fields with propagated (dev.gen << 16)
			mem64[out + gt.GpuSlab.gpu_va] = va
			mem64[out + gt.GpuSlab.size] = bytes
			ta = mem32[dev + GpuDevice.gen]
			ta = ta << 16
			tb := flg
			tb = tb & 0xffff
			ta = ta | tb
			mem32[out + gt.GpuSlab.flags] = ta
			ta = gt.GPU_BACKEND_INTEL_DRM
			mem32[out + gt.GpuSlab.backend_tag] = ta
			ta = 0
			mem32[out + gt.GpuSlab.handle] = ta
			mem32[out + gt.GpuSlab.resource] = ta
			mem64[out + gt.GpuSlab.cpu_va] = ta
			mem64[out + gt.GpuSlab._pad0] = ta

			ta = mem32[dev + GpuDevice.driver_kind]
			if ta == DRV_XE then
				// 1. XE_GEM_CREATE
				addr_stack @a0, frame.xgc
				a1 = drm.DrmXeGemCreate.SIZE
				invoke mem.zero
				mem64[stack + frame.xgc + drm.DrmXeGemCreate.size] = bytes
				ta = mem32[dev + GpuDevice.sysmem_region_bit]
				tb = mem32[dev + GpuDevice.vram_region_bit]
				a0 := flg
				a0 = a0 & gt.GPU_MEM_HOST_VISIBLE
				if a0 == 0 then
					if tb ~= 0 then
						ta := tb
					end
				end
				mem32[stack + frame.xgc + drm.DrmXeGemCreate.placement] = ta
				if ta == tb then
					if tb ~= 0 then
						a0 = drm.XE_GEM_FLAG_NEEDS_VISIBLE_VRAM
						mem32[stack + frame.xgc + drm.DrmXeGemCreate.flags] = a0
						a0 = drm.XE_GEM_CPU_CACHING_WC
					else
						a0 = drm.XE_GEM_CPU_CACHING_WB
					end
				else
					a0 = drm.XE_GEM_CPU_CACHING_WB
				end
				mem16[stack + frame.xgc + drm.DrmXeGemCreate.cpu_caching] = a0
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_XE_GEM_CREATE
				addr_stack @a2, frame.xgc
				sys_trap sys.SYS_IOCTL
				if rv <s 0 then
					ta = gt.GPU_ERR_OOM
					mem64[stack + frame.err_code] = ta
					goto .ba_fail_cleanup
				end
				ta = mem32[stack + frame.xgc + drm.DrmXeGemCreate.handle]
				mem32[out + gt.GpuSlab.handle] = ta

				// 2. XE_GEM_MMAP_OFFSET + mmap
				addr_stack @a0, frame.xmo
				a1 = drm.DrmXeGemMmapOffset.SIZE
				invoke mem.zero
				ta = mem32[out + gt.GpuSlab.handle]
				mem32[stack + frame.xmo + drm.DrmXeGemMmapOffset.handle] = ta
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_XE_GEM_MMAP_OFFSET
				addr_stack @a2, frame.xmo
				sys_trap sys.SYS_IOCTL
				if rv <s 0 then
					ta = gt.GPU_ERR_IO
					mem64[stack + frame.err_code] = ta
					goto .ba_fail_cleanup
				end
				a5 = mem64[stack + frame.xmo + drm.DrmXeGemMmapOffset.offset]
				a0 = 0
				a1 := bytes
				a2 = sys.PROT_READ | sys.PROT_WRITE
				a3 = sys.MAP_SHARED
				a4 = mem64[dev + GpuDevice.fd]
				sys_trap sys.SYS_MMAP
				if rv <s 0 then
					ta = gt.GPU_ERR_OOM
					mem64[stack + frame.err_code] = ta
					goto .ba_fail_cleanup
				end
				mem64[out + gt.GpuSlab.cpu_va] = rv

				// 3. XE_VM_BIND MAP with platform pat_index & signaling xe_bind_syncobj
				addr_stack @a0, frame.xsy
				a1 = drm.DrmXeSync.SIZE
				invoke mem.zero
				ta = drm.XE_SYNC_TYPE_SYNCOBJ
				mem32[stack + frame.xsy + drm.DrmXeSync.type] = ta
				ta = drm.XE_SYNC_FLAG_SIGNAL
				mem32[stack + frame.xsy + drm.DrmXeSync.flags] = ta
				ta = mem32[dev + GpuDevice.xe_bind_syncobj]
				mem64[stack + frame.xsy + drm.DrmXeSync.handle] = ta

				addr_stack @a0, frame.xvb
				a1 = drm.DrmXeVmBind.SIZE
				invoke mem.zero
				ta = mem32[dev + GpuDevice.xe_vm_id]
				mem32[stack + frame.xvb + drm.DrmXeVmBind.vm_id] = ta
				ta = 1
				mem32[stack + frame.xvb + drm.DrmXeVmBind.num_binds] = ta
				mem32[stack + frame.xvb + drm.DrmXeVmBind.num_syncs] = ta
				addr_stack @ta, frame.xsy
				mem64[stack + frame.xvb + drm.DrmXeVmBind.syncs] = ta
				ta = mem32[out + gt.GpuSlab.handle]
				mem32[stack + frame.xvb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.obj] = ta
				ta = mem32[dev + GpuDevice.pat_index]
				mem16[stack + frame.xvb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.pat_index] = ta
				mem64[stack + frame.xvb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.range] = bytes
				mem64[stack + frame.xvb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.addr] = va
				ta = drm.XeVmBindOp.MAP
				mem32[stack + frame.xvb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.op] = ta
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_XE_VM_BIND
				addr_stack @a2, frame.xvb
				sys_trap sys.SYS_IOCTL
				if rv <s 0 then
					ta = gt.GPU_ERR_IO
					mem64[stack + frame.err_code] = ta
					goto .ba_fail_cleanup
				end
				rv = gt.GPU_OK
				goto .ba_ret
			end

			// DRV_I915 path
			ta = mem32[dev + GpuDevice.i915_bo_count]
			if ta >=u I915_MAX_BOS then
				ta = gt.GPU_ERR_OOM
				mem64[stack + frame.err_code] = ta
				goto .ba_fail_cleanup
			end
			// 1. I915_GEM_CREATE
			mem64[stack + frame.igc + drm.DrmI915GemCreate.size] = bytes
			ta = 0
			mem32[stack + frame.igc + drm.DrmI915GemCreate.handle] = ta
			mem32[stack + frame.igc + drm.DrmI915GemCreate.pad] = ta
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_I915_GEM_CREATE
			addr_stack @a2, frame.igc
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				ta = gt.GPU_ERR_OOM
				mem64[stack + frame.err_code] = ta
				goto .ba_fail_cleanup
			end
			ta = mem32[stack + frame.igc + drm.DrmI915GemCreate.handle]
			mem32[out + gt.GpuSlab.handle] = ta

			// 2. I915_GEM_MMAP_OFFSET (FIXED if VRAM, WC if non-LLC iGPU, else WB; fallback WC -> MMAP_GTT)
			addr_stack @a0, frame.imo
			a1 = drm.DrmI915GemMmapOffset.SIZE
			invoke mem.zero
			ta = mem32[out + gt.GpuSlab.handle]
			mem32[stack + frame.imo + drm.DrmI915GemMmapOffset.handle] = ta
			ta = mem32[dev + GpuDevice.has_vram]
			if ta ~= 0 then
				ta = drm.I915_MMAP_OFFSET_FIXED
			else
				tb = mem32[dev + GpuDevice.has_llc]
				if tb == 0 then
					ta = drm.I915_MMAP_OFFSET_WC
				else
					ta = drm.I915_MMAP_OFFSET_WB
				end
			end
			mem64[stack + frame.imo + drm.DrmI915GemMmapOffset.flags] = ta
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_I915_GEM_MMAP_OFFSET
			addr_stack @a2, frame.imo
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				ta = mem64[stack + frame.imo + drm.DrmI915GemMmapOffset.flags]
				if ta ~= drm.I915_MMAP_OFFSET_WC then
					ta = drm.I915_MMAP_OFFSET_WC
					mem64[stack + frame.imo + drm.DrmI915GemMmapOffset.flags] = ta
					a0 = mem64[dev + GpuDevice.fd]
					movi @a1, drm.DRM_IOCTL_I915_GEM_MMAP_OFFSET
					addr_stack @a2, frame.imo
					sys_trap sys.SYS_IOCTL
				end
			end
			if rv >=s 0 then
				a5 = mem64[stack + frame.imo + drm.DrmI915GemMmapOffset.offset]
			else
				ta = mem32[out + gt.GpuSlab.handle]
				mem32[stack + frame.img + drm.DrmI915GemMmapGtt.handle] = ta
				ta = 0
				mem32[stack + frame.img + drm.DrmI915GemMmapGtt.pad] = ta
				mem64[stack + frame.img + drm.DrmI915GemMmapGtt.offset] = ta
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_I915_GEM_MMAP_GTT
				addr_stack @a2, frame.img
				sys_trap sys.SYS_IOCTL
				if rv <s 0 then
					ta = gt.GPU_ERR_IO
					mem64[stack + frame.err_code] = ta
					goto .ba_fail_cleanup
				end
				a5 = mem64[stack + frame.img + drm.DrmI915GemMmapGtt.offset]
			end

			a0 = 0
			a1 := bytes
			a2 = sys.PROT_READ | sys.PROT_WRITE
			a3 = sys.MAP_SHARED
			a4 = mem64[dev + GpuDevice.fd]
			sys_trap sys.SYS_MMAP
			if rv <s 0 then
				ta = gt.GPU_ERR_OOM
				mem64[stack + frame.err_code] = ta
				goto .ba_fail_cleanup
			end
			mem64[out + gt.GpuSlab.cpu_va] = rv

			// 3. Register (handle, va, size) in dev.i915_bo_* softpin table
			ta = mem32[dev + GpuDevice.i915_bo_count]
			tb = mem32[out + gt.GpuSlab.handle]
			a0 := dev
			a0 = a0 + GpuDevice.i915_bo_handles
			mem32[a0 + ta * 4] = tb
			a0 := dev
			a0 = a0 + GpuDevice.i915_bo_vas
			mem64[a0 + ta * 8] = va
			a0 := dev
			a0 = a0 + GpuDevice.i915_bo_sizes
			mem64[a0 + ta * 8] = bytes
			ta = ta + 1
			mem32[dev + GpuDevice.i915_bo_count] = ta
			rv = gt.GPU_OK
			goto .ba_ret

			.ba_fail_cleanup:
			a0 = mem64[out + gt.GpuSlab.cpu_va]
			if a0 ~= 0 then
				a1 := bytes
				sys_trap sys.SYS_MUNMAP
			end
			ta = mem32[out + gt.GpuSlab.handle]
			if ta ~= 0 then
				mem32[stack + frame.gc + drm.DrmGemClose.handle] = ta
				ta = 0
				mem32[stack + frame.gc + drm.DrmGemClose.pad] = ta
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_GEM_CLOSE
				addr_stack @a2, frame.gc
				sys_trap sys.SYS_IOCTL
			end
			a0 := out
			a1 = gt.GpuSlab.SIZE
			invoke mem.zero
			rv = mem64[stack + frame.err_code]
			.ba_ret:
		end
		ret
	end

bo_free:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, slab @ abi.s1, ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(xvb: drm.DrmXeVmBind, xsy: drm.DrmXeSync[2], gc: drm.DrmGemClose), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .bf_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .bf_ret
			end
			dev := a0
			slab := a1

			// 1. munmap CPU VA
			a0 = mem64[slab + gt.GpuSlab.cpu_va]
			a1 = mem64[slab + gt.GpuSlab.size]
			if a0 ~= 0 then
				sys_trap sys.SYS_MUNMAP
			end

			// 2. Driver-specific unbind / softpin unregister
			ta = mem32[dev + GpuDevice.driver_kind]
			if ta == DRV_XE then
				addr_stack @a0, frame.xsy
				a1 = drm.DrmXeSync.SIZE * 2
				invoke mem.zero
				ta = drm.XE_SYNC_TYPE_SYNCOBJ
				mem32[stack + frame.xsy + drm.DrmXeSync.type] = ta
				ta = drm.XE_SYNC_FLAG_SIGNAL
				mem32[stack + frame.xsy + drm.DrmXeSync.flags] = ta
				ta = mem32[dev + GpuDevice.xe_bind_syncobj]
				mem64[stack + frame.xsy + drm.DrmXeSync.handle] = ta

				addr_stack @a0, frame.xvb
				a1 = drm.DrmXeVmBind.SIZE
				invoke mem.zero
				ta = mem32[dev + GpuDevice.xe_vm_id]
				mem32[stack + frame.xvb + drm.DrmXeVmBind.vm_id] = ta
				ta = 1
				mem32[stack + frame.xvb + drm.DrmXeVmBind.num_binds] = ta
				tb = mem64[dev + GpuDevice.fence_seq]
				if tb >u 0 then
					ta = drm.XE_SYNC_TYPE_TIMELINE_SYNCOBJ
					mem32[stack + frame.xsy + drm.DrmXeSync.SIZE + drm.DrmXeSync.type] = ta
					ta = mem32[dev + GpuDevice.xe_exec_syncobj]
					mem64[stack + frame.xsy + drm.DrmXeSync.SIZE + drm.DrmXeSync.handle] = ta
					mem64[stack + frame.xsy + drm.DrmXeSync.SIZE + drm.DrmXeSync.timeline_value] = tb
					ta = 2
				else
					ta = 1
				end
				mem32[stack + frame.xvb + drm.DrmXeVmBind.num_syncs] = ta
				addr_stack @ta, frame.xsy
				mem64[stack + frame.xvb + drm.DrmXeVmBind.syncs] = ta
				ta = mem64[slab + gt.GpuSlab.size]
				mem64[stack + frame.xvb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.range] = ta
				ta = mem64[slab + gt.GpuSlab.gpu_va]
				mem64[stack + frame.xvb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.addr] = ta
				ta = drm.XeVmBindOp.UNMAP
				mem32[stack + frame.xvb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.op] = ta
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_XE_VM_BIND
				addr_stack @a2, frame.xvb
				sys_trap sys.SYS_IOCTL
			elseif ta == DRV_I915 then
				a0 = mem32[dev + GpuDevice.i915_bo_count]
				a1 = mem32[slab + gt.GpuSlab.handle]
				ta = 0
				while ta <u a0 do
					a2 := dev
					a2 = a2 + GpuDevice.i915_bo_handles
					tb = mem32[a2 + ta * 4]
					if tb == a1 then
						a0 = a0 - 1
						tb = mem32[a2 + a0 * 4]
						mem32[a2 + ta * 4] = tb
						a2 := dev
						a2 = a2 + GpuDevice.i915_bo_vas
						tb = mem64[a2 + a0 * 8]
						mem64[a2 + ta * 8] = tb
						a2 := dev
						a2 = a2 + GpuDevice.i915_bo_sizes
						tb = mem64[a2 + a0 * 8]
						mem64[a2 + ta * 8] = tb
						mem32[dev + GpuDevice.i915_bo_count] = a0
						goto .bf_close
					end
					ta = ta + 1
				end
			end

			.bf_close:
			ta = mem32[slab + gt.GpuSlab.handle]
			if ta ~= 0 then
				mem32[stack + frame.gc + drm.DrmGemClose.handle] = ta
				ta = 0
				mem32[stack + frame.gc + drm.DrmGemClose.pad] = ta
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_GEM_CLOSE
				addr_stack @a2, frame.gc
				sys_trap sys.SYS_IOCTL
			end
			ta = 0
			mem64[slab + gt.GpuSlab.cpu_va] = ta
			mem64[slab + gt.GpuSlab.gpu_va] = ta
			mem32[slab + gt.GpuSlab.handle] = ta
			rv = gt.GPU_OK
			.bf_ret:
		end
		ret
	end

slab_sync_host:
	do
		let rv @ abi.ret0
		rv = gt.GPU_OK
		ret
	end

slab_export_dmabuf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let out_fd @ abi.s0, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, locals(ph: drm.DrmPrimeHandle), align 16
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
			ta = mem32[a1 + gt.GpuSlab.handle]
			mem32[stack + frame.ph + drm.DrmPrimeHandle.handle] = ta
			movi @ta, drm.DRM_CLOEXEC | drm.DRM_RDWR
			mem32[stack + frame.ph + drm.DrmPrimeHandle.flags] = ta
			ta = -1
			mem32[stack + frame.ph + drm.DrmPrimeHandle.fd] = ta
			a0 = mem64[a0 + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_PRIME_HANDLE_TO_FD
			addr_stack @a2, frame.ph
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .sed_ret
			end
			ta = mem32[stack + frame.ph + drm.DrmPrimeHandle.fd]
			mem32[out_fd] = ta
			rv = gt.GPU_OK
			.sed_ret:
		end
		ret
	end

// Initializes GpuCmdBuf, propagates gen = (ib.flags >> 16) & 0xffff (default GEN125),
// and sets tail-carve ceiling cb.ib_cap_bytes = ib.size.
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
		if ta <u 512 then
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		ta = mem64[ib + gt.GpuBuffer.gpu_va]
		tb := ta
		tb = tb & 63
		if tb ~= 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		mem64[cb + gt.GpuCmdBuf.ib_gpu_va] = ta
		ta = mem64[ib + gt.GpuBuffer.cpu_va]
		mem64[cb + gt.GpuCmdBuf.ib_cpu_va] = ta
		ta = mem64[ib + gt.GpuBuffer.size]
		mem64[cb + gt.GpuCmdBuf.ib_cap_bytes] = ta
		ta = 0
		mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
		mem32[cb + gt.GpuCmdBuf.dispatch_count] = ta
		mem32[cb + gt.GpuCmdBuf.err] = ta
		mem32[cb + gt.GpuCmdBuf._pad0] = ta
		ta = mem32[ib + gt.GpuBuffer.flags]
		ta = ta >> 16
		ta = ta & 0xffff
		if ta == 0 then
			ta = mi.IntelGen.GEN125
		end
		mem32[cb + gt.GpuCmdBuf.flags] = ta
		rv = gt.GPU_OK
		ret
	end

// Initializes icmd.BatchStream bounded below tail-carved data (cb.ib_cap_bytes >> 2).
_cmd_open_stream:
	do
		let cb @ abi.arg0, st @ abi.arg1
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[cb + gt.GpuCmdBuf.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
		ta = ta >> 2
		tb = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
		tb = tb >> 2
		if ta >=u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[cb + gt.GpuCmdBuf.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		mem64[st + icmd.BatchStream.dwords] = ta
		mem64[st + icmd.BatchStream.cap] = tb
		ta = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
		mem64[st + icmd.BatchStream.base] = ta
		rv = gt.GPU_OK
		ret
	end

cmd_end:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let cb @ abi.s0, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, locals(st: icmd.BatchStream), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ce_ret
			end
			cb := a0
			addr_stack @a1, frame.st
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .ce_ret
			end
			addr_stack @a0, frame.st
			invoke icmd.emit_bb_end
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .ce_ret
			end
			ta = mem64[stack + frame.st + icmd.BatchStream.dwords]
			ta = ta << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = gt.GPU_OK
			.ce_ret:
		end
		ret
	end

// Fixed 20-byte-stride table for /dev/dri/renderD128..135
_str_render_paths:
	byte "/dev/dri/renderD128", 0
	byte "/dev/dri/renderD129", 0
	byte "/dev/dri/renderD130", 0
	byte "/dev/dri/renderD131", 0
	byte "/dev/dri/renderD132", 0
	byte "/dev/dri/renderD133", 0
	byte "/dev/dri/renderD134", 0
	byte "/dev/dri/renderD135", 0

end

// ============================================================================
// Compute Region: Pipelines, Dual-Path Compute Dispatch, Sync & Unified Ops
// ============================================================================

region compute, align=16

// pipeline_create(out_pipe: *GpuPipeline, desc: *GpuShaderDesc, arena: *GpuArena) -> i64
pipeline_create:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let pipe @ abi.s0, desc @ abi.s1, arena @ abi.s2
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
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
			// Align arena cursor up to 64B (INTEL_SHADER_ALIGN)
			tb = mem64[arena + gt.GpuArena.cursor]
			tb = tb + (INTEL_SHADER_ALIGN - 1)
			tb = tb & -64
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
			rv = gt.GPU_OK
			.pc_ret:
		end
		ret
	end

// Dual-path compute dispatch:
//   gen <= 120 (Gen8/Gen9/Gen12.0): tail-carves IDD + CURBE, emits PIPELINE_SELECT ->
//     STATE_BASE_ADDRESS_GEN -> MEDIA_VFE_STATE -> MEDIA_CURBE_LOAD -> MEDIA_ID_LOAD ->
//     GPGPU_WALKER (15 dw) -> MEDIA_STATE_FLUSH -> PIPE_CONTROL_GEN.
//   gen >= 125 (Gen12.5/Xe2/Xe3): tail-carves 320B argument block (288B payload), emits
//     STATE_BASE_ADDRESS_GEN -> emit_dispatch_gen (COMPUTE_WALKER 39/40 dw + InlineData).
cmd_dispatch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let cb @ abi.s0, disp @ abi.s1, pipe @ abi.s2, gen @ abi.s3, mocs @ abi.s4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: icmd.BatchStream, sba: icmd.StateBaseAddressDesc, cwd: icmd.ComputeWalkerDesc, gwd: icmd.GpgpuWalkerDesc, curbe_off: u64, curbe_len: u64, idd_off: u64, thr_cnt: u32, lanes: u32), align 16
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

			gen = mem32[cb + gt.GpuCmdBuf.flags]
			gen = gen & 0xffff
			if gen == 0 then
				gen = mi.IntelGen.GEN125
			end
			a0 := gen
			invoke ics.mocs_for_gen
			mocs := rv

			// Compute total_lanes = max(lx, 1) * max(ly, 1) * max(lz, 1)
			ta = mem32[pipe + gt.GpuPipeline.local_x]
			if ta == 0 then
				ta = 1
			end
			tb = mem32[pipe + gt.GpuPipeline.local_y]
			if tb == 0 then
				tb = 1
			end
			ta = ta * tb
			tb = mem32[pipe + gt.GpuPipeline.local_z]
			if tb == 0 then
				tb = 1
			end
			ta = ta * tb
			mem32[stack + frame.lanes] = ta

			if gen <=u mi.IntelGen.GEN12 then
				// ---- Gen8 / Gen9 / Gen12.0 GPGPU_WALKER + CURBE path ----
				// threads_per_tg = (lanes + 7) >> 3 (SIMD8)
				ta = ta + 7
				ta = ta >> 3
				if ta == 0 then
					ta = 1
				end
				mem32[stack + frame.thr_cnt] = ta

				// curbe_len = ((288 + threads_per_tg * 32) + 63) & ~63
				tb := ta
				tb = tb << 5
				tb = tb + 288
				tb = tb + 63
				tb = tb & -64
				mem64[stack + frame.curbe_len] = tb

				// Carve (64B IDD + curbe_len) from IB tail (64B aligned)
				ta = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				ta = ta & -64
				a0 := tb
				a0 = a0 + 64
				if ta <u a0 then
					ta = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = ta
					rv = gt.GPU_ERR_OVERFLOW
					goto .cd_ret
				end
				ta = ta - tb
				mem64[stack + frame.curbe_off] = ta
				ta = ta - 64
				mem64[stack + frame.idd_off] = ta
				// Guard against colliding with command stream + 64 dwords (256B)
				tb = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				tb = tb + 256
				if ta <=u tb then
					ta = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = ta
					rv = gt.GPU_ERR_OVERFLOW
					goto .cd_ret
				end
				mem64[cb + gt.GpuCmdBuf.ib_cap_bytes] = ta

				// Zero & populate CURBE at ib_cpu + curbe_off
				a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				ta = mem64[stack + frame.curbe_off]
				a0 = a0 + ta
				a1 = mem64[stack + frame.curbe_len]
				invoke mem.zero

				// Copy buf_va[0..3] -> curbe + 0..31 (GRF r1)
				a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				ta = mem64[stack + frame.curbe_off]
				a0 = a0 + ta
				a1 := disp
				a1 = a1 + gt.GpuDispatch.buf_va
				a2 = 32
				invoke mem.copy

				// Copy uniforms[0..min(num_uniforms, 8)-1] -> curbe + 32..63 (GRF r2..r9)
				a2 = mem32[disp + gt.GpuDispatch.num_uniforms]
				if a2 >u gt.GPU_MAX_UNIFORMS then
					a2 = gt.GPU_MAX_UNIFORMS
				end
				if a2 >u 0 then
					a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
					ta = mem64[stack + frame.curbe_off]
					a0 = a0 + ta
					a0 = a0 + 32
					a1 := disp
					a1 = a1 + gt.GpuDispatch.uniforms
					a2 = a2 << 2
					invoke mem.copy
				end

				// Write per-thread subgroup_id = 0..threads_per_tg-1 at curbe + 288 + t * 32 (GRF r10.0)
				a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				ta = mem64[stack + frame.curbe_off]
				a0 = a0 + ta
				a0 = a0 + 288
				ta = 0
				tb = mem32[stack + frame.thr_cnt]
				while ta <u tb do
					mem32[a0] = ta
					a0 = a0 + 32
					ta = ta + 1
				end

				// Write 32B INTERFACE_DESCRIPTOR_DATA at ib_cpu + idd_off
				a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				ta = mem64[stack + frame.idd_off]
				a0 = a0 + ta
				a1 = mem64[pipe + gt.GpuBuffer.gpu_va]
				a1 = a1 & 0xfc0 // kernel_offset relative to 4KB-aligned Instruction Base
				a2 = 0 // binding_table_off = 0
				a3 = mem32[stack + frame.thr_cnt]
				ta = mem32[pipe + gt.GpuPipeline.branchstack]
				a4 := ta
				a4 = a4 >> 8
				a4 = a4 & 0xffff
				a4 = a4 << 4
				a5 := gen
				ta = ta & 1
				if ta ~= 0 then
					movi @tb, ics.IDD_FLAG_BARRIER
					a5 = a5 | tb
				end
				invoke ics.write_interface_descriptor_gen
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// Open BatchStream & emit Gen8/9/12.0 compute sequence
				a0 := cb
				addr_stack @a1, frame.st
				invoke _cmd_open_stream
				if rv ~= 0 then
					goto .cd_ret
				end

				// 1. PIPELINE_SELECT (GPGPU)
				addr_stack @a0, frame.st
				if gen <u mi.IntelGen.GEN9 then
					movi @a1, mi.CMD_PIPELINE_SELECT_GPGPU_GEN8
				else
					movi @a1, mi.CMD_PIPELINE_SELECT_GPGPU
				end
				invoke icmd.emit_dword
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// 2. STATE_BASE_ADDRESS_GEN (dyn_va = ib_gpu_va, inst_va = pipe.code_buf.gpu_va)
				addr_stack @a0, frame.sba
				a1 = icmd.StateBaseAddressDesc.SIZE
				invoke mem.zero
				ta = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
				mem64[stack + frame.sba + icmd.StateBaseAddressDesc.dynamic_va] = ta
				ta = mem64[pipe + gt.GpuBuffer.gpu_va]
				mem64[stack + frame.sba + icmd.StateBaseAddressDesc.instruction_va] = ta
				addr_stack @a0, frame.st
				addr_stack @a1, frame.sba
				a2 := gen
				a3 := mocs
				invoke icmd.emit_state_base_address_gen
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// 3. MEDIA_VFE_STATE (curbe_alloc_size in 32B GRF units)
				addr_stack @a0, frame.st
				a1 = 64
				a2 = 1
				a3 = mem64[stack + frame.curbe_len]
				a3 = a3 >> 5
				a4 = 0
				invoke icmd.emit_media_vfe_state
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// 4. MEDIA_CURBE_LOAD (offset relative to 4KB-aligned Dynamic State Base)
				addr_stack @a0, frame.st
				a1 = mem64[stack + frame.curbe_len]
				a2 = mem64[stack + frame.curbe_off]
				ta = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
				ta = ta & 0xfc0
				a2 = a2 + ta
				invoke icmd.emit_media_curbe_load
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// 5. MEDIA_ID_LOAD (32B IDD at idd_off relative to 4KB-aligned Dynamic State Base)
				addr_stack @a0, frame.st
				a1 = 32
				a2 = mem64[stack + frame.idd_off]
				ta = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
				ta = ta & 0xfc0
				a2 = a2 + ta
				invoke icmd.emit_media_id_load
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// 6. GPGPU_WALKER (15 dw)
				addr_stack @a0, frame.gwd
				a1 = icmd.GpgpuWalkerDesc.SIZE
				invoke mem.zero
				ta = mi.WALKER_SIMD8
				mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.simd_size] = ta
				ta = mem32[disp + gt.GpuDispatch.grid_x]
				mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.grid_x] = ta
				ta = mem32[disp + gt.GpuDispatch.grid_y]
				mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.grid_y] = ta
				ta = mem32[disp + gt.GpuDispatch.grid_z]
				mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.grid_z] = ta
				ta = mem32[stack + frame.thr_cnt]
				mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.threads_per_tg] = ta
				// Right execution mask for SIMD8: (lanes % 8 == 0) ? 0xff : (1 << rem) - 1
				ta = mem32[stack + frame.lanes]
				ta = ta & 7
				if ta == 0 then
					tb = 0xff
				else
					tb = 1
					while ta >u 0 do
						tb = tb << 1
						ta = ta - 1
					end
					tb = tb - 1
				end
				mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.right_mask] = tb
				movi @tb, 0xffffffff
				mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.bottom_mask] = tb
				addr_stack @a0, frame.st
				addr_stack @a1, frame.gwd
				invoke icmd.emit_gpgpu_walker
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// 7. MEDIA_STATE_FLUSH
				addr_stack @a0, frame.st
				invoke icmd.emit_media_state_flush
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// 8. Optional post-dispatch PIPE_CONTROL_GEN
				ta = mem32[disp + gt.GpuDispatch.flags]
				ta = ta & gt.GPU_DISPATCH_NO_FLUSH
				if ta == 0 then
					addr_stack @a0, frame.st
					movi @a1, mi.PC_COMPUTE_FLUSH_FLAGS
					a2 = 0
					a3 = 0
					a4 = 0
					a5 := gen
					invoke icmd.emit_pipe_control_gen
					if rv ~= 0 then
						mem32[cb + gt.GpuCmdBuf.err] = rv
						goto .cd_ret
					end
				end
			else
				// ---- Gen12.5 / Xe2 / Xe3 COMPUTE_WALKER + InlineData path ----
				if gen >=u mi.IntelGen.XE2 then
					ta = ta + 15
					ta = ta >> 4
				else
					ta = ta + 7
					ta = ta >> 3
				end
				if ta == 0 then
					ta = 1
				end
				mem32[stack + frame.thr_cnt] = ta

				// Carve 320B (64B aligned) from IB tail for 288B argument block
				ta = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				ta = ta & -64
				if ta <u 320 then
					ta = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = ta
					rv = gt.GPU_ERR_OVERFLOW
					goto .cd_ret
				end
				ta = ta - 320
				tb = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				tb = tb + 320 // 80 dwords headroom
				if ta <=u tb then
					ta = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = ta
					rv = gt.GPU_ERR_OVERFLOW
					goto .cd_ret
				end
				mem64[stack + frame.curbe_off] = ta
				mem64[cb + gt.GpuCmdBuf.ib_cap_bytes] = ta

				// Zero 288B argument block at ib_cpu + arg_off
				a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				a0 = a0 + ta
				a1 = 288
				invoke mem.zero

				// Copy buf_va[0..3] -> arg_block + 0..31
				a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				ta = mem64[stack + frame.curbe_off]
				a0 = a0 + ta
				a1 := disp
				a1 = a1 + gt.GpuDispatch.buf_va
				a2 = 32
				invoke mem.copy

				// Copy uniforms[0..min(num_uniforms, 8)-1] -> arg_block + 32..63
				a2 = mem32[disp + gt.GpuDispatch.num_uniforms]
				if a2 >u gt.GPU_MAX_UNIFORMS then
					a2 = gt.GPU_MAX_UNIFORMS
				end
				if a2 >u 0 then
					a0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
					ta = mem64[stack + frame.curbe_off]
					a0 = a0 + ta
					a0 = a0 + 32
					a1 := disp
					a1 = a1 + gt.GpuDispatch.uniforms
					a2 = a2 << 2
					invoke mem.copy
				end

				// Open BatchStream & emit STATE_BASE_ADDRESS_GEN + emit_dispatch_gen
				a0 := cb
				addr_stack @a1, frame.st
				invoke _cmd_open_stream
				if rv ~= 0 then
					goto .cd_ret
				end

				addr_stack @a0, frame.sba
				a1 = icmd.StateBaseAddressDesc.SIZE
				invoke mem.zero
				ta = mem64[pipe + gt.GpuBuffer.gpu_va]
				mem64[stack + frame.sba + icmd.StateBaseAddressDesc.instruction_va] = ta
				addr_stack @a0, frame.st
				addr_stack @a1, frame.sba
				a2 := gen
				a3 := mocs
				invoke icmd.emit_state_base_address_gen
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end

				// Build ComputeWalkerDesc
				addr_stack @a0, frame.cwd
				a1 = icmd.ComputeWalkerDesc.SIZE
				invoke mem.zero
				ta = mem64[pipe + gt.GpuBuffer.gpu_va]
				ta = ta & 0xfc0
				mem64[stack + frame.cwd + icmd.ComputeWalkerDesc.kernel_offset] = ta
				ta = mem32[pipe + gt.GpuPipeline.local_x]
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.local_x] = ta
				ta = mem32[pipe + gt.GpuPipeline.local_y]
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.local_y] = ta
				ta = mem32[pipe + gt.GpuPipeline.local_z]
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.local_z] = ta
				ta = mem32[disp + gt.GpuDispatch.grid_x]
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.grid_x] = ta
				ta = mem32[disp + gt.GpuDispatch.grid_y]
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.grid_y] = ta
				ta = mem32[disp + gt.GpuDispatch.grid_z]
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.grid_z] = ta
				if gen >=u mi.IntelGen.XE2 then
					movi @ta, mi.WALKER_SIMD16
				else
					ta = mi.WALKER_SIMD8
				end
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.simd_size] = ta
				ta = mem32[stack + frame.thr_cnt]
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.threads_per_tg] = ta
				ta = mem32[pipe + gt.GpuPipeline.branchstack]
				tb := ta
				tb = tb & 1
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.uses_barrier] = tb
				ta = ta >> 8
				ta = ta & 0xffff
				ta = ta << 4
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.slm_bytes] = ta
				ta = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
				tb = mem64[stack + frame.curbe_off]
				ta = ta + tb
				mem64[stack + frame.cwd + icmd.ComputeWalkerDesc.arg_va] = ta
				ta = mem32[pipe + gt.GpuPipeline.full_regs]
				if ta == 0 then
					ta = 128
				end
				mem32[stack + frame.cwd + icmd.ComputeWalkerDesc.reg_count] = ta

				addr_stack @a0, frame.st
				addr_stack @a1, frame.cwd
				ta = mem32[disp + gt.GpuDispatch.flags]
				ta = ta & gt.GPU_DISPATCH_NO_FLUSH
				if ta == 0 then
					a2 = 1
				else
					a2 = 0
				end
				a3 := gen
				invoke ics.emit_dispatch_gen
				if rv ~= 0 then
					mem32[cb + gt.GpuCmdBuf.err] = rv
					goto .cd_ret
				end
			end

			ta = mem64[stack + frame.st + icmd.BatchStream.dwords]
			ta = ta << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			ta = mem32[cb + gt.GpuCmdBuf.dispatch_count]
			ta = ta + 1
			mem32[cb + gt.GpuCmdBuf.dispatch_count] = ta
			rv = gt.GPU_OK
			.cd_ret:
		end
		ret
	end

cmd_barrier:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let cb @ abi.s0, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, locals(st: icmd.BatchStream), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cb_ret
			end
			cb := a0
			addr_stack @a1, frame.st
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .cb_ret
			end
			a5 = mem32[cb + gt.GpuCmdBuf.flags]
			a5 = a5 & 0xffff
			if a5 == 0 then
				a5 = mi.IntelGen.GEN125
			end
			addr_stack @a0, frame.st
			movi @a1, mi.PC_COMPUTE_FLUSH_FLAGS
			a2 = 0
			a3 = 0
			a4 = 0
			invoke icmd.emit_pipe_control_gen
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cb_ret
			end
			ta = mem64[stack + frame.st + icmd.BatchStream.dwords]
			ta = ta << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = gt.GPU_OK
			.cb_ret:
		end
		ret
	end

cmd_write32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let cb @ abi.s0, va @ abi.s1, val @ abi.s2, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(st: icmd.BatchStream), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cw32_ret
			end
			cb := a0
			va := a1
			val := a2
			addr_stack @a1, frame.st
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .cw32_ret
			end
			addr_stack @a0, frame.st
			a1 := va
			a2 := val
			a3 = 0
			a4 = 0
			invoke icmd.emit_store_data_imm
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cw32_ret
			end
			ta = mem64[stack + frame.st + icmd.BatchStream.dwords]
			ta = ta << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = gt.GPU_OK
			.cw32_ret:
		end
		ret
	end

cmd_write64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let cb @ abi.s0, va @ abi.s1, val @ abi.s2, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(st: icmd.BatchStream), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cw64_ret
			end
			cb := a0
			va := a1
			val := a2
			addr_stack @a1, frame.st
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .cw64_ret
			end
			addr_stack @a0, frame.st
			a1 := va
			a2 := val
			movi @ta, 0xffffffff
			a2 = a2 & ta
			a3 := val
			a3 = a3 >> 32
			a4 = 1
			invoke icmd.emit_store_data_imm
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cw64_ret
			end
			ta = mem64[stack + frame.st + icmd.BatchStream.dwords]
			ta = ta << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = gt.GPU_OK
			.cw64_ret:
		end
		ret
	end

cmd_timestamp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let cb @ abi.s0, va @ abi.s1, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(st: icmd.BatchStream), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ct_ret
			end
			cb := a0
			va := a1
			addr_stack @a1, frame.st
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .ct_ret
			end
			a5 = mem32[cb + gt.GpuCmdBuf.flags]
			a5 = a5 & 0xffff
			if a5 == 0 then
				a5 = mi.IntelGen.GEN125
			end
			addr_stack @a0, frame.st
			movi @a1, mi.PC_CS_STALL | mi.PC_POST_SYNC_TIMESTAMP
			a2 := va
			a3 = 0
			a4 = 0
			invoke icmd.emit_pipe_control_gen
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .ct_ret
			end
			ta = mem64[stack + frame.st + icmd.BatchStream.dwords]
			ta = ta << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = gt.GPU_OK
			.ct_ret:
		end
		ret
	end

// Submits a recorded batch buffer to Xe (XE_EXEC + timeline syncobj) or i915 (EXECBUFFER2 softpin).
submit_queue:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let dev @ abi.s0, cb @ abi.s1, qid @ abi.s2, outf @ abi.s3, batch_hdl @ abi.s4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(syncs: drm.DrmXeSync[2], xex: drm.DrmXeExec, eb: drm.DrmI915GemExecbuffer2, objs: drm.DrmI915GemExecObject2[32], batch_va: u64, next_seq: u64), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sq_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sq_ret
			end
			dev := a0
			cb := a1
			qid := a2
			outf := a4
			ta = mem32[cb + gt.GpuCmdBuf.err]
			if ta ~= 0 then
				rv = sext32(ta)
				goto .sq_ret
			end

			ta = mem64[dev + GpuDevice.fence_seq]
			ta = ta + 1
			mem64[stack + frame.next_seq] = ta

			ta = mem32[dev + GpuDevice.driver_kind]
			if ta == DRV_XE then
				// Sync[0]: wait on xe_bind_syncobj; Sync[1]: signal timeline xe_exec_syncobj @ next_seq
				addr_stack @a0, frame.syncs
				a1 = drm.DrmXeSync.SIZE * 2
				invoke mem.zero
				ta = drm.XE_SYNC_TYPE_SYNCOBJ
				mem32[stack + frame.syncs + drm.DrmXeSync.type] = ta
				ta = mem32[dev + GpuDevice.xe_bind_syncobj]
				mem64[stack + frame.syncs + drm.DrmXeSync.handle] = ta

				ta = drm.XE_SYNC_TYPE_TIMELINE_SYNCOBJ
				mem32[stack + frame.syncs + drm.DrmXeSync.SIZE + drm.DrmXeSync.type] = ta
				ta = drm.XE_SYNC_FLAG_SIGNAL
				mem32[stack + frame.syncs + drm.DrmXeSync.SIZE + drm.DrmXeSync.flags] = ta
				batch_hdl = mem32[dev + GpuDevice.xe_exec_syncobj]
				mem64[stack + frame.syncs + drm.DrmXeSync.SIZE + drm.DrmXeSync.handle] = batch_hdl
				ta = mem64[stack + frame.next_seq]
				mem64[stack + frame.syncs + drm.DrmXeSync.SIZE + drm.DrmXeSync.timeline_value] = ta

				addr_stack @a0, frame.xex
				a1 = drm.DrmXeExec.SIZE
				invoke mem.zero
				if qid == gt.GPU_QUEUE_GFX then
					ta = mem32[dev + GpuDevice.xe_render_q]
				else
					ta = mem32[dev + GpuDevice.xe_compute_q]
				end
				mem32[stack + frame.xex + drm.DrmXeExec.exec_queue_id] = ta
				ta = 2
				mem32[stack + frame.xex + drm.DrmXeExec.num_syncs] = ta
				addr_stack @ta, frame.syncs
				mem64[stack + frame.xex + drm.DrmXeExec.syncs] = ta
				ta = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
				mem64[stack + frame.xex + drm.DrmXeExec.address] = ta
				ta = 1
				mem16[stack + frame.xex + drm.DrmXeExec.num_batch_buffer] = ta

				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_XE_EXEC
				addr_stack @a2, frame.xex
				sys_trap sys.SYS_IOCTL
				if rv <s 0 then
					rv = gt.GPU_ERR_IO
					goto .sq_ret
				end
				ta = mem64[stack + frame.next_seq]
				mem64[dev + GpuDevice.fence_seq] = ta
				if outf ~= 0 then
					mem64[outf + gt.GpuFence.value] = ta
					ta = 0
					mem64[outf + gt.GpuFence.fence_cpu_va] = ta
					mem32[outf + gt.GpuFence.sync_obj] = batch_hdl
					ta = gt.GPU_BACKEND_INTEL_DRM
					mem32[outf + gt.GpuFence.backend_tag] = ta
				end
				rv = gt.GPU_OK
				goto .sq_ret
			end

			// DRV_I915 softpin EXECBUFFER2 path
			a3 = mem32[dev + GpuDevice.i915_bo_count]
			if a3 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sq_ret
			end
			if a3 >u I915_MAX_BOS then
				a3 = I915_MAX_BOS
			end
			addr_stack @a0, frame.objs
			a1 := a3
			ta = drm.DrmI915GemExecObject2.SIZE
			a1 = a1 * ta
			invoke mem.zero

			// Populate exec_object2 entries; match batch BO containing ib_gpu_va and place it last
			a0 = 0 // src index
			a1 = 0 // dst index
			batch_hdl = 0
			ta = 0
			mem64[stack + frame.batch_va] = ta
			a4 = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
			a3 = mem32[dev + GpuDevice.i915_bo_count]
			if a3 >u I915_MAX_BOS then
				a3 = I915_MAX_BOS
			end
			while a0 <u a3 do
				a2 := dev
				a2 = a2 + GpuDevice.i915_bo_vas
				ta = mem64[a2 + a0 * 8]
				a2 := dev
				a2 = a2 + GpuDevice.i915_bo_sizes
				tb = mem64[a2 + a0 * 8]
				// Check if batch_hdl == 0 && a4 >=u bo_va && (a4 - bo_va) <u bo_size
				if batch_hdl == 0 then
					if a4 >=u ta then
						a2 := a4
						a2 = a2 - ta
						if a2 <u tb then
							a2 := dev
							a2 = a2 + GpuDevice.i915_bo_handles
							batch_hdl = mem32[a2 + a0 * 4]
							mem64[stack + frame.batch_va] = ta
							a0 = a0 + 1
							continue
						end
					end
				end
				a2 := dev
				a2 = a2 + GpuDevice.i915_bo_handles
				tb = mem32[a2 + a0 * 4]
				addr_stack @a2, frame.objs
				ta := a1
				ta = ta << 6
				a2 = a2 + ta
				ta := a1
				ta = ta << 3
				a2 = a2 - ta
				mem32[a2 + drm.DrmI915GemExecObject2.handle] = tb
				tb := dev
				tb = tb + GpuDevice.i915_bo_vas
				ta = mem64[tb + a0 * 8]
				mem64[a2 + drm.DrmI915GemExecObject2.offset] = ta
				movi @ta, drm.EXEC_OBJECT_PINNED | drm.EXEC_OBJECT_SUPPORTS_48B_ADDRESS | drm.EXEC_OBJECT_WRITE
				mem64[a2 + drm.DrmI915GemExecObject2.flags] = ta
				a1 = a1 + 1
				a0 = a0 + 1
			end
			if batch_hdl == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .sq_ret
			end
			addr_stack @a2, frame.objs
			ta := a1
			ta = ta << 6
			a2 = a2 + ta
			ta := a1
			ta = ta << 3
			a2 = a2 - ta
			mem32[a2 + drm.DrmI915GemExecObject2.handle] = batch_hdl
			ta = mem64[stack + frame.batch_va]
			mem64[a2 + drm.DrmI915GemExecObject2.offset] = ta
			movi @ta, drm.EXEC_OBJECT_PINNED | drm.EXEC_OBJECT_SUPPORTS_48B_ADDRESS
			mem64[a2 + drm.DrmI915GemExecObject2.flags] = ta
			a1 = a1 + 1

			addr_stack @a0, frame.eb
			a1 = drm.DrmI915GemExecbuffer2.SIZE
			invoke mem.zero
			addr_stack @ta, frame.objs
			mem64[stack + frame.eb + drm.DrmI915GemExecbuffer2.buffers_ptr] = ta
			ta = mem32[dev + GpuDevice.i915_bo_count]
			if ta >u I915_MAX_BOS then
				ta = I915_MAX_BOS
			end
			mem32[stack + frame.eb + drm.DrmI915GemExecbuffer2.buffer_count] = ta
			ta = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
			tb = mem64[stack + frame.batch_va]
			ta = ta - tb
			mem32[stack + frame.eb + drm.DrmI915GemExecbuffer2.batch_start_offset] = ta
			ta = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			mem32[stack + frame.eb + drm.DrmI915GemExecbuffer2.batch_len] = ta
			movi @ta, drm.I915_EXEC_RENDER | drm.I915_EXEC_NO_RELOC
			mem64[stack + frame.eb + drm.DrmI915GemExecbuffer2.flags] = ta
			ta = mem32[dev + GpuDevice.i915_ctx_id]
			mem64[stack + frame.eb + drm.DrmI915GemExecbuffer2.rsvd1] = ta

			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_I915_GEM_EXECBUFFER2
			addr_stack @a2, frame.eb
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .sq_ret
			end
			ta = mem64[stack + frame.next_seq]
			mem64[dev + GpuDevice.fence_seq] = ta
			if outf ~= 0 then
				mem64[outf + gt.GpuFence.value] = ta
				ta = 0
				mem64[outf + gt.GpuFence.fence_cpu_va] = ta
				mem32[outf + gt.GpuFence.sync_obj] = batch_hdl
				ta = gt.GPU_BACKEND_INTEL_DRM
				mem32[outf + gt.GpuFence.backend_tag] = ta
			end
			rv = gt.GPU_OK
			.sq_ret:
		end
		ret
	end

submit:
	do
		let a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		a4 := a2
		a2 = gt.GPU_QUEUE_COMPUTE
		a3 = 0
		tail_invoke submit_queue
	end

wait:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, fnc @ abi.s1, tmo @ abi.s2, ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(stw: drm.DrmSyncobjTimelineWait, hdl: u32, pt: u64, ts: sys.Timespec, gw: drm.DrmI915GemWait), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .w_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .w_ret
			end
			dev := a0
			fnc := a1
			tmo := a2
			ta = mem32[dev + GpuDevice.driver_kind]
			if ta == DRV_XE then
				// Convert relative timeout_ns to absolute CLOCK_MONOTONIC deadline for SYNCOBJ_TIMELINE_WAIT
				if tmo <s 0 then
					movi @tmo, 0x7fffffffffffffff
				elseif tmo >s 0 then
					a0 = sys.CLOCK_MONOTONIC
					addr_stack @a1, frame.ts
					sys_trap sys.SYS_CLOCK_GETTIME
					if rv <s 0 then
						rv = gt.GPU_ERR_IO
						goto .w_ret
					end
					ta = mem64[stack + frame.ts + sys.Timespec.tv_sec]
					movi @tb, 1000000000
					ta = ta * tb
					tb = mem64[stack + frame.ts + sys.Timespec.tv_nsec]
					ta = ta + tb
					movi @tb, 0x7fffffffffffffff
					tb = tb - ta
					if tmo >u tb then
						movi @tmo, 0x7fffffffffffffff
					else
						tmo = tmo + ta
					end
				end
				ta = mem32[fnc + gt.GpuFence.sync_obj]
				mem32[stack + frame.hdl] = ta
				ta = mem64[fnc + gt.GpuFence.value]
				mem64[stack + frame.pt] = ta
				addr_stack @ta, frame.hdl
				mem64[stack + frame.stw + drm.DrmSyncobjTimelineWait.handles] = ta
				addr_stack @ta, frame.pt
				mem64[stack + frame.stw + drm.DrmSyncobjTimelineWait.points] = ta
				mem64[stack + frame.stw + drm.DrmSyncobjTimelineWait.timeout_nsec] = tmo
				ta = 1
				mem32[stack + frame.stw + drm.DrmSyncobjTimelineWait.count_handles] = ta
				ta = drm.DRM_SYNCOBJ_WAIT_FLAGS_WAIT_FOR_SUBMIT
				mem32[stack + frame.stw + drm.DrmSyncobjTimelineWait.flags] = ta
				ta = 0
				mem32[stack + frame.stw + drm.DrmSyncobjTimelineWait.first_signaled] = ta
				mem32[stack + frame.stw + drm.DrmSyncobjTimelineWait.pad] = ta
				mem64[stack + frame.stw + drm.DrmSyncobjTimelineWait.deadline_nsec] = ta
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT
				addr_stack @a2, frame.stw
				sys_trap sys.SYS_IOCTL
			else
				ta = mem32[fnc + gt.GpuFence.sync_obj]
				mem32[stack + frame.gw + drm.DrmI915GemWait.bo_handle] = ta
				ta = 0
				mem32[stack + frame.gw + drm.DrmI915GemWait.flags] = ta
				mem64[stack + frame.gw + drm.DrmI915GemWait.timeout_ns] = tmo
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_I915_GEM_WAIT
				addr_stack @a2, frame.gw
				sys_trap sys.SYS_IOCTL
			end
			if rv <s 0 then
				movi @ta, -LINUX_ETIME
				if rv == ta then
					rv = gt.GPU_ERR_TIMEOUT
				else
					rv = gt.GPU_ERR_IO
				end
				goto .w_ret
			end
			rv = gt.GPU_OK
			.w_ret:
		end
		ret
	end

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

dispatch_sync:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, outf @ abi.s1, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(f: gt.GpuFence), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ds_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .ds_ret
			end
			dev := a0
			outf := a2
			if outf == 0 then
				addr_stack @outf, frame.f
			end
			a2 := outf
			invoke submit
			if rv ~= 0 then
				goto .ds_ret
			end
			a0 := dev
			a1 := outf
			a2 = -1
			invoke wait
			.ds_ret:
		end
		ret
	end

fill_ops:
	do
		let ops @ abi.arg0, ta @ abi.t0, rv @ abi.ret0
		if ops == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		addr.near @ta, device_open
		mem64[ops + gt.GpuBackendOps.fn_dev_open] = ta
		addr.near @ta, device_close
		mem64[ops + gt.GpuBackendOps.fn_dev_close] = ta
		addr.near @ta, bo_alloc
		mem64[ops + gt.GpuBackendOps.fn_slab_alloc] = ta
		addr.near @ta, bo_free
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
		rv = gt.GPU_OK
		ret
	end

end

// Standard unified backend region stub
region text, align=16
end

// ============================================================================
// Graphics Region: 2D RENDER_SURFACE_STATE Descriptor & 3D Render Pass Helpers
// ============================================================================

region gfx, align=16

// Writes a 64-byte Gen9..Xe3 2D RENDER_SURFACE_STATE for a GpuTexDesc.
tex_write_desc:
	do
		let out @ abi.arg0, tex @ abi.arg1, idx @ abi.arg2, val @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		if out == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if tex == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		tb = mem64[tex + gt.GpuTexDesc.gpu_va]
		if tb == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		ta = mem32[tex + gt.GpuTexDesc.width]
		if ta == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		val = mem32[tex + gt.GpuTexDesc.height]
		if val == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end

		// Zero 64B RenderSurfaceState
		idx = 0
		ta = 0
		while idx <u 16 do
			mem32[out + idx * 4] = ta
			idx = idx + 1
		end

		// DW0: SURF_TYPE_2D | RGBA8_UNORM | VALIGN_4 | HALIGN_4
		movi @ta, mi.SURF_TYPE_2D | mi.SURF_FMT_R8G8B8A8_UNORM | mi.SURF_VALIGN_4 | mi.SURF_HALIGN_4
		mem32[out + mi.RenderSurfaceState.dw0] = ta

		// DW1: WB MOCS in [30:25] (MOCS_GEN12_WB = 2, valid WB on Gen9..Xe3)
		movi @ta, mi.MOCS_GEN12_WB << 25
		mem32[out + mi.RenderSurfaceState.dw1] = ta

		// DW2: (w - 1) | ((h - 1) << 16)
		ta = mem32[tex + gt.GpuTexDesc.width]
		ta = ta - 1
		ta = ta & 0x3fff
		val = mem32[tex + gt.GpuTexDesc.height]
		val = val - 1
		val = val & 0x3fff
		val = val << 16
		ta = ta | val
		mem32[out + mi.RenderSurfaceState.dw2] = ta

		// DW3: (pitch - 1) & 0x3ffff (default w * 4 if pitch == 0)
		ta = mem32[tex + gt.GpuTexDesc.pitch]
		if ta == 0 then
			ta = mem32[tex + gt.GpuTexDesc.width]
			ta = ta << 2
		end
		ta = ta - 1
		movi @val, 0x3ffff
		ta = ta & val
		mem32[out + mi.RenderSurfaceState.dw3] = ta

		// DW7: Identity Shader Channel Select RGBA
		movi @ta, mi.SURF_SCS_RGBA
		mem32[out + mi.RenderSurfaceState.dw7] = ta

		// DW8..DW9: 64-bit SurfaceBaseAddress
		mem32[out + mi.RenderSurfaceState.dw8] = tb
		tb = tb >> 32
		mem32[out + mi.RenderSurfaceState.dw9] = tb
		rv = gt.GPU_OK
		ret
	end

cmd_begin_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cb @ abi.s0, pass @ abi.s1, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(st: icmd.BatchStream), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cbp_ret
			end
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cbp_ret
			end
			cb := a0
			pass := a1
			addr_stack @a1, frame.st
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .cbp_ret
			end
			a2 = mem32[cb + gt.GpuCmdBuf.flags]
			a2 = a2 & 0xffff
			if a2 == 0 then
				a2 = mi.IntelGen.GEN125
			end
			addr_stack @a0, frame.st
			a1 := pass
			invoke igfx.emit_render_pass_gen
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cbp_ret
			end
			ta = mem64[stack + frame.st + icmd.BatchStream.dwords]
			ta = ta << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = gt.GPU_OK
			.cbp_ret:
		end
		ret
	end

cmd_end_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let cb @ abi.s0, ta @ abi.t0, rv @ abi.ret0
		frame save abi.lr, abi.s0, locals(st: icmd.BatchStream), align 16
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cep_ret
			end
			cb := a0
			addr_stack @a1, frame.st
			invoke _cmd_open_stream
			if rv ~= 0 then
				goto .cep_ret
			end
			a5 = mem32[cb + gt.GpuCmdBuf.flags]
			a5 = a5 & 0xffff
			if a5 == 0 then
				a5 = mi.IntelGen.GEN125
			end
			addr_stack @a0, frame.st
			movi @a1, mi.PC_GFX_FLUSH_FLAGS
			a2 = 0
			a3 = 0
			a4 = 0
			invoke icmd.emit_pipe_control_gen
			if rv ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = rv
				goto .cep_ret
			end
			ta = mem64[stack + frame.st + icmd.BatchStream.dwords]
			ta = ta << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = ta
			rv = gt.GPU_OK
			.cep_ret:
		end
		ret
	end

end
