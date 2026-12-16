// std/bifrost/driver_nvidia.asm — Layer 2: Raw NVIDIA SM30..SM89 (Nouveau DRM VM_BIND + EXEC) Bifrost Driver
// Targets: Linux `sysv_x64` & `aapcs64` (clean 0-byte-import stub on non-Linux ABIs).
// Reuses std/bifrost/driver_gpu_ops.asm over std/gpu/backend/nvidia_drm.asm (zero boilerplate).

module_version 1, 0, 0

import "types.asm" as bt
import "core.asm" as core
import "driver_gpu_ops.asm" as br

if_abi linux
	import "../gpu/nvidia/cmd.asm" as nvcmd
	import "../gpu/nvidia/compute.asm" as nvcs
	import "../gpu/nvidia/gfx.asm" as nvgfx
	import "../gpu/backend/nvidia_drm.asm" as be
end

// hydro: function fill_cfg(out_cfg: *br.BridgeCfg): i32
contract fill_cfg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function open_device(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
contract open_device
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 416
	stack_net 0
end

region text, align=16

if_abi linux

	fill_cfg:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let out @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				out := a0
				a1 = br.BridgeCfg.SIZE
				invoke core._zero
				t0 = bt.BackendKind.NVIDIA
				mem32[out + br.BridgeCfg.kind] = t0:32
				t0 = 0x10de
				mem32[out + br.BridgeCfg.vendor_id] = t0:32
				t0 = 32
				mem32[out + br.BridgeCfg.wave_size] = t0:32
				t0 = be.GpuDevice.SIZE
				mem32[out + br.BridgeCfg.dev_bytes] = t0:32
				t0 = be.GpuDevice.info
				mem32[out + br.BridgeCfg.info_offset] = t0:32
				t0 = 1
				mem32[out + br.BridgeCfg.poll_takes_dev] = t0:32
				movi @t0, bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.DMABUF | bt.CapFlags.TIMESTAMPS | bt.CapFlags.DISCRETE
				mem32[out + br.BridgeCfg.flags] = t0:32
				a0 = out
				a0 += br.BridgeCfg.gops
				invoke be.fill_ops
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	open_device:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, desc @ abi.s1, ops_p @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cfg: br.BridgeCfg, dcopy: bt.DeviceDesc), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				desc := a1
				t0 = mem64[desc + bt.DeviceDesc.mem]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				if r0 <u 256 then
					r0 = bt.Status.OOM
					goto .done
				end
				ops_p := t0
				a0 := ops_p
				invoke br.get_ops
				addr_stack @a0, frame.cfg
				invoke fill_cfg
				addr_stack @a0, frame.dcopy
				a1 := desc
				a2 = bt.DeviceDesc.SIZE
				invoke core._copy
				t0 = mem64[desc + bt.DeviceDesc.mem]
				t0 += 256
				addr_stack @a1, frame.dcopy
				mem64[a1 + bt.DeviceDesc.mem] = t0
				r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				r0 -= 256
				mem64[a1 + bt.DeviceDesc.mem_bytes] = r0
				addr_stack @t0, frame.cfg
				mem64[a1 + bt.DeviceDesc.user_ctx] = t0
				a0 := dev
				a2 := ops_p
				invoke core.open_ops
				.done:
			end
			ret
		end

else

	fill_cfg:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

	open_device:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

end

end

region core, align=16
if_abi linux
	emit nvcmd.text
	emit nvcs.text
	emit nvgfx.text
	emit be.core
	emit be.compute
	emit be.gfx
end
	emit text
end
