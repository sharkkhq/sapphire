// std/bifrost/driver_adreno.asm — Layer 2: Raw Qualcomm Adreno A7xx Bifrost Driver (/dev/dxg & Win32 D3DKMT)
// Targets: `aapcs64` (WSL2 /dev/dxg) & `win64_a64` (Windows 11 ARM64 D3DKMT); clean 0-byte stub elsewhere.
// Reuses std/bifrost/driver_gpu_ops.asm over std/gpu/backend/adreno_{dxg,win32}.asm.

module_version 1, 0, 0

import "../gpu/types.asm" as gt
import "types.asm" as bt
import "core.asm" as core
import "driver_gpu_ops.asm" as br

if_abi aapcs64
	import "../gpu/mem.asm" as gmem
	import "../gpu/adreno/pm4.asm" as pm4
	import "../gpu/adreno/compute.asm" as adcs
	import "../gpu/adreno/cmd.asm" as acmd
	import "../gpu/dxg/rt.asm" as dxgrt
	import "../gpu/backend/adreno_dxg.asm" as be
elseif_abi win64_a64
	import "../gpu/mem.asm" as gmem
	import "../gpu/adreno/pm4.asm" as pm4
	import "../gpu/adreno/compute.asm" as adcs
	import "../gpu/adreno/cmd.asm" as acmd
	import "../gpu/backend/adreno_win32.asm" as be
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

if_abi aapcs64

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
				t0 = bt.BackendKind.ADRENO
				mem32[out + br.BridgeCfg.kind] = t0:32
				t0 = 0x5143
				mem32[out + br.BridgeCfg.vendor_id] = t0:32
				t0 = 64
				mem32[out + br.BridgeCfg.wave_size] = t0:32
				t0 = be.GpuDevice.SIZE
				mem32[out + br.BridgeCfg.dev_bytes] = t0:32
				t0 = be.GpuDevice.info
				mem32[out + br.BridgeCfg.info_offset] = t0:32
				t0 = 0
				mem32[out + br.BridgeCfg.poll_takes_dev] = t0:32
				movi @t0, bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CapFlags.TIMESTAMPS
				mem32[out + br.BridgeCfg.flags] = t0:32
				addr.near @t0, be.dev_open
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_dev_open] = t0
				addr.near @t0, be.dev_close
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_dev_close] = t0
				addr.near @t0, be.slab_alloc
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_slab_alloc] = t0
				addr.near @t0, be.slab_free
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_slab_free] = t0
				addr.near @t0, be.slab_sync_host
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_slab_sync_host] = t0
				addr.near @t0, be.pipeline_create
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_pipeline_create] = t0
				addr.near @t0, be.cmd_begin
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_begin] = t0
				addr.near @t0, be.cmd_dispatch
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_dispatch] = t0
				addr.near @t0, be.cmd_barrier
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_barrier] = t0
				addr.near @t0, be.cmd_timestamp
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_timestamp] = t0
				addr.near @t0, be.cmd_end
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_end] = t0
				addr.near @t0, be.submit
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_submit] = t0
				addr.near @t0, be.wait
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_wait] = t0
				addr.near @t0, be.poll
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_poll] = t0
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

elseif_abi win64_a64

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
				t0 = bt.BackendKind.ADRENO
				mem32[out + br.BridgeCfg.kind] = t0:32
				t0 = 0x5143
				mem32[out + br.BridgeCfg.vendor_id] = t0:32
				t0 = 64
				mem32[out + br.BridgeCfg.wave_size] = t0:32
				t0 = be.GpuDevice.SIZE
				mem32[out + br.BridgeCfg.dev_bytes] = t0:32
				t0 = be.GpuDevice.info
				mem32[out + br.BridgeCfg.info_offset] = t0:32
				t0 = 0
				mem32[out + br.BridgeCfg.poll_takes_dev] = t0:32
				movi @t0, bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CapFlags.TIMESTAMPS
				mem32[out + br.BridgeCfg.flags] = t0:32
				addr.near @t0, be.dev_open
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_dev_open] = t0
				addr.near @t0, be.dev_close
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_dev_close] = t0
				addr.near @t0, be.slab_alloc
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_slab_alloc] = t0
				addr.near @t0, be.slab_free
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_slab_free] = t0
				addr.near @t0, be.slab_sync_host
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_slab_sync_host] = t0
				addr.near @t0, be.pipeline_create
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_pipeline_create] = t0
				addr.near @t0, be.cmd_begin
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_begin] = t0
				addr.near @t0, be.cmd_dispatch
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_dispatch] = t0
				addr.near @t0, be.cmd_barrier
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_barrier] = t0
				addr.near @t0, be.cmd_timestamp
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_timestamp] = t0
				addr.near @t0, be.cmd_end
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_end] = t0
				addr.near @t0, be.submit
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_submit] = t0
				addr.near @t0, be.wait
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_wait] = t0
				addr.near @t0, be.poll
				mem64[out + br.BridgeCfg.gops + gt.GpuBackendOps.fn_poll] = t0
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
if_abi aapcs64
	emit gmem.text
	emit pm4.text
	emit adcs.text
	emit acmd.text
	emit dxgrt.text
	emit be.text
elseif_abi win64_a64
	emit gmem.text
	emit pm4.text
	emit adcs.text
	emit acmd.text
	emit be.text
end
	emit text
end
