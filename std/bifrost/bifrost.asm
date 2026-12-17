// std/bifrost/bifrost.asm — Layer 1/2: Bifrost Core — Portable Bare-Metal Graphics & Compute API
// For high-level Three.js-style scene graphs, PBR, post-processing, animation & UI2D, see Bifrost Ergo (`std/bifrost/ergo.asm`).
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Zero hidden globals, zero heap allocations, zero artificial caps, 0 bytes emitted on import.
// Caller explicitly places only the regions needed:
//   emit bf.core      (core table/registry/dispatcher + sim backend + internal mem.text)
//   emit bf.compute   (optional compute-specific driver region)
//   emit bf.gfx       (optional 3D graphics driver region)
//   emit bf.swapchain (optional cross-OS zero-copy swapchain region)

module_version 1, 0, 0

import "types.asm" as bt
import "core.asm" as core
import "sim.asm" as sim
import "swapchain.asm" as sw

// ---- Zero-Byte Prefix-Free Re-Exports of Core Functions ----
alias format_bpp         = core.format_bpp
alias format_is_block4x4 = core.format_is_block4x4
alias calc_mip_levels    = core.calc_mip_levels
alias resolve_mip_levels = core.resolve_mip_levels
alias tex_mip_layout     = core.tex_mip_layout
alias upload_tex_mip     = core.upload_tex_mip
alias slice_buffer       = core.slice_buffer
alias table_init        = core.table_init
alias table_alloc       = core.table_alloc
alias table_get         = core.table_get
alias table_free        = core.table_free
alias registry_init     = core.registry_init
alias registry_add      = core.registry_add
alias registry_find     = core.registry_find
alias resolve_program   = core.resolve_program
alias pack_clear_color  = core.pack_clear_color
alias write_tex_table   = core.write_tex_table

alias open_ops          = core.open_ops
alias close             = core.close
alias caps              = core.caps
alias alloc_slab        = core.alloc_slab
alias free_slab         = core.free_slab
alias sync_host         = core.sync_host
alias new_buffer        = core.new_buffer
alias free_buffer       = core.free_buffer
alias new_texture       = core.new_texture
alias free_texture      = core.free_texture
alias new_compute       = core.new_compute
alias new_gfx           = core.new_gfx
alias free_pipeline     = core.free_pipeline
alias begin             = core.begin
alias finish            = core.finish
alias bind              = core.bind
alias constants         = core.constants
alias begin_pass        = core.begin_pass
alias viewport          = core.viewport
alias scissor           = core.scissor
alias draw              = core.draw
alias draw_indirect     = core.draw_indirect
alias end_pass          = core.end_pass
alias dispatch          = core.dispatch
alias dispatch_indirect = core.dispatch_indirect
alias copy              = core.copy
alias barrier           = core.barrier
alias timestamp         = core.timestamp
alias submit            = core.submit
alias submit_batch      = core.submit_batch
alias wait              = core.wait
alias poll              = core.poll

alias new_swapchain     = sw.new_swapchain
alias set_presenter     = sw.set_presenter
alias drain             = sw.drain
alias acquire           = sw.acquire
alias present           = sw.present
alias resize            = sw.resize
alias free_swapchain    = sw.free_swapchain

// ---- High-Level Device Open (Selects DriverOps by desc.kind / override / AUTO) ----

// hydro: function open(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
contract open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

// hydro: function open_with_registry(dev: *bt.Device, desc: *const bt.DeviceDesc, reg: *const bt.DriverRegistry): i32
contract open_with_registry
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

region text, align=16

// open(dev, desc) -> Status.OK / -err
// Selection order:
//   1. Explicit desc.driver_ops override (pluggable custom / hardware driver)
//   2. Built-in SIM backend (when kind == SIM or AUTO fallback)
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, desc @ abi.s1, ops_p @ abi.s2
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dcopy: bt.DeviceDesc), align 16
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

			// 1. Caller-supplied DriverOps always wins
			ops_p = mem64[desc + bt.DeviceDesc.driver_ops]
			if ops_p ~= 0 then
				a0 := dev
				a1 := desc
				a2 := ops_p
				invoke core.open_ops
				goto .done
			end

			// 2. SIM or AUTO fallback (hardware drivers plug in via transport/backend in M2..M4)
			t0:32 = mem32[desc + bt.DeviceDesc.kind]
			if t0:32 == bt.BackendKind.SIM then
				goto .use_sim
			end
			if t0:32 == bt.BackendKind.AUTO then
				goto .use_sim
			end
			r0 = bt.Status.UNSUPPORTED
			goto .done

			.use_sim:
			// Carve persistent 256-byte DriverOps at caller mem[0..256) (zero globals, zero stack dangling)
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
			invoke sim.get_ops
			addr_stack @a0, frame.dcopy
			a1 := desc
			movi @a2, bt.DeviceDesc.SIZE
			invoke core._copy
			t0 = mem64[desc + bt.DeviceDesc.mem]
			t0 += 256
			addr_stack @a1, frame.dcopy
			mem64[a1 + bt.DeviceDesc.mem] = t0
			r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
			r0 -= 256
			mem64[a1 + bt.DeviceDesc.mem_bytes] = r0
			a0 := dev
			a2 := ops_p
			invoke core.open_ops
			.done:
		end
		ret
	end

// open_with_registry(dev, desc, reg) -> Status.OK / -err
// Resolves desc.kind via open-ended caller-owned DriverRegistry before falling back to open().
open_with_registry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, desc @ abi.s1, reg @ abi.s2
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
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
			reg := a2
			if reg ~= 0 then
				t0:32 = mem32[desc + bt.DeviceDesc.kind]
				if t0:32 ~= bt.BackendKind.AUTO then
					a0 := reg
					a1:32 = t0:32
					invoke core.registry_find
					if r0 ~= 0 then
						a2 := r0
						a0 := dev
						a1 := desc
						invoke core.open_ops
						goto .done
					end
				end
			end
			a0 := dev
			a1 := desc
			invoke open
			.done:
		end
		ret
	end

end

// ---- Composable Zero-Overhead Regions ----

region core, align=16
	emit core.text
	emit sim.text
	emit text
end

region compute, align=16
end

region gfx, align=16
end

region swapchain, align=16
	emit sw.text
end
