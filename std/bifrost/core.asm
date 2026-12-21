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

				// hydro: function calc_mip_levels(w: u32, h: u32): u32
				contract calc_mip_levels
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function resolve_mip_levels(w: u32, h: u32, requested: u32): u32
				contract resolve_mip_levels
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.t0, abi.t1, abi.lr, flags
					stack_max 64
					stack_net 0
				end

				// Internal: GFX10.3 SW_4KB_S (5) 12-bit intra-block byte offset (bpe=1/2/4/8/16, x, y) -> ret0
				contract amd_sw4kb_s_swizzle_offset
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				// Internal: GFX10.3 SW_4KB_S total byte size (fmt, w, h, mip_levels) -> ret0=bytes
				contract amd_sw4kb_s_total_bytes
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 128
					stack_net 0
				end

				// Internal: GFX10.3 SW_4KB_S single mip info (tex*, mip, out_layout*, out_first_tail_and_pitch_blks*) -> ret0=Status
				contract amd_sw4kb_s_mip_info
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 160
					stack_net 0
				end

				// Internal: Contiguous linear mip-chain total bytes (fmt, w, h, (mips<<32)|align) -> ret0=bytes
				contract linear_mip_total_bytes
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 160
					stack_net 0
				end

				// hydro: function tex_mip_layout(dev: *const bt.Device, tex: *const bt.Texture, mip: u32, out: *bt.MipLayout): i32
				contract tex_mip_layout
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 320
					stack_net 0
				end

				// hydro: function upload_tex_mip(dev: *const bt.Device, tex: *const bt.Texture, desc: *const bt.TexMipUpload): i32
				contract upload_tex_mip
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 512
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

				// hydro: function copy_wc_to_wb(dst: *u8, src: *const u8, bytes: usize)
				contract copy_wc_to_wb
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   none
					clobbers  abi.volatile, flags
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

				// Sequential streaming WC->WB bulk readback: 64B SIMD main loop + 16B + 1B tails.
				// Uses ONLY volatile q0..q3 (NEON) / xmm0..xmm3 (SSE2) + GP args/t0; pin-safe across all 6 ABIs.
				copy_wc_to_wb:
					do
						let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
						let t0 @ abi.t0
						if dst == 0 then
							ret
						end
						if src == 0 then
							ret
						end
						if n == 0 then
							ret
						end
						while n >=u 64 do
							if_arch aarch64
								ldp q0, q1, [@src], 32
								ldp q2, q3, [@src], 32
								stp q0, q1, [@dst], 32
								stp q2, q3, [@dst], 32
							elseif_arch x86
								movdqu xmm0, oword [@src]
								movdqu xmm1, oword [@src + 16]
								movdqu xmm2, oword [@src + 32]
								movdqu xmm3, oword [@src + 48]
								movdqu oword [@dst], xmm0
								movdqu oword [@dst + 16], xmm1
								movdqu oword [@dst + 32], xmm2
								movdqu oword [@dst + 48], xmm3
								add @src, 64
								add @dst, 64
							end
							n = n - 64
						end
						while n >=u 16 do
							if_arch aarch64
								ldr q0, [@src], 16
								str q0, [@dst], 16
							elseif_arch x86
								movdqu xmm0, oword [@src]
								movdqu oword [@dst], xmm0
								add @src, 16
								add @dst, 16
							end
							n = n - 16
						end
						while n >u 0 do
							t0 = mem8[src]
							mem8[dst] = t0:32
							src = src + 1
							dst = dst + 1
							n = n - 1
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

				calc_mip_levels:
					do
						let w @ abi.arg0, h @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						t0:32 = w:32
						t1:32 = h:32
						if t0:32 == 0 then
							r0 = 0
							ret
						end
						if t1:32 == 0 then
							r0 = 0
							ret
						end
						if t1:32 >u t0:32 then
							t0:32 = t1:32
						end
						r0 = 1
						while t0:32 >u 1 do
							t0:32 >>= 1
							r0 += 1
						end
						ret
					end

				resolve_mip_levels:
					do
						frame save abi.lr, align 16
							let w @ abi.arg0, h @ abi.arg1, req @ abi.arg2
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							t0:32 = req:32
							if t0:32 <=u 1 then
								r0 = 1
								goto .done
							end
							invoke calc_mip_levels
							if r0:32 == 0 then
								r0 = 1
								goto .done
							end
							t1:32 = req:32
							if t1:32 <u r0:32 then
								r0:32 = t1:32
							end
							.done:
						end
						ret
					end

				// GFX10.3 SW_4KB_S (mode 5) exact 12-bit intra-block byte offset (pipe/bank-independent across RDNA2/3!)
				amd_sw4kb_s_swizzle_offset:
					do
						let bpe @ abi.arg0, x @ abi.arg1, y @ abi.arg2
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						t1:32 = bpe:32
						r0 = 0
						if t1:32 == 4 then
							// [0:0, 1:0, 2:X0, 3:X1, 4:Y0, 5:Y1, 6:Y2, 7:X2, 8:Y3, 9:X3, 10:Y4, 11:X4]
							t0:32 = x:32
							t0:32 &= 3
							t0:32 <<= 2
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 7
							t0:32 <<= 4
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 4
							t0:32 <<= 5
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 8
							t0:32 <<= 5
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 8
							t0:32 <<= 6
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 16
							t0:32 <<= 6
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 16
							t0:32 <<= 7
							r0:32 |= t0:32
						elseif t1:32 == 8 then
							// [0:0, 1:0, 2:0, 3:X0, 4:Y0, 5:Y1, 6:X1, 7:X2, 8:Y2, 9:X3, 10:Y3, 11:X4]
							t0:32 = x:32
							t0:32 &= 1
							t0:32 <<= 3
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 3
							t0:32 <<= 4
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 6
							t0:32 <<= 5
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 4
							t0:32 <<= 6
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 8
							t0:32 <<= 6
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 8
							t0:32 <<= 7
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 16
							t0:32 <<= 7
							r0:32 |= t0:32
						elseif t1:32 == 16 then
							// [0:0, 1:0, 2:0, 3:0, 4:Y0, 5:Y1, 6:X0, 7:X1, 8:Y2, 9:X2, 10:Y3, 11:X3]
							t0:32 = y:32
							t0:32 &= 3
							t0:32 <<= 4
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 3
							t0:32 <<= 6
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 4
							t0:32 <<= 6
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 4
							t0:32 <<= 7
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 8
							t0:32 <<= 7
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 8
							t0:32 <<= 8
							r0:32 |= t0:32
						elseif t1:32 == 2 then
							// [0:0, 1:X0, 2:X1, 3:X2, 4:Y0, 5:Y1, 6:Y2, 7:X3, 8:Y3, 9:X4, 10:Y4, 11:X5]
							t0:32 = x:32
							t0:32 &= 7
							t0:32 <<= 1
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 7
							t0:32 <<= 4
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 8
							t0:32 <<= 4
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 8
							t0:32 <<= 5
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 16
							t0:32 <<= 5
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 16
							t0:32 <<= 6
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 32
							t0:32 <<= 6
							r0:32 |= t0:32
						else
							// bpe == 1: [0:X0, 1:X1, 2:X2, 3:X3, 4:Y0, 5:Y1, 6:Y2, 7:Y3, 8:Y4, 9:X4, 10:Y5, 11:X5]
							t0:32 = x:32
							t0:32 &= 15
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 15
							t0:32 <<= 4
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 16
							t0:32 <<= 4
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 16
							t0:32 <<= 5
							r0:32 |= t0:32
							t0:32 = y:32
							t0:32 &= 32
							t0:32 <<= 5
							r0:32 |= t0:32
							t0:32 = x:32
							t0:32 &= 32
							t0:32 <<= 6
							r0:32 |= t0:32
						end
						ret
					end

				// GFX10.3 SW_4KB_S total bytes (exact ShiftCeil NPOT + 4KiB mip tail block)
				amd_sw4kb_s_total_bytes:
					do
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(el_w0: u32, el_h0: u32, mips: u32, bw: u32, bh: u32, first_tail: u32, cw: u32, ch: u32), align 16
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
							sv0:32 = a0:32 // fmt
							sv1:32 = a1:32 // w
							sv2:32 = a2:32 // h
							mem32[stack + frame.mips] = a3:32
							if sv1:32 == 0 then
								r0 = 0
								goto .done
							end
							if sv2:32 == 0 then
								r0 = 0
								goto .done
							end
							a0:32 = sv0:32
							invoke format_bpp
							if r0:32 == 0 then
								r0 = 0
								goto .done
							end
							sv3:32 = r0:32 // bpe
							a0:32 = sv0:32
							invoke format_is_block4x4
							if r0:32 ~= 0 then
								sv1:32 += 3
								sv1:32 >>= 2
								sv2:32 += 3
								sv2:32 >>= 2
							end
							mem32[stack + frame.el_w0] = sv1:32
							mem32[stack + frame.el_h0] = sv2:32

							// (blk_w, blk_h) for SW_4KB_S
							if sv3:32 == 1 then
								t0:32 = 64
								t1:32 = 64
							elseif sv3:32 == 2 then
								t0:32 = 64
								t1:32 = 32
							elseif sv3:32 == 4 then
								t0:32 = 32
								t1:32 = 32
							elseif sv3:32 == 8 then
								t0:32 = 32
								t1:32 = 16
							else
								t0:32 = 16
								t1:32 = 16
							end
							mem32[stack + frame.bw] = t0:32
							mem32[stack + frame.bh] = t1:32

							// Find firstMipInTail using iterative ShiftCeil: cw = (cw + 1) >> 1
							sv0:32 = mem32[stack + frame.mips]
							mem32[stack + frame.first_tail] = sv0:32
							sv1:32 = mem32[stack + frame.el_w0]
							sv2:32 = mem32[stack + frame.el_h0]
							sv3:32 = 0
							while sv3:32 <u sv0:32 do
								t0:32 = sv0:32
								t0:32 -= sv3:32
								if t0:32 <=u 8 then
									t1:32 = mem32[stack + frame.bw]
									t1:32 >>= 1
									if sv1:32 <=u t1:32 then
										t1:32 = mem32[stack + frame.bh]
										if sv2:32 <=u t1:32 then
											mem32[stack + frame.first_tail] = sv3:32
											goto .found_tail
										end
									end
								end
								sv1:32 += 1
								sv1:32 >>= 1
								sv2:32 += 1
								sv2:32 >>= 1
								sv3:32 += 1
							end
							.found_tail:
							// Total = (first_tail < mips ? 4096 : 0) + sum_{i=0..first_tail-1} blks_x * blks_y * 4096
							sv4 = 0
							sv1:32 = mem32[stack + frame.first_tail]
							if sv1:32 <u sv0:32 then
								sv4 = 4096
							end
							t0:32 = mem32[stack + frame.el_w0]
							mem32[stack + frame.cw] = t0:32
							t0:32 = mem32[stack + frame.el_h0]
							mem32[stack + frame.ch] = t0:32
							sv3:32 = 0
							while sv3:32 <u sv1:32 do
								t0:32 = mem32[stack + frame.cw]
								t1:32 = mem32[stack + frame.bw]
								t0:32 += t1:32
								t0:32 -= 1
								if t1:32 == 64 then
									t0:32 >>= 6
								elseif t1:32 == 32 then
									t0:32 >>= 5
								else
									t0:32 >>= 4
								end
								sv2 := t0 // blks_x

								t0:32 = mem32[stack + frame.ch]
								t1:32 = mem32[stack + frame.bh]
								t0:32 += t1:32
								t0:32 -= 1
								if t1:32 == 64 then
									t0:32 >>= 6
								elseif t1:32 == 32 then
									t0:32 >>= 5
								else
									t0:32 >>= 4
								end
								sv2 *= t0
								sv2 <<= 12
								sv4 += sv2

								t0:32 = mem32[stack + frame.cw]
								t0:32 += 1
								t0:32 >>= 1
								mem32[stack + frame.cw] = t0:32
								t0:32 = mem32[stack + frame.ch]
								t0:32 += 1
								t0:32 >>= 1
								mem32[stack + frame.ch] = t0:32
								sv3:32 += 1
							end
							r0 := sv4
							.done:
						end
						ret
					end

				// GFX10.3 SW_4KB_S single-mip layout query (a0=tex*, a1=mip, a2=out_MipLayout*, a3=out_aux_u64_or_0)
				// out_aux packs: lo32 = (in_tail ? 1 : 0) | (pitch_blks << 1), hi32 = (bw << 16) | bh
				amd_sw4kb_s_mip_info:
					do
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tex_p: u64, out_p: u64, aux_p: u64, mip: u32, mips: u32, el_w0: u32, el_h0: u32, bw: u32, bh: u32, first_tail: u32, bpe: u32, is_b4: u32, cw: u32, ch: u32, mip_pblks: u32, mip_sz: u64), align 16
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
							mem64[stack + frame.tex_p] = a0
							mem32[stack + frame.mip] = a1:32
							mem64[stack + frame.out_p] = a2
							mem64[stack + frame.aux_p] = a3
							sv0:32 = mem32[a0 + bt.Texture.mip_levels]
							if sv0:32 == 0 then
								sv0:32 = 1
							end
							mem32[stack + frame.mips] = sv0:32
							if a1:32 >=u sv0:32 then
								r0 = bt.Status.INVALID
								goto .done
							end
							sv1:32 = mem32[a0 + bt.Texture.format]
							a0:32 = sv1:32
							invoke format_bpp
							if r0:32 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem32[stack + frame.bpe] = r0:32
							a0:32 = sv1:32
							invoke format_is_block4x4
							mem32[stack + frame.is_b4] = r0:32

							sv2 = mem64[stack + frame.tex_p]
							sv3:32 = mem32[sv2 + bt.Texture.width]
							sv4:32 = mem32[sv2 + bt.Texture.height]
							if r0:32 ~= 0 then
								sv3:32 += 3
								sv3:32 >>= 2
								sv4:32 += 3
								sv4:32 >>= 2
							end
							mem32[stack + frame.el_w0] = sv3:32
							mem32[stack + frame.el_h0] = sv4:32

							t0:32 = mem32[stack + frame.bpe]
							if t0:32 == 1 then
								t0:32 = 64
								t1:32 = 64
							elseif t0:32 == 2 then
								t0:32 = 64
								t1:32 = 32
							elseif t0:32 == 4 then
								t0:32 = 32
								t1:32 = 32
							elseif t0:32 == 8 then
								t0:32 = 32
								t1:32 = 16
							else
								t0:32 = 16
								t1:32 = 16
							end
							mem32[stack + frame.bw] = t0:32
							mem32[stack + frame.bh] = t1:32

							// Find firstMipInTail via iterative ShiftCeil
							sv0:32 = mem32[stack + frame.mips]
							mem32[stack + frame.first_tail] = sv0:32
							sv1:32 = mem32[stack + frame.el_w0]
							sv2:32 = mem32[stack + frame.el_h0]
							sv3:32 = 0
							while sv3:32 <u sv0:32 do
								t0:32 = sv0:32
								t0:32 -= sv3:32
								if t0:32 <=u 8 then
									t1:32 = mem32[stack + frame.bw]
									t1:32 >>= 1
									if sv1:32 <=u t1:32 then
										t1:32 = mem32[stack + frame.bh]
										if sv2:32 <=u t1:32 then
											mem32[stack + frame.first_tail] = sv3:32
											goto .got_ft
										end
									end
								end
								sv1:32 += 1
								sv1:32 >>= 1
								sv2:32 += 1
								sv2:32 >>= 1
								sv3:32 += 1
							end
							.got_ft:
							// Compute actual mip width/height (texels) iteratively
							sv1:32 = mem32[stack + frame.mip]
							sv2 = mem64[stack + frame.tex_p]
							t0:32 = mem32[sv2 + bt.Texture.width]
							t1:32 = mem32[sv2 + bt.Texture.height]
							sv3:32 = 0
							while sv3:32 <u sv1:32 do
								if t0:32 >u 1 then
									t0:32 >>= 1
								end
								if t1:32 >u 1 then
									t1:32 >>= 1
								end
								sv3:32 += 1
							end
							sv3 = mem64[stack + frame.out_p]
							mem32[sv3 + bt.MipLayout.width] = t0:32
							mem32[sv3 + bt.MipLayout.height] = t1:32
							// Natural tight pitch for caller linear source rows
							t1:32 = mem32[stack + frame.is_b4]
							if t1:32 ~= 0 then
								t0:32 += 3
								t0:32 >>= 2
							end
							t1:32 = mem32[stack + frame.bpe]
							t0:32 *= t1:32
							mem32[sv3 + bt.MipLayout.pitch] = t0:32
							t0:32 = bt.MIP_LAYOUT_AMD_SW4KB_S
							mem32[sv3 + bt.MipLayout.flags] = t0:32

							// Offset & size: tail vs non-tail
							sv2:32 = mem32[stack + frame.first_tail]
							if sv1:32 >=u sv2:32 then
								// Tail mip: m = 7 - (mip - first_tail); m=7 -> 0x800 (2048B), m=6 -> 0x600 (512B), m<=5 -> m<<8 (256B)
								t0:32 = sv1:32
								t0:32 -= sv2:32
								t1:32 = 7
								t1:32 -= t0:32 // m in 0..7
								if t1:32 >u 6 then
									t0 = 2048
									mem64[sv3 + bt.MipLayout.byte_off] = t0
									mem64[sv3 + bt.MipLayout.size_bytes] = t0
								else
									t0 := t1
									t0 <<= 8
									mem64[sv3 + bt.MipLayout.byte_off] = t0
									if t1:32 == 6 then
										t0 = 512
									else
										t0 = 256
									end
									mem64[sv3 + bt.MipLayout.size_bytes] = t0
								end
								sv4 = mem64[stack + frame.aux_p]
								if sv4 ~= 0 then
									t0:32 = mem32[stack + frame.bw]
									t0 <<= 16
									t1:32 = mem32[stack + frame.bh]
									t0 |= t1
									t0 <<= 32
									t0 |= 1 // in_tail = 1
									mem64[sv4] = t0
								end
							else
								// Non-tail mip: walk j=0..first_tail-1 with ShiftCeil; accumulate sizes for j > mip, save j == mip
								sv4 = 0
								if sv2:32 <u sv0:32 then
									sv4 = 4096
								end
								t0:32 = mem32[stack + frame.el_w0]
								mem32[stack + frame.cw] = t0:32
								t0:32 = mem32[stack + frame.el_h0]
								mem32[stack + frame.ch] = t0:32
								sv3:32 = 0
								while sv3:32 <u sv2:32 do
									t0:32 = mem32[stack + frame.cw]
									t1:32 = mem32[stack + frame.bw]
									t0:32 += t1:32
									t0:32 -= 1
									if t1:32 == 64 then
										t0:32 >>= 6
									elseif t1:32 == 32 then
										t0:32 >>= 5
									else
										t0:32 >>= 4
									end
									sv0 := t0 // blks_x

									t0:32 = mem32[stack + frame.ch]
									t1:32 = mem32[stack + frame.bh]
									t0:32 += t1:32
									t0:32 -= 1
									if t1:32 == 64 then
										t0:32 >>= 6
									elseif t1:32 == 32 then
										t0:32 >>= 5
									else
										t0:32 >>= 4
									end
									t0 *= sv0
									t0 <<= 12 // blks_x * blks_y * 4096
									if sv3:32 == sv1:32 then
										mem32[stack + frame.mip_pblks] = sv0:32
										mem64[stack + frame.mip_sz] = t0
									elseif sv3:32 >u sv1:32 then
										sv4 += t0
									end

									t0:32 = mem32[stack + frame.cw]
									t0:32 += 1
									t0:32 >>= 1
									mem32[stack + frame.cw] = t0:32
									t0:32 = mem32[stack + frame.ch]
									t0:32 += 1
									t0:32 >>= 1
									mem32[stack + frame.ch] = t0:32
									sv3:32 += 1
								end
								sv3 = mem64[stack + frame.out_p]
								mem64[sv3 + bt.MipLayout.byte_off] = sv4
								t0 = mem64[stack + frame.mip_sz]
								mem64[sv3 + bt.MipLayout.size_bytes] = t0
								sv4 = mem64[stack + frame.aux_p]
								if sv4 ~= 0 then
									t0:32 = mem32[stack + frame.bw]
									t0 <<= 16
									t1:32 = mem32[stack + frame.bh]
									t0 |= t1
									t0 <<= 32
									t1:32 = mem32[stack + frame.mip_pblks]
									t1 <<= 1 // bit0=0 (not tail), bits[31:1]=pitch_blks
									t0 |= t1
									mem64[sv4] = t0
								end
							end
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				// Contiguous linear mip-chain total bytes (a0=fmt, a1=w, a2=h, a3=(mips<<32)|align_bytes)
				linear_mip_total_bytes:
					do
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cw: u32, ch: u32, bpp: u32, is_b4: u32, mips: u32, aln: u32), align 16
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
							mem32[stack + frame.cw] = a1:32
							mem32[stack + frame.ch] = a2:32
							t0 := a3
							t0 >>= 32
							if t0:32 == 0 then
								t0:32 = 1
							end
							mem32[stack + frame.mips] = t0:32
							t1:32 = a3:32
							if t1:32 == 0 then
								t1:32 = 16
							end
							mem32[stack + frame.aln] = t1:32
							sv0:32 = a0:32 // fmt
							invoke format_bpp
							if r0:32 == 0 then
								r0 = 0
								goto .done
							end
							mem32[stack + frame.bpp] = r0:32
							a0:32 = sv0:32
							invoke format_is_block4x4
							mem32[stack + frame.is_b4] = r0:32

							// Hoist loop state into registers (zero stack traffic in loop)
							sv2:32 = mem32[stack + frame.cw]
							sv3:32 = mem32[stack + frame.ch]
							sv0:32 = mem32[stack + frame.mips]
							a0:32 = mem32[stack + frame.bpp]
							a1:32 = mem32[stack + frame.is_b4]
							a2:32 = mem32[stack + frame.aln]
							sv4 = 0
							sv1:32 = 0
							while sv1:32 <u sv0:32 do
								// Full 64-bit row-pitch & size math (immune to 32-bit width wraparound)
								t0:32 = sv2:32
								t1:32 = sv3:32
								if a1:32 ~= 0 then
									t0 += 3
									t0 >>= 2
									t1 += 3
									t1 >>= 2
								end
								t0 *= a0
								a3 := a2
								a3 -= 1
								t0 += a3
								a3 = 0
								a3 -= a2
								t0 &= a3
								t0 *= t1
								sv4 += t0

								if sv2:32 >u 1 then
									sv2:32 >>= 1
								end
								if sv3:32 >u 1 then
									sv3:32 >>= 1
								end
								sv1:32 += 1
							end
							r0 := sv4
							.done:
						end
						ret
					end

				// Portable single-mip layout query across ALL Bifrost backends (zero caps!)
				tex_mip_layout:
					do
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dev_p: u64, tex_p: u64, out_p: u64, mip: u32, mips: u32, bpp: u32, is_b4: u32, aln: u32, lay_fl: u32), align 16
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a3 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem64[stack + frame.dev_p] = a0
							mem64[stack + frame.tex_p] = a1
							mem32[stack + frame.mip] = a2:32
							mem64[stack + frame.out_p] = a3
							sv0:32 = mem32[a1 + bt.Texture.mip_levels]
							if sv0:32 == 0 then
								sv0:32 = 1
							end
							mem32[stack + frame.mips] = sv0:32
							if a2:32 >=u sv0:32 then
								r0 = bt.Status.INVALID
								goto .done
							end
							// AMD multi-mip uses GFX10.3 SW_4KB_S tiled mip-tree + mip-tail!
							t0:32 = mem32[a0 + bt.Device.kind]
							if t0:32 == bt.BackendKind.AMD then
								if sv0:32 >u 1 then
									a0 := a1
									a1:32 = a2:32
									a2 := a3
									a3 = 0
									invoke amd_sw4kb_s_mip_info
									goto .done
								end
								t1:32 = 256
								t0:32 = bt.MIP_LAYOUT_LINEAR
								mem32[stack + frame.lay_fl] = t0:32
							elseif t0:32 == bt.BackendKind.ADRENO then
								t1:32 = 64
								t0:32 = bt.MIP_LAYOUT_ADRENO_LIN
								mem32[stack + frame.lay_fl] = t0:32
							elseif t0:32 == bt.BackendKind.INTEL then
								t1:32 = 256
								t0:32 = bt.MIP_LAYOUT_LINEAR
								mem32[stack + frame.lay_fl] = t0:32
							else
								t1:32 = 16
								t0:32 = bt.MIP_LAYOUT_LINEAR
								mem32[stack + frame.lay_fl] = t0:32
							end
							mem32[stack + frame.aln] = t1:32

							sv1:32 = mem32[a1 + bt.Texture.format]
							a0:32 = sv1:32
							invoke format_bpp
							if r0:32 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem32[stack + frame.bpp] = r0:32
							a0:32 = sv1:32
							invoke format_is_block4x4
							mem32[stack + frame.is_b4] = r0:32

							// Hoist loop state into registers (zero stack traffic in loop):
							//   a0 = cw | (ch<<32), a1 = bpp | (is_b4<<32),
							//   a2 = out_p, a3 = aln | (lay_fl<<32),
							//   sv2 = tex_p, sv3 = mip, sv4 = byte_off, sv0 = index
							sv2 = mem64[stack + frame.tex_p]
							t0:32 = mem32[sv2 + bt.Texture.width]
							t1:32 = mem32[sv2 + bt.Texture.height]
							t1 <<= 32
							t0 |= t1
							a0 = t0
							t0:32 = mem32[stack + frame.bpp]
							t1:32 = mem32[stack + frame.is_b4]
							t1 <<= 32
							t0 |= t1
							a1 = t0
							t0:32 = mem32[stack + frame.aln]
							t1:32 = mem32[stack + frame.lay_fl]
							t1 <<= 32
							t0 |= t1
							a3 = t0
							a2 = mem64[stack + frame.out_p]
							sv3:32 = mem32[stack + frame.mip]
							sv4 = 0 // running byte_off
							sv0:32 = 0
							while sv0:32 <=u sv3:32 do
								t0:32 = a0:32
								t1 = a0
								t1 >>= 32
								if sv0:32 == sv3:32 then
									mem32[a2 + bt.MipLayout.width] = t0:32
									mem32[a2 + bt.MipLayout.height] = t1:32
								end
								sv1 = a1
								sv1 >>= 32
								if sv1:32 ~= 0 then
									t0 += 3
									t0 >>= 2
									t1 += 3
									t1 >>= 2
								end
								sv1:32 = a1:32
								t0 *= sv1
								if sv0:32 == 0 then
									sv1:32 = mem32[sv2 + bt.Texture.pitch]
									if sv1:32 ~= 0 then
										t0 := sv1
									else
										sv1:32 = a3:32
										sv1 -= 1
										t0 += sv1
										sv1 += 1
										sv1 = -sv1
										t0 &= sv1
									end
								else
									sv1:32 = a3:32
									sv1 -= 1
									t0 += sv1
									sv1 += 1
									sv1 = -sv1
									t0 &= sv1
								end
								sv1 = t0
								sv1 *= t1 // mip bytes
								if sv0:32 == sv3:32 then
									mem64[a2 + bt.MipLayout.byte_off] = sv4
									mem64[a2 + bt.MipLayout.size_bytes] = sv1
									mem32[a2 + bt.MipLayout.pitch] = t0:32
									t1 = a3
									t1 >>= 32
									mem32[a2 + bt.MipLayout.flags] = t1:32
								else
									sv4 += sv1
								end
								t0:32 = a0:32
								if t0:32 >u 1 then
									t0:32 >>= 1
								end
								t1 = a0
								t1 >>= 32
								if t1:32 >u 1 then
									t1:32 >>= 1
								end
								t1 <<= 32
								t0 |= t1
								a0 = t0
								sv0:32 += 1
							end
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				// Portable 3-arg multi-mip upload across ALL backends (swizzles SW_4KB_S on AMD multi-mip, linear copy on others!)
				upload_tex_mip:
					do
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lay: bt.MipLayout, aux: u64, dev_p: u64, tex_p: u64, dst_base: u64, src_ptr: u64, src_pitch: u32, mip: u32, bpe: u32, is_b4: u32, el_w: u32, el_h: u32, bw: u32, bh: u32, in_tail: u32, pitch_blks: u32), align 16
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
							let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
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
							mem64[stack + frame.dev_p] = a0
							mem64[stack + frame.tex_p] = a1
							t0 = mem64[a2 + bt.TexMipUpload.src_ptr]
							if t0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem64[stack + frame.src_ptr] = t0
							t0:32 = mem32[a2 + bt.TexMipUpload.src_pitch]
							mem32[stack + frame.src_pitch] = t0:32
							t0:32 = mem32[a2 + bt.TexMipUpload.mip_level]
							mem32[stack + frame.mip] = t0:32
							t0 = mem64[a2 + bt.TexMipUpload.dst_override]
							if t0 == 0 then
								t0 = mem64[a1 + bt.Texture.cpu_va]
							end
							if t0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem64[stack + frame.dst_base] = t0

							sv0:32 = mem32[a1 + bt.Texture.format]
							a0:32 = sv0:32
							invoke format_bpp
							if r0:32 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem32[stack + frame.bpe] = r0:32
							a0:32 = sv0:32
							invoke format_is_block4x4
							mem32[stack + frame.is_b4] = r0:32

							// Dispatch AMD SW_4KB_S multi-mip swizzle vs linear row copy
							sv0 = mem64[stack + frame.dev_p]
							sv1 = mem64[stack + frame.tex_p]
							t0:32 = mem32[sv0 + bt.Device.kind]
							t1:32 = mem32[sv1 + bt.Texture.mip_levels]
							if t0:32 == bt.BackendKind.AMD then
								if t1:32 >u 1 then
									a0 := sv1
									a1:32 = mem32[stack + frame.mip]
									addr_stack @a2, frame.lay
									addr_stack @a3, frame.aux
									invoke amd_sw4kb_s_mip_info
									if r0 ~= 0 then
										goto .done
									end
									// Unpack aux: lo32 = in_tail | (pitch_blks << 1), hi32 = (bw << 16) | bh
									t0 = mem64[stack + frame.aux]
									t1:32 = t0:32
									t1:32 &= 1
									mem32[stack + frame.in_tail] = t1:32
									t1:32 = t0:32
									t1:32 >>= 1
									mem32[stack + frame.pitch_blks] = t1:32
									t0 >>= 32
									t1:32 = t0:32
									t1:32 &= 0xffff
									mem32[stack + frame.bh] = t1:32
									t0:32 >>= 16
									mem32[stack + frame.bw] = t0:32

									// Element dims (blocks for BCn, texels for uncompressed)
									t0:32 = mem32[stack + frame.lay + bt.MipLayout.width]
									t1:32 = mem32[stack + frame.lay + bt.MipLayout.height]
									sv2:32 = mem32[stack + frame.is_b4]
									if sv2:32 ~= 0 then
										t0:32 += 3
										t0:32 >>= 2
										t1:32 += 3
										t1:32 >>= 2
									end
									mem32[stack + frame.el_w] = t0:32
									mem32[stack + frame.el_h] = t1:32
									sv2:32 = mem32[stack + frame.src_pitch]
									if sv2:32 == 0 then
										sv2:32 = mem32[stack + frame.bpe]
										sv2:32 *= t0:32
										mem32[stack + frame.src_pitch] = sv2:32
									end

									// Swizzle every element (x, y) into dst_base + mip_off + blk_off + inblock(bpe, bx, by)
									sv4 = mem64[stack + frame.dst_base]
									t0 = mem64[stack + frame.lay + bt.MipLayout.byte_off]
									sv4 += t0 // mip base in tiled allocation
									sv1:32 = 0 // y = 0..el_h-1
									.sw_y:
									t0:32 = mem32[stack + frame.el_h]
									if sv1:32 >=u t0:32 then
										r0 = bt.Status.OK
										goto .done
									end
									sv0:32 = 0 // x = 0..el_w-1
									.sw_x:
									t0:32 = mem32[stack + frame.el_w]
									if sv0:32 >=u t0:32 then
										sv1:32 += 1
										goto .sw_y
									end
									// Compute block offset (0 if in_tail, else ((y/bh)*pitch_blks + (x/bw)) * 4096)
									sv2 = 0
									t0:32 = mem32[stack + frame.in_tail]
									if t0:32 == 0 then
										t0:32 = mem32[stack + frame.bh]
										t1:32 = sv1:32
										// power-of-two divide y / bh
										if t0:32 == 64 then
											t1:32 >>= 6
										elseif t0:32 == 32 then
											t1:32 >>= 5
										else
											t1:32 >>= 4
										end
										sv2 := t1
										t0:32 = mem32[stack + frame.pitch_blks]
										sv2 *= t0
										t0:32 = mem32[stack + frame.bw]
										t1:32 = sv0:32
										if t0:32 == 64 then
											t1:32 >>= 6
										elseif t0:32 == 32 then
											t1:32 >>= 5
										else
											t1:32 >>= 4
										end
										sv2 += t1
										sv2 <<= 12
									end
									// inblock(bpe, x & (bw-1), y & (bh-1))
									a0:32 = mem32[stack + frame.bpe]
									t0:32 = mem32[stack + frame.bw]
									t0:32 -= 1
									a1:32 = sv0:32
									a1:32 &= t0:32
									t1:32 = mem32[stack + frame.bh]
									t1:32 -= 1
									a2:32 = sv1:32
									a2:32 &= t1:32
									invoke amd_sw4kb_s_swizzle_offset
									sv2 += r0
									sv2 += sv4 // final dst element ptr

									// src element ptr = src_ptr + y * src_pitch + x * bpe
									t0:32 = mem32[stack + frame.src_pitch]
									sv3 := sv1
									sv3 *= t0
									t1:32 = mem32[stack + frame.bpe]
									t0 := sv0
									t0 *= t1
									sv3 += t0
									t0 = mem64[stack + frame.src_ptr]
									sv3 += t0

									// Copy bpe bytes (1, 2, 4, 8, or 16)
									if t1:32 == 4 then
										t0:32 = mem32[sv3]
										mem32[sv2] = t0:32
									elseif t1:32 == 8 then
										t0 = mem64[sv3]
										mem64[sv2] = t0
									elseif t1:32 == 16 then
										t0 = mem64[sv3]
										mem64[sv2] = t0
										t0 = mem64[sv3 + 8]
										mem64[sv2 + 8] = t0
									elseif t1:32 == 2 then
										t0:32 = mem16[sv3]
										mem16[sv2] = t0:32
									else
										t0:32 = mem8[sv3]
										mem8[sv2] = t0:32
									end
									sv0:32 += 1
									goto .sw_x
								end
							end

							// Linear upload path (CPU, Adreno, Metal staging, SIM, AMD single-mip)
							a0 := sv0
							a1 := sv1
							a2:32 = mem32[stack + frame.mip]
							addr_stack @a3, frame.lay
							invoke tex_mip_layout
							if r0 ~= 0 then
								goto .done
							end
							t0:32 = mem32[stack + frame.lay + bt.MipLayout.width]
							t1:32 = mem32[stack + frame.lay + bt.MipLayout.height]
							sv2:32 = mem32[stack + frame.is_b4]
							if sv2:32 ~= 0 then
								t0:32 += 3
								t0:32 >>= 2
								t1:32 += 3
								t1:32 >>= 2
							end
							sv2:32 = mem32[stack + frame.bpe]
							t0:32 *= sv2:32 // copy row bytes
							mem32[stack + frame.el_w] = t0:32
							mem32[stack + frame.el_h] = t1:32
							sv3:32 = mem32[stack + frame.src_pitch]
							if sv3:32 == 0 then
								sv3:32 = t0:32
								mem32[stack + frame.src_pitch] = sv3:32
							end

							sv4 = mem64[stack + frame.dst_base]
							t0 = mem64[stack + frame.lay + bt.MipLayout.byte_off]
							sv4 += t0 // dst row ptr
							sv3 = mem64[stack + frame.src_ptr] // src row ptr
							sv0:32 = 0 // row = 0..el_h-1
							sv1:32 = mem32[stack + frame.el_h]
							while sv0:32 <u sv1:32 do
								a0 := sv4
								a1 := sv3
								a2:32 = mem32[stack + frame.el_w]
								invoke _copy
								t0:32 = mem32[stack + frame.lay + bt.MipLayout.pitch]
								sv4 += t0
								t1:32 = mem32[stack + frame.src_pitch]
								sv3 += t1
								sv0:32 += 1
							end
							r0 = bt.Status.OK
							.done:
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
						frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(stride: u64, tex_p: u64, flt: u32, wrp: u32, mips: u32, last_mip: u32), align 16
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
								t0:32 = mem32[a0 + bt.Texture.mip_levels]
								if t0:32 == 0 then
									t0:32 = 1
								end
								if t0:32 >u 16 then
									t0:32 = 16
								end
								mem32[stack + frame.mips] = t0:32
								t0:32 -= 1
								mem32[stack + frame.last_mip] = t0:32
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
									// rsrc[3]: base DST_SEL/TYPE + if mips > 1: LAST_LEVEL[19:16] | SW_4KB_S(5)[24:20]
									// rsrc[4]: 0 for tiled (mips > 1), else pitch_texels - 1
									// rsrc[5]: MAX_MIP[7:4] | PERF_MOD(4 << 20)
									mem32[a1 + 12] = t1:32
									t1:32 = mem32[stack + frame.mips]
									if t1:32 >u 1 then
										t0:32 = mem32[a1 + 12]
										t1:32 = mem32[stack + frame.last_mip]
										t1:32 <<= 16
										t0:32 |= t1:32
										movi @t1:32, 5 << 20 // SW_4KB_S = 5
										t0:32 |= t1:32
										mem32[a1 + 12] = t0:32
										t0:32 = 0
										mem32[a1 + 16] = t0:32 // DEPTH = 0 for tiled 2D!
									else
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
									end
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
									// rsrc[5] = (last_mip << 4) | PERF_MOD(4 << 20)
									movi @t0:32, 4 << 20
									t1:32 = mem32[stack + frame.mips]
									if t1:32 >u 1 then
										t1:32 = mem32[stack + frame.last_mip]
										t1:32 <<= 4
										t0:32 |= t1:32
									end
									mem32[a1 + 20] = t0:32
									// Extract extended filter bits: min(bit0), mip_f([3:2]), aniso([6:4]), mag_ovr(bit7), mag(bit8)
									a2:32 = mem32[stack + frame.flt]
									a3:32 = a2:32
									a3:32 >>= 4
									a3:32 &= 7 // aniso_ratio (0..4)
									if a3:32 >u 4 then
										a3:32 = 4
									end
									// samp[0]: CLAMP | DISABLE_CUBE_WRAP | MAX_ANISO_RATIO[11:9] | ANISO_THRESHOLD[18:16] | ANISO_BIAS[26:21]
									t0:32 = mem32[stack + frame.wrp]
									t0:32 &= 1
									if t0:32 == bt.Wrap.CLAMP then
										movi @t0:32, (1 << 28) | 2 | (2 << 3) | (2 << 6)
									else
										movi @t0:32, 1 << 28
									end
									if a3:32 >u 0 then
										t1:32 = a3:32
										t1:32 <<= 9
										t0:32 |= t1:32
										t1:32 = a3:32
										t1:32 >>= 1
										t1:32 <<= 16
										t0:32 |= t1:32
										t1:32 = a3:32
										t1:32 <<= 21
										t0:32 |= t1:32
									end
									mem32[a1 + 32] = t0:32
									// samp[1]: MIN_LOD=0 | MAX_LOD=(last_mip << 20) | PERF_MIP=((aniso+6)<<24)
									t0:32 = 0
									t1:32 = mem32[stack + frame.mips]
									if t1:32 >u 1 then
										t0:32 = mem32[stack + frame.last_mip]
										t0:32 <<= 20
									end
									if a3:32 >u 0 then
										t1:32 = a3:32
										t1:32 += 6
										t1:32 <<= 24
										t0:32 |= t1:32
									end
									mem32[a1 + 36] = t0:32
									// samp[2]: XY_MAG_FILTER[21:20] | XY_MIN_FILTER[23:22] | MIP_FILTER[27:26]
									t0:32 = a2:32
									t0:32 &= 1 // min_f
									t1:32 = t0:32             // mag_f = min_f unless MAG_OVERRIDE(bit7)
									a0:32 = a2:32
									a0:32 &= 128
									if a0:32 ~= 0 then
										t1:32 = a2:32
										t1:32 >>= 8
										t1:32 &= 1
									end
									if a3:32 >u 0 then
										t0:32 |= 2 // ANISO_POINT / ANISO_BILINEAR
										t1:32 |= 2
									end
									t0:32 <<= 22
									t1:32 <<= 20
									t0:32 |= t1:32
									t1:32 = mem32[stack + frame.mips]
									if t1:32 >u 1 then
										t1:32 = a2:32
										t1:32 >>= 2
										t1:32 &= 3
										if t1:32 == 3 then
											t1:32 = 2
										end
										t1:32 <<= 26
										t0:32 |= t1:32
									end
									mem32[a1 + 40] = t0:32
								elseif kind:32 == bt.BackendKind.CPU then
									// CpuTexDesc (48B): data_ptr, w, h, stride, fmt, flags, mip_levels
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
									// Map bt.Format -> CPU_TEX_FMT_* (0=RGBA8..7=RGBA8_SRGB, 8=BC1..17=ASTC_4X4_SRGB)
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
									elseif t0:32 == bt.Format.BC1 then
										t1:32 = 8
									elseif t0:32 == bt.Format.BC1_SRGB then
										t1:32 = 9
									elseif t0:32 == bt.Format.BC3 then
										t1:32 = 10
									elseif t0:32 == bt.Format.BC3_SRGB then
										t1:32 = 11
									elseif t0:32 == bt.Format.BC4 then
										t1:32 = 12
									elseif t0:32 == bt.Format.BC5 then
										t1:32 = 13
									elseif t0:32 == bt.Format.BC7 then
										t1:32 = 14
									elseif t0:32 == bt.Format.BC7_SRGB then
										t1:32 = 15
									elseif t0:32 == bt.Format.ASTC_4X4 then
										t1:32 = 16
									elseif t0:32 == bt.Format.ASTC_4X4_SRGB then
										t1:32 = 17
									end
									mem32[a1 + 20] = t1:32
									// flags: bit0=WRAP_CLAMP, bit1=MIN_NEAREST, bits[3:2]=MIP_FILTER, bits[6:4]=ANISO, bits[8:7]=MAG
									t0:32 = mem32[stack + frame.wrp]
									t0:32 &= 1
									t1:32 = mem32[stack + frame.flt]
									a2:32 = t1:32
									a2:32 &= 1
									if a2:32 == 0 then
										t0:32 |= 2
									end
									t1:32 &= 0x1fc // preserve MIP_FILTER[3:2] | ANISO[6:4] | MAG[8:7]
									t0:32 |= t1:32
									mem32[a1 + 24] = t0:32
									t0:32 = mem32[stack + frame.mips]
									mem32[a1 + 28] = t0:32
								elseif kind:32 == bt.BackendKind.ADRENO then
									// GfxTexDesc (32B): gpu_va, w, h, pitch, filter (full flags), wrap|(mips<<16), format
									t0 = mem64[a0 + bt.Texture.gpu_va]
									mem64[a1 + 0] = t0
									t0:32 = mem32[a0 + bt.Texture.width]
									mem32[a1 + 8] = t0:32
									t0:32 = mem32[a0 + bt.Texture.height]
									mem32[a1 + 12] = t0:32
									t0:32 = mem32[a0 + bt.Texture.pitch]
									mem32[a1 + 16] = t0:32
									t0:32 = mem32[stack + frame.flt]
									mem32[a1 + 20] = t0:32
									t0:32 = mem32[stack + frame.wrp]
									t0:32 &= 1
									t1:32 = mem32[stack + frame.mips]
									t1:32 <<= 16
									t0:32 |= t1:32
									mem32[a1 + 24] = t0:32
									t0:32 = mem32[a0 + bt.Texture.format]
									mem32[a1 + 28] = t0:32
								else
									// Portable 48B descriptor for Metal/Intel/NVIDIA/SIM/Custom:
									// +0 gpu_va, +8 cpu_va, +16 handle, +24 width, +28 height, +32 pitch, +36 format, +40 filter, +44 wrap|(mips<<16)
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
									t0:32 &= 1
									t1:32 = mem32[stack + frame.mips]
									t1:32 <<= 16
									t0:32 |= t1:32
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
