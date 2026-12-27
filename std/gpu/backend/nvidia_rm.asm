// std/gpu/backend/nvidia_rm.asm — Layer 2: NVIDIA RM / nvdriver Compute + GPFIFO Runtime
// Dependencies: Layer 0 (abi/linux, abi/nvidia_rm, gpu/types, gpu/nvidia/regs),
//               Layer 1 (gpu/nvidia/cmd, gpu/nvidia/compute).
// Targets both clean-room nvdriver (nvidia_rs.ko) and stock nvidia.ko (/dev/nvidiactl + /dev/nvidia0).
// Dynamically reads /sys/module/nvidia/version for NV_ESC_CHECK_VERSION_STR (no hardcoded driver version!).
// Zero libc, zero libcuda, 0 bytes emitted on import, dual-arch pin-safe.

module_version 1, 0, 0

import "../../abi/linux.asm" as sys
import "../../abi/nvidia_rm.asm" as nvrm
import "../types.asm" as gt
import "../nvidia/cmd.hydro" as nvcmd

// Caller-owned NVIDIA RM / nvdriver channel state (128 bytes)
struct RmDevice
	ctl_fd:       i64 // +0  /dev/nvidiactl fd (-1 if closed)
	gpu_fd:       i64 // +8  /dev/nvidia0 fd (-1 if closed)
	h_client:     u32 // +16 NV01_ROOT_CLIENT handle
	h_device:     u32 // +20 NV01_DEVICE_0 handle
	h_subdev:     u32 // +24 NV20_SUBDEVICE_0 handle
	h_vaspace:    u32 // +28 FERMI_VASPACE_A handle
	h_channel:    u32 // +32 GPFIFO channel handle
	h_compute:    u32 // +36 Compute engine class handle
	h_usermode:   u32 // +40 USERMODE doorbell handle
	work_token:   u32 // +44 doorbell work_submit_token (or chid on GV100)
	gpfifo_cpu:   u64 // +48 CPU pointer to GPFIFO ring (entries * 8 B)
	gpfifo_gpu:   u64 // +56 GPU VA of GPFIFO ring
	userd_cpu:    u64 // +64 CPU pointer to USERD 512B slot
	doorbell_cpu: u64 // +72 CPU pointer to 64 KiB USERMODE BAR0 doorbell window
	gp_put:       u32 // +80 current GPFIFO put index
	gp_mask:      u32 // +84 (gpfifo_entries - 1), power-of-two mask
	cls_compute:  u32 // +88 compute class ID (0xc3c0..0xc9c0)
	qmd_ver:      u32 // +92 2 (Volta/Turing) or 3 (Ampere/Ada)
	va_cursor:    u64 // +96 bump GPU VA cursor
	gpu_id:       u32 // +104 RM gpu_id from CardInfo
	open_flags:   u32 // +108 1 if open
	_pad0:        u64[2] // +112..127
end
assert RmDevice.SIZE == 128

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function read_driver_version(out_buf64: *u8): i64
contract read_driver_version
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 96
	stack_net 0
end

// hydro: function check_version(ctl_fd: i64, ver_cstr: *const u8): i64
contract check_version
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 160
	stack_net 0
end

// hydro: function rm_alloc(ctl_fd: i64, h_root: u32, h_parent: u32, h_new: u32, class_id: u32, params: *u8): i64
contract rm_alloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end

// hydro: function rm_control(ctl_fd: i64, h_client: u32, h_obj: u32, cmd: u32, params: *u8, params_size: u32): i64
contract rm_control
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end

// hydro: function rm_free(ctl_fd: i64, h_root: u32, h_parent: u32, h_obj: u32): i64
contract rm_free
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 96
	stack_net 0
end

// hydro: function gpfifo_kick(dev: *RmDevice, push_va: u64, push_bytes: u32, w1_flags: u32): i64
contract gpfifo_kick
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit nvidia_rm.text`)
// ============================================================================

region text, align=16

// read_driver_version(out_buf64) -> length (>0) or fallback "580.178.04"
read_driver_version:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			let out @ abi.s0, fd @ abi.s1
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .rdv_ret
			end
			out := a0
			// Zero 64 bytes
			ta = 0
			tb = 0
			while ta <u 64 do
				mem64[out + ta] = tb
				ta = ta + 8
			end
			// Open /sys/module/nvidia/version
			a0 = sys.AT_FDCWD
			addr.near @a1, _str_sys_ver
			movi @a2, sys.O_RDONLY | sys.O_CLOEXEC
			a3 = 0
			sys_trap sys.SYS_OPENAT
			if rv <s 0 then
				// Fallback to nvdriver default "580.178.04"
				addr.near @ta, _str_def_ver
				tb = 0
				while tb <u 10 do
					a0 = mem8[ta + tb]
					mem8[out + tb] = a0
					tb = tb + 1
				end
				rv = 10
				goto .rdv_ret
			end
			fd := rv
			a0 := fd
			a1 := out
			a2 = 63
			sys_trap sys.SYS_READ
			ta := rv
			a0 := fd
			sys_trap sys.SYS_CLOSE
			if ta <=s 0 then
				rv = 0
				goto .rdv_ret
			end
			// Strip trailing newline/CR
			while ta >s 0 do
				tb := ta
				tb = tb - 1
				a0 = mem8[out + tb]
				if a0 == 10 then
					a1 = 0
					mem8[out + tb] = a1
					ta = ta - 1
				elseif a0 == 13 then
					a1 = 0
					mem8[out + tb] = a1
					ta = ta - 1
				else
					goto .rdv_done
				end
			end
			.rdv_done:
			rv := ta
			.rdv_ret:
		end
		ret
	end

// check_version(ctl_fd, ver_cstr) -> 0 on match, GPU_ERR_IO on error
check_version:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, locals(ver: u8[72]), align 16
			if a1 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .cv_ret
			end
			addr_stack @a2, frame.ver
			ta = 0
			tb = 0
			while ta <u nvrm.NvRmApiVersion.SIZE do
				mem64[a2 + ta] = tb
				ta = ta + 8
			end
			// cmd = '2' (NV_RM_API_VERSION_CMD_STRICT)
			ta = 0x32
			mem32[a2 + nvrm.NvRmApiVersion.cmd] = ta
			// Copy version string into ver[8..71]
			a3 := a2
			a3 = a3 + nvrm.NvRmApiVersion.version_string
			ta = 0
			while ta <u 63 do
				tb = mem8[a1 + ta]
				mem8[a3 + ta] = tb
				if tb == 0 then
					goto .cv_ioctl
				end
				ta = ta + 1
			end
			.cv_ioctl:
			movi @a1, nvrm.NV_IOCTL_CHECK_VERSION_STR
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .cv_ret
			end
			rv = 0
			.cv_ret:
		end
		ret
	end

// rm_alloc(ctl_fd, h_root, h_parent, h_new, class_id, params_ptr) -> 0 or negative
rm_alloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, locals(req: u8[48]), align 16
			addr_stack @ta, frame.req
			mem32[ta + nvrm.NvRmAlloc.h_root] = a1
			mem32[ta + nvrm.NvRmAlloc.h_parent] = a2
			mem32[ta + nvrm.NvRmAlloc.h_new] = a3
			mem32[ta + nvrm.NvRmAlloc.class_id] = a4
			mem64[ta + nvrm.NvRmAlloc.params] = a5
			a1 = 0
			mem64[ta + nvrm.NvRmAlloc.rights] = a1
			mem32[ta + nvrm.NvRmAlloc.params_size] = a1
			mem32[ta + nvrm.NvRmAlloc.flags] = a1
			mem32[ta + nvrm.NvRmAlloc.status] = a1
			mem32[ta + 44] = a1
			a2 := ta
			movi @a1, nvrm.NV_IOCTL_RM_ALLOC
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .ra_ret
			end
			addr_stack @ta, frame.req
			ta = mem32[ta + nvrm.NvRmAlloc.status]
			if ta ~= nvrm.NV_OK then
				rv = gt.GPU_ERR_IO
				goto .ra_ret
			end
			rv = 0
			.ra_ret:
		end
		ret
	end

// rm_control(ctl_fd, h_client, h_obj, cmd, params_ptr, params_size) -> 0 or negative
rm_control:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, locals(req: u8[32]), align 16
			addr_stack @ta, frame.req
			mem32[ta + nvrm.NvRmControl.h_client] = a1
			mem32[ta + nvrm.NvRmControl.h_object] = a2
			mem32[ta + nvrm.NvRmControl.cmd] = a3
			a1 = 0
			mem32[ta + nvrm.NvRmControl.flags] = a1
			mem64[ta + nvrm.NvRmControl.params] = a4
			mem32[ta + nvrm.NvRmControl.params_size] = a5
			mem32[ta + nvrm.NvRmControl.status] = a1
			a2 := ta
			movi @a1, nvrm.NV_IOCTL_RM_CONTROL
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .rc_ret
			end
			addr_stack @ta, frame.req
			ta = mem32[ta + nvrm.NvRmControl.status]
			if ta ~= nvrm.NV_OK then
				rv = gt.GPU_ERR_IO
				goto .rc_ret
			end
			rv = 0
			.rc_ret:
		end
		ret
	end

// rm_free(ctl_fd, h_root, h_parent, h_obj) -> 0 or negative
rm_free:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, ta @ abi.t0
		frame save abi.lr, locals(req: u8[16]), align 16
			addr_stack @ta, frame.req
			mem32[ta + nvrm.NvRmFree.h_root] = a1
			mem32[ta + nvrm.NvRmFree.h_parent] = a2
			mem32[ta + nvrm.NvRmFree.h_object] = a3
			a1 = 0
			mem32[ta + nvrm.NvRmFree.status] = a1
			a2 := ta
			movi @a1, nvrm.NV_IOCTL_RM_FREE
			sys_trap sys.SYS_IOCTL
			if rv <s 0 then
				rv = gt.GPU_ERR_IO
				goto .rf_ret
			end
			rv = 0
			.rf_ret:
		end
		ret
	end

// gpfifo_kick(dev: *RmDevice, push_va: u64, push_bytes: u32, w1_flags: u32) -> 0 or GPU_ERR_INVALID
// Writes 64-bit GPFIFO entry at gpfifo_cpu[gp_put], advances USERD+0x8c (GP_PUT), rings USERMODE+0x90 doorbell!
gpfifo_kick:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.lr, abi.s0, align 16
			let dev @ abi.s0
			if a0 == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .gk_ret
			end
			dev := a0
			ta = mem64[dev + RmDevice.gpfifo_cpu]
			if ta == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .gk_ret
			end
			ta = mem64[dev + RmDevice.userd_cpu]
			if ta == 0 then
				rv = gt.GPU_ERR_INVALID
				goto .gk_ret
			end
			// Encode 64-bit GPFIFO entry
			a0 := a1
			a1 := a2
			a2 := a3
			invoke nvcmd.encode_gpfifo
			// Store entry at gpfifo_cpu[gp_put]
			ta = mem32[dev + RmDevice.gp_put]
			tb := ta
			tb = tb << 3
			ta = mem64[dev + RmDevice.gpfifo_cpu]
			ta = ta + tb
			mem64[ta] = rv
			// Advance gp_put = (gp_put + 1) & gp_mask
			ta = mem32[dev + RmDevice.gp_put]
			ta = ta + 1
			tb = mem32[dev + RmDevice.gp_mask]
			ta = ta & tb
			mem32[dev + RmDevice.gp_put] = ta
			// Write GP_PUT to USERD + 0x8c
			tb = mem64[dev + RmDevice.userd_cpu]
			mem32[tb + nvrm.NV_USERD_GP_PUT_OFF] = ta
			// Ring Volta+ USERMODE doorbell at +0x90 if mapped
			tb = mem64[dev + RmDevice.doorbell_cpu]
			if tb ~= 0 then
				ta = mem32[dev + RmDevice.work_token]
				mem32[tb + nvrm.NV_USERMODE_DOORBELL_OFF] = ta
			end
			rv = 0
			.gk_ret:
		end
		ret
	end

_str_sys_ver: byte "/sys/module/nvidia/version", 0
_str_def_ver: byte "580.178.04", 0

end
