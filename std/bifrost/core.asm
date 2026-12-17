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

				// hydro: function format_is_block4x4(fmt: u32): u32
				contract format_is_block4x4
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

				// hydro: function resolve_program(prog: *const bt.Program, primary_isa: u32, secondary_isa: u32): *const bt.Program
				contract resolve_program
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 64
					stack_net 0
				end

				contract _f32_unorm8
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function pack_clear_color(fmt: u32, att: *const bt.Attach): u32
				contract pack_clear_color
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 128
					stack_net 0
				end

				// hydro: function write_tex_table(dev: *const bt.Device, dst_buf: *const bt.Buffer, bindings: *const bt.TexBinding, count: u32): i32
				contract write_tex_table
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 128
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
							when bt.Format.RGBA8_SNORM then
								r0 = 4
							when bt.Format.BC1 then
								r0 = 8
							when bt.Format.BC1_SRGB then
								r0 = 8
							when bt.Format.BC3 then
								r0 = 16
							when bt.Format.BC3_SRGB then
								r0 = 16
							when bt.Format.BC4 then
								r0 = 8
							when bt.Format.BC5 then
								r0 = 16
							when bt.Format.BC6H_UF16 then
								r0 = 16
							when bt.Format.BC7 then
								r0 = 16
							when bt.Format.BC7_SRGB then
								r0 = 16
							when bt.Format.ASTC_4X4 then
								r0 = 16
							when bt.Format.ASTC_4X4_SRGB then
								r0 = 16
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

				format_is_block4x4:
					do
						let fmt @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
						t0:32 = fmt:32
						r0 = 0
						if t0:32 >=u bt.Format.BC1 then
							if t0:32 <=u bt.Format.ASTC_4X4_SRGB then
								r0 = 1
							end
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

				// resolve_program(prog: arg0, primary_isa: arg1, secondary_isa: arg2) -> *const bt.Program or 0
				// Resolves ProgramKind.BUNDLE entries in priority order: primary_isa -> secondary_isa -> SHADER_IR.
				// Non-bundle programs are returned verbatim.
				resolve_program:
					do
						let prog @ abi.s0, pri @ abi.s1, sec @ abi.s2, sec_hit @ abi.s3, ir_hit @ abi.s4
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
							if a0 == 0 then
								r0 = 0
								goto .done
							end
							prog := a0
							pri:32 = a1:32
							sec:32 = a2:32
							t0:32 = mem32[prog + bt.Program.kind]
							if t0:32 ~= bt.ProgramKind.BUNDLE then
								r0 := prog
								goto .done
							end
							a0 = mem64[prog + bt.Program.code_ptr]
							a1 = mem64[prog + bt.Program.code_bytes]
							if a0 == 0 then
								r0 = 0
								goto .done
							end
							sec_hit = 0
							ir_hit = 0
							a2 = 0
							while a2 <u a1 do
								movi @t0, bt.ProgramEntry.SIZE
								t0 *= a2
								t0 += a0
								t1:32 = mem32[t0 + bt.ProgramEntry.isa_id]
								a3 := t0
								a3 += bt.ProgramEntry.prog
								if pri:32 ~= 0 then
									if t1:32 == pri:32 then
										r0 := a3
										goto .done
									end
								end
								if sec:32 ~= 0 then
									if t1:32 == sec:32 then
										if sec_hit == 0 then
											sec_hit := a3
										end
									end
								end
								t1:32 = mem32[a3 + bt.Program.kind]
								if t1:32 == bt.ProgramKind.SHADER_IR then
									if ir_hit == 0 then
										ir_hit := a3
									end
								elseif t1:32 == bt.ProgramKind.SHADER_IR2 then
									if ir_hit == 0 then
										ir_hit := a3
									end
								end
								a2 += 1
							end
							if sec_hit ~= 0 then
								r0 := sec_hit
							else
								r0 := ir_hit
							end
							.done:
						end
						ret
					end

				// _f32_unorm8(fbits: arg0) -> u8 [0..255] rounded from IEEE-754 f32 in [0.0, 1.0]
				_f32_unorm8:
					do
						let fbits @ abi.arg0, exp @ abi.arg1, sh @ abi.arg2
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						t0:32 = fbits:32
						t0:32 &= 0x80000000
						if t0:32 ~= 0 then
							r0 = 0
							ret
						end
						exp:32 = fbits:32
						exp:32 >>= 23
						exp:32 &= 0xff
						if exp:32 <u 118 then
							r0 = 0
							ret
						end
						if exp:32 >=u 127 then
							if exp:32 == 255 then
								t0:32 = fbits:32
								t0:32 &= 0x7fffff
								if t0:32 ~= 0 then
									r0 = 0
									ret
								end
							end
							r0 = 255
							ret
						end
						t0:32 = fbits:32
						t0:32 &= 0x7fffff
						t0:32 |= 0x800000
						t1 = 255
						t0 *= t1
						// shift = 150 - exp in [24..32]; ((t0 >> (shift - 1)) + 1) >> 1
						t0 >>= 23
						sh = 126
						t1:32 = exp:32
						sh -= t1
						while sh >u 0 do
							t0 >>= 1
							sh -= 1
						end
						t0 += 1
						t0 >>= 1
						if t0 >u 255 then
							t0 = 255
						end
						r0 := t0
						ret
					end

				// pack_clear_color(fmt: arg0, att: arg1 = *const bt.Attach) -> u32 packed native pixel
				// Standardizes Attach.clear_r/g/b/a as f32 [0.0, 1.0] RGBA across all backends.
				// Backward-compat guard: if clear_g|clear_b|clear_a == 0 and clear_r >=u 0x80000000,
				// returns raw packed u32 clear_r verbatim; FMT_R32U returns clear_r bit-pattern verbatim.
				pack_clear_color:
					do
						let fmt @ abi.s0, att @ abi.s1, rr @ abi.s2, gg @ abi.s3, bb @ abi.s4
						let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
							if a1 == 0 then
								r0 = 0
								goto .done
							end
							fmt:32 = a0:32
							att := a1
							t0:32 = mem32[att + bt.Attach.clear_r]
							if fmt:32 == bt.Format.R32U then
								r0:32 = t0:32
								goto .done
							elseif fmt:32 == bt.Format.R32F then
								r0:32 = t0:32
								goto .done
							end
							t1:32 = mem32[att + bt.Attach.clear_g]
							a0:32 = mem32[att + bt.Attach.clear_b]
							t1:32 |= a0:32
							a0:32 = mem32[att + bt.Attach.clear_a]
							t1:32 |= a0:32
							if t1:32 == 0 then
								movi @a0:32, 0x80000000
								if t0:32 >=u a0:32 then
									r0:32 = t0:32
									goto .done
								end
							end
							a0:32 = t0:32
							invoke _f32_unorm8
							rr:32 = r0:32
							a0:32 = mem32[att + bt.Attach.clear_g]
							invoke _f32_unorm8
							gg:32 = r0:32
							a0:32 = mem32[att + bt.Attach.clear_b]
							invoke _f32_unorm8
							bb:32 = r0:32
							a0:32 = mem32[att + bt.Attach.clear_a]
							invoke _f32_unorm8
							// r0:32 = aa
							if fmt:32 == bt.Format.BGRA8 then
								t0:32 = bb:32
								t1:32 = gg:32
								t1:32 <<= 8
								t0:32 |= t1:32
								t1:32 = rr:32
								t1:32 <<= 16
								t0:32 |= t1:32
								t1:32 = r0:32
								t1:32 <<= 24
								t0:32 |= t1:32
								r0:32 = t0:32
							elseif fmt:32 == bt.Format.R8 then
								movi @t1:32, 0x01010101
								r0:32 = rr:32
								r0:32 *= t1:32
							else
								t0:32 = rr:32
								t1:32 = gg:32
								t1:32 <<= 8
								t0:32 |= t1:32
								t1:32 = bb:32
								t1:32 <<= 16
								t0:32 |= t1:32
								t1:32 = r0:32
								t1:32 <<= 24
								t0:32 |= t1:32
								r0:32 = t0:32
							end
							.done:
						end
						ret
					end

				// write_tex_table(dev: arg0, dst_buf: arg1, bindings: arg2, count: arg3) -> Status.OK / -err
				// Packs native hardware/CPU texture descriptors into dst_buf.cpu_va for the active backend.
				write_tex_table:
					do
						let kind @ abi.s0, dst @ abi.s1, binds @ abi.s2, cnt @ abi.s3, idx @ abi.s4
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(stride: u64, tex_p: u64, flt: u32, wrp: u32), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a3:32 == 0 then
								r0 = bt.Status.OK
								goto .done
							end
							if a2 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							kind:32 = mem32[a0 + bt.Device.kind]
							dst = mem64[a1 + bt.Buffer.cpu_va]
							if dst == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							binds := a2
							cnt:32 = a3:32
							if kind:32 == bt.BackendKind.ADRENO then
								t0 = 32
							else
								t0 = 48
							end
							mem64[stack + frame.stride] = t0
							t1:32 = cnt:32
							t1 *= t0
							t0 = mem64[a1 + bt.Buffer.size]
							if t0 <u t1 then
								r0 = bt.Status.OVERFLOW
								goto .done
							end

							idx = 0
							while idx <u cnt do
								// Load TexBinding[idx]
								t0 := idx
								t0 <<= 4
								t0 += binds
								a0 = mem64[t0 + bt.TexBinding.tex]
								if a0 == 0 then
									r0 = bt.Status.INVALID
									goto .done
								end
								mem64[stack + frame.tex_p] = a0
								t1:32 = mem32[t0 + bt.TexBinding.filter]
								mem32[stack + frame.flt] = t1:32
								t1:32 = mem32[t0 + bt.TexBinding.wrap]
								mem32[stack + frame.wrp] = t1:32

								// Compute slot pointer = dst + idx * stride
								a1 = mem64[stack + frame.stride]
								a1 *= idx
								a1 += dst
								// Zero slot
								a2 = 0
								a3 = mem64[stack + frame.stride]
								while a2 <u a3 do
									t0 = 0
									mem64[a1 + a2] = t0
									a2 += 8
								end

								a0 = mem64[stack + frame.tex_p]
								if kind:32 == bt.BackendKind.AMD then
									// GFX10.3 linear 2D T# (32B) + S# (16B) = 48B
									a2 = mem64[a0 + bt.Texture.gpu_va]
									if a2 == 0 then
										r0 = bt.Status.INVALID
										goto .done
									end
									t0:32 = mem32[a0 + bt.Texture.width]
									t1:32 = mem32[a0 + bt.Texture.height]
									if t0:32 == 0 then
										r0 = bt.Status.INVALID
										goto .done
									end
									if t1:32 == 0 then
										r0 = bt.Status.INVALID
										goto .done
									end
									// Map bt.Format -> (gfx10_fmt in a3:32, rsrc3 stored directly to [a1+12], bpp in t0:32)
									t0:32 = mem32[a0 + bt.Texture.format]
									movi @t1:32, 0x90000fac
									a3:32 = 56
									if t0:32 == bt.Format.BGRA8 then
										movi @t1:32, 0x90000f2e
										t0:32 = 4
									elseif t0:32 == bt.Format.R8 then
										a3:32 = 1
										movi @t1:32, 0x90000204
										t0:32 = 1
									elseif t0:32 == bt.Format.R32U then
										a3:32 = 20
										movi @t1:32, 0x90000204
										t0:32 = 4
									elseif t0:32 == bt.Format.R32F then
										a3:32 = 22
										movi @t1:32, 0x90000204
										t0:32 = 4
									elseif t0:32 == bt.Format.D32F then
										a3:32 = 22
										movi @t1:32, 0x90000204
										t0:32 = 4
									elseif t0:32 == bt.Format.RG16F then
										a3:32 = 29
										movi @t1:32, 0x9000022c
										t0:32 = 4
									elseif t0:32 == bt.Format.RGBA16F then
										a3:32 = 71
										t0:32 = 8
									elseif t0:32 == bt.Format.RGBA32F then
										a3:32 = 77
										t0:32 = 16
									elseif t0:32 == bt.Format.RGBA8_SRGB then
										a3:32 = 130
										t0:32 = 4
									elseif t0:32 == bt.Format.RGBA8_SNORM then
										a3:32 = 57
										t0:32 = 4
									elseif t0:32 == bt.Format.BC1 then
										a3:32 = 169
										t0:32 = 2
									elseif t0:32 == bt.Format.BC1_SRGB then
										a3:32 = 170
										t0:32 = 2
									elseif t0:32 == bt.Format.BC3 then
										a3:32 = 173
										t0:32 = 4
									elseif t0:32 == bt.Format.BC3_SRGB then
										a3:32 = 174
										t0:32 = 4
									elseif t0:32 == bt.Format.BC4 then
										a3:32 = 175
										movi @t1:32, 0x90000204
										t0:32 = 2
									elseif t0:32 == bt.Format.BC5 then
										a3:32 = 177
										movi @t1:32, 0x9000022c
										t0:32 = 4
									elseif t0:32 == bt.Format.BC6H_UF16 then
										a3:32 = 179
										movi @t1:32, 0x900003ac
										t0:32 = 4
									elseif t0:32 == bt.Format.BC7 then
										a3:32 = 181
										t0:32 = 4
									elseif t0:32 == bt.Format.BC7_SRGB then
										a3:32 = 182
										t0:32 = 4
									else
										t0:32 = 4
									end
									// rsrc[3]
									mem32[a1 + 12] = t1:32
									// rsrc[4] = pitch_texels - 1 (pitch / bpp - 1; for BCn 8B/4x4 -> pitch>>1, 16B/4x4 -> pitch>>2)
									t1:32 = mem32[a0 + bt.Texture.pitch]
									if t1:32 ~= 0 then
										if t0:32 == 16 then
											t1:32 >>= 4
										elseif t0:32 == 8 then
											t1:32 >>= 3
										elseif t0:32 == 4 then
											t1:32 >>= 2
										elseif t0:32 == 2 then
											t1:32 >>= 1
										end
									else
										t1:32 = mem32[a0 + bt.Texture.width]
									end
									if t1:32 >u 0 then
										t1:32 -= 1
									end
									mem32[a1 + 16] = t1:32
									// rsrc[0] = gpu_va >> 8
									t0 := a2
									t0 >>= 8
									mem32[a1 + 0] = t0:32
									// w - 1 in t1:32
									t1:32 = mem32[a0 + bt.Texture.width]
									t1:32 -= 1
									// rsrc[1] = ((va >> 40) & 0xff) | (gfx10_fmt << 20) | (((w - 1) & 3) << 30)
									t0 := a2
									t0 >>= 40
									t0:32 &= 0xff
									a3:32 <<= 20
									t0:32 |= a3:32
									a3:32 = t1:32
									a3:32 &= 3
									a3:32 <<= 30
									t0:32 |= a3:32
									mem32[a1 + 4] = t0:32
									// rsrc[2] = ((w - 1) >> 2) | ((h - 1) << 14) | 0x80000000
									t0:32 = t1:32
									t0:32 >>= 2
									a3:32 = mem32[a0 + bt.Texture.height]
									a3:32 -= 1
									a3:32 <<= 14
									t0:32 |= a3:32
									movi @a3:32, 0x80000000
									t0:32 |= a3:32
									mem32[a1 + 8] = t0:32
									// rsrc[5] = PERF_MOD (4 << 20)
									movi @t0:32, 4 << 20
									mem32[a1 + 20] = t0:32
									// samp[0]: CLAMP (0=WRAP, 2=CLAMP_LAST_TEXEL) | DISABLE_CUBE_WRAP(1<<28)
									t0:32 = mem32[stack + frame.wrp]
									if t0:32 == bt.Wrap.CLAMP then
										movi @t0:32, (1 << 28) | 2 | (2 << 3) | (2 << 6)
									else
										movi @t0:32, 1 << 28
									end
									mem32[a1 + 32] = t0:32
									// samp[2]: XY_MAG_FILTER(flt<<20) | XY_MIN_FILTER(flt<<22)
									t0:32 = mem32[stack + frame.flt]
									t0:32 &= 1
									t1:32 = t0:32
									t0:32 <<= 20
									t1:32 <<= 22
									t0:32 |= t1:32
									mem32[a1 + 40] = t0:32
								elseif kind:32 == bt.BackendKind.CPU then
									// CpuTexDesc (48B): data_ptr, w, h, stride, fmt, flags
									t0 = mem64[a0 + bt.Texture.cpu_va]
									if t0 == 0 then
										t0 = mem64[a0 + bt.Texture.gpu_va]
									end
									mem64[a1 + 0] = t0
									t0:32 = mem32[a0 + bt.Texture.width]
									mem32[a1 + 8] = t0:32
									t0:32 = mem32[a0 + bt.Texture.height]
									mem32[a1 + 12] = t0:32
									t0:32 = mem32[a0 + bt.Texture.pitch]
									mem32[a1 + 16] = t0:32
									// Map bt.Format -> CPU_TEX_FMT_* (0=RGBA8,1=RGBA16F,2=RGBA32F,3=BGRA8,4=R8,5=R32U,6=R32F,7=RGBA8_SRGB)
									t0:32 = mem32[a0 + bt.Texture.format]
									t1:32 = 0
									if t0:32 == bt.Format.RGBA16F then
										t1:32 = 1
									elseif t0:32 == bt.Format.RGBA32F then
										t1:32 = 2
									elseif t0:32 == bt.Format.BGRA8 then
										t1:32 = 3
									elseif t0:32 == bt.Format.R8 then
										t1:32 = 4
									elseif t0:32 == bt.Format.R32U then
										t1:32 = 5
									elseif t0:32 == bt.Format.R32F then
										t1:32 = 6
									elseif t0:32 == bt.Format.D32F then
										t1:32 = 6
									elseif t0:32 == bt.Format.RGBA8_SRGB then
										t1:32 = 7
									end
									mem32[a1 + 20] = t1:32
									// flags: bit 0 = WRAP_CLAMP, bit 1 = FILTER_NEAREST
									t0:32 = mem32[stack + frame.wrp]
									t0:32 &= 1
									t1:32 = mem32[stack + frame.flt]
									if t1:32 == bt.Filter.NEAREST then
										t0:32 |= 2
									end
									mem32[a1 + 24] = t0:32
								elseif kind:32 == bt.BackendKind.ADRENO then
									// GfxTexDesc (32B): gpu_va, w, h, pitch, filter, wrap, format
									t0 = mem64[a0 + bt.Texture.gpu_va]
									mem64[a1 + 0] = t0
									t0:32 = mem32[a0 + bt.Texture.width]
									mem32[a1 + 8] = t0:32
									t0:32 = mem32[a0 + bt.Texture.height]
									mem32[a1 + 12] = t0:32
									t0:32 = mem32[a0 + bt.Texture.pitch]
									mem32[a1 + 16] = t0:32
									t0:32 = mem32[stack + frame.flt]
									t0:32 &= 1
									mem32[a1 + 20] = t0:32
									t0:32 = mem32[stack + frame.wrp]
									t0:32 &= 1
									mem32[a1 + 24] = t0:32
									t0:32 = mem32[a0 + bt.Texture.format]
									mem32[a1 + 28] = t0:32
								else
									// Portable 48B descriptor for Metal/Intel/NVIDIA/SIM/Custom:
									// +0 gpu_va, +8 cpu_va, +16 handle, +24 width, +28 height, +32 pitch, +36 format, +40 filter, +44 wrap
									t0 = mem64[a0 + bt.Texture.gpu_va]
									mem64[a1 + 0] = t0
									t0 = mem64[a0 + bt.Texture.cpu_va]
									mem64[a1 + 8] = t0
									t0 = mem64[a0 + bt.Texture.handle]
									mem64[a1 + 16] = t0
									t0:32 = mem32[a0 + bt.Texture.width]
									mem32[a1 + 24] = t0:32
									t0:32 = mem32[a0 + bt.Texture.height]
									mem32[a1 + 28] = t0:32
									t0:32 = mem32[a0 + bt.Texture.pitch]
									mem32[a1 + 32] = t0:32
									t0:32 = mem32[a0 + bt.Texture.format]
									mem32[a1 + 36] = t0:32
									t0:32 = mem32[stack + frame.flt]
									mem32[a1 + 40] = t0:32
									t0:32 = mem32[stack + frame.wrp]
									mem32[a1 + 44] = t0:32
								end
								idx += 1
							end
							r0 = bt.Status.OK
							.done:
						end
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
