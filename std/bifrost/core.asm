// std/bifrost/core.asm — Layer 1: Freestanding Generational Resource Table, Registry & Dynamic Dispatch
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Dependencies: std/bifrost/types.asm (Layer 0) ONLY.
// Zero OS imports, zero syscalls, zero mutable globals, zero heap allocations, 0 bytes on import.
// Pin-safe (never touches r15/x28/x18), <= 4 GP args, // hydro: annotated, 100% contract-proven.

module_version 1, 0, 0

import "types.asm" as bt

FREE_NONE = 0xFFFFFFFF

// ---- Typed Callback Contracts for Open-Ended DriverOps Dispatch ----

contract cb_ops_1
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_net 0
	end

	contract cb_ops_2
		callback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_net 0
		end

		contract cb_ops_3
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_net 0
			end

			contract cb_ops_4
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_net 0
				end

				// ---- Layer 1 Core Helper Contracts ----

				// hydro: function format_bpp(fmt: u32): u32
				contract format_bpp
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.t0, flags
					stack_max 0
					stack_net 0
				end

				contract _zero
					inputs    abi.arg0, abi.arg1
					outputs   none
					clobbers  abi.arg2, abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				contract _copy
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   none
					clobbers  abi.arg3, abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function slice_buffer(slab: *const bt.Slab, offset: u64, len: u64, out_buf: *bt.Buffer): i32
				contract slice_buffer
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function table_init(tbl: *bt.ResTable, slots: *bt.ResSlot, cap: u32): i32
				contract table_init
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.t0, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function table_alloc(tbl: *bt.ResTable, kind: u32, out_h: *bt.Handle): i32
				contract table_alloc
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.arg3, abi.t0, abi.t1, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function table_get(tbl: *const bt.ResTable, handle: u64, expect_kind: u32): *bt.ResSlot
				contract table_get
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.arg3, abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function table_free(tbl: *bt.ResTable, handle: u64, expect_kind: u32): i32
				contract table_free
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function registry_init(reg: *bt.DriverRegistry, entries: *bt.DriverEntry, cap: u32): i32
				contract registry_init
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.t0, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function registry_add(reg: *bt.DriverRegistry, kind: u32, ops: *const bt.DriverOps): i32
				contract registry_add
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.arg3, abi.t0, abi.t1, flags
					stack_max 64
					stack_net 0
				end

				// hydro: function registry_find(reg: *const bt.DriverRegistry, kind: u32): *const bt.DriverOps
				contract registry_find
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				// ---- Dynamic DriverOps Public Dispatch Contracts (all <= 4 GP args, pin-safe) ----

				// hydro: function open_ops(dev: *bt.Device, desc: *const bt.DeviceDesc, ops: *const bt.DriverOps): i32
				contract open_ops
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function close(dev: *bt.Device): i32
				contract close
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function caps(dev: *const bt.Device, out_caps: *bt.Caps): i32
				contract caps
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function alloc_slab(dev: *bt.Device, bytes: u64, mem: u32, out_slab: *bt.Slab): i32
				contract alloc_slab
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function free_slab(dev: *bt.Device, slab: *bt.Slab): i32
				contract free_slab
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function sync_host(dev: *bt.Device, slab: *const bt.Slab, offset: u64, len: u64): i32
				contract sync_host
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function new_buffer(dev: *bt.Device, desc: *const bt.BufferDesc, out_buf: *bt.Buffer): i32
				contract new_buffer
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function free_buffer(dev: *bt.Device, buf: *bt.Buffer): i32
				contract free_buffer
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function new_texture(dev: *bt.Device, desc: *const bt.TextureDesc, out_tex: *bt.Texture): i32
				contract new_texture
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function free_texture(dev: *bt.Device, tex: *bt.Texture): i32
				contract free_texture
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function new_compute(dev: *bt.Device, desc: *const bt.ComputeDesc, out_pipe: *bt.Handle): i32
				contract new_compute
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function new_gfx(dev: *bt.Device, desc: *const bt.GfxDesc, out_pipe: *bt.Handle): i32
				contract new_gfx
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function free_pipeline(dev: *bt.Device, handle: u64): i32
				contract free_pipeline
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function begin(dev: *bt.Device, cmd: *bt.Cmd, ib: *const bt.Buffer): i32
				contract begin
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function finish(cmd: *bt.Cmd): i32
				contract finish
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function bind(cmd: *bt.Cmd, handle: u64): i32
				contract bind
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function constants(cmd: *bt.Cmd, stage: u32, src: *const u8, bytes: u32): i32
				contract constants
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function begin_pass(cmd: *bt.Cmd, pass: *const bt.Pass): i32
				contract begin_pass
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function viewport(cmd: *bt.Cmd, vp: *const bt.Viewport): i32
				contract viewport
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function scissor(cmd: *bt.Cmd, rect: *const bt.Rect): i32
				contract scissor
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function draw(cmd: *bt.Cmd, desc: *const bt.Draw): i32
				contract draw
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function draw_indirect(cmd: *bt.Cmd, desc: *const bt.IndirectDraw): i32
				contract draw_indirect
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function end_pass(cmd: *bt.Cmd): i32
				contract end_pass
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function dispatch(cmd: *bt.Cmd, desc: *const bt.Dispatch): i32
				contract dispatch
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function dispatch_indirect(cmd: *bt.Cmd, buf_va: u64, offset: u64): i32
				contract dispatch_indirect
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function copy(cmd: *bt.Cmd, desc: *const bt.Copy): i32
				contract copy
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function barrier(cmd: *bt.Cmd, mask: u32): i32
				contract barrier
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function timestamp(cmd: *bt.Cmd, dst_va: u64, flags: u32): i32
				contract timestamp
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function submit(dev: *bt.Device, queue: u32, cmd: *bt.Cmd, out_fence: *bt.Fence): i32
				contract submit
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function submit_batch(dev: *bt.Device, desc: *const bt.Submit, out_fence: *bt.Fence): i32
				contract submit_batch
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function wait(dev: *bt.Device, fence: *bt.Fence, timeout_ns: u64): i32
				contract wait
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function poll(dev: *bt.Device, fence: *bt.Fence): i32
				contract poll
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// ============================================================================
				// Implementation
				// ============================================================================

				region text, align=16

				_zero:
					do
						let dst @ abi.arg0, len @ abi.arg1, p @ abi.arg2, end_p @ abi.t0, z @ abi.t1
						z = 0
						end_p = len
						end_p &= -32
						p = dst
						end_p += dst
						while p <u end_p do
							mem64[p] = z
							mem64[p + 8] = z
							mem64[p + 16] = z
							mem64[p + 24] = z
							p += 32
						end
						end_p = len
						end_p &= -8
						end_p += dst
						while p <u end_p do
							mem64[p] = z
							p += 8
						end
						end_p = dst
						end_p += len
						while p <u end_p do
							mem8[p] = z:32
							p += 1
						end
						ret
					end

				_copy:
					do
						let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2, i @ abi.arg3
						let val @ abi.t0, lim @ abi.t1
						lim = len
						lim &= -32
						i = 0
						while i <u lim do
							val = mem64[src + i]
							mem64[dst + i] = val
							i += 8
							val = mem64[src + i]
							mem64[dst + i] = val
							i += 8
							val = mem64[src + i]
							mem64[dst + i] = val
							i += 8
							val = mem64[src + i]
							mem64[dst + i] = val
							i += 8
						end
						lim = len
						lim &= -8
						while i <u lim do
							val = mem64[src + i]
							mem64[dst + i] = val
							i += 8
						end
						while i <u len do
							val = mem8[src + i]
							mem8[dst + i] = val:32
							i += 1
						end
						ret
					end

				format_bpp:
					do
						let fmt @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
						t0:32 = fmt:32
						r0 = 0
						match t0
							when bt.Format.R8 then
								r0 = 1
							when bt.Format.RGBA8 then
								r0 = 4
							when bt.Format.BGRA8 then
								r0 = 4
							when bt.Format.RGBA8_SRGB then
								r0 = 4
							when bt.Format.R32U then
								r0 = 4
							when bt.Format.D32F then
								r0 = 4
							when bt.Format.R32F then
								r0 = 4
							when bt.Format.RG16F then
								r0 = 4
							when bt.Format.RGBA16F then
								r0 = 8
							when bt.Format.RGBA32F then
								r0 = 16
						end
						ret
					end

				slice_buffer:
					do
						let slab @ abi.arg0, off @ abi.arg1, len @ abi.arg2, out @ abi.arg3
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						if slab == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						if out == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						if len == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						t0 = mem64[slab + bt.Slab.size]
						if off >u t0 then
							r0 = bt.Status.INVALID
							ret
						end
						t1 = t0
						t1 -= off
						if len >u t1 then
							r0 = bt.Status.OOM
							ret
						end
						t0 = mem64[slab + bt.Slab.gpu_va]
						t0 += off
						mem64[out + bt.Buffer.gpu_va] = t0
						t0 = mem64[slab + bt.Slab.cpu_va]
						if t0 ~= 0 then
							t0 += off
						end
						mem64[out + bt.Buffer.cpu_va] = t0
						mem64[out + bt.Buffer.size] = len
						mem64[out + bt.Buffer.offset] = off
						t0 = 0
						mem64[out + bt.Buffer.handle] = t0
						t1:32 = mem32[slab + bt.Slab.mem]
						mem32[out + bt.Buffer.mem] = t1:32
						mem32[out + bt.Buffer._pad0] = t0:32
						r0 = bt.Status.OK
						ret
					end

				table_init:
					do
						let tbl @ abi.arg0, slots @ abi.arg1, cap @ abi.arg2
						let t0 @ abi.t0, r0 @ abi.ret0
						if tbl == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						if slots == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						if cap:32 == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						movi @t0, FREE_NONE
						if cap:32 >=u t0:32 then
							r0 = bt.Status.INVALID
							ret
						end
						mem64[tbl + bt.ResTable.slots] = slots
						mem32[tbl + bt.ResTable.cap] = cap:32
						mem32[tbl + bt.ResTable.free_head] = t0:32
						t0 = 0
						mem32[tbl + bt.ResTable.alive] = t0:32
						mem32[tbl + bt.ResTable.bump] = t0:32
						mem32[tbl + bt.ResTable._pad0] = t0:32
						t0 = 1
						mem32[tbl + bt.ResTable.next_gen] = t0:32
						r0 = bt.Status.OK
						ret
					end

				table_alloc:
					do
						let tbl @ abi.arg0, kind @ abi.arg1, out @ abi.arg2, idx @ abi.arg3
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						let s_slot @ abi.s0, s_gen @ abi.s1
						frame save abi.s0, abi.s1, align 16
							if tbl == 0 then
								r0 = bt.Status.INVALID
								goto .ta_done
							end
							if out == 0 then
								r0 = bt.Status.INVALID
								goto .ta_done
							end
							if kind:32 == 0 then
								r0 = bt.Status.INVALID
								goto .ta_done
							end

							idx:32 = mem32[tbl + bt.ResTable.free_head]
							movi @t0, FREE_NONE
							if idx:32 ~= t0:32 then
								s_slot = idx
								s_slot <<= 6
								t1 = mem64[tbl + bt.ResTable.slots]
								s_slot += t1
								t1:32 = mem32[s_slot + bt.ResSlot.next_free]
								mem32[tbl + bt.ResTable.free_head] = t1:32
							else
								idx:32 = mem32[tbl + bt.ResTable.bump]
								t1:32 = mem32[tbl + bt.ResTable.cap]
								if idx:32 >=u t1:32 then
									r0 = bt.Status.OOM
									goto .ta_done
								end
								t1:32 = idx:32
								t1:32 += 1
								mem32[tbl + bt.ResTable.bump] = t1:32
								s_slot = idx
								s_slot <<= 6
								t1 = mem64[tbl + bt.ResTable.slots]
								s_slot += t1
							end

							// Zero slot payload fields deterministically
							t1 = 0
							mem64[s_slot + bt.ResSlot.va] = t1
							mem64[s_slot + bt.ResSlot.cpu_va] = t1
							mem64[s_slot + bt.ResSlot.size] = t1
							mem64[s_slot + bt.ResSlot.aux0] = t1
							mem64[s_slot + bt.ResSlot.aux1] = t1
							mem32[s_slot + bt.ResSlot.w] = t1:32
							mem32[s_slot + bt.ResSlot.h] = t1:32

							// Assign non-zero monotonic generation
							s_gen:32 = mem32[tbl + bt.ResTable.next_gen]
							if s_gen:32 == 0 then
								s_gen = 1
							end
							t1:32 = s_gen:32
							t1:32 += 1
							if t1:32 == 0 then
								t1 = 1
							end
							mem32[tbl + bt.ResTable.next_gen] = t1:32

							mem32[s_slot + bt.ResSlot.gen] = s_gen:32
							mem32[s_slot + bt.ResSlot.kind] = kind:32
							t1 = 1
							mem32[s_slot + bt.ResSlot.flags] = t1:32
							mem32[s_slot + bt.ResSlot.next_free] = t0:32

							t1:32 = mem32[tbl + bt.ResTable.alive]
							t1:32 += 1
							mem32[tbl + bt.ResTable.alive] = t1:32

							mem32[out + bt.Handle.id] = idx:32
							mem32[out + bt.Handle.gen] = s_gen:32
							r0 = bt.Status.OK
							.ta_done:
						end
						ret
					end

				table_get:
					do
						let tbl @ abi.arg0, h @ abi.arg1, expect @ abi.arg2, id @ abi.arg3
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						if tbl == 0 then
							r0 = 0
							ret
						end
						// Unpack Handle { id: lo32, gen: hi32 }
						id:32 = h:32
						t0 = h
						t0 >>= 32
						if t0:32 == 0 then
							r0 = 0
							ret
						end
						t1:32 = mem32[tbl + bt.ResTable.bump]
						if id:32 >=u t1:32 then
							r0 = 0
							ret
						end
						t1 = id
						t1 <<= 6
						r0 = mem64[tbl + bt.ResTable.slots]
						r0 += t1
						if expect:32 ~= 0 then
							// Fast path: 1 single 64-bit load proves alive (kind!=0), gen, AND kind!
							t1:32 = expect:32
							t1 <<= 32
							t0 |= t1
							t1 = mem64[r0 + bt.ResSlot.gen]
							if t1 ~= t0 then
								r0 = 0
							end
							ret
						end
						t1:32 = mem32[r0 + bt.ResSlot.flags]
						t1:32 &= 1
						if t1:32 == 0 then
							r0 = 0
							ret
						end
						t1:32 = mem32[r0 + bt.ResSlot.gen]
						if t1:32 ~= t0:32 then
							r0 = 0
						end
						ret
					end

				table_free:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let tbl @ abi.s0, id_s @ abi.s1, slot @ abi.s2
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
							tbl := a0
							id_s:32 = a1:32
							invoke table_get
							if r0 == 0 then
								r0 = bt.Status.INVALID
								goto .tf_done
							end
							slot := r0
							t0 = 0
							mem32[slot + bt.ResSlot.flags] = t0:32
							mem32[slot + bt.ResSlot.kind] = t0:32
							t1:32 = mem32[slot + bt.ResSlot.gen]
							t1:32 += 1
							if t1:32 == 0 then
								t1 = 1
							end
							mem32[slot + bt.ResSlot.gen] = t1:32
							t1:32 = mem32[tbl + bt.ResTable.free_head]
							mem32[slot + bt.ResSlot.next_free] = t1:32
							mem32[tbl + bt.ResTable.free_head] = id_s:32
							t1:32 = mem32[tbl + bt.ResTable.alive]
							if t1:32 >u 0 then
								t1:32 -= 1
								mem32[tbl + bt.ResTable.alive] = t1:32
							end
							r0 = bt.Status.OK
							.tf_done:
						end
						ret
					end

				registry_init:
					do
						let reg @ abi.arg0, entries @ abi.arg1, cap @ abi.arg2
						let t0 @ abi.t0, r0 @ abi.ret0
						if reg == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						if entries == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						if cap:32 == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						mem64[reg + bt.DriverRegistry.entries] = entries
						t0 = 0
						mem32[reg + bt.DriverRegistry.count] = t0:32
						mem32[reg + bt.DriverRegistry.cap] = cap:32
						mem64[reg + bt.DriverRegistry._pad0] = t0
						r0 = bt.Status.OK
						ret
					end

				registry_add:
					do
						let a0 @ abi.arg0, kind @ abi.arg1, ops @ abi.arg2, idx @ abi.arg3
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						let base @ abi.s0, reg @ abi.s1
						frame save abi.s0, abi.s1, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .ra_done
							end
							if ops == 0 then
								r0 = bt.Status.INVALID
								goto .ra_done
							end
							if kind:32 == 0 then
								r0 = bt.Status.INVALID
								goto .ra_done
							end
							reg := a0
							base = mem64[reg + bt.DriverRegistry.entries]
							t0:32 = mem32[reg + bt.DriverRegistry.count]
							idx = 0
							while idx:32 <u t0:32 do
								t1 = idx
								t1 <<= 4
								t1 += base
								r0:32 = mem32[t1 + bt.DriverEntry.kind]
								if r0:32 == kind:32 then
									mem64[t1 + bt.DriverEntry.ops] = ops
									r0 = bt.Status.OK
									goto .ra_done
								end
								idx:32 += 1
							end
							t1:32 = mem32[reg + bt.DriverRegistry.cap]
							if t0:32 >=u t1:32 then
								r0 = bt.Status.OOM
								goto .ra_done
							end
							t1 = t0
							t1 <<= 4
							t1 += base
							mem32[t1 + bt.DriverEntry.kind] = kind:32
							r0 = 0
							mem32[t1 + bt.DriverEntry._pad0] = r0:32
							mem64[t1 + bt.DriverEntry.ops] = ops
							t0:32 += 1
							mem32[reg + bt.DriverRegistry.count] = t0:32
							r0 = bt.Status.OK
							.ra_done:
						end
						ret
					end

				registry_find:
					do
						let reg @ abi.arg0, kind @ abi.arg1, idx @ abi.arg2, cnt @ abi.arg3
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						if reg == 0 then
							r0 = 0
							ret
						end
						t0 = mem64[reg + bt.DriverRegistry.entries]
						cnt:32 = mem32[reg + bt.DriverRegistry.count]
						idx = 0
						while idx:32 <u cnt:32 do
							t1 = idx
							t1 <<= 4
							t1 += t0
							r0:32 = mem32[t1 + bt.DriverEntry.kind]
							if r0:32 == kind:32 then
								r0 = mem64[t1 + bt.DriverEntry.ops]
								ret
							end
							idx:32 += 1
						end
						r0 = 0
						ret
					end

				// ============================================================================
				// Dynamic DriverOps Dispatchers (<= 4 GP args, cached Cmd.ops fast path)
				// ============================================================================

				open_ops:
					do
						let dev @ abi.s0, ops_s @ abi.s1
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.s0, abi.s1, abi.lr, align 16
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
							ops_s := a2
							fn_p = mem64[ops_s + bt.DriverOps.open]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							mem64[dev + bt.Device.ops] = ops_s
							invoke_ind @fn_p // advise:contract cb_ops_2
							if r0 == bt.Status.OK then
								mem64[dev + bt.Device.ops] = ops_s
							else
								fn_p = 0
								mem64[dev + bt.Device.ops] = fn_p
								mem64[dev + bt.Device.state] = fn_p
							end
							.done:
						end
						ret
					end

				close:
					do
						let dev @ abi.s0, a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.s0, abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							dev := a0
							fn_p = mem64[dev + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.close]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_1
							fn_p = 0
							mem64[dev + bt.Device.ops] = fn_p
							mem64[dev + bt.Device.state] = fn_p
							.done:
						end
						ret
					end

				caps:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.caps]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				alloc_slab:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.alloc_slab]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_4
							.done:
						end
						ret
					end

				free_slab:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.free_slab]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				sync_host:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.sync_host]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_4
							.done:
						end
						ret
					end

				new_buffer:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.new_buffer]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				free_buffer:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.free_buffer]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				new_texture:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.new_texture]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				free_texture:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.free_texture]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				new_compute:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.new_compute]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				new_gfx:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.new_gfx]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				free_pipeline:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.free_pipeline]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				begin:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem64[a1 + bt.Cmd.dev] = a0
							mem64[a1 + bt.Cmd.ops] = fn_p
							fn_p = mem64[fn_p + bt.DriverOps.begin]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				// Command-recording fast paths read cached `cmd.ops` directly (single pointer hop)

				finish:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.finish]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_1
							.done:
						end
						ret
					end

				bind:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.bind]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				constants:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.constants]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_4
							.done:
						end
						ret
					end

				begin_pass:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.begin_pass]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				viewport:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.viewport]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				scissor:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.scissor]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				draw:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.draw]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				draw_indirect:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.draw_indirect]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				end_pass:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.end_pass]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_1
							.done:
						end
						ret
					end

				dispatch:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.dispatch]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				dispatch_indirect:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.dispatch_indirect]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				copy:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.copy]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				barrier:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.barrier]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				timestamp:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Cmd.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.timestamp]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				submit:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.submit]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_4
							.done:
						end
						ret
					end

				submit_batch:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.submit_batch]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				wait:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.wait]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				poll:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[a0 + bt.Device.ops]
							if fn_p == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							fn_p = mem64[fn_p + bt.DriverOps.poll]
							if fn_p == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				end
