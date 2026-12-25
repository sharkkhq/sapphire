// std/bifrost/auto.asm — Layer 2: Universal (Platform x CPU x GPU) Auto-Probing Device Selector
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Zero hidden globals, zero libc, zero Mesa/Vulkan/OpenGL, 0 bytes emitted on import.
// Walks transport.adapters() in descending score order (discrete vs integrated via Power.*),
// opening the best raw silicon driver available and falling back cleanly to SIM if headless.

module_version 1, 0, 0

import "types.asm" as bt
import "core.asm" as core
import "drivers/sim.asm" as sim
import "bifrost.asm" as bf
import "drivers/transport.asm" as xport
import "drivers/amd.asm" as amd_drv
import "drivers/intel.asm" as intel_drv
import "drivers/nvidia.asm" as nv_drv
import "drivers/adreno.asm" as adreno_drv
import "drivers/metal.asm" as metal_drv
import "drivers/cpu.asm" as cpu_drv
import "drivers/mali.asm" as mali_drv
import "drivers/videocore.asm" as vc_drv

alias adapters        = xport.adapters
alias drm_render_path = xport.drm_render_path

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function open(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
contract open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 3072
	stack_net 0
end

contract _try_open_kind
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 2304
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// _try_open_kind(dev: arg0, desc: arg1, kind: arg2) -> Status.OK / -err
// Carves persistent 256B DriverOps at desc.mem[0..256) and opens the matching driver.
// Enforces DeviceFlags.REQUIRE_GFX and DeviceFlags.REQUIRE_MRT post-open so compute-only
// or single-MRT adapters fall through cleanly to the next eligible backend.
_try_open_kind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, desc @ abi.s1, kind @ abi.s2, ops_p @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(dcopy: bt.DeviceDesc, ctmp: bt.Caps), align 16
			dev := a0
			desc := a1
			kind:32 = a2:32

			// Direct delegation for Bridge-backed drivers (Intel, NVIDIA, Adreno, Metal)
			if kind:32 == bt.BackendKind.INTEL then
				a0 := dev
				a1 := desc
				invoke intel_drv.open_device
				goto .check_req
			elseif kind:32 == bt.BackendKind.NVIDIA then
				a0 := dev
				a1 := desc
				invoke nv_drv.open_device
				goto .check_req
			elseif kind:32 == bt.BackendKind.ADRENO then
				a0 := dev
				a1 := desc
				invoke adreno_drv.open_device
				goto .check_req
			elseif kind:32 == bt.BackendKind.METAL then
				a0 := dev
				a1 := desc
				invoke metal_drv.open_device
				goto .check_req
			end

			t0 = mem64[desc + bt.DeviceDesc.mem]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
			if r0 <u bt.DriverOps.SIZE then
				r0 = bt.Status.OOM
				goto .done
			end
			ops_p := t0

			// Populate DriverOps for requested kind
			a0 := ops_p
			a1 = bt.DriverOps.SIZE
			invoke core._zero
			if kind:32 == bt.BackendKind.AMD then
				a0 := ops_p
				invoke amd_drv.get_ops
			elseif kind:32 == bt.BackendKind.CPU then
				a0 := ops_p
				invoke cpu_drv.get_ops
			elseif kind:32 == bt.BackendKind.SIM then
				a0 := ops_p
				invoke sim.get_ops
			elseif kind:32 == bt.BackendKind.MALI then
				a0 := ops_p
				invoke mali_drv.get_ops
			elseif kind:32 == bt.BackendKind.VIDEOCORE then
				a0 := ops_p
				invoke vc_drv.get_ops
			else
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end

			// Shift DeviceDesc.mem past persistent DriverOps
			addr_stack @a0, frame.dcopy
			a1 := desc
			movi @a2, bt.DeviceDesc.SIZE
			invoke core._copy
			t0 = mem64[desc + bt.DeviceDesc.mem]
			t0 += bt.DriverOps.SIZE
			addr_stack @a1, frame.dcopy
			mem64[a1 + bt.DeviceDesc.mem] = t0
			r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
			r0 -= bt.DriverOps.SIZE
			mem64[a1 + bt.DeviceDesc.mem_bytes] = r0
			a0 := dev
			a2 := ops_p
			invoke core.open_ops

			.check_req:
			if r0 ~= bt.Status.OK then
				goto .done
			end
			t0:32 = mem32[desc + bt.DeviceDesc.flags]
			t1:32 = t0:32
			t1:32 &= bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
			if t1:32 == 0 then
				r0 = bt.Status.OK
				goto .done
			end
			ops_p = mem64[dev + bt.Device.ops]
			if ops_p == 0 then
				goto .reject
			end
			t1:32 = t0:32
			t1:32 &= bt.DeviceFlags.REQUIRE_GFX
			if t1:32 ~= 0 then
				t1 = mem64[ops_p + bt.DriverOps.new_gfx]
				if t1 == 0 then
					goto .reject
				end
				t1 = mem64[ops_p + bt.DriverOps.draw]
				if t1 == 0 then
					goto .reject
				end
			end
			addr_stack @a0, frame.ctmp
			a1 = bt.Caps.SIZE
			invoke core._zero
			a0 := dev
			addr_stack @a1, frame.ctmp
			invoke core.caps
			if r0 ~= bt.Status.OK then
				goto .reject
			end
			t0:32 = mem32[desc + bt.DeviceDesc.flags]
			t1:32 = t0:32
			t1:32 &= bt.DeviceFlags.REQUIRE_GFX
			if t1:32 ~= 0 then
				t1:32 = mem32[stack + frame.ctmp + bt.Caps.flags]
				t1:32 &= bt.CapFlags.GFX
				if t1:32 == 0 then
					goto .reject
				end
			end
			t1:32 = t0:32
			t1:32 &= bt.DeviceFlags.REQUIRE_MRT
			if t1:32 ~= 0 then
				t1:32 = mem32[stack + frame.ctmp + bt.Caps.max_mrts]
				if t1:32 <u 2 then
					goto .reject
				end
			end
			r0 = bt.Status.OK
			goto .done

			.reject:
			a0 := dev
			invoke core.close
			r0 = bt.Status.UNSUPPORTED
			.done:
		end
		ret
	end

// open(dev, desc) -> Status.OK / -err
// Selection order:
//   1. Explicit desc.driver_ops override
//   2. Explicit desc.kind != AUTO
//   3. AUTO: probe transport.adapters() in descending score order -> best hardware -> SIM fallback
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, desc @ abi.s1, idx @ abi.s2, cnt @ abi.s3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(adps: bt.Adapter[8], n: u32), align 16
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

			// 1. Explicit caller DriverOps always wins
			t0 = mem64[desc + bt.DeviceDesc.driver_ops]
			if t0 ~= 0 then
				a0 := dev
				a1 := desc
				a2 := t0
				invoke core.open_ops
				goto .done
			end

			// 2. Explicit backend kind
			t0:32 = mem32[desc + bt.DeviceDesc.kind]
			if t0:32 ~= bt.BackendKind.AUTO then
				a0 := dev
				a1 := desc
				a2:32 = t0:32
				invoke _try_open_kind
				goto .done
			end

			// 3. AUTO: enumerate scored adapters & open highest-scoring supported driver
			addr_stack @a0, frame.adps
			a1 = 8
			a2:32 = mem32[desc + bt.DeviceDesc.power]
			addr_stack @a3, frame.n
			invoke xport.adapters
			if r0 ~= bt.Status.OK then
				a0 := dev
				a1 := desc
				a2 = bt.BackendKind.SIM
				invoke _try_open_kind
				goto .done
			end

			cnt:32 = mem32[stack + frame.n]
			idx = 0
			while idx:32 <u cnt:32 do
				t0 = idx
				t0 <<= 6
				addr_stack @r0, frame.adps
				r0 += t0
				a2:32 = mem32[r0 + bt.Adapter.kind]
				a0 := dev
				a1 := desc
				invoke _try_open_kind
				if r0 == bt.Status.OK then
					goto .done
				end
				idx:32 += 1
			end
			r0 = bt.Status.NO_DEVICE
			.done:
		end
		ret
	end

end

// Composable Layer 2 regions
region core, align=16
	emit_once bf.core
	emit_once xport.text
	emit_once amd_drv.core
	emit_once intel_drv.core
	emit_once nv_drv.core
	emit_once adreno_drv.core
	emit_once metal_drv.core
	emit_once cpu_drv.core
	emit_once mali_drv.core
	emit_once vc_drv.core
	emit_once text
end

// Composable Win64 PE64 import regions (0 bytes on non-Win64)
region pe_iat, align=8
	emit_once cpu_drv.pe_iat
	emit_once adreno_drv.pe_iat
end

region pe_idt, align=4
	emit_once cpu_drv.pe_idt
	emit_once adreno_drv.pe_idt
end

region pe_rdata, align=8
	emit_once cpu_drv.pe_rdata
	emit_once adreno_drv.pe_rdata
end
