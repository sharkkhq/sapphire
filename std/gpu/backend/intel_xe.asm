// std/gpu/backend/intel_xe.asm — Layer 2: Unified Zero-Cost Intel Gen12/Xe Backend (Linux DRM/Xe)
// Dependencies: Layer 0 (abi/linux, abi/drm, gpu/types, gpu/intel/mi_regs),
//               Layer 1 (mem, gpu/intel/cmd, gpu/intel/compute, gpu/intel/gfx).
// Zero libc, zero libdrm, zero hidden heap allocations, 0 bytes emitted on import.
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

INTEL_VENDOR_ID = 0x8086
XE_VA_BASE      = 0x10000000
LINUX_ETIME     = 62

// Caller-owned unified Intel Xe GPU device state (160 bytes; zero hidden heap allocations)
struct GpuDevice
	fd:               i64              // +0   DRM render node fd (-1 if closed)
	vm_id:            u32              // +8   Xe VM handle
	compute_queue_id: u32              // +12  Xe compute exec_queue handle
	render_queue_id:  u32              // +16  Xe render/3D exec_queue handle
	device_id:        u32              // +20  PCI device ID
	va_base:          u64              // +24  lowest usable GPU VA
	va_cursor:        u64              // +32  bump GPU VA cursor (64 KiB aligned)
	min_align:        u32              // +40  min page alignment (>= 4096)
	open_flags:       u32              // +44  1 if open, 0 if closed
	fence_seq:        u64              // +48  monotonic user fence sequence
	fence_slab:       gt.GpuSlab       // +56..103 (48 B)
	info:             gt.GpuDeviceInfo // +104..151 (48 B)
	_pad0:            u64              // +152..159
end
assert GpuDevice.SIZE == 160
assert GpuDevice.va_base == 24
assert GpuDevice.info == 104

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function device_open_path(dev: *GpuDevice, path_cstr: *const u8): i64
contract device_open_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 768
	stack_net 0
end

// hydro: function device_open(dev: *GpuDevice): i64
contract device_open
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 784
	stack_net 0
end

// hydro: function device_close(dev: *GpuDevice): i64
contract device_close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 384
	stack_net 0
end

// hydro: function bo_alloc(dev: *GpuDevice, bytes: u64, flags: u32, out_slab: *u8): i64
contract bo_alloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 448
	stack_net 0
end

// hydro: function bo_free(dev: *GpuDevice, slab: *u8): i64
contract bo_free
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
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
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

// hydro: function cmd_end(cb: *u8): i64
contract cmd_end
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function submit(dev: *GpuDevice, cb: *u8, out_fence: *u8): i64
contract submit
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 320
	stack_net 0
end

// hydro: function wait(dev: *GpuDevice, fence: *const u8, timeout_ns: i64): i64
contract wait
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 192
	stack_net 0
end

// hydro: function poll(dev: *GpuDevice, fence: *const u8): i64
contract poll
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function dispatch_sync(dev: *GpuDevice, cb: *u8, out_fence: *u8): i64
contract dispatch_sync
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 384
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

// hydro: function submit_queue(dev: *GpuDevice, cb: *u8, queue_id: u32, shared_bo: u32, out_fence: *u8): i64
contract submit_queue
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 320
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
// Implementation
//   region core    : device open/close, BO alloc/free/sync, cmd_begin/end
//   region compute : pipeline_create, cmd_dispatch/barrier/write/timestamp, submit/wait/poll/dispatch_sync/fill_ops
//   region text    : unified backend region stub (0 bytes)
//   region gfx     : 3D render pass & multi-queue submission
// ============================================================================

region core, align=16

_default_render_path:
	byte "/dev/dri/renderD128", 0

	align 16
device_open_path:
	do
		let p_dev @ abi.arg0, p_path @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, fd @ abi.s1, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, locals(ver: drm.DrmVersion, name_buf: u8[16], vm_req: drm.DrmXeVmCreate, eci: drm.DrmXeEngineClassInstance, q_req: drm.DrmXeExecQueueCreate, qd: drm.DrmXeExecQueueDestroy, vd: drm.DrmXeVmDestroy), align 16
			if p_dev == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			dev := p_dev
			fd = -1
			if p_path == 0 then
				addr.near @p_path, _default_render_path
			end

			// Zero device struct
			a0 := dev
			a1 = GpuDevice.SIZE
			invoke mem.zero
			t0 = -1
			mem64[dev + GpuDevice.fd] = t0

			// openat(AT_FDCWD, path, O_RDWR, 0)
			a0 = sys.AT_FDCWD
			a1 := p_path
			a2 = sys.O_RDWR
			a3 = 0
			sys_trap sys.SYS_OPENAT
			if res <s 0 then
				res = gt.GPU_ERR_NO_DEVICE
				goto .done
			end
			fd := res

			// Verify DRM driver name == "xe"
			addr_stack @a0, frame.ver
			a1 = drm.DrmVersion.SIZE
			invoke mem.zero
			t0 = 15
			mem64[stack + frame.ver + drm.DrmVersion.name_len] = t0
			addr_stack @t0, frame.name_buf
			mem64[stack + frame.ver + drm.DrmVersion.name] = t0
			a0 := fd
			movi @a1, drm.DRM_IOCTL_VERSION
			addr_stack @a2, frame.ver
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				goto .fail_cleanup
			end
			t0 = mem8[stack + frame.name_buf]
			if t0 ~= 0x78 then
				goto .fail_cleanup
			end
			t0 = mem8[stack + frame.name_buf + 1]
			if t0 ~= 0x65 then
				goto .fail_cleanup
			end
			t0 = mem8[stack + frame.name_buf + 2]
			if t0 ~= 0 then
				goto .fail_cleanup
			end

			// Create Xe VM
			addr_stack @a0, frame.vm_req
			a1 = drm.DrmXeVmCreate.SIZE
			invoke mem.zero
			a0 := fd
			movi @a1, drm.DRM_IOCTL_XE_VM_CREATE
			addr_stack @a2, frame.vm_req
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				goto .fail_cleanup
			end
			t0 = mem32[stack + frame.vm_req + drm.DrmXeVmCreate.vm_id]
			mem32[dev + GpuDevice.vm_id] = t0

			// Create compute exec queue (fallback to RENDER if no dedicated CCS)
			addr_stack @a0, frame.eci
			a1 = drm.DrmXeEngineClassInstance.SIZE
			invoke mem.zero
			t0 = drm.XeEngineClass.COMPUTE
			mem16[stack + frame.eci + drm.DrmXeEngineClassInstance.engine_class] = t0

			addr_stack @a0, frame.q_req
			a1 = drm.DrmXeExecQueueCreate.SIZE
			invoke mem.zero
			t0 = 1
			mem16[stack + frame.q_req + drm.DrmXeExecQueueCreate.width] = t0
			mem16[stack + frame.q_req + drm.DrmXeExecQueueCreate.num_placements] = t0
			t0 = mem32[dev + GpuDevice.vm_id]
			mem32[stack + frame.q_req + drm.DrmXeExecQueueCreate.vm_id] = t0
			addr_stack @t0, frame.eci
			mem64[stack + frame.q_req + drm.DrmXeExecQueueCreate.instances] = t0

			a0 := fd
			movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_CREATE
			addr_stack @a2, frame.q_req
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				t0 = drm.XeEngineClass.RENDER
				mem16[stack + frame.eci + drm.DrmXeEngineClassInstance.engine_class] = t0
				a0 := fd
				movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_CREATE
				addr_stack @a2, frame.q_req
				sys_trap sys.SYS_IOCTL
				if res <s 0 then
					goto .fail_cleanup
				end
			end
			t0 = mem32[stack + frame.q_req + drm.DrmXeExecQueueCreate.exec_queue_id]
			mem32[dev + GpuDevice.compute_queue_id] = t0

			// Create render exec queue
			t0 = drm.XeEngineClass.RENDER
			mem16[stack + frame.eci + drm.DrmXeEngineClassInstance.engine_class] = t0
			t0 = 0
			mem32[stack + frame.q_req + drm.DrmXeExecQueueCreate.exec_queue_id] = t0
			a0 := fd
			movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_CREATE
			addr_stack @a2, frame.q_req
			sys_trap sys.SYS_IOCTL
			if res >=s 0 then
				t0 = mem32[stack + frame.q_req + drm.DrmXeExecQueueCreate.exec_queue_id]
				mem32[dev + GpuDevice.render_queue_id] = t0
			end

			// Populate fd & VA cursor before allocating user-fence BO
			mem64[dev + GpuDevice.fd] = fd
			movi @t0, XE_VA_BASE
			mem64[dev + GpuDevice.va_base] = t0
			mem64[dev + GpuDevice.va_cursor] = t0
			t0 = 4096
			mem32[dev + GpuDevice.min_align] = t0

			// Allocate 4096B user-fence slab
			a0 := dev
			a1 = 4096
			a2 = gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT
			a3 := dev
			a3 = a3 + GpuDevice.fence_slab
			invoke bo_alloc
			if res ~= 0 then
				goto .fail_cleanup
			end
			t0 = mem64[dev + GpuDevice.fence_slab + gt.GpuSlab.cpu_va]
			a0 = 0
			mem64[t0] = a0
			mem64[dev + GpuDevice.fence_seq] = a0

			t0 = 1
			mem32[dev + GpuDevice.open_flags] = t0
			t0 = gt.GPU_BACKEND_INTEL_DRM
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.backend_id] = t0
			movi @t0, INTEL_VENDOR_ID
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.vendor_id] = t0
			t0 = 1024
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size] = t0
			t0 = 64
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align] = t0
			mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.shader_align] = t0

			res = gt.GPU_OK
			goto .done

			.fail_cleanup:
			t0 = mem32[dev + GpuDevice.render_queue_id]
			if t0 ~= 0 then
				addr_stack @a0, frame.qd
				a1 = drm.DrmXeExecQueueDestroy.SIZE
				invoke mem.zero
				t0 = mem32[dev + GpuDevice.render_queue_id]
				mem32[stack + frame.qd + drm.DrmXeExecQueueDestroy.exec_queue_id] = t0
				a0 := fd
				movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_DESTROY
				addr_stack @a2, frame.qd
				sys_trap sys.SYS_IOCTL
			end
			t0 = mem32[dev + GpuDevice.compute_queue_id]
			if t0 ~= 0 then
				addr_stack @a0, frame.qd
				a1 = drm.DrmXeExecQueueDestroy.SIZE
				invoke mem.zero
				t0 = mem32[dev + GpuDevice.compute_queue_id]
				mem32[stack + frame.qd + drm.DrmXeExecQueueDestroy.exec_queue_id] = t0
				a0 := fd
				movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_DESTROY
				addr_stack @a2, frame.qd
				sys_trap sys.SYS_IOCTL
			end
			t0 = mem32[dev + GpuDevice.vm_id]
			if t0 ~= 0 then
				addr_stack @a0, frame.vd
				a1 = drm.DrmXeVmDestroy.SIZE
				invoke mem.zero
				t0 = mem32[dev + GpuDevice.vm_id]
				mem32[stack + frame.vd + drm.DrmXeVmDestroy.vm_id] = t0
				a0 := fd
				movi @a1, drm.DRM_IOCTL_XE_VM_DESTROY
				addr_stack @a2, frame.vd
				sys_trap sys.SYS_IOCTL
			end
			a0 := fd
			sys_trap sys.SYS_CLOSE
			t0 = -1
			mem64[dev + GpuDevice.fd] = t0
			t0 = 0
			mem32[dev + GpuDevice.vm_id] = t0
			mem32[dev + GpuDevice.compute_queue_id] = t0
			mem32[dev + GpuDevice.render_queue_id] = t0
			res = gt.GPU_ERR_NO_DEVICE
			.done:
		end
		ret
	end

device_open:
	do
		let a1 @ abi.arg1
		a1 = 0
		tail_invoke device_open_path
	end

device_close:
	do
		let p_dev @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, fd @ abi.s1, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, locals(qd: drm.DrmXeExecQueueDestroy, vd: drm.DrmXeVmDestroy), align 16
			if p_dev == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			dev := p_dev
			fd = mem64[dev + GpuDevice.fd]
			if fd <s 0 then
				res = gt.GPU_OK
				goto .done
			end

			// Free user-fence BO if allocated
			t0 = mem64[dev + GpuDevice.fence_slab + gt.GpuSlab.size]
			if t0 ~= 0 then
				a0 := dev
				a1 := dev
				a1 = a1 + GpuDevice.fence_slab
				invoke bo_free
				a0 := dev
				a0 = a0 + GpuDevice.fence_slab
				a1 = gt.GpuSlab.SIZE
				invoke mem.zero
			end

			// Destroy render queue if open
			t0 = mem32[dev + GpuDevice.render_queue_id]
			if t0 ~= 0 then
				addr_stack @a0, frame.qd
				a1 = drm.DrmXeExecQueueDestroy.SIZE
				invoke mem.zero
				t0 = mem32[dev + GpuDevice.render_queue_id]
				mem32[stack + frame.qd + drm.DrmXeExecQueueDestroy.exec_queue_id] = t0
				a0 := fd
				movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_DESTROY
				addr_stack @a2, frame.qd
				sys_trap sys.SYS_IOCTL
			end

			// Destroy compute queue if open
			t0 = mem32[dev + GpuDevice.compute_queue_id]
			if t0 ~= 0 then
				addr_stack @a0, frame.qd
				a1 = drm.DrmXeExecQueueDestroy.SIZE
				invoke mem.zero
				t0 = mem32[dev + GpuDevice.compute_queue_id]
				mem32[stack + frame.qd + drm.DrmXeExecQueueDestroy.exec_queue_id] = t0
				a0 := fd
				movi @a1, drm.DRM_IOCTL_XE_EXEC_QUEUE_DESTROY
				addr_stack @a2, frame.qd
				sys_trap sys.SYS_IOCTL
			end

			// Destroy VM if open
			t0 = mem32[dev + GpuDevice.vm_id]
			if t0 ~= 0 then
				addr_stack @a0, frame.vd
				a1 = drm.DrmXeVmDestroy.SIZE
				invoke mem.zero
				t0 = mem32[dev + GpuDevice.vm_id]
				mem32[stack + frame.vd + drm.DrmXeVmDestroy.vm_id] = t0
				a0 := fd
				movi @a1, drm.DRM_IOCTL_XE_VM_DESTROY
				addr_stack @a2, frame.vd
				sys_trap sys.SYS_IOCTL
			end

			a0 := fd
			sys_trap sys.SYS_CLOSE
			t0 = -1
			mem64[dev + GpuDevice.fd] = t0
			t0 = 0
			mem32[dev + GpuDevice.open_flags] = t0
			mem32[dev + GpuDevice.vm_id] = t0
			mem32[dev + GpuDevice.compute_queue_id] = t0
			mem32[dev + GpuDevice.render_queue_id] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

bo_alloc:
	do
		let p_dev @ abi.arg0, p_bytes @ abi.arg1, p_flags @ abi.arg2, p_out @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let dev @ abi.s0, sz @ abi.s1, flg @ abi.s2, out @ abi.s3, va @ abi.s4
		let t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(gem: drm.DrmXeGemCreate, mm: drm.DrmXeGemMmapOffset, vmb: drm.DrmXeVmBind, gc: drm.DrmGemClose, handle: u64, cpu_va: u64, old_va: u64), align 16
			if p_dev == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_out == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_bytes == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			dev := p_dev
			// Page-align size (4096) with overflow check
			sz := p_bytes
			sz = sz + 4095
			if sz <u p_bytes then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			sz = sz & -4096
			flg := p_flags
			out := p_out

			// DRM_IOCTL_XE_GEM_CREATE
			addr_stack @a0, frame.gem
			a1 = drm.DrmXeGemCreate.SIZE
			invoke mem.zero
			mem64[stack + frame.gem + drm.DrmXeGemCreate.size] = sz
			t0 = 1
			mem32[stack + frame.gem + drm.DrmXeGemCreate.placement] = t0
			t0 = drm.XE_GEM_CPU_CACHING_WC
			mem16[stack + frame.gem + drm.DrmXeGemCreate.cpu_caching] = t0
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_XE_GEM_CREATE
			addr_stack @a2, frame.gem
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				res = gt.GPU_ERR_IO
				goto .done
			end
			t0 = mem32[stack + frame.gem + drm.DrmXeGemCreate.handle]
			mem64[stack + frame.handle] = t0

			// DRM_IOCTL_XE_GEM_MMAP_OFFSET
			addr_stack @a0, frame.mm
			a1 = drm.DrmXeGemMmapOffset.SIZE
			invoke mem.zero
			t0 = mem64[stack + frame.handle]
			mem32[stack + frame.mm + drm.DrmXeGemMmapOffset.handle] = t0
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_XE_GEM_MMAP_OFFSET
			addr_stack @a2, frame.mm
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				goto .fail_close_gem
			end

			// mmap(0, sz, PROT_READ|PROT_WRITE, MAP_SHARED, fd, offset)
			a0 = 0
			a1 := sz
			a2 = sys.PROT_READ | sys.PROT_WRITE
			a3 = sys.MAP_SHARED
			a4 = mem64[dev + GpuDevice.fd]
			a5 = mem64[stack + frame.mm + drm.DrmXeGemMmapOffset.offset]
			sys_trap sys.SYS_MMAP
			if res <s 0 then
				goto .fail_close_gem
			end
			mem64[stack + frame.cpu_va] = res

			// Bump-allocate 64 KiB aligned GPU VA (save old_va for rollback)
			va = mem64[dev + GpuDevice.va_cursor]
			mem64[stack + frame.old_va] = va
			t0 := sz
			movi @a0, 65535
			t0 = t0 + a0
			t0 = t0 & -65536
			t0 = t0 + va
			mem64[dev + GpuDevice.va_cursor] = t0

			// DRM_IOCTL_XE_VM_BIND (MAP)
			addr_stack @a0, frame.vmb
			a1 = drm.DrmXeVmBind.SIZE
			invoke mem.zero
			t0 = mem32[dev + GpuDevice.vm_id]
			mem32[stack + frame.vmb + drm.DrmXeVmBind.vm_id] = t0
			t0 = 1
			mem32[stack + frame.vmb + drm.DrmXeVmBind.num_binds] = t0
			t0 = mem64[stack + frame.handle]
			mem32[stack + frame.vmb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.obj] = t0
			mem64[stack + frame.vmb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.range] = sz
			mem64[stack + frame.vmb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.addr] = va
			t0 = drm.XeVmBindOp.MAP
			mem32[stack + frame.vmb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.op] = t0
			t0 = drm.XE_VM_BIND_FLAG_IMMEDIATE
			mem32[stack + frame.vmb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.flags] = t0
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_XE_VM_BIND
			addr_stack @a2, frame.vmb
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				t0 = mem64[stack + frame.old_va]
				mem64[dev + GpuDevice.va_cursor] = t0
				a0 = mem64[stack + frame.cpu_va]
				a1 := sz
				sys_trap sys.SYS_MUNMAP
				goto .fail_close_gem
			end

			// Fill GpuSlab
			mem64[out + gt.GpuSlab.gpu_va] = va
			t0 = mem64[stack + frame.cpu_va]
			mem64[out + gt.GpuSlab.cpu_va] = t0
			mem64[out + gt.GpuSlab.size] = sz
			t0 = mem64[stack + frame.handle]
			mem32[out + gt.GpuSlab.handle] = t0
			t0 = 0
			mem32[out + gt.GpuSlab.resource] = t0
			mem32[out + gt.GpuSlab.flags] = flg
			t0 = gt.GPU_BACKEND_INTEL_DRM
			mem32[out + gt.GpuSlab.backend_tag] = t0
			t0 = 0
			mem64[out + gt.GpuSlab._pad0] = t0
			res = gt.GPU_OK
			goto .done

			.fail_close_gem:
			t0 = mem64[stack + frame.handle]
			mem32[stack + frame.gc + drm.DrmGemClose.handle] = t0
			t0 = 0
			mem32[stack + frame.gc + drm.DrmGemClose.pad] = t0
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_GEM_CLOSE
			addr_stack @a2, frame.gc
			sys_trap sys.SYS_IOCTL
			res = gt.GPU_ERR_IO
			.done:
		end
		ret
	end

bo_free:
	do
		let p_dev @ abi.arg0, p_slab @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, slab @ abi.s1, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, locals(vmb: drm.DrmXeVmBind, gc: drm.DrmGemClose), align 16
			if p_dev == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_slab == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			dev := p_dev
			slab := p_slab

			// Unbind from Xe VM
			addr_stack @a0, frame.vmb
			a1 = drm.DrmXeVmBind.SIZE
			invoke mem.zero
			t0 = mem32[dev + GpuDevice.vm_id]
			mem32[stack + frame.vmb + drm.DrmXeVmBind.vm_id] = t0
			t0 = 1
			mem32[stack + frame.vmb + drm.DrmXeVmBind.num_binds] = t0
			t0 = mem64[slab + gt.GpuSlab.size]
			mem64[stack + frame.vmb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.range] = t0
			t0 = mem64[slab + gt.GpuSlab.gpu_va]
			mem64[stack + frame.vmb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.addr] = t0
			t0 = drm.XeVmBindOp.UNMAP
			mem32[stack + frame.vmb + drm.DrmXeVmBind.bind + drm.DrmXeVmBindOp.op] = t0
			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_XE_VM_BIND
			addr_stack @a2, frame.vmb
			sys_trap sys.SYS_IOCTL

			// munmap(cpu_va, size)
			a0 = mem64[slab + gt.GpuSlab.cpu_va]
			if a0 ~= 0 then
				a1 = mem64[slab + gt.GpuSlab.size]
				sys_trap sys.SYS_MUNMAP
			end

			// DRM_IOCTL_GEM_CLOSE
			t0 = mem32[slab + gt.GpuSlab.handle]
			if t0 ~= 0 then
				mem32[stack + frame.gc + drm.DrmGemClose.handle] = t0
				t0 = 0
				mem32[stack + frame.gc + drm.DrmGemClose.pad] = t0
				a0 = mem64[dev + GpuDevice.fd]
				movi @a1, drm.DRM_IOCTL_GEM_CLOSE
				addr_stack @a2, frame.gc
				sys_trap sys.SYS_IOCTL
			end

			res = gt.GPU_OK
			.done:
		end
		ret
	end

slab_sync_host:
	do
		let dev @ abi.arg0, slab @ abi.arg1, off @ abi.arg2, len @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if dev == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if slab == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		t0 := off
		t0 = t0 + len
		if t0 <u off then
			res = gt.GPU_ERR_INVALID
			ret
		end
		t1 = mem64[slab + gt.GpuSlab.size]
		if t0 >u t1 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		barrier.rw
		res = gt.GPU_OK
		ret
	end

cmd_begin:
	do
		let cb @ abi.arg0, ib @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if cb == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if ib == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		t0 = mem64[ib + gt.GpuBuffer.gpu_va]
		t1 = mem64[ib + gt.GpuBuffer.cpu_va]
		if t0 == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if t1 == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		mem64[cb + gt.GpuCmdBuf.ib_gpu_va] = t0
		mem64[cb + gt.GpuCmdBuf.ib_cpu_va] = t1
		t0 = mem64[ib + gt.GpuBuffer.size]
		if t0 <u 64 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		t0 = t0 & -4
		mem64[cb + gt.GpuCmdBuf.ib_cap_bytes] = t0
		t0 = 0
		mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
		mem32[cb + gt.GpuCmdBuf.dispatch_count] = t0
		mem32[cb + gt.GpuCmdBuf.flags] = t0
		mem32[cb + gt.GpuCmdBuf.err] = t0
		res = gt.GPU_OK
		ret
	end

cmd_end:
	do
		let p_cb @ abi.arg0
		let a0 @ abi.arg0
		let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.lr, locals(st: icmd.BatchStream), align 16
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cb := p_cb
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			mem64[stack + frame.st + icmd.BatchStream.base] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.dwords] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.cap] = t0

			addr_stack @a0, frame.st
			invoke icmd.emit_bb_end
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end
			t0 = mem64[stack + frame.st + icmd.BatchStream.dwords]
			t0 = t0 << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

end

region compute, align=16

pipeline_create:
	do
		let p_out @ abi.arg0, p_desc @ abi.arg1, p_arena @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let out @ abi.s0, desc @ abi.s1, arena @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			if p_out == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_desc == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_arena == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			out := p_out
			desc := p_desc
			arena := p_arena

			// Validate code pointer, size (>0, 64B aligned), and arena CPU VA
			t0 = mem64[desc + gt.GpuShaderDesc.code_ptr]
			if t0 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			t1 = mem64[desc + gt.GpuShaderDesc.code_bytes]
			if t1 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			a0 := t1
			a0 = a0 & 63
			if a0 ~= 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			a0 = mem64[arena + gt.GpuArena.slab_cpu_va]
			if a0 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end

			// Bump-allocate 64-byte-aligned code buffer from GpuArena with overflow checks
			t0 = mem64[arena + gt.GpuArena.cursor]
			a0 := t0
			t0 = t0 + 63
			if t0 <u a0 then
				res = gt.GPU_ERR_OOM
				goto .done
			end
			t0 = t0 & -64
			a0 := t0
			a0 = a0 + t1
			if a0 <u t0 then
				res = gt.GPU_ERR_OOM
				goto .done
			end
			a1 = mem64[arena + gt.GpuArena.size]
			if a0 >u a1 then
				res = gt.GPU_ERR_OOM
				goto .done
			end
			mem64[arena + gt.GpuArena.cursor] = a0
			a1 = mem64[arena + gt.GpuArena.high_water]
			if a0 >u a1 then
				mem64[arena + gt.GpuArena.high_water] = a0
			end
			a0 = mem64[arena + gt.GpuArena.slab_gpu_va]
			a0 = a0 + t0
			mem64[out + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va] = a0
			a0 = mem64[arena + gt.GpuArena.slab_cpu_va]
			a0 = a0 + t0
			mem64[out + gt.GpuPipeline.code_buf + gt.GpuBuffer.cpu_va] = a0
			mem64[out + gt.GpuPipeline.code_buf + gt.GpuBuffer.size] = t1
			mem64[out + gt.GpuPipeline.code_buf + gt.GpuBuffer.offset] = t0
			a1 = gt.GPU_MEM_SHADER_CODE
			mem32[out + gt.GpuPipeline.code_buf + gt.GpuBuffer.flags] = a1
			a1 = 0
			mem32[out + gt.GpuPipeline.code_buf + gt.GpuBuffer._pad0] = a1

			a1 = mem64[desc + gt.GpuShaderDesc.code_ptr]
			a2 := t1
			invoke mem.copy

			t0 = mem64[desc + gt.GpuShaderDesc.code_bytes]
			mem64[out + gt.GpuPipeline.code_bytes] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.instr_units]
			mem32[out + gt.GpuPipeline.instr_units] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.full_regs]
			mem32[out + gt.GpuPipeline.full_regs] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.const_vec4s]
			mem32[out + gt.GpuPipeline.const_vec4s] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.buf_cbase]
			mem32[out + gt.GpuPipeline.buf_cbase] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.user_cbase]
			mem32[out + gt.GpuPipeline.user_cbase] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.branchstack]
			mem32[out + gt.GpuPipeline.branchstack] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.local_x]
			mem32[out + gt.GpuPipeline.local_x] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.local_y]
			mem32[out + gt.GpuPipeline.local_y] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.local_z]
			mem32[out + gt.GpuPipeline.local_z] = t0
			t0 = mem32[desc + gt.GpuShaderDesc.num_bufs]
			mem32[out + gt.GpuPipeline.num_bufs] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

cmd_dispatch:
	do
		let p_cb @ abi.arg0, p_disp @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let cb @ abi.s0, disp @ abi.s1, pipe @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(st: icmd.BatchStream, wd: icmd.ComputeWalkerDesc), align 16
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_disp == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cb := p_cb
			disp := p_disp
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			pipe = mem64[disp + gt.GpuDispatch.pipeline_ptr]
			if pipe == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end

			t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			mem64[stack + frame.st + icmd.BatchStream.base] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.dwords] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.cap] = t0

			// Emit STATE_BASE_ADDRESS with Instruction Base = pipe.code_buf.gpu_va (kernel_offset = 0)
			addr_stack @a0, frame.st
			a1 = 0
			a2 = 0
			a3 = 0
			a4 = mem64[pipe + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
			a5 = 0
			invoke icmd.emit_state_base_address
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end

			addr_stack @a0, frame.wd
			a1 = icmd.ComputeWalkerDesc.SIZE
			invoke mem.zero
			t0 = 0
			mem64[stack + frame.wd + icmd.ComputeWalkerDesc.kernel_offset] = t0
			// Compute local_x/y/z (each >= 1) and SIMD8 threads_per_tg = (lx*ly*lz + 7) >> 3
			t0 = mem32[pipe + gt.GpuPipeline.local_x]
			if t0 == 0 then
				t0 = 1
			end
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_x] = t0
			t1 = mem32[pipe + gt.GpuPipeline.local_y]
			if t1 == 0 then
				t1 = 1
			end
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_y] = t1
			t0 = t0 * t1
			t1 = mem32[pipe + gt.GpuPipeline.local_z]
			if t1 == 0 then
				t1 = 1
			end
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_z] = t1
			t0 = t0 * t1
			t0 = t0 + 7
			t0 = t0 >> 3
			if t0 == 0 then
				t0 = 1
			end
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.threads_per_tg] = t0

			t0 = mem32[disp + gt.GpuDispatch.grid_x]
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_x] = t0
			t0 = mem32[disp + gt.GpuDispatch.grid_y]
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_y] = t0
			t0 = mem32[disp + gt.GpuDispatch.grid_z]
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_z] = t0
			t0 = mi.WALKER_SIMD8
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.simd_size] = t0

			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = 1
			t0 = mem32[disp + gt.GpuDispatch.flags]
			t0 = t0 & gt.GPU_DISPATCH_NO_FLUSH
			if t0 ~= 0 then
				a2 = 0
			end
			invoke ics.emit_dispatch
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end
			t0 = mem64[stack + frame.st + icmd.BatchStream.dwords]
			t0 = t0 << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			t0 = mem32[cb + gt.GpuCmdBuf.dispatch_count]
			t0 = t0 + 1
			mem32[cb + gt.GpuCmdBuf.dispatch_count] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

cmd_barrier:
	do
		let p_cb @ abi.arg0, p_scope @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.lr, locals(st: icmd.BatchStream), align 16
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cb := p_cb
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			mem64[stack + frame.st + icmd.BatchStream.base] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.dwords] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.cap] = t0

			addr_stack @a0, frame.st
			movi @a1, mi.PC_COMPUTE_FLUSH_FLAGS
			a2 = 0
			a3 = 0
			a4 = 0
			invoke icmd.emit_pipe_control
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end
			t0 = mem64[stack + frame.st + icmd.BatchStream.dwords]
			t0 = t0 << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

cmd_write32:
	do
		let p_cb @ abi.arg0, p_va @ abi.arg1, p_val @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let cb @ abi.s0, va @ abi.s1, val @ abi.s2, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(st: icmd.BatchStream), align 16
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cb := p_cb
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			va := p_va
			val := p_val
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			mem64[stack + frame.st + icmd.BatchStream.base] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.dwords] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.cap] = t0

			addr_stack @a0, frame.st
			a1 := va
			a2 := val
			a3 = 0
			a4 = 0
			invoke icmd.emit_store_data_imm
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end
			t0 = mem64[stack + frame.st + icmd.BatchStream.dwords]
			t0 = t0 << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

cmd_write64:
	do
		let p_cb @ abi.arg0, p_va @ abi.arg1, p_val @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let cb @ abi.s0, va @ abi.s1, val @ abi.s2, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(st: icmd.BatchStream), align 16
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cb := p_cb
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			va := p_va
			val := p_val
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			mem64[stack + frame.st + icmd.BatchStream.base] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.dwords] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.cap] = t0

			addr_stack @a0, frame.st
			a1 := va
			a2 := val
			a3 := val
			a3 = a3 >> 32
			a4 = 1
			invoke icmd.emit_store_data_imm
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end
			t0 = mem64[stack + frame.st + icmd.BatchStream.dwords]
			t0 = t0 << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

cmd_timestamp:
	do
		let p_cb @ abi.arg0, p_va @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let cb @ abi.s0, va @ abi.s1, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, locals(st: icmd.BatchStream), align 16
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cb := p_cb
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			va := p_va
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			mem64[stack + frame.st + icmd.BatchStream.base] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.dwords] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.cap] = t0

			addr_stack @a0, frame.st
			movi @a1, mi.PC_CS_STALL | mi.PC_POST_SYNC_TIMESTAMP
			a2 := va
			a3 = 0
			a4 = 0
			invoke icmd.emit_pipe_control
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end
			t0 = mem64[stack + frame.st + icmd.BatchStream.dwords]
			t0 = t0 << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

submit:
	do
		let p_dev @ abi.arg0, p_cb @ abi.arg1, p_fence @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, cb @ abi.s1, fence @ abi.s2, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(ex: drm.DrmXeExec, sy: drm.DrmXeSync), align 16
			if p_dev == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_fence == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			dev := p_dev
			cb := p_cb
			fence := p_fence
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			if t0 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			t0 = mem64[dev + GpuDevice.fence_slab + gt.GpuSlab.cpu_va]
			if t0 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end

			// Prepare user-fence signal DrmXeSync
			addr_stack @a0, frame.sy
			a1 = drm.DrmXeSync.SIZE
			invoke mem.zero
			t0 = drm.XE_SYNC_TYPE_USER_FENCE
			mem32[stack + frame.sy + drm.DrmXeSync.type] = t0
			t0 = drm.XE_SYNC_FLAG_SIGNAL
			mem32[stack + frame.sy + drm.DrmXeSync.flags] = t0
			t0 = mem64[dev + GpuDevice.fence_slab + gt.GpuSlab.gpu_va]
			mem64[stack + frame.sy + drm.DrmXeSync.handle] = t0
			t0 = mem64[dev + GpuDevice.fence_seq]
			t0 = t0 + 1
			mem64[stack + frame.sy + drm.DrmXeSync.timeline_value] = t0

			addr_stack @a0, frame.ex
			a1 = drm.DrmXeExec.SIZE
			invoke mem.zero
			t0 = mem32[dev + GpuDevice.compute_queue_id]
			mem32[stack + frame.ex + drm.DrmXeExec.exec_queue_id] = t0
			t0 = 1
			mem32[stack + frame.ex + drm.DrmXeExec.num_syncs] = t0
			addr_stack @t0, frame.sy
			mem64[stack + frame.ex + drm.DrmXeExec.syncs] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
			mem64[stack + frame.ex + drm.DrmXeExec.address] = t0
			t0 = 1
			mem16[stack + frame.ex + drm.DrmXeExec.num_batch_buffer] = t0

			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_XE_EXEC
			addr_stack @a2, frame.ex
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				res = gt.GPU_ERR_IO
				goto .done
			end

			t0 = mem64[stack + frame.sy + drm.DrmXeSync.timeline_value]
			mem64[dev + GpuDevice.fence_seq] = t0
			mem64[fence + gt.GpuFence.value] = t0
			t0 = mem64[dev + GpuDevice.fence_slab + gt.GpuSlab.cpu_va]
			mem64[fence + gt.GpuFence.fence_cpu_va] = t0
			t0 = 0
			mem32[fence + gt.GpuFence.sync_obj] = t0
			t0 = gt.GPU_BACKEND_INTEL_DRM
			mem32[fence + gt.GpuFence.backend_tag] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

wait:
	do
		let p_dev @ abi.arg0, p_fence @ abi.arg1, p_timeout @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, fence @ abi.s1, tout @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(wf: drm.DrmXeWaitUserFence), align 16
			if p_dev == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_fence == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			dev := p_dev
			fence := p_fence
			tout := p_timeout
			t0 = mem64[fence + gt.GpuFence.fence_cpu_va]
			if t0 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end

			// Fast-path check before ioctl
			t1 = mem64[t0]
			t0 = mem64[fence + gt.GpuFence.value]
			if t1 >=u t0 then
				res = gt.GPU_OK
				goto .done
			end

			addr_stack @a0, frame.wf
			a1 = drm.DrmXeWaitUserFence.SIZE
			invoke mem.zero
			t0 = mem64[fence + gt.GpuFence.fence_cpu_va]
			mem64[stack + frame.wf + drm.DrmXeWaitUserFence.addr] = t0
			t0 = drm.XeUfenceOp.GTE
			mem16[stack + frame.wf + drm.DrmXeWaitUserFence.op] = t0
			t0 = mem64[fence + gt.GpuFence.value]
			mem64[stack + frame.wf + drm.DrmXeWaitUserFence.value] = t0
			t0 = -1
			mem64[stack + frame.wf + drm.DrmXeWaitUserFence.mask] = t0
			mem64[stack + frame.wf + drm.DrmXeWaitUserFence.timeout] = tout
			t0 = mem32[dev + GpuDevice.compute_queue_id]
			mem32[stack + frame.wf + drm.DrmXeWaitUserFence.exec_queue_id] = t0

			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_XE_WAIT_USER_FENCE
			addr_stack @a2, frame.wf
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				movi @t0, -LINUX_ETIME
				if res == t0 then
					res = gt.GPU_ERR_TIMEOUT
				else
					res = gt.GPU_ERR_IO
				end
				goto .done
			end
			res = gt.GPU_OK
			.done:
		end
		ret
	end

// Non-blocking poll: returns 1 if signaled (mem64[fence_cpu_va] >= value), 0 otherwise or if invalid.
poll:
	do
		let dev @ abi.arg0, fence @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if dev == 0 then
			res = 0
			ret
		end
		if fence == 0 then
			res = 0
			ret
		end
		t0 = mem64[fence + gt.GpuFence.fence_cpu_va]
		if t0 == 0 then
			res = 0
			ret
		end
		t1 = mem64[t0]
		t0 = mem64[fence + gt.GpuFence.value]
		if t1 >=u t0 then
			res = 1
		else
			res = 0
		end
		ret
	end

dispatch_sync:
	do
		let p_dev @ abi.arg0, p_cb @ abi.arg1, p_fence @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, fence @ abi.s1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, align 16
			dev := p_dev
			fence := p_fence
			invoke submit
			if res ~= 0 then
				goto .done
			end
			a0 := dev
			a1 := fence
			a2 = -1
			invoke wait
			.done:
		end
		ret
	end

fill_ops:
	do
		let ops @ abi.arg0, fn_p @ abi.t0, res @ abi.ret0
		if ops == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		addr.near @fn_p, device_open
		mem64[ops + gt.GpuBackendOps.fn_dev_open] = fn_p
		addr.near @fn_p, device_close
		mem64[ops + gt.GpuBackendOps.fn_dev_close] = fn_p
		addr.near @fn_p, bo_alloc
		mem64[ops + gt.GpuBackendOps.fn_slab_alloc] = fn_p
		addr.near @fn_p, bo_free
		mem64[ops + gt.GpuBackendOps.fn_slab_free] = fn_p
		addr.near @fn_p, slab_sync_host
		mem64[ops + gt.GpuBackendOps.fn_slab_sync_host] = fn_p
		addr.near @fn_p, pipeline_create
		mem64[ops + gt.GpuBackendOps.fn_pipeline_create] = fn_p
		addr.near @fn_p, cmd_begin
		mem64[ops + gt.GpuBackendOps.fn_cmd_begin] = fn_p
		addr.near @fn_p, cmd_dispatch
		mem64[ops + gt.GpuBackendOps.fn_cmd_dispatch] = fn_p
		addr.near @fn_p, cmd_barrier
		mem64[ops + gt.GpuBackendOps.fn_cmd_barrier] = fn_p
		addr.near @fn_p, cmd_write32
		mem64[ops + gt.GpuBackendOps.fn_cmd_write32] = fn_p
		addr.near @fn_p, cmd_write64
		mem64[ops + gt.GpuBackendOps.fn_cmd_write64] = fn_p
		addr.near @fn_p, cmd_timestamp
		mem64[ops + gt.GpuBackendOps.fn_cmd_timestamp] = fn_p
		addr.near @fn_p, cmd_end
		mem64[ops + gt.GpuBackendOps.fn_cmd_end] = fn_p
		addr.near @fn_p, submit
		mem64[ops + gt.GpuBackendOps.fn_submit] = fn_p
		addr.near @fn_p, wait
		mem64[ops + gt.GpuBackendOps.fn_wait] = fn_p
		addr.near @fn_p, poll
		mem64[ops + gt.GpuBackendOps.fn_poll] = fn_p
		res = gt.GPU_OK
		ret
	end

end

// Standard unified backend region stub (0 bytes; matches AMD/Adreno/Apple selectors)
region text, align=16
end

region gfx, align=16

cmd_begin_pass:
	do
		let p_cb @ abi.arg0, p_pass @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let cb @ abi.s0, pass @ abi.s1, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, locals(st: icmd.BatchStream), align 16
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_pass == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cb := p_cb
			pass := p_pass
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			mem64[stack + frame.st + icmd.BatchStream.base] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.dwords] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.cap] = t0

			addr_stack @a0, frame.st
			a1 := pass
			invoke igfx.emit_render_pass
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end
			t0 = mem64[stack + frame.st + icmd.BatchStream.dwords]
			t0 = t0 << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

cmd_end_pass:
	do
		let p_cb @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.lr, locals(st: icmd.BatchStream), align 16
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cb := p_cb
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
			mem64[stack + frame.st + icmd.BatchStream.base] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.dwords] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
			t0 = t0 >> 2
			mem64[stack + frame.st + icmd.BatchStream.cap] = t0

			addr_stack @a0, frame.st
			movi @a1, mi.PC_GFX_FLUSH_FLAGS
			a2 = 0
			a3 = 0
			a4 = 0
			invoke icmd.emit_pipe_control
			if res ~= 0 then
				mem32[cb + gt.GpuCmdBuf.err] = res
				goto .done
			end
			t0 = mem64[stack + frame.st + icmd.BatchStream.dwords]
			t0 = t0 << 2
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

submit_queue:
	do
		let p_dev @ abi.arg0, p_cb @ abi.arg1, p_qid @ abi.arg2, p_sbo @ abi.arg3, p_fence @ abi.arg4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, cb @ abi.s1, qid @ abi.s2, fence @ abi.s3, t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, locals(ex: drm.DrmXeExec, sy: drm.DrmXeSync), align 16
			if p_dev == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_cb == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_fence == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			dev := p_dev
			cb := p_cb
			qid := p_qid
			fence := p_fence
			t0 = mem32[cb + gt.GpuCmdBuf.err]
			if t0 ~= 0 then
				res = sext32(t0)
				goto .done
			end
			t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
			if t0 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			t0 = mem64[dev + GpuDevice.fence_slab + gt.GpuSlab.cpu_va]
			if t0 == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end

			// Validate target queue handle
			if qid == gt.GPU_QUEUE_COMPUTE then
				t0 = mem32[dev + GpuDevice.compute_queue_id]
			else
				t0 = mem32[dev + GpuDevice.render_queue_id]
			end
			if t0 == 0 then
				res = gt.GPU_ERR_UNSUPPORTED
				goto .done
			end

			// Prepare user-fence signal DrmXeSync
			addr_stack @a0, frame.sy
			a1 = drm.DrmXeSync.SIZE
			invoke mem.zero
			t0 = drm.XE_SYNC_TYPE_USER_FENCE
			mem32[stack + frame.sy + drm.DrmXeSync.type] = t0
			t0 = drm.XE_SYNC_FLAG_SIGNAL
			mem32[stack + frame.sy + drm.DrmXeSync.flags] = t0
			t0 = mem64[dev + GpuDevice.fence_slab + gt.GpuSlab.gpu_va]
			mem64[stack + frame.sy + drm.DrmXeSync.handle] = t0
			t0 = mem64[dev + GpuDevice.fence_seq]
			t0 = t0 + 1
			mem64[stack + frame.sy + drm.DrmXeSync.timeline_value] = t0

			addr_stack @a0, frame.ex
			a1 = drm.DrmXeExec.SIZE
			invoke mem.zero
			if qid == gt.GPU_QUEUE_COMPUTE then
				t0 = mem32[dev + GpuDevice.compute_queue_id]
			else
				t0 = mem32[dev + GpuDevice.render_queue_id]
			end
			mem32[stack + frame.ex + drm.DrmXeExec.exec_queue_id] = t0
			t0 = 1
			mem32[stack + frame.ex + drm.DrmXeExec.num_syncs] = t0
			addr_stack @t0, frame.sy
			mem64[stack + frame.ex + drm.DrmXeExec.syncs] = t0
			t0 = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
			mem64[stack + frame.ex + drm.DrmXeExec.address] = t0
			t0 = 1
			mem16[stack + frame.ex + drm.DrmXeExec.num_batch_buffer] = t0

			a0 = mem64[dev + GpuDevice.fd]
			movi @a1, drm.DRM_IOCTL_XE_EXEC
			addr_stack @a2, frame.ex
			sys_trap sys.SYS_IOCTL
			if res <s 0 then
				res = gt.GPU_ERR_IO
				goto .done
			end

			t0 = mem64[stack + frame.sy + drm.DrmXeSync.timeline_value]
			mem64[dev + GpuDevice.fence_seq] = t0
			mem64[fence + gt.GpuFence.value] = t0
			t0 = mem64[dev + GpuDevice.fence_slab + gt.GpuSlab.cpu_va]
			mem64[fence + gt.GpuFence.fence_cpu_va] = t0
			t0 = 0
			mem32[fence + gt.GpuFence.sync_obj] = t0
			t0 = gt.GPU_BACKEND_INTEL_DRM
			mem32[fence + gt.GpuFence.backend_tag] = t0
			res = gt.GPU_OK
			.done:
		end
		ret
	end

end
