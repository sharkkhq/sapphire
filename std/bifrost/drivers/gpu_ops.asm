// std/bifrost/drivers/gpu_ops.asm — Layer 1: Universal 6-ABI Bridge Adapting Any `std/gpu/backend/*` (`GpuBackendOps`)
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Dependencies: std/bifrost/types.asm, std/bifrost/core.asm, std/gpu/types.asm, std/mem.asm.
// Adapts Intel (Gen8..Xe3 i915/xe), NVIDIA (SM30..SM89 Nouveau/RM), Qualcomm Adreno (A7xx DXG/Win32),
// Apple Silicon (Metal), and any future `std/gpu/backend/*` driver into Bifrost `DriverOps` with
// ZERO duplicated boilerplate, zero hidden globals, zero heap allocations, 0 bytes on import.

module_version 1, 0, 0

import "std/mem.hydro" as smem
import "std/gpu/types.asm" as gt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core

// Unimplemented slots use the standard Core status path.
alias draw_indirect = core.draw_indirect
alias dispatch_indirect = core.dispatch_indirect
alias submit_batch = core.submit_batch

BRIDGE_SHADER_SLAB_BYTES = 1024 * 1024

// Caller-provided target backend descriptor (160 bytes; passed via DeviceDesc.user_ctx)
struct BridgeCfg, layout=c
	kind: u32
	vendor_id: u32
	wave_size: u32
	dev_bytes: u32
	info_offset: u32
	poll_takes_dev: u32
	flags: u32
	max_mrts: u32
	gops: gt.GpuBackendOps
end
assert BridgeCfg.SIZE == 160
assert BridgeCfg.max_mrts == 28
assert BridgeCfg.gops == 32

// Caller-owned universal bridge state carved from DeviceDesc.mem (320 bytes + raw GpuDevice bytes)
struct BridgeState, layout=c
	res_tbl: bt.ResTable
	cfg: BridgeCfg
	shader_slab: gt.GpuSlab
	shader_arena: gt.GpuArena
	gpu_dev_ptr: u64
	pipes_ptr: u64
	pipe_cap: u32
	pipe_next: u32
	backend_id: u32
	_pad0: u32
end
assert BridgeState.SIZE == 320
assert BridgeState.cfg == 32
assert BridgeState.shader_slab == 192
assert BridgeState.gpu_dev_ptr == 288

// Typed indirect callback contracts for gt.GpuBackendOps
contract cb_gpu_1
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_net 0
	end

	contract cb_gpu_2
		callback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_net 0
		end

		contract cb_gpu_3
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_net 0
			end

			contract cb_gpu_4
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_net 0
				end

				// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

				// hydro: function get_ops(out_ops: *bt.DriverOps)
				contract get_ops
					inputs    abi.arg0
					clobbers  abi.t0, flags
					stack_max 0
					stack_net 0
				end

				// hydro: function open(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
				contract open
					inputs    abi.arg0, abi.arg1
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
					clobbers  abi.t0, abi.t1, flags
					stack_max 0
					stack_net 0
				end

				contract alloc_slab
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract free_slab
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract sync_host
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract new_buffer
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract free_buffer
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract new_compute
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract free_pipeline
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract begin
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract finish
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract bind
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract dispatch
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract barrier
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract _fill_u32
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract timestamp
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract submit
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract wait
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract poll
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				contract _cb_load
					inputs    abi.arg0, abi.arg1
					outputs   none
					clobbers  abi.t0, flags
					stack_max 0
					stack_net 0
				end

				contract _cb_store
					inputs    abi.arg0, abi.arg1
					outputs   none
					clobbers  abi.t0, flags
					stack_max 0
					stack_net 0
				end

				// ============================================================================
				// Implementation
				// ============================================================================

				region text, align=16

				_cb_load:
					do
						let cmd @ abi.arg0, cb @ abi.arg1, t0 @ abi.t0
						t0 = mem64[cmd + bt.Cmd.ib_gpu_va]
						mem64[cb + gt.GpuCmdBuf.ib_gpu_va] = t0
						t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
						mem64[cb + gt.GpuCmdBuf.ib_cpu_va] = t0
						t0 = mem64[cmd + bt.Cmd.ib_cap]
						mem64[cb + gt.GpuCmdBuf.ib_cap_bytes] = t0
						t0 = mem64[cmd + bt.Cmd.cursor]
						mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
						t0:32 = mem32[cmd + bt.Cmd.aux0]
						mem32[cb + gt.GpuCmdBuf.dispatch_count] = t0:32
						t0:32 = mem32[cmd + bt.Cmd.aux1]
						mem32[cb + gt.GpuCmdBuf.flags] = t0:32
						t0:32 = mem32[cmd + bt.Cmd.err]
						mem32[cb + gt.GpuCmdBuf.err] = t0:32
						t0 = 0
						mem32[cb + gt.GpuCmdBuf._pad0] = t0:32
						ret
					end

				_cb_store:
					do
						let cmd @ abi.arg0, cb @ abi.arg1, t0 @ abi.t0
						// Some encoders carve dispatch data from the tail of the packet buffer.
						t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
						mem64[cmd + bt.Cmd.ib_cap] = t0
						t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
						mem64[cmd + bt.Cmd.cursor] = t0
						t0:32 = mem32[cb + gt.GpuCmdBuf.dispatch_count]
						mem32[cmd + bt.Cmd.aux0] = t0:32
						t0:32 = mem32[cb + gt.GpuCmdBuf.flags]
						mem32[cmd + bt.Cmd.aux1] = t0:32
						t0:32 = mem32[cb + gt.GpuCmdBuf.err]
						mem32[cmd + bt.Cmd.err] = t0:32
						ret
					end

				get_ops:
					do
						let out @ abi.arg0, fn_p @ abi.t0
						if out == 0 then
							ret
						end
						addr.near @fn_p, open
						mem64[out + bt.DriverOps.open] = fn_p
						addr.near @fn_p, close
						mem64[out + bt.DriverOps.close] = fn_p
						addr.near @fn_p, caps
						mem64[out + bt.DriverOps.caps] = fn_p
						addr.near @fn_p, alloc_slab
						mem64[out + bt.DriverOps.alloc_slab] = fn_p
						addr.near @fn_p, free_slab
						mem64[out + bt.DriverOps.free_slab] = fn_p
						addr.near @fn_p, sync_host
						mem64[out + bt.DriverOps.sync_host] = fn_p
						addr.near @fn_p, new_buffer
						mem64[out + bt.DriverOps.new_buffer] = fn_p
						addr.near @fn_p, free_buffer
						mem64[out + bt.DriverOps.free_buffer] = fn_p
						addr.near @fn_p, new_compute
						mem64[out + bt.DriverOps.new_compute] = fn_p
						addr.near @fn_p, free_pipeline
						mem64[out + bt.DriverOps.free_pipeline] = fn_p
						addr.near @fn_p, begin
						mem64[out + bt.DriverOps.begin] = fn_p
						addr.near @fn_p, finish
						mem64[out + bt.DriverOps.finish] = fn_p
						addr.near @fn_p, bind
						mem64[out + bt.DriverOps.bind] = fn_p
						addr.near @fn_p, dispatch
						mem64[out + bt.DriverOps.dispatch] = fn_p
						addr.near @fn_p, barrier
						mem64[out + bt.DriverOps.barrier] = fn_p
						addr.near @fn_p, timestamp
						mem64[out + bt.DriverOps.timestamp] = fn_p
						addr.near @fn_p, submit
						mem64[out + bt.DriverOps.submit] = fn_p
						addr.near @fn_p, wait
						mem64[out + bt.DriverOps.wait] = fn_p
						addr.near @fn_p, poll
						mem64[out + bt.DriverOps.poll] = fn_p
						ret
					end

				open:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let dev @ abi.s0, desc @ abi.s1, st @ abi.s2, cur @ abi.s3, rcap @ abi.s4
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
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
							t0 = mem64[desc + bt.DeviceDesc.user_ctx]
							if t0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t0 = mem64[desc + bt.DeviceDesc.mem]
							t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
							if t0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							movi @r0, 8192
							if t1 <u r0 then
								r0 = bt.Status.OOM
								goto .done
							end
							st := t0
							a0 := st
							movi @a1, BridgeState.SIZE
							invoke core._zero

							// Copy caller's BridgeCfg
							a0 = st
							a0 += BridgeState.cfg
							a1 = mem64[desc + bt.DeviceDesc.user_ctx]
							a2 = BridgeCfg.SIZE
							invoke core._copy

							// Carve backend GpuDevice struct (64B aligned)
							cur = BridgeState.SIZE
							cur += 63
							cur &= -64
							t0:32 = mem32[st + BridgeState.cfg + BridgeCfg.dev_bytes]
							if t0:32 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t1 = st
							t1 += cur
							mem64[st + BridgeState.gpu_dev_ptr] = t1
							cur += t0
							cur += 63
							cur &= -64

							// Carve caller-sized ResTable
							rcap = 64
							t0:32 = mem32[desc + bt.DeviceDesc.max_buffers]
							if t0:32 >u 0 then
								rcap := t0
								t0:32 = mem32[desc + bt.DeviceDesc.max_pipelines]
								rcap += t0
								t0:32 = mem32[desc + bt.DeviceDesc.max_slabs]
								rcap += t0
							end
							t0 = rcap
							t0 <<= 6
							t1 = cur
							t1 += t0
							r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
							if t1 >=u r0 then
								r0 = bt.Status.OOM
								goto .done
							end
							a0 := st
							a1 = st
							a1 += cur
							a2 := rcap
							invoke core.table_init
							t0 = rcap
							t0 <<= 6
							cur += t0
							cur += 63
							cur &= -64

							// Carve GpuPipeline[32] (or max_pipelines)
							t0:32 = mem32[desc + bt.DeviceDesc.max_pipelines]
							if t0:32 == 0 then
								t0 = 32
							end
							movi @t1, gt.GpuPipeline.SIZE
							t1 *= t0
							r0 = cur
							r0 += t1
							t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
							if r0 >u t1 then
								r0 = bt.Status.OOM
								goto .done
							end
							t1 = st
							t1 += cur
							mem64[st + BridgeState.pipes_ptr] = t1
							mem32[st + BridgeState.pipe_cap] = t0:32
							mem64[dev + bt.Device.mem_used] = r0

							// Open underlying hardware device via gops.fn_dev_open(gpu_dev)
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_dev_open]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							a0 = mem64[st + BridgeState.gpu_dev_ptr]
							invoke_ind @t0 // advise:contract cb_gpu_1
							if r0 ~= 0 then
								r0 = bt.Status.NO_DEVICE
								goto .done
							end
							// Cache underlying backend_id from GpuDeviceInfo for GpuFence.backend_tag
							t0 = mem64[st + BridgeState.gpu_dev_ptr]
							t1:32 = mem32[st + BridgeState.cfg + BridgeCfg.info_offset]
							t0 += t1
							t0:32 = mem32[t0 + gt.GpuDeviceInfo.backend_id]
							mem32[st + BridgeState.backend_id] = t0:32

							// Allocate 1 MiB shader code slab + arena via gops.fn_slab_alloc
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_slab_alloc]
							if t0 ~= 0 then
								a0 = mem64[st + BridgeState.gpu_dev_ptr]
								movi @a1, BRIDGE_SHADER_SLAB_BYTES
								movi @a2, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_SHADER_CODE
								a3 = st
								a3 += BridgeState.shader_slab
								invoke_ind @t0 // advise:contract cb_gpu_4
								if r0 == 0 then
									t0 = mem64[st + BridgeState.shader_slab + gt.GpuSlab.gpu_va]
									mem64[st + BridgeState.shader_arena + gt.GpuArena.slab_gpu_va] = t0
									t0 = mem64[st + BridgeState.shader_slab + gt.GpuSlab.cpu_va]
									mem64[st + BridgeState.shader_arena + gt.GpuArena.slab_cpu_va] = t0
									t0 = mem64[st + BridgeState.shader_slab + gt.GpuSlab.size]
									mem64[st + BridgeState.shader_arena + gt.GpuArena.size] = t0
									t0 = 0
									mem64[st + BridgeState.shader_arena + gt.GpuArena.cursor] = t0
									mem64[st + BridgeState.shader_arena + gt.GpuArena.high_water] = t0
									t0:32 = mem32[st + BridgeState.shader_slab + gt.GpuSlab.flags]
									mem32[st + BridgeState.shader_arena + gt.GpuArena.flags] = t0:32
								end
							end

							mem64[dev + bt.Device.state] = st
							mem64[dev + bt.Device.mem] = st
							t0 = mem64[desc + bt.DeviceDesc.mem_bytes]
							mem64[dev + bt.Device.mem_bytes] = t0
							t0:32 = mem32[st + BridgeState.cfg + BridgeCfg.kind]
							mem32[dev + bt.Device.kind] = t0:32
							mem64[dev + bt.Device.res_table] = st
							t0:32 = mem32[st + BridgeState.res_tbl + bt.ResTable.cap]
							mem32[dev + bt.Device.res_cap] = t0:32
							t0 = 0
							mem32[dev + bt.Device.res_alive] = t0:32
							mem32[dev + bt.Device.lost] = t0:32
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				close:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let dev @ abi.s0, st @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							dev := a0
							st = mem64[dev + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.OK
								goto .done
							end
							t0 = mem64[st + BridgeState.shader_slab + gt.GpuSlab.size]
							if t0 ~= 0 then
								t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_slab_free]
								if t0 ~= 0 then
									a0 = mem64[st + BridgeState.gpu_dev_ptr]
									a1 = st
									a1 += BridgeState.shader_slab
									invoke_ind @t0 // advise:contract cb_gpu_2
								end
							end
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_dev_close]
							if t0 ~= 0 then
								a0 = mem64[st + BridgeState.gpu_dev_ptr]
								invoke_ind @t0 // advise:contract cb_gpu_1
							end
							t0 = 0
							mem64[dev + bt.Device.state] = t0
							mem64[dev + bt.Device.ops] = t0
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				caps:
					do
						let dev @ abi.arg0, out @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						if dev == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						if out == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						t1 = mem64[dev + bt.Device.state]
						if t1 == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						t0:32 = mem32[t1 + BridgeState.cfg + BridgeCfg.kind]
						mem32[out + bt.Caps.kind] = t0:32
						t0:32 = mem32[t1 + BridgeState.cfg + BridgeCfg.vendor_id]
						mem32[out + bt.Caps.vendor_id] = t0:32
						t0:32 = mem32[t1 + BridgeState.cfg + BridgeCfg.flags]
						mem32[out + bt.Caps.flags] = t0:32
						t0:32 = mem32[t1 + BridgeState.cfg + BridgeCfg.wave_size]
						mem32[out + bt.Caps.wave_size] = t0:32
						t0:32 = mem32[t1 + BridgeState.cfg + BridgeCfg.max_mrts]
						mem32[out + bt.Caps.max_mrts] = t0:32

						// Read GpuDeviceInfo from underlying GpuDevice + info_offset
						t0:32 = mem32[t1 + BridgeState.cfg + BridgeCfg.info_offset]
						t1 = mem64[t1 + BridgeState.gpu_dev_ptr]
						t1 += t0
						t0:32 = mem32[t1 + gt.GpuDeviceInfo.device_id]
						mem32[out + bt.Caps.device_id] = t0:32
						t0 = mem64[t1 + gt.GpuDeviceInfo.vram_bytes]
						mem64[out + bt.Caps.vram_bytes] = t0
						t0 = mem64[t1 + gt.GpuDeviceInfo.clock_freq_hz]
						mem64[out + bt.Caps.clock_hz] = t0
						t0:32 = mem32[t1 + gt.GpuDeviceInfo.max_wg_size]
						mem32[out + bt.Caps.max_wg_size] = t0:32
						t0:32 = mem32[t1 + gt.GpuDeviceInfo.min_buf_align]
						mem32[out + bt.Caps.min_buf_align] = t0:32
						t0:32 = mem32[t1 + gt.GpuDeviceInfo.shader_align]
						mem32[out + bt.Caps.shader_align] = t0:32
						t0 = 256
						mem32[out + bt.Caps.tex_pitch_align] = t0:32
						t0 = 256
						mem32[out + bt.Caps.max_push_bytes] = t0:32
						t0 = 16
						mem32[out + bt.Caps.max_anisotropy] = t0:32
						r0 = bt.Status.OK
						ret
					end

				alloc_slab:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let dev @ abi.s0, st @ abi.s1, bytes @ abi.s2, out @ abi.s3, mflags @ abi.s4
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gs: gt.GpuSlab), align 16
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
							dev := a0
							bytes := a1
							mflags:32 = a2:32
							out := a3
							st = mem64[dev + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_slab_alloc]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							a0 = mem64[st + BridgeState.gpu_dev_ptr]
							a1 := bytes
							// Translate bt.Mem flags accurately (preserve DEVICE_LOCAL when neither UPLOAD nor READBACK!)
							a2 = gt.GPU_MEM_STORAGE_BUF
							movi @t0:32, bt.Mem.UPLOAD | bt.Mem.READBACK | bt.Mem.CMD | bt.Mem.SHADER
							t1:32 = mflags:32
							t1:32 &= t0:32
							if t1:32 ~= 0 then
								a2 |= gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT
							else
								a2 |= gt.GPU_MEM_DEVICE_LOCAL
							end
							t0:32 = mem32[st + BridgeState.backend_id]
							if t0:32 == gt.GPU_BACKEND_ADRENO_DXG then
								t1:32 = mflags:32
								t1:32 &= bt.Mem.READBACK | bt.Mem.CMD | bt.Mem.SHADER | bt.Mem.EXPORT
								if t1:32 == bt.Mem.READBACK then
									a2 |= gt.GPU_MEM_READBACK
								end
							end
							t1:32 = mflags:32
							t1:32 &= bt.Mem.CMD
							if t1:32 ~= 0 then
								a2 |= gt.GPU_MEM_CMD_BUFFER
							end
							t1:32 = mflags:32
							t1:32 &= bt.Mem.SHADER
							if t1:32 ~= 0 then
								a2 |= gt.GPU_MEM_SHADER_CODE
							end
							t1:32 = mflags:32
							t1:32 &= bt.Mem.EXPORT
							if t1:32 ~= 0 then
								a2 |= gt.GPU_MEM_EXPORTABLE
							end
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_slab_alloc]
							addr_stack @a3, frame.gs
							invoke_ind @t0 // advise:contract cb_gpu_4
							if r0 ~= 0 then
								r0 = bt.Status.OOM
								goto .done
							end
							t0 = mem64[stack + frame.gs + gt.GpuSlab.gpu_va]
							mem64[out + bt.Slab.gpu_va] = t0
							t0 = mem64[stack + frame.gs + gt.GpuSlab.cpu_va]
							mem64[out + bt.Slab.cpu_va] = t0
							t0 = mem64[stack + frame.gs + gt.GpuSlab.size]
							mem64[out + bt.Slab.size] = t0
							t0:32 = mem32[stack + frame.gs + gt.GpuSlab.handle]
							mem32[out + bt.Slab.handle] = t0:32
							t0:32 = mem32[stack + frame.gs + gt.GpuSlab.resource]
							mem32[out + bt.Slab.aux] = t0:32
							mem32[out + bt.Slab.mem] = mflags:32
							t0:32 = mem32[st + BridgeState.cfg + BridgeCfg.kind]
							mem32[out + bt.Slab.tag] = t0:32
							mem64[out + bt.Slab.owner] = dev
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				free_slab:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let st @ abi.s0, slab @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, locals(gs: gt.GpuSlab), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							st = mem64[a0 + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							slab := a1
							t0 = mem64[slab + bt.Slab.size]
							if t0 == 0 then
								r0 = bt.Status.OK
								goto .done
							end
							t0 = mem64[slab + bt.Slab.gpu_va]
							mem64[stack + frame.gs + gt.GpuSlab.gpu_va] = t0
							t0 = mem64[slab + bt.Slab.cpu_va]
							mem64[stack + frame.gs + gt.GpuSlab.cpu_va] = t0
							t0 = mem64[slab + bt.Slab.size]
							mem64[stack + frame.gs + gt.GpuSlab.size] = t0
							t0:32 = mem32[slab + bt.Slab.handle]
							mem32[stack + frame.gs + gt.GpuSlab.handle] = t0:32
							t0:32 = mem32[slab + bt.Slab.aux]
							mem32[stack + frame.gs + gt.GpuSlab.resource] = t0:32
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_slab_free]
							if t0 ~= 0 then
								a0 = mem64[st + BridgeState.gpu_dev_ptr]
								addr_stack @a1, frame.gs
								invoke_ind @t0 // advise:contract cb_gpu_2
							end
							t0 = 0
							mem64[slab + bt.Slab.size] = t0
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				sync_host:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t0 = mem64[a0 + bt.Device.state]
							if t0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							a0 = mem64[t0 + BridgeState.gpu_dev_ptr]
							t0 = mem64[t0 + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_slab_sync_host]
							if t0 == 0 then
								r0 = bt.Status.OK
								goto .done
							end
							invoke_ind @t0 // advise:contract cb_gpu_4
							.done:
						end
						ret
					end

				new_buffer:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, slab_p @ abi.s4
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_slab: bt.Slab, h: bt.Handle), align 16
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
							desc := a1
							out := a2
							st = mem64[dev + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t0 = mem64[desc + bt.BufferDesc.size]
							if t0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							slab_p = mem64[desc + bt.BufferDesc.slab]
							if slab_p == 0 then
								a0 := dev
								a1 := t0
								a2:32 = mem32[desc + bt.BufferDesc.mem]
								addr_stack @a3, frame.tmp_slab
								invoke alloc_slab
								if r0 ~= bt.Status.OK then
									goto .done
								end
								addr_stack @slab_p, frame.tmp_slab
							end
							a0 := st
							a1 = bt.ResKind.BUFFER
							addr_stack @a2, frame.h
							invoke core.table_alloc
							if r0 ~= bt.Status.OK then
								goto .done
							end
							t0 = mem64[slab_p + bt.Slab.gpu_va]
							mem64[out + bt.Buffer.gpu_va] = t0
							t0 = mem64[slab_p + bt.Slab.cpu_va]
							mem64[out + bt.Buffer.cpu_va] = t0
							t0 = mem64[desc + bt.BufferDesc.size]
							mem64[out + bt.Buffer.size] = t0
							t1 = 0
							mem64[out + bt.Buffer.offset] = t1
							t0 = mem64[stack + frame.h]
							mem64[out + bt.Buffer.handle] = t0
							t0 = mem64[desc + bt.BufferDesc.init_data]
							t1 = mem64[desc + bt.BufferDesc.init_bytes]
							if t0 ~= 0 then
								if t1 >u 0 then
									a0 = mem64[out + bt.Buffer.cpu_va]
									a1 := t0
									a2 := t1
									invoke core._copy
								end
							end
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				free_buffer:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let st @ abi.s0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							st = mem64[a0 + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							a0 := st
							a1 = mem64[a1 + bt.Buffer.handle]
							a2 = bt.ResKind.BUFFER
							invoke core.table_free
							.done:
						end
						ret
					end

				new_compute:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, gp @ abi.s4
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sd: gt.GpuShaderDesc), align 16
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
							desc := a1
							out := a2
							st = mem64[dev + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t0:32 = mem32[desc + bt.ComputeDesc.flags]
							t0:32 &= bt.COMPUTE_FLAG_WAVE64
							if t0:32 ~= 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							t0:32 = mem32[st + BridgeState.pipe_next]
							t1:32 = mem32[st + BridgeState.pipe_cap]
							if t0:32 >=u t1:32 then
								r0 = bt.Status.OOM
								goto .done
							end
							movi @t1, gt.GpuPipeline.SIZE
							gp = t0
							gp *= t1
							t1 = mem64[st + BridgeState.pipes_ptr]
							gp += t1

							t0 = mem64[desc + bt.ComputeDesc.prog + bt.Program.code_ptr]
							mem64[stack + frame.sd + gt.GpuShaderDesc.code_ptr] = t0
							t0 = mem64[desc + bt.ComputeDesc.prog + bt.Program.code_bytes]
							mem64[stack + frame.sd + gt.GpuShaderDesc.code_bytes] = t0
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.instr_units]
							mem32[stack + frame.sd + gt.GpuShaderDesc.instr_units] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.full_regs]
							mem32[stack + frame.sd + gt.GpuShaderDesc.full_regs] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.const_vec4s]
							mem32[stack + frame.sd + gt.GpuShaderDesc.const_vec4s] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.buf_cbase]
							mem32[stack + frame.sd + gt.GpuShaderDesc.buf_cbase] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.user_cbase]
							mem32[stack + frame.sd + gt.GpuShaderDesc.user_cbase] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.branchstack]
							mem32[stack + frame.sd + gt.GpuShaderDesc.branchstack] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.local_x]
							mem32[stack + frame.sd + gt.GpuShaderDesc.local_x] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.local_y]
							mem32[stack + frame.sd + gt.GpuShaderDesc.local_y] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.local_z]
							mem32[stack + frame.sd + gt.GpuShaderDesc.local_z] = t0:32
							t0:32 = mem32[desc + bt.ComputeDesc.prog + bt.Program.num_bufs]
							mem32[stack + frame.sd + gt.GpuShaderDesc.num_bufs] = t0:32

							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_pipeline_create]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							a0 := gp
							addr_stack @a1, frame.sd
							a2 = st
							a2 += BridgeState.shader_arena
							invoke_ind @t0 // advise:contract cb_gpu_3
							if r0 ~= 0 then
								r0 = bt.Status.OOM
								goto .done
							end

							a0 := st
							a1 = bt.ResKind.PIPELINE
							a2 := out
							invoke core.table_alloc
							if r0 ~= bt.Status.OK then
								goto .done
							end
							a0 := st
							a1 = mem64[out]
							a2 = bt.ResKind.PIPELINE
							invoke core.table_get
							if r0 ~= 0 then
								mem64[r0 + bt.ResSlot.aux0] = gp
							end
							t0:32 = mem32[st + BridgeState.pipe_next]
							t0:32 += 1
							mem32[st + BridgeState.pipe_next] = t0:32
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				free_pipeline:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							a0 = mem64[a0 + bt.Device.state]
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							a2 = bt.ResKind.PIPELINE
							invoke core.table_free
							.done:
						end
						ret
					end

				begin:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let dev @ abi.s0, cmd @ abi.s1, ib @ abi.s2, st @ abi.s3
						let t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(cb: gt.GpuCmdBuf, gb: gt.GpuBuffer), align 16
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
							cmd := a1
							ib := a2
							st = mem64[dev + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t0 = mem64[ib + bt.Buffer.gpu_va]
							mem64[stack + frame.gb + gt.GpuBuffer.gpu_va] = t0
							t0 = mem64[ib + bt.Buffer.cpu_va]
							mem64[stack + frame.gb + gt.GpuBuffer.cpu_va] = t0
							t0 = mem64[ib + bt.Buffer.size]
							mem64[stack + frame.gb + gt.GpuBuffer.size] = t0
							t0 = 0
							mem64[stack + frame.gb + gt.GpuBuffer.offset] = t0
							mem64[stack + frame.gb + gt.GpuBuffer.flags] = t0
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_begin]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							addr_stack @a0, frame.cb
							addr_stack @a1, frame.gb
							invoke_ind @t0 // advise:contract cb_gpu_2
							if r0 ~= 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem64[cmd + bt.Cmd.dev] = dev
							t0 = mem64[dev + bt.Device.ops]
							mem64[cmd + bt.Cmd.ops] = t0
							t0 = mem64[ib + bt.Buffer.gpu_va]
							mem64[cmd + bt.Cmd.ib_gpu_va] = t0
							t0 = mem64[ib + bt.Buffer.cpu_va]
							mem64[cmd + bt.Cmd.ib_cpu_va] = t0
							t0 = mem64[ib + bt.Buffer.size]
							mem64[cmd + bt.Cmd.ib_cap] = t0
							t0 = 0
							mem64[cmd + bt.Cmd.cursor] = t0
							mem64[cmd + bt.Cmd.cur_pipe] = t0
							mem32[cmd + bt.Cmd.flags] = t0:32
							// Keep backend flags and dispatch count separate from Core's packet flags.
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_store
							t0 = bt.CmdState.RECORDING
							mem32[cmd + bt.Cmd.state] = t0:32
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				finish:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let cmd @ abi.s0, st @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, locals(cb: gt.GpuCmdBuf), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							cmd := a0
							t0 = mem64[cmd + bt.Cmd.dev]
							st = mem64[t0 + bt.Device.state]
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_load
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_end]
							if t0 ~= 0 then
								addr_stack @a0, frame.cb
								invoke_ind @t0 // advise:contract cb_gpu_1
								if r0 ~= 0 then
									r0 = bt.Status.OVERFLOW
									goto .done
								end
							end
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_store
							t0 = bt.CmdState.FINISHED
							mem32[cmd + bt.Cmd.state] = t0:32
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				bind:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
						if a0 == 0 then
							r0 = bt.Status.INVALID
							ret
						end
						mem64[a0 + bt.Cmd.cur_pipe] = a1
						r0 = bt.Status.OK
						ret
					end

				dispatch:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2, gp @ abi.s3
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(cb: gt.GpuCmdBuf, gd: gt.GpuDispatch), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							cmd := a0
							desc := a1
							t0 = mem64[cmd + bt.Cmd.dev]
							st = mem64[t0 + bt.Device.state]
							t0 = mem64[desc + bt.Dispatch.pipeline]
							if t0 ~= 0 then
								mem64[cmd + bt.Cmd.cur_pipe] = t0
							end
							a0 := st
							a1 = mem64[cmd + bt.Cmd.cur_pipe]
							a2 = bt.ResKind.PIPELINE
							invoke core.table_get
							if r0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							gp = mem64[r0 + bt.ResSlot.aux0]
							addr_stack @a0, frame.gd
							a1 = gt.GpuDispatch.SIZE
							invoke core._zero
							mem64[stack + frame.gd + gt.GpuDispatch.pipeline_ptr] = gp
							t0 = mem64[desc + bt.Dispatch.buf_va + 0]
							mem64[stack + frame.gd + gt.GpuDispatch.buf_va + 0] = t0
							t0 = mem64[desc + bt.Dispatch.buf_va + 8]
							mem64[stack + frame.gd + gt.GpuDispatch.buf_va + 8] = t0
							t0 = mem64[desc + bt.Dispatch.buf_va + 16]
							mem64[stack + frame.gd + gt.GpuDispatch.buf_va + 16] = t0
							t0 = mem64[desc + bt.Dispatch.buf_va + 24]
							mem64[stack + frame.gd + gt.GpuDispatch.buf_va + 24] = t0
							t0:32 = mem32[desc + bt.Dispatch.gx]
							mem32[stack + frame.gd + gt.GpuDispatch.grid_x] = t0:32
							t0:32 = mem32[desc + bt.Dispatch.gy]
							if t0:32 == 0 then
								t0 = 1
							end
							mem32[stack + frame.gd + gt.GpuDispatch.grid_y] = t0:32
							t0:32 = mem32[desc + bt.Dispatch.gz]
							if t0:32 == 0 then
								t0 = 1
							end
							mem32[stack + frame.gd + gt.GpuDispatch.grid_z] = t0:32
							t0:32 = mem32[desc + bt.Dispatch.flags]
							mem32[stack + frame.gd + gt.GpuDispatch.flags] = t0:32
							t0 = mem64[desc + bt.Dispatch.push_ptr]
							t1:32 = mem32[desc + bt.Dispatch.push_bytes]
							if t0 ~= 0 then
								if t1:32 >u 0 then
									if t1:32 >u 32 then
										t1 = 32
									end
									addr_stack @a0, frame.gd
									a0 += gt.GpuDispatch.uniforms
									a1 := t0
									a2 := t1
									invoke core._copy
									t1:32 = mem32[desc + bt.Dispatch.push_bytes]
									if t1:32 >u 32 then
										t1 = 32
									end
									t1:32 += 3
									t1:32 >>= 2
									mem32[stack + frame.gd + gt.GpuDispatch.num_uniforms] = t1:32
								end
							end
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_load
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_dispatch]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							addr_stack @a0, frame.cb
							addr_stack @a1, frame.gd
							invoke_ind @t0 // advise:contract cb_gpu_2
							if r0 ~= 0 then
								r0 = bt.Status.OVERFLOW
								goto .done
							end
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_store
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				barrier:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let cmd @ abi.s0, st @ abi.s1, mask @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cb: gt.GpuCmdBuf), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1:32 == 0 then
								r0 = bt.Status.OK
								goto .done
							end
							cmd := a0
							mask:32 = a1:32
							t0 = mem64[cmd + bt.Cmd.dev]
							st = mem64[t0 + bt.Device.state]
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_load
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_barrier]
							if t0 ~= 0 then
								// Translate bt.Barrier bits into minimal gt.GPU_BARRIER_* flags (keeps L2 hot!)
								a1 = 0
								movi @a0:32, bt.Barrier.COMPUTE | bt.Barrier.TO_COMPUTE
								t1:32 = mask:32
								t1:32 &= a0:32
								if t1:32 ~= 0 then
									a1 |= gt.GPU_BARRIER_COMPUTE_TO_COMPUTE
								end
								t1:32 = mask:32
								t1:32 &= bt.Barrier.TO_HOST
								if t1:32 ~= 0 then
									a1 |= gt.GPU_BARRIER_COMPUTE_TO_HOST
								end
								t1:32 = mask:32
								t1:32 &= bt.Barrier.TO_INDIRECT
								if t1:32 ~= 0 then
									a1 |= gt.GPU_BARRIER_COMPUTE_TO_INDIRECT
								end
								if a1 == 0 then
									a1 = gt.GPU_BARRIER_ALL
								end
								addr_stack @a0, frame.cb
								invoke_ind @t0 // advise:contract cb_gpu_2
								if r0 ~= 0 then
									r0 = bt.Status.OVERFLOW
									goto .done
								end
							end
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_store
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				// Record into a local cursor. A failed packet must not publish a partial fill.
				_fill_u32:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let cmd @ abi.s0, dst @ abi.s1, remaining @ abi.s2, value @ abi.s3, writer @ abi.s4
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: gt.GpuCmdBuf), align 16
							cmd := a0
							dst = mem64[a1 + bt.Copy.dst_va]
							remaining = mem64[a1 + bt.Copy.bytes]
							value:32 = mem32[a1 + bt.Copy.src_va]
							r0 = bt.Status.INVALID
							t0:32 = mem32[cmd + bt.Cmd.state]
							if t0:32 ~= bt.CmdState.RECORDING then
								goto .done
							end
							if remaining == 0 then
								r0 = bt.Status.OK
								goto .done
							end
							if dst == 0 then
								goto .done
							end
							t0 := dst
							t0 |= remaining
							t0 &= 3
							if t0 ~= 0 then
								goto .done
							end
							t1 := dst
							t1 += remaining
							if t1 <u dst then
								goto .done
							end
							t0 = mem64[cmd + bt.Cmd.dev]
							if t0 == 0 then
								goto .done
							end
							t0 = mem64[t0 + bt.Device.state]
							if t0 == 0 then
								goto .done
							end
							writer = mem64[t0 + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_write32]
							if writer == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_load
							while remaining ~= 0 do
								addr_stack @a0, frame.cb
								a1 := dst
								a2 := value
								invoke_ind @writer // advise:contract cb_gpu_3
								if r0 ~= 0 then
									r0 = bt.Status.OVERFLOW
									goto .done
								end
								dst += 4
								remaining -= 4
							end
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_store
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				timestamp:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let cmd @ abi.s0, dst @ abi.s1, st @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cb: gt.GpuCmdBuf), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							cmd := a0
							dst := a1
							t0 = mem64[cmd + bt.Cmd.dev]
							st = mem64[t0 + bt.Device.state]
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_load
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_cmd_timestamp]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							addr_stack @a0, frame.cb
							a1 := dst
							invoke_ind @t0 // advise:contract cb_gpu_2
							if r0 ~= 0 then
								r0 = bt.Status.OVERFLOW
								goto .done
							end
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_store
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				submit:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let st @ abi.s0, q @ abi.s1, cmd @ abi.s2, out @ abi.s3
						let t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(cb: gt.GpuCmdBuf, gf: gt.GpuFence), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a2 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a3 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							st = mem64[a0 + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							q:32 = a1:32
							cmd := a2
							out := a3
							a0 := cmd
							addr_stack @a1, frame.cb
							invoke _cb_load
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_submit]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							a0 = mem64[st + BridgeState.gpu_dev_ptr]
							addr_stack @a1, frame.cb
							addr_stack @a2, frame.gf
							invoke_ind @t0 // advise:contract cb_gpu_3
							if r0 ~= 0 then
								r0 = bt.Status.IO
								goto .done
							end
							t0 = mem64[stack + frame.gf + gt.GpuFence.value]
							mem64[out + bt.Fence.value] = t0
							t0 = mem64[stack + frame.gf + gt.GpuFence.fence_cpu_va]
							mem64[out + bt.Fence.cpu_va] = t0
							t0:32 = mem32[stack + frame.gf + gt.GpuFence.sync_obj]
							mem32[out + bt.Fence.sync_obj] = t0:32
							mem32[out + bt.Fence.queue] = q:32
							t0:32 = mem32[st + BridgeState.cfg + BridgeCfg.kind]
							mem32[out + bt.Fence.tag] = t0:32
							t0 = 0
							mem32[out + bt.Fence.status] = t0:32
							r0 = bt.Status.OK
							.done:
						end
						ret
					end

				wait:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let st @ abi.s0, tout @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, locals(gf: gt.GpuFence), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							st = mem64[a0 + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							tout := a2
							t0 = mem64[a1 + bt.Fence.value]
							mem64[stack + frame.gf + gt.GpuFence.value] = t0
							t0 = mem64[a1 + bt.Fence.cpu_va]
							mem64[stack + frame.gf + gt.GpuFence.fence_cpu_va] = t0
							t0:32 = mem32[a1 + bt.Fence.sync_obj]
							mem32[stack + frame.gf + gt.GpuFence.sync_obj] = t0:32
							t0:32 = mem32[st + BridgeState.backend_id]
							mem32[stack + frame.gf + gt.GpuFence.backend_tag] = t0:32
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_wait]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							a0 = mem64[st + BridgeState.gpu_dev_ptr]
							addr_stack @a1, frame.gf
							a2 := tout
							invoke_ind @t0 // advise:contract cb_gpu_3
							movi @t0, gt.GPU_ERR_TIMEOUT
							if r0 == t0 then
								r0 = bt.Status.TIMEOUT
							elseif r0 ~= 0 then
								r0 = bt.Status.IO
							end
							.done:
						end
						ret
					end

				poll:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let st @ abi.s0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, locals(gf: gt.GpuFence), align 16
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							if a1 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							st = mem64[a0 + bt.Device.state]
							if st == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							t0 = mem64[a1 + bt.Fence.value]
							mem64[stack + frame.gf + gt.GpuFence.value] = t0
							t0 = mem64[a1 + bt.Fence.cpu_va]
							mem64[stack + frame.gf + gt.GpuFence.fence_cpu_va] = t0
							t0:32 = mem32[a1 + bt.Fence.sync_obj]
							mem32[stack + frame.gf + gt.GpuFence.sync_obj] = t0:32
							t0:32 = mem32[st + BridgeState.backend_id]
							mem32[stack + frame.gf + gt.GpuFence.backend_tag] = t0:32
							t0 = mem64[st + BridgeState.cfg + BridgeCfg.gops + gt.GpuBackendOps.fn_poll]
							if t0 == 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							t1:32 = mem32[st + BridgeState.cfg + BridgeCfg.poll_takes_dev]
							if t1:32 ~= 0 then
								a0 = mem64[st + BridgeState.gpu_dev_ptr]
								addr_stack @a1, frame.gf
								invoke_ind @t0 // advise:contract cb_gpu_2
							else
								addr_stack @a0, frame.gf
								invoke_ind @t0 // advise:contract cb_gpu_1
							end
							// All GpuBackendOps.fn_poll backends return 1=ready, 0=pending, GPU_ERR_TIMEOUT=pending, <0=error
							movi @t0, gt.GPU_ERR_TIMEOUT
							if r0 == 1 then
								r0 = 1
							elseif r0 == 0 then
								r0 = 0
							elseif r0 == t0 then
								r0 = 0
							else
								r0 = bt.Status.IO
							end
							.done:
						end
						ret
					end

				end

				region core, exec, align=16
					emit_once smem.text
					emit_once text
				end
