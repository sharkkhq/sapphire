// std/bifrost/drivers/videocore.asm — Layer 2: Broadcom VideoCore (V3D) Bifrost Driver Entry
// Targets: All 6 ABI profiles (0 bytes emitted on import, pin-safe).
// Status: SCAFFOLD — honestly reports SiliconProfile (WIRED_* = 0) and rejects open
// with ERR_UNSUPPORTED until Linux V3D DRM + BCL/RCL + QPU ISA lowering are wired.

module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/drivers/profiles.asm" as prof

// hydro: function get_ops(out: *bt.DriverOps)
contract get_ops
	inputs    abi.arg0
	outputs   abi.arg0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function open(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
contract open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

region core, align=16
	emit_once prof.text

get_ops:
	do
		let out @ abi.arg0, fn_p @ abi.t0
		if out == 0 then
			ret
		end
		addr.near @fn_p, open
		mem64[out + bt.DriverOps.open] = fn_p
		addr.near @fn_p, prof.probe_videocore
		mem64[out + bt.DriverOps.silicon_profile] = fn_p
		ret
	end

open:
	do
		let r0 @ abi.ret0
		r0 = bt.Status.UNSUPPORTED
		ret
	end
end
