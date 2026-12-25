// std/bifrost/swapchain.asm — Layer 1: Freestanding N-Slot Mailbox Swapchain (All 6 ABIs + EXE1 + VAPOR)
// Dependencies: std/bifrost/types.asm (Layer 0), std/bifrost/core.asm (Layer 1), std/bifrost/drivers/sim.asm (Layer 1).
// Zero hidden globals, zero heap allocations, zero artificial slot cap (caller owns SwapSlot[slot_count]).
// Supports offscreen/headless/VAPOR out of the box (0 syscalls!) and plugs cleanly into std/os/window.asm
// via an optional caller-provided present callback (`Swapchain.ops` = fn(win, Backbuffer*) -> i32).
// Emits 0 bytes on import. Pin-safe (never touches r15/x28/x18), <= 4 GP args, // hydro: annotated.

module_version 1, 0, 0

import "types.asm" as bt
import "core.asm" as core
import "drivers/sim.asm" as sim

// Optional OS presentation callback: present_cb(win: arg0, bb: arg1) -> Status.OK / -err
contract cb_present
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_net 0
	end

	// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

	// hydro: function new_swapchain(dev: *bt.Device, sc: *bt.Swapchain, desc: *const bt.SwapchainDesc): i32
	contract new_swapchain
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 544
		stack_net 0
	end

	// hydro: function set_presenter(sc: *bt.Swapchain, present_cb: u64): i32
	contract set_presenter
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	// hydro: function drain(sc: *bt.Swapchain): i32
	contract drain
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	// hydro: function acquire(sc: *bt.Swapchain, out_bb: *bt.Backbuffer): i32
	contract acquire
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	// hydro: function present(sc: *bt.Swapchain, cmd: *bt.Cmd, bb: *const bt.Backbuffer): i32
	contract present
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	// hydro: function resize(sc: *bt.Swapchain, width: u32, height: u32): i32
	contract resize
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 416
		stack_net 0
	end

	// hydro: function free_swapchain(sc: *bt.Swapchain): i32
	contract free_swapchain
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 320
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	set_presenter:
		do
			let sc @ abi.arg0, cb @ abi.arg1, r0 @ abi.ret0
			if sc == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			mem64[sc + bt.Swapchain.ops] = cb
			r0 = bt.Status.OK
			ret
		end

	new_swapchain:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, sc @ abi.s1, desc @ abi.s2, idx @ abi.s3, sl @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(td: bt.TextureDesc, tex: bt.Texture, pitch: u32, bpp: u32, fb_bytes: u64), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				sc := a1
				desc := a2

				t0 = mem64[desc + bt.SwapchainDesc.slots_ptr]
				t1:32 = mem32[desc + bt.SwapchainDesc.slot_count]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.SwapchainDesc.width]
				t1:32 = mem32[desc + bt.SwapchainDesc.height]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				a0 := sc
				a1 = bt.Swapchain.SIZE
				invoke core._zero

				// Default format = Format.RGBA8 if caller left 0
				t0:32 = mem32[desc + bt.SwapchainDesc.format]
				if t0:32 == 0 then
					t0 = bt.Format.RGBA8
				end
				mem32[sc + bt.Swapchain.format] = t0:32
				a0:32 = t0:32
				invoke core.format_info
				if r0 ~= 0 then
					r0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				end
				if r0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mem32[stack + frame.bpp] = r0:32

				// Compute 256B-aligned linear pitch & required slab bytes
				t0:32 = mem32[desc + bt.SwapchainDesc.width]
				t1 = t0
				t1 *= r0
				t1 += 255
				t1 &= -256
				mem32[stack + frame.pitch] = t1:32
				t0:32 = mem32[desc + bt.SwapchainDesc.height]
				t1 *= t0
				t0 = mem64[desc + bt.SwapchainDesc.max_fb_bytes]
				if t0 >u t1 then
					t1 := t0
				end
				mem64[stack + frame.fb_bytes] = t1

				// Populate Swapchain header
				mem64[sc + bt.Swapchain.dev] = dev
				t0 = mem64[desc + bt.SwapchainDesc.win]
				mem64[sc + bt.Swapchain.win] = t0
				t0 = mem64[desc + bt.SwapchainDesc.slots_ptr]
				mem64[sc + bt.Swapchain.slots] = t0
				t0:32 = mem32[desc + bt.SwapchainDesc.slot_count]
				mem32[sc + bt.Swapchain.slot_count] = t0:32
				t0:32 = mem32[desc + bt.SwapchainDesc.width]
				mem32[sc + bt.Swapchain.width] = t0:32
				t0:32 = mem32[desc + bt.SwapchainDesc.height]
				mem32[sc + bt.Swapchain.height] = t0:32
				t0:32 = mem32[stack + frame.pitch]
				mem32[sc + bt.Swapchain.gpu_w] = t0:32
				t0:32 = mem32[desc + bt.SwapchainDesc.height]
				mem32[sc + bt.Swapchain.gpu_h] = t0:32
				t0:32 = mem32[desc + bt.SwapchainDesc.chrome_h]
				mem32[sc + bt.Swapchain.chrome_h] = t0:32
				t0:32 = mem32[desc + bt.SwapchainDesc.present_mode]
				mem32[sc + bt.Swapchain.present_mode] = t0:32
				t0 = mem64[stack + frame.fb_bytes]
				mem64[sc + bt.Swapchain.max_fb_bytes] = t0

				// Allocate N caller-owned SwapSlots (rollback cleanly on any OOM!)
				idx = 0
				.alloc_lp:
				t0:32 = mem32[sc + bt.Swapchain.slot_count]
				if idx:32 >=u t0:32 then
					r0 = bt.Status.OK
					goto .done
				end
				movi @t1, bt.SwapSlot.SIZE
				sl = idx
				sl *= t1
				t1 = mem64[sc + bt.Swapchain.slots]
				sl += t1

				a0 := sl
				a1 = bt.SwapSlot.SIZE
				invoke core._zero
				movi @t0, -1
				mem32[sl + bt.SwapSlot.dmabuf_fd] = t0:32

				// Allocate backing exportable GPU slab
				a0 := dev
				a1 = mem64[stack + frame.fb_bytes]
				a2 = bt.Mem.GPU | bt.Mem.UPLOAD | bt.Mem.READBACK | bt.Mem.EXPORT
				a3 := sl
				invoke core.alloc_slab
				if r0 ~= bt.Status.OK then
					goto .rollback
				end

				// Bind Texture view directly over slot's Slab (0 extra BO allocation!)
				addr_stack @a0, frame.td
				a1 = bt.TextureDesc.SIZE
				invoke core._zero
				t0:32 = mem32[sc + bt.Swapchain.width]
				mem32[stack + frame.td + bt.TextureDesc.width] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.height]
				mem32[stack + frame.td + bt.TextureDesc.height] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.format]
				mem32[stack + frame.td + bt.TextureDesc.format] = t0:32
				t0 = bt.Mem.GPU | bt.Mem.READBACK
				mem32[stack + frame.td + bt.TextureDesc.mem] = t0:32
				mem64[stack + frame.td + bt.TextureDesc.slab] = sl
				a0 := dev
				addr_stack @a1, frame.td
				addr_stack @a2, frame.tex
				invoke core.new_texture
				if r0 ~= bt.Status.OK then
					a0 := dev
					a1 := sl
					invoke core.free_slab
					r0 = bt.Status.OOM
					goto .rollback
				end
				t0 = mem64[stack + frame.tex + bt.Texture.handle]
				mem64[sl + bt.SwapSlot.tex] = t0
				t0:32 = mem32[stack + frame.tex + bt.Texture.pitch]
				mem32[sl + bt.SwapSlot.pitch] = t0:32
				t0 = bt.SwapSlotState.FREE
				mem32[sl + bt.SwapSlot.state] = t0:32
				idx:32 += 1
				goto .alloc_lp

				.rollback:
				// Free all previously allocated slots [0..idx) on partial-init failure (zero leaks!)
				mem32[sc + bt.Swapchain.slot_count] = idx:32
				a0 := sc
				invoke free_swapchain
				r0 = bt.Status.OOM
				.done:
			end
			ret
		end

	drain:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let sc @ abi.s0, dev @ abi.s1, idx @ abi.s2, sl @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sc := a0
				dev = mem64[sc + bt.Swapchain.dev]
				if dev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				idx = 0
				.lp:
				t0:32 = mem32[sc + bt.Swapchain.slot_count]
				if idx:32 >=u t0:32 then
					r0 = bt.Status.OK
					goto .done
				end
				movi @t1, bt.SwapSlot.SIZE
				sl = idx
				sl *= t1
				t1 = mem64[sc + bt.Swapchain.slots]
				sl += t1
				t0:32 = mem32[sl + bt.SwapSlot.state]
				if t0:32 == bt.SwapSlotState.IN_FLIGHT then
					a0 := dev
					a1 = sl
					a1 += bt.SwapSlot.fence
					movi @a2, -1
					invoke core.wait
					t0 = bt.SwapSlotState.FREE
					mem32[sl + bt.SwapSlot.state] = t0:32
				end
				idx:32 += 1
				goto .lp
				.done:
			end
			ret
		end

	acquire:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let sc @ abi.s0, out @ abi.s1, dev @ abi.s2, k @ abi.s3, sl @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slot_idx: u32, caps: bt.Caps), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sc := a0
				out := a1
				dev = mem64[sc + bt.Swapchain.dev]
				if dev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dev + bt.Device.lost]
				if t0:32 ~= 0 then
					r0 = bt.Status.LOST
					goto .done
				end

				// Check SIM/VAPOR acquire & compositor stall faults when running on SIM
				t0:32 = mem32[dev + bt.Device.kind]
				if t0:32 == bt.BackendKind.SIM then
					t1 = mem64[dev + bt.Device.state]
					if t1 ~= 0 then
						t0:32 = mem32[t1 + sim.SimState.faults + sim.SimFaults.inject_mask]
						t0:32 &= sim.FaultOp.ACQUIRE
						if t0:32 ~= 0 then
							r0 = smem32[t1 + sim.SimState.faults + sim.SimFaults.inject_err]
							if r0 == 0 then
								r0 = bt.Status.OUT_OF_DATE
							end
							goto .done
						end
						t0:32 = mem32[t1 + sim.SimState.faults + sim.SimFaults.stall_mask]
						t0:32 &= sim.StallMask.COMPOSITOR
						if t0:32 ~= 0 then
							r0 = bt.Status.TIMEOUT
							goto .done
						end
					end
				end

				// Pass 0 (0-syscall pure-memory fast path): grab any FREE slot before invoking poll ioctls!
				k = 0
				.p0:
				t0:32 = mem32[sc + bt.Swapchain.slot_count]
				if k:32 >=u t0:32 then
					goto .p1_init
				end
				t1:32 = mem32[sc + bt.Swapchain.cur_slot]
				t1:32 += k:32
				if t1:32 >=u t0:32 then
					t1:32 -= t0:32
				end
				mem32[stack + frame.slot_idx] = t1:32
				movi @t0, bt.SwapSlot.SIZE
				sl = t1
				sl *= t0
				t0 = mem64[sc + bt.Swapchain.slots]
				sl += t0
				t0:32 = mem32[sl + bt.SwapSlot.state]
				if t0:32 == bt.SwapSlotState.FREE then
					goto .got
				end
				k:32 += 1
				goto .p0

				// Pass 1 (0-wait Mailbox fast path): poll IN_FLIGHT slots for already-signaled fence
				.p1_init:
				k = 0
				.p1:
				t0:32 = mem32[sc + bt.Swapchain.slot_count]
				if k:32 >=u t0:32 then
					goto .p2
				end
				t1:32 = mem32[sc + bt.Swapchain.cur_slot]
				t1:32 += k:32
				if t1:32 >=u t0:32 then
					t1:32 -= t0:32
				end
				mem32[stack + frame.slot_idx] = t1:32
				movi @t0, bt.SwapSlot.SIZE
				sl = t1
				sl *= t0
				t0 = mem64[sc + bt.Swapchain.slots]
				sl += t0
				t0:32 = mem32[sl + bt.SwapSlot.state]
				if t0:32 == bt.SwapSlotState.IN_FLIGHT then
					a0 := dev
					a1 = sl
					a1 += bt.SwapSlot.fence
					invoke core.poll
					if r0 == 1 then
						goto .got
					end
					if r0 <s 0 then
						goto .done
					end
				end
				k:32 += 1
				goto .p1

				// Pass 2: wait on oldest IN_FLIGHT slot (starting from cur_slot)
				.p2:
				t1:32 = mem32[sc + bt.Swapchain.cur_slot]
				mem32[stack + frame.slot_idx] = t1:32
				movi @t0, bt.SwapSlot.SIZE
				sl = t1
				sl *= t0
				t0 = mem64[sc + bt.Swapchain.slots]
				sl += t0
				t0:32 = mem32[sl + bt.SwapSlot.state]
				if t0:32 == bt.SwapSlotState.ACQUIRED then
					r0 = bt.Status.BUSY
					goto .done
				end
				if t0:32 == bt.SwapSlotState.IN_FLIGHT then
					a0 := dev
					a1 = sl
					a1 += bt.SwapSlot.fence
					movi @a2, -1
					invoke core.wait
					if r0 ~= bt.Status.OK then
						goto .done
					end
				end

				.got:
				t0 = bt.SwapSlotState.ACQUIRED
				mem32[sl + bt.SwapSlot.state] = t0:32
				t0 = mem64[sl + bt.SwapSlot.slab + bt.Slab.gpu_va]
				mem64[out + bt.Backbuffer.gpu_va] = t0
				t0 = mem64[sl + bt.SwapSlot.slab + bt.Slab.cpu_va]
				mem64[out + bt.Backbuffer.cpu_va] = t0
				t0 = mem64[sl + bt.SwapSlot.tex]
				mem64[out + bt.Backbuffer.tex] = t0
				t0:32 = mem32[stack + frame.slot_idx]
				mem32[out + bt.Backbuffer.slot] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.width]
				mem32[out + bt.Backbuffer.width] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.height]
				mem32[out + bt.Backbuffer.height] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.gpu_w]
				mem32[out + bt.Backbuffer.pitch] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.format]
				mem32[out + bt.Backbuffer.format] = t0:32
				// Advertise device host-WC mapping capability on the acquired backbuffer
				t0 = 0
				mem32[out + bt.Backbuffer.flags] = t0:32
				a0 := dev
				addr_stack @a1, frame.caps
				invoke core.caps
				if r0 == bt.Status.OK then
					t0:32 = mem32[stack + frame.caps + bt.Caps.flags]
					t0:32 &= bt.CAP_HOST_WC
					mem32[out + bt.Backbuffer.flags] = t0:32
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	present:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let sc @ abi.s0, cmd @ abi.s1, bb @ abi.s2, dev @ abi.s3, sl @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sc := a0
				cmd := a1
				bb := a2
				dev = mem64[sc + bt.Swapchain.dev]
				if dev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[bb + bt.Backbuffer.slot]
				t1:32 = mem32[sc + bt.Swapchain.slot_count]
				if t0:32 >=u t1:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @t1, bt.SwapSlot.SIZE
				sl = t0
				sl *= t1
				t1 = mem64[sc + bt.Swapchain.slots]
				sl += t1

				// Enforce FSM: slot MUST be ACQUIRED before present!
				t0:32 = mem32[sl + bt.SwapSlot.state]
				if t0:32 ~= bt.SwapSlotState.ACQUIRED then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Check SIM/VAPOR present fault
				t0:32 = mem32[dev + bt.Device.kind]
				if t0:32 == bt.BackendKind.SIM then
					t1 = mem64[dev + bt.Device.state]
					if t1 ~= 0 then
						t0:32 = mem32[t1 + sim.SimState.faults + sim.SimFaults.inject_mask]
						t0:32 &= sim.FaultOp.PRESENT
						if t0:32 ~= 0 then
							t0 = bt.SwapSlotState.FREE
							mem32[sl + bt.SwapSlot.state] = t0:32
							r0 = smem32[t1 + sim.SimState.faults + sim.SimFaults.inject_err]
							if r0 == 0 then
								r0 = bt.Status.OUT_OF_DATE
							end
							goto .done
						end
					end
				end

				// Submit optional recorded command buffer on Queue.GFX
				if cmd ~= 0 then
					a0 := dev
					a1 = bt.Queue.GFX
					a2 := cmd
					a3 = sl
					a3 += bt.SwapSlot.fence
					invoke core.submit
					if r0 ~= bt.Status.OK then
						t0 = bt.SwapSlotState.FREE
						mem32[sl + bt.SwapSlot.state] = t0:32
						goto .done
					end
					t0 = bt.SwapSlotState.IN_FLIGHT
					mem32[sl + bt.SwapSlot.state] = t0:32
				else
					t0 = bt.SwapSlotState.FREE
					mem32[sl + bt.SwapSlot.state] = t0:32
				end

				// Optional OS window presenter hook (waits for GPU fence before host blit if callback set)
				t0 = mem64[sc + bt.Swapchain.ops]
				if t0 ~= 0 then
					if cmd ~= 0 then
						a0 := dev
						a1 = sl
						a1 += bt.SwapSlot.fence
						movi @a2, -1
						invoke core.wait
						if r0 ~= bt.Status.OK then
							goto .done
						end
						t1 = bt.SwapSlotState.FREE
						mem32[sl + bt.SwapSlot.state] = t1:32
					end
					t0 = mem64[sc + bt.Swapchain.ops]
					a0 = mem64[sc + bt.Swapchain.win]
					a1 := bb
					invoke_ind @t0 // advise:contract cb_present
					if r0 ~= bt.Status.OK then
						goto .done
					end
				end

				// Advance ring cursor
				t0:32 = mem32[bb + bt.Backbuffer.slot]
				t0:32 += 1
				t1:32 = mem32[sc + bt.Swapchain.slot_count]
				if t0:32 >=u t1:32 then
					t0 = 0
				end
				mem32[sc + bt.Swapchain.cur_slot] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	resize:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let sc @ abi.s0, dev @ abi.s1, nw @ abi.s2, nh @ abi.s3, idx @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(td: bt.TextureDesc, tex: bt.Texture, sl: u64, pitch: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sc := a0
				nw:32 = a1:32
				nh:32 = a2:32
				dev = mem64[sc + bt.Swapchain.dev]
				if dev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Check SIM/VAPOR resize fault
				t0:32 = mem32[dev + bt.Device.kind]
				if t0:32 == bt.BackendKind.SIM then
					t1 = mem64[dev + bt.Device.state]
					if t1 ~= 0 then
						t0:32 = mem32[t1 + sim.SimState.faults + sim.SimFaults.inject_mask]
						t0:32 &= sim.FaultOp.RESIZE
						if t0:32 ~= 0 then
							r0 = smem32[t1 + sim.SimState.faults + sim.SimFaults.inject_err]
							if r0 == 0 then
								r0 = bt.Status.OOM
							end
							goto .done
						end
					end
				end

				// Fast no-op early-out when dimensions haven't changed (avoids GPU drain + reallocation!)
				t0:32 = mem32[sc + bt.Swapchain.width]
				if t0:32 == nw:32 then
					t1:32 = mem32[sc + bt.Swapchain.height]
					if t1:32 == nh:32 then
						r0 = bt.Status.OK
						goto .done
					end
				end

				// Compute new 256B-aligned pitch & verify fits within pre-allocated max_fb_bytes
				a0:32 = mem32[sc + bt.Swapchain.format]
				invoke core.format_info
				if r0 ~= 0 then
					r0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				end
				t1 = nw
				t1 *= r0
				t1 += 255
				t1 &= -256
				mem32[stack + frame.pitch] = t1:32
				t1 *= nh
				t0 = mem64[sc + bt.Swapchain.max_fb_bytes]
				if t1 >u t0 then
					r0 = bt.Status.OOM
					goto .done
				end

				// Drain all in-flight slots before rebinding texture dimensions
				a0 := sc
				invoke drain

				mem32[sc + bt.Swapchain.width] = nw:32
				mem32[sc + bt.Swapchain.height] = nh:32
				t0:32 = mem32[stack + frame.pitch]
				mem32[sc + bt.Swapchain.gpu_w] = t0:32
				mem32[sc + bt.Swapchain.gpu_h] = nh:32

				// Rebind each slot's Texture handle over its existing Slab (0 BO reallocations!)
				idx = 0
				.rlp:
				t0:32 = mem32[sc + bt.Swapchain.slot_count]
				if idx:32 >=u t0:32 then
					r0 = bt.Status.OK
					goto .done
				end
				movi @t1, bt.SwapSlot.SIZE
				t0 = idx
				t0 *= t1
				t1 = mem64[sc + bt.Swapchain.slots]
				t0 += t1
				mem64[stack + frame.sl] = t0

				// Free old Texture descriptor
				t1 = mem64[t0 + bt.SwapSlot.tex]
				if t1 ~= 0 then
					addr_stack @a0, frame.tex
					a1 = bt.Texture.SIZE
					invoke core._zero
					t0 = mem64[stack + frame.sl]
					t1 = mem64[t0 + bt.SwapSlot.tex]
					mem64[stack + frame.tex + bt.Texture.handle] = t1
					a0 := dev
					addr_stack @a1, frame.tex
					invoke core.free_texture
				end

				// Create new Texture descriptor at updated (nw, nh) over existing Slab
				addr_stack @a0, frame.td
				a1 = bt.TextureDesc.SIZE
				invoke core._zero
				mem32[stack + frame.td + bt.TextureDesc.width] = nw:32
				mem32[stack + frame.td + bt.TextureDesc.height] = nh:32
				t0:32 = mem32[sc + bt.Swapchain.format]
				mem32[stack + frame.td + bt.TextureDesc.format] = t0:32
				t0 = bt.Mem.GPU | bt.Mem.READBACK
				mem32[stack + frame.td + bt.TextureDesc.mem] = t0:32
				t0 = mem64[stack + frame.sl]
				mem64[stack + frame.td + bt.TextureDesc.slab] = t0
				a0 := dev
				addr_stack @a1, frame.td
				addr_stack @a2, frame.tex
				invoke core.new_texture
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0 = mem64[stack + frame.sl]
				t1 = mem64[stack + frame.tex + bt.Texture.handle]
				mem64[t0 + bt.SwapSlot.tex] = t1
				t1:32 = mem32[stack + frame.tex + bt.Texture.pitch]
				mem32[t0 + bt.SwapSlot.pitch] = t1:32
				t1 = bt.SwapSlotState.FREE
				mem32[t0 + bt.SwapSlot.state] = t1:32
				idx:32 += 1
				goto .rlp
				.done:
			end
			ret
		end

	free_swapchain:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let sc @ abi.s0, dev @ abi.s1, idx @ abi.s2, sl @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(tex: bt.Texture), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sc := a0
				dev = mem64[sc + bt.Swapchain.dev]
				if dev == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				a0 := sc
				invoke drain

				idx = 0
				.flp:
				t0:32 = mem32[sc + bt.Swapchain.slot_count]
				if idx:32 >=u t0:32 then
					t0 = 0
					mem64[sc + bt.Swapchain.dev] = t0
					mem32[sc + bt.Swapchain.slot_count] = t0:32
					r0 = bt.Status.OK
					goto .done
				end
				movi @t1, bt.SwapSlot.SIZE
				sl = idx
				sl *= t1
				t1 = mem64[sc + bt.Swapchain.slots]
				sl += t1

				t0 = mem64[sl + bt.SwapSlot.tex]
				if t0 ~= 0 then
					addr_stack @a0, frame.tex
					a1 = bt.Texture.SIZE
					invoke core._zero
					t0 = mem64[sl + bt.SwapSlot.tex]
					mem64[stack + frame.tex + bt.Texture.handle] = t0
					a0 := dev
					addr_stack @a1, frame.tex
					invoke core.free_texture
					t0 = 0
					mem64[sl + bt.SwapSlot.tex] = t0
				end
				t0 = mem64[sl + bt.SwapSlot.slab + bt.Slab.size]
				if t0 ~= 0 then
					a0 := dev
					a1 := sl
					invoke core.free_slab
				end
				idx:32 += 1
				goto .flp
				.done:
			end
			ret
		end

	end
