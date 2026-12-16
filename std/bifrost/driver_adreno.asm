// std/bifrost/driver_adreno.asm — Layer 2: Raw Qualcomm Adreno A7xx Bifrost Driver (/dev/dxg & Win32 D3DKMT)
// Targets: `aapcs64` (WSL2 /dev/dxg) & `win64_a64` (Windows 11 ARM64 D3DKMT); clean 0-byte stub elsewhere.
// Compute + full bare-metal A7xx 3D Hardware Rasterization (`gfx.asm` pass-scoped `emit_draw_ex` + `emit_draw_fast` + `emit_end_pass`)!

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
	import "../gpu/adreno/gfx.asm" as agfx
	import "../gpu/dxg/rt.asm" as dxgrt
	import "../gpu/backend/adreno_dxg.asm" as be
elseif_abi win64_a64
	import "../gpu/mem.asm" as gmem
	import "../gpu/adreno/pm4.asm" as pm4
	import "../gpu/adreno/compute.asm" as adcs
	import "../gpu/adreno/cmd.asm" as acmd
	import "../gpu/adreno/gfx.asm" as agfx
	import "../gpu/backend/adreno_win32.asm" as be
end

// Adreno A7xx Graphics Pipeline Record (80 bytes; stored inside gt.GpuPipeline[128] slot)
struct AdrenoGfxPipe, layout=c
	vs_gpu_va:      u64 // +0
	fs_gpu_va:      u64 // +8
	vs_instrlen:    u32 // +16
	vs_full_regs:   u32 // +20
	vs_const_vec4s: u32 // +24
	fs_instrlen:    u32 // +28
	fs_full_regs:   u32 // +32
	fs_const_vec4s: u32 // +36
	vb_stride:      u32 // +40
	cull_mode:      u32 // +44
	num_varyings:   u32 // +48
	num_attrs:      u32 // +52
	color_fmt:      u32 // +56
	depth_fmt:      u32 // +60
	_pad0:          u64 // +64
	_pad1:          u64 // +72
end
assert AdrenoGfxPipe.SIZE == 80

// Active Render Pass State (128 bytes; carved at ops_p + 256 per device — 100% reentrant!)
struct AdrenoPassState, layout=c
	color_gpu_va:  u64 // +0
	color_cpu_va:  u64 // +8
	depth_gpu_va:  u64 // +16
	depth_cpu_va:  u64 // +24
	last_pipe:     u64 // +32
	consts_ptr:    u64 // +40
	color_pitch:   u32 // +48
	depth_pitch:   u32 // +52
	width:         u32 // +56
	height:        u32 // +60
	color_swap:    u32 // +64 (0=RGBA8, 1=BGRA8, -1=depth-only)
	has_color:     u32 // +68
	has_depth:     u32 // +72
	in_pass:       u32 // +76
	draw_count:    u32 // +80
	consts_bytes:  u32 // +84
	consts_stages: u32 // +88
	_pad0:         u32 // +92
	_pad1:         u64 // +96
	_pad2:         u64 // +104
	_pad3:         u64 // +112
	_pad4:         u64 // +120
end
assert AdrenoPassState.SIZE == 128

// Safe VAPOR fault-injection & recovery state (48 bytes; carved at ops_p + 384 per device)
// Never submits corrupt PM4 or invalid GPU VAs to hardware — zero desktop/WDDM TDR risk!
ADRENO_GFX_TAG = 0x47465831
FAULT_ALLOC    = 1 << 0
FAULT_TEXTURE  = 1 << 1
FAULT_GFX      = 1 << 2
FAULT_DRAW     = 1 << 3
FAULT_SUBMIT   = 1 << 4

struct AdrenoFaults, layout=c
	inject_mask:     u32 // +0  FAULT_* bitmask
	inject_err:      i32 // +4  Status error to return (0 -> default)
	crash_at_submit: u32 // +8  if nonzero: next submit latches Device.lost=1 in software (0 HW TDR!)
	faults_hit:      u32 // +12 total injected faults observed
	recover_count:   u32 // +16 total successful recover() calls
	_pad0:           u32 // +20
	_pad1:           u64 // +24
	_pad2:           u64 // +32
	_pad3:           u64 // +40
end
assert AdrenoFaults.SIZE == 48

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

// hydro: function faults_ptr(dev: *bt.Device): *AdrenoFaults
contract faults_ptr
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function recover(dev: *bt.Device): i32
contract recover
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function hw_exec_state(dev: *bt.Device): i32
contract hw_exec_state
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

if_arch aarch64
	if_abi darwin_a64
	else
		contract _adreno_new_texture
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract _adreno_free_texture
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract _adreno_new_gfx
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 384
			stack_net 0
		end

		contract _adreno_constants
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
			stack_net 0
		end

		contract _adreno_begin_pass
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 256
			stack_net 0
		end

		contract _adreno_vp_sc
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 32
			stack_net 0
		end

		contract _adreno_draw
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 896
			stack_net 0
		end

		contract _adreno_end_pass
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 256
			stack_net 0
		end

		contract _adreno_alloc_slab
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 384
			stack_net 0
		end

		contract _adreno_submit
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 768
			stack_net 0
		end
	end
end

region text, align=16

if_arch aarch64
	if_abi darwin_a64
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

		faults_ptr:
			do
				let r0 @ abi.ret0
				r0 = 0
				ret
			end

		recover:
			do
				let r0 @ abi.ret0
				r0 = bt.Status.UNSUPPORTED
				ret
			end

		hw_exec_state:
			do
				let r0 @ abi.ret0
				r0 = bt.Status.UNSUPPORTED
				ret
			end
	else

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
					if r0 <u 448 then
						r0 = bt.Status.OOM
						goto .done
					end
					ops_p := t0
					a0 := ops_p
					invoke br.get_ops
					// Wire hardened Adreno A7xx alloc/submit + native 3D Graphics verbs onto DriverOps!
					addr.near @t0, _adreno_alloc_slab
					mem64[ops_p + bt.DriverOps.alloc_slab] = t0
					addr.near @t0, _adreno_submit
					mem64[ops_p + bt.DriverOps.submit] = t0
					addr.near @t0, _adreno_new_texture
					mem64[ops_p + bt.DriverOps.new_texture] = t0
					addr.near @t0, _adreno_free_texture
					mem64[ops_p + bt.DriverOps.free_texture] = t0
					addr.near @t0, _adreno_new_gfx
					mem64[ops_p + bt.DriverOps.new_gfx] = t0
					addr.near @t0, _adreno_constants
					mem64[ops_p + bt.DriverOps.constants] = t0
					addr.near @t0, _adreno_begin_pass
					mem64[ops_p + bt.DriverOps.begin_pass] = t0
					addr.near @t0, _adreno_vp_sc
					mem64[ops_p + bt.DriverOps.viewport] = t0
					mem64[ops_p + bt.DriverOps.scissor] = t0
					addr.near @t0, _adreno_draw
					mem64[ops_p + bt.DriverOps.draw] = t0
					addr.near @t0, _adreno_end_pass
					mem64[ops_p + bt.DriverOps.end_pass] = t0
					// Zero 128B AdrenoPassState (ops_p+256) + 64B AdrenoFaults area (ops_p+384)
					a0 = ops_p
					a0 += 256
					a1 = 192
					invoke core._zero
					addr_stack @a0, frame.cfg
					invoke fill_cfg
					addr_stack @a0, frame.dcopy
					a1 := desc
					a2 = bt.DeviceDesc.SIZE
					invoke core._copy
					t0 = mem64[desc + bt.DeviceDesc.mem]
					t0 += 448
					addr_stack @a1, frame.dcopy
					mem64[a1 + bt.DeviceDesc.mem] = t0
					r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
					r0 -= 448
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

		// faults_ptr(dev: *bt.Device) -> *AdrenoFaults (0 if invalid or not Adreno)
		faults_ptr:
			do
				let dev @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
				if dev == 0 then
					r0 = 0
					ret
				end
				t0:32 = mem32[dev + bt.Device.kind]
				if t0:32 ~= bt.BackendKind.ADRENO then
					r0 = 0
					ret
				end
				r0 = mem64[dev + bt.Device.ops]
				if r0 == 0 then
					ret
				end
				r0 += 384
				ret
			end

		// hw_exec_state(dev: *bt.Device) -> real hardware WDDM execution_state (1=ACTIVE, !=1 TDR/reset, <0 error)
		hw_exec_state:
			do
				let a0 @ abi.arg0, st @ abi.t0, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					st = mem64[a0 + bt.Device.state]
					if st == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a0 = mem64[st + br.BridgeState.gpu_dev_ptr]
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					addr.near @st, be.exec_state
					invoke_ind @st // advise:contract br.cb_gpu_1
					.done:
				end
				ret
			end

		// recover(dev: *bt.Device) -> Status.OK (clears Device.lost & injected faults, resets pass state, verifies real HW ACTIVE!)
		recover:
			do
				let a0 @ abi.arg0, dev @ abi.s0, ops_p @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					dev := a0
					ops_p = mem64[dev + bt.Device.ops]
					if ops_p == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					// Verify underlying Adreno hardware context is healthy (ACTIVE == 1)
					a0 := dev
					invoke hw_exec_state
					if r0 ~= 1 then
						r0 = bt.Status.LOST
						goto .done
					end
					t0 = 0
					mem32[dev + bt.Device.lost] = t0:32
					// Reset active pass state & clear fault injection latches
					mem32[ops_p + 256 + AdrenoPassState.in_pass] = t0:32
					mem32[ops_p + 256 + AdrenoPassState.draw_count] = t0:32
					mem64[ops_p + 256 + AdrenoPassState.last_pipe] = t0
					mem32[ops_p + 384 + AdrenoFaults.inject_mask] = t0:32
					mem32[ops_p + 384 + AdrenoFaults.inject_err] = t0:32
					mem32[ops_p + 384 + AdrenoFaults.crash_at_submit] = t0:32
					t0:32 = mem32[ops_p + 384 + AdrenoFaults.recover_count]
					t0:32 += 1
					mem32[ops_p + 384 + AdrenoFaults.recover_count] = t0:32
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		// _adreno_alloc_slab(dev, bytes, mem, out_slab) -> Status (guards Device.lost & FAULT_ALLOC before /dev/dxg)
		_adreno_alloc_slab:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[a0 + bt.Device.lost]
					if t0:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					t0 = mem64[a0 + bt.Device.ops]
					if t0 ~= 0 then
						t1:32 = mem32[t0 + 384 + AdrenoFaults.inject_mask]
						t1:32 &= FAULT_ALLOC
						if t1:32 ~= 0 then
							t1:32 = mem32[t0 + 384 + AdrenoFaults.faults_hit]
							t1:32 += 1
							mem32[t0 + 384 + AdrenoFaults.faults_hit] = t1:32
							r0 = smem32[t0 + 384 + AdrenoFaults.inject_err]
							if r0 == 0 then
								r0 = bt.Status.OOM
							end
							goto .done
						end
					end
					invoke br.alloc_slab
					.done:
				end
				ret
			end

		// _adreno_submit(dev, queue, cmd, out_fence) -> Status
		// Guards Device.lost, unclosed render pass, crash_at_submit (safe software LOST latch!), & FAULT_SUBMIT!
		_adreno_submit:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a2 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[a0 + bt.Device.lost]
					if t0:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					t0 = mem64[a0 + bt.Device.ops]
					if t0 ~= 0 then
						// Reject submitting an unclosed render pass (prevents partial PM4 reaching hardware!)
						t1:32 = mem32[t0 + 256 + AdrenoPassState.in_pass]
						if t1:32 ~= 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						t1:32 = mem32[t0 + 384 + AdrenoFaults.crash_at_submit]
						if t1:32 ~= 0 then
							t1:32 = 0
							mem32[t0 + 384 + AdrenoFaults.crash_at_submit] = t1:32
							t1:32 = 1
							mem32[a0 + bt.Device.lost] = t1:32
							t1:32 = mem32[t0 + 384 + AdrenoFaults.faults_hit]
							t1:32 += 1
							mem32[t0 + 384 + AdrenoFaults.faults_hit] = t1:32
							r0 = bt.Status.LOST
							goto .done
						end
						t1:32 = mem32[t0 + 384 + AdrenoFaults.inject_mask]
						t1:32 &= FAULT_SUBMIT
						if t1:32 ~= 0 then
							t1:32 = mem32[t0 + 384 + AdrenoFaults.faults_hit]
							t1:32 += 1
							mem32[t0 + 384 + AdrenoFaults.faults_hit] = t1:32
							r0 = smem32[t0 + 384 + AdrenoFaults.inject_err]
							if r0 == 0 then
								r0 = bt.Status.TIMEOUT
							end
							goto .done
						end
					end
					invoke br.submit
					.done:
				end
				ret
			end

		// _adreno_new_texture(dev, desc, out_tex) -> Status
		// Supports RGBA8/BGRA8 (64B-aligned linear pitch) and D32F (TILE6_3: 256B-aligned pitch, 16-aligned height, 4096B base).
		_adreno_new_texture:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, pitch @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sl: bt.Slab, h: bt.Handle, bytes: u64, owned: u32, fmt: u32), align 16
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
					t0:32 = mem32[dev + bt.Device.lost]
					if t0:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					t0 = mem64[dev + bt.Device.ops]
					if t0 ~= 0 then
						t1:32 = mem32[t0 + 384 + AdrenoFaults.inject_mask]
						t1:32 &= FAULT_TEXTURE
						if t1:32 ~= 0 then
							t1:32 = mem32[t0 + 384 + AdrenoFaults.faults_hit]
							t1:32 += 1
							mem32[t0 + 384 + AdrenoFaults.faults_hit] = t1:32
							r0 = smem32[t0 + 384 + AdrenoFaults.inject_err]
							if r0 == 0 then
								r0 = bt.Status.OOM
							end
							goto .done
						end
					end
					st = mem64[dev + bt.Device.state]
					if st == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[desc + bt.TextureDesc.width]
					t1:32 = mem32[desc + bt.TextureDesc.height]
					if t0:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if t1:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					movi @a0:32, 16384
					if t0:32 >u a0:32 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if t1:32 >u a0:32 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a0:32 = mem32[desc + bt.TextureDesc.format]
					mem32[stack + frame.fmt] = a0:32
					invoke core.format_bpp
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[desc + bt.TextureDesc.width]
					t1:32 = mem32[stack + frame.fmt]
					if t1:32 == bt.Format.D32F then
						// TILE6_3 macrotiled Z32_FLOAT: pitch = align_up(w, 64) * 4, height = align_up(h, 16)
						pitch:32 = t0:32
						pitch:32 += 63
						pitch:32 &= 0xffffffc0
						pitch:32 <<= 2
						t1:32 = mem32[desc + bt.TextureDesc.height]
						t1:32 += 15
						t1:32 &= 0xfffffff0
					else
						pitch = t0
						pitch *= r0
						pitch += 63
						pitch &= -64
						t1:32 = mem32[desc + bt.TextureDesc.height]
					end
					t0 = pitch
					t0 *= t1
					mem64[stack + frame.bytes] = t0

					// Use caller-supplied slab if provided (e.g. swapchain), else allocate GPU slab!
					t0 = mem64[desc + bt.TextureDesc.slab]
					if t0 ~= 0 then
						a0 = mem64[t0 + bt.Slab.gpu_va]
						mem64[stack + frame.sl + bt.Slab.gpu_va] = a0
						a0 = mem64[t0 + bt.Slab.cpu_va]
						mem64[stack + frame.sl + bt.Slab.cpu_va] = a0
						a0 = mem64[stack + frame.bytes]
						mem64[stack + frame.sl + bt.Slab.size] = a0
						t1:32 = 0
						mem32[stack + frame.sl + bt.Slab.handle] = t1:32
						mem32[stack + frame.owned] = t1:32
					else
						a0 := dev
						a1 = mem64[stack + frame.bytes]
						a2:32 = mem32[desc + bt.TextureDesc.mem]
						a2:32 |= bt.Mem.UPLOAD | bt.Mem.READBACK
						addr_stack @a3, frame.sl
						invoke core.alloc_slab
						if r0 ~= bt.Status.OK then
							goto .done
						end
						t1:32 = 1
						mem32[stack + frame.owned] = t1:32
					end

					a0 := st
					a1 = bt.ResKind.TEXTURE
					addr_stack @a2, frame.h
					invoke core.table_alloc
					if r0 ~= bt.Status.OK then
						t1:32 = mem32[stack + frame.owned]
						if t1:32 ~= 0 then
							a0 := dev
							addr_stack @a1, frame.sl
							invoke core.free_slab
						end
						r0 = bt.Status.OOM
						goto .done
					end
					a0 := st
					a1 = mem64[stack + frame.h]
					a2 = bt.ResKind.TEXTURE
					invoke core.table_get
					if r0 == 0 then
						r0 = bt.Status.IO
						goto .done
					end
					t0 = mem64[stack + frame.sl + bt.Slab.gpu_va]
					mem64[r0 + bt.ResSlot.va] = t0
					t0 = mem64[stack + frame.sl + bt.Slab.cpu_va]
					mem64[r0 + bt.ResSlot.cpu_va] = t0
					t0 = mem64[stack + frame.sl + bt.Slab.size]
					mem64[r0 + bt.ResSlot.size] = t0
					// aux0 = width[15:0] | height[31:16] | pitch[63:32]
					t0:32 = mem32[desc + bt.TextureDesc.width]
					t1:32 = mem32[desc + bt.TextureDesc.height]
					t1 <<= 16
					t0 |= t1
					t1 = pitch
					t1 <<= 32
					t0 |= t1
					mem64[r0 + bt.ResSlot.aux0] = t0
					// aux1 = fmt[7:0] | (owned << 8) | (slab_handle[31:0] << 32)
					t0:32 = mem32[stack + frame.fmt]
					t1:32 = mem32[stack + frame.owned]
					t1:32 <<= 8
					t0:32 |= t1:32
					t1:32 = mem32[stack + frame.sl + bt.Slab.handle]
					t1 <<= 32
					t0 |= t1
					mem64[r0 + bt.ResSlot.aux1] = t0

					// Populate out_tex
					a0 := out
					a1 = bt.Texture.SIZE
					invoke core._zero
					t0 = mem64[stack + frame.h]
					mem64[out + bt.Texture.handle] = t0
					t0 = mem64[stack + frame.sl + bt.Slab.gpu_va]
					mem64[out + bt.Texture.gpu_va] = t0
					t0 = mem64[stack + frame.sl + bt.Slab.cpu_va]
					mem64[out + bt.Texture.cpu_va] = t0
					t0:32 = mem32[desc + bt.TextureDesc.width]
					mem32[out + bt.Texture.width] = t0:32
					t0:32 = mem32[desc + bt.TextureDesc.height]
					mem32[out + bt.Texture.height] = t0:32
					mem32[out + bt.Texture.pitch] = pitch:32
					t0:32 = mem32[stack + frame.fmt]
					mem32[out + bt.Texture.format] = t0:32
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		_adreno_free_texture:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let dev @ abi.s0, tex @ abi.s1, st @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sl: bt.Slab), align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					dev := a0
					tex := a1
					st = mem64[dev + bt.Device.state]
					if st == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a0 := st
					a1 = mem64[tex + bt.Texture.handle]
					a2 = bt.ResKind.TEXTURE
					invoke core.table_get
					if r0 == 0 then
						r0 = bt.Status.OK
						goto .done
					end
					t0 = mem64[r0 + bt.ResSlot.aux1]
					t1 = t0
					t1 &= 0x100
					if t1 ~= 0 then
						// Driver-owned GPU slab -> free cleanly!
						a1 := r0
						t1 = mem64[a1 + bt.ResSlot.va]
						mem64[stack + frame.sl + bt.Slab.gpu_va] = t1
						t1 = mem64[a1 + bt.ResSlot.cpu_va]
						mem64[stack + frame.sl + bt.Slab.cpu_va] = t1
						t1 = mem64[a1 + bt.ResSlot.size]
						mem64[stack + frame.sl + bt.Slab.size] = t1
						t0 >>= 32
						mem32[stack + frame.sl + bt.Slab.handle] = t0:32
						t1:32 = 0
						mem32[stack + frame.sl + bt.Slab.aux] = t1:32
						a0 := dev
						addr_stack @a1, frame.sl
						invoke core.free_slab
					end
					a0 := st
					a1 = mem64[tex + bt.Texture.handle]
					a2 = bt.ResKind.TEXTURE
					invoke core.table_free
					t0 = 0
					mem64[tex + bt.Texture.handle] = t0
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		// _adreno_new_gfx(dev, desc, out_handle) -> Status
		// Uploads VS + FS A7xx IR3 binaries into BridgeState.shader_arena (128B aligned) and stores AdrenoGfxPipe.
		_adreno_new_gfx:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
				let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, gp @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vbuf: gt.GpuBuffer, fbuf: gt.GpuBuffer, h: bt.Handle), align 16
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
					t0:32 = mem32[st + br.BridgeState.pipe_next]
					t1:32 = mem32[st + br.BridgeState.pipe_cap]
					if t0:32 >=u t1:32 then
						r0 = bt.Status.OOM
						goto .done
					end
					movi @t1, gt.GpuPipeline.SIZE
					gp = t0
					gp *= t1
					t1 = mem64[st + br.BridgeState.pipes_ptr]
					gp += t1

					// Upload VS IR3 code (128B aligned; validate code_ptr, 128B alignment, full_regs <= 48, Device.lost, FAULT_GFX)
					t0:32 = mem32[dev + bt.Device.lost]
					if t0:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					t0 = mem64[dev + bt.Device.ops]
					if t0 ~= 0 then
						t1:32 = mem32[t0 + 384 + AdrenoFaults.inject_mask]
						t1:32 &= FAULT_GFX
						if t1:32 ~= 0 then
							t1:32 = mem32[t0 + 384 + AdrenoFaults.faults_hit]
							t1:32 += 1
							mem32[t0 + 384 + AdrenoFaults.faults_hit] = t1:32
							r0 = smem32[t0 + 384 + AdrenoFaults.inject_err]
							if r0 == 0 then
								r0 = bt.Status.OOM
							end
							goto .done
						end
					end
					t0 = mem64[desc + bt.GfxDesc.vs + bt.Program.code_ptr]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[desc + bt.GfxDesc.fs + bt.Program.code_ptr]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[desc + bt.GfxDesc.vs + bt.Program.full_regs]
					if t0:32 >u 48 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[desc + bt.GfxDesc.fs + bt.Program.full_regs]
					if t0:32 >u 48 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a0 = st
					a0 += br.BridgeState.shader_arena
					a1 = mem64[desc + bt.GfxDesc.vs + bt.Program.code_bytes]
					if a1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = a1
					t0 &= 127
					if t0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a2 = 128
					a3 = gt.GPU_MEM_SHADER_CODE
					addr_stack @a4, frame.vbuf
					invoke gmem.arena_alloc
					if r0 ~= 0 then
						r0 = bt.Status.OOM
						goto .done
					end
					a0 = mem64[stack + frame.vbuf + gt.GpuBuffer.cpu_va]
					a1 = mem64[desc + bt.GfxDesc.vs + bt.Program.code_ptr]
					a2 = mem64[desc + bt.GfxDesc.vs + bt.Program.code_bytes]
					invoke core._copy

					// Upload FS IR3 code (128B aligned)
					a0 = st
					a0 += br.BridgeState.shader_arena
					a1 = mem64[desc + bt.GfxDesc.fs + bt.Program.code_bytes]
					if a1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a2 = 128
					a3 = gt.GPU_MEM_SHADER_CODE
					addr_stack @a4, frame.fbuf
					invoke gmem.arena_alloc
					if r0 ~= 0 then
						r0 = bt.Status.OOM
						goto .done
					end
					a0 = mem64[stack + frame.fbuf + gt.GpuBuffer.cpu_va]
					a1 = mem64[desc + bt.GfxDesc.fs + bt.Program.code_ptr]
					a2 = mem64[desc + bt.GfxDesc.fs + bt.Program.code_bytes]
					invoke core._copy

					// Populate AdrenoGfxPipe inside gp[0..79]
					t0 = mem64[stack + frame.vbuf + gt.GpuBuffer.gpu_va]
					mem64[gp + AdrenoGfxPipe.vs_gpu_va] = t0
					t0 = mem64[stack + frame.fbuf + gt.GpuBuffer.gpu_va]
					mem64[gp + AdrenoGfxPipe.fs_gpu_va] = t0
					t0:32 = mem32[desc + bt.GfxDesc.vs + bt.Program.instr_units]
					if t0:32 == 0 then
						t0 = mem64[desc + bt.GfxDesc.vs + bt.Program.code_bytes]
						t0 >>= 7
					end
					mem32[gp + AdrenoGfxPipe.vs_instrlen] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.vs + bt.Program.full_regs]
					t1:32 = mem32[desc + bt.GfxDesc.vs + bt.Program.branchstack]
					t1:32 <<= 16
					t0:32 |= t1:32
					mem32[gp + AdrenoGfxPipe.vs_full_regs] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.vs + bt.Program.const_vec4s]
					mem32[gp + AdrenoGfxPipe.vs_const_vec4s] = t0:32

					t0:32 = mem32[desc + bt.GfxDesc.fs + bt.Program.instr_units]
					if t0:32 == 0 then
						t0 = mem64[desc + bt.GfxDesc.fs + bt.Program.code_bytes]
						t0 >>= 7
					end
					mem32[gp + AdrenoGfxPipe.fs_instrlen] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.fs + bt.Program.full_regs]
					t1:32 = mem32[desc + bt.GfxDesc.fs + bt.Program.branchstack]
					t1:32 <<= 16
					t0:32 |= t1:32
					mem32[gp + AdrenoGfxPipe.fs_full_regs] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.fs + bt.Program.const_vec4s]
					mem32[gp + AdrenoGfxPipe.fs_const_vec4s] = t0:32

					t0:32 = mem32[desc + bt.GfxDesc.vb_stride]
					if t0:32 == 0 then
						t0 = 32
					end
					mem32[gp + AdrenoGfxPipe.vb_stride] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.cull]
					if t0:32 >u 2 then
						t0 = 0
					end
					mem32[gp + AdrenoGfxPipe.cull_mode] = t0:32
					t0 = 4
					t1:32 = mem32[gp + AdrenoGfxPipe.vb_stride]
					if t1:32 >=u 48 then
						t0 = 8
					end
					mem32[gp + AdrenoGfxPipe.num_varyings] = t0:32
					t0 = 2
					if t1:32 >=u 48 then
						t0 = 3
					end
					mem32[gp + AdrenoGfxPipe.num_attrs] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 0]
					mem32[gp + AdrenoGfxPipe.color_fmt] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
					mem32[gp + AdrenoGfxPipe.depth_fmt] = t0:32

					// Register handle in ResTable
					a0 := st
					a1 = bt.ResKind.PIPELINE
					addr_stack @a2, frame.h
					invoke core.table_alloc
					if r0 ~= bt.Status.OK then
						goto .done
					end
					a0 := st
					a1 = mem64[stack + frame.h]
					a2 = bt.ResKind.PIPELINE
					invoke core.table_get
					if r0 == 0 then
						r0 = bt.Status.IO
						goto .done
					end
					mem64[r0 + bt.ResSlot.aux0] = gp
					movi @t0, ADRENO_GFX_TAG
					mem64[r0 + bt.ResSlot.aux1] = t0
					t0:32 = mem32[st + br.BridgeState.pipe_next]
					t0:32 += 1
					mem32[st + br.BridgeState.pipe_next] = t0:32
					t0 = mem64[stack + frame.h]
					mem64[out] = t0
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		_adreno_constants:
			do
				let cmd @ abi.arg0, stages @ abi.arg1, data @ abi.arg2, bytes @ abi.arg3
				let t0 @ abi.t0, r0 @ abi.ret0
				if cmd == 0 then
					r0 = bt.Status.INVALID
					ret
				end
				t0 = mem64[cmd + bt.Cmd.ops]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					ret
				end
				t0 += 256
				mem64[t0 + AdrenoPassState.consts_ptr] = data
				mem32[t0 + AdrenoPassState.consts_bytes] = bytes:32
				mem32[t0 + AdrenoPassState.consts_stages] = stages:32
				r0 = bt.Status.OK
				ret
			end

		_adreno_vp_sc:
			do
				let r0 @ abi.ret0
				r0 = bt.Status.OK
				ret
			end

		// _adreno_begin_pass(cmd, pass) -> Status
		_adreno_begin_pass:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let cmd @ abi.s0, pass @ abi.s1, st @ abi.s2, ps @ abi.s3, sl @ abi.s4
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
					cmd := a0
					pass := a1
					t0 = mem64[cmd + bt.Cmd.dev]
					t1:32 = mem32[t0 + bt.Device.lost]
					if t1:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					st = mem64[t0 + bt.Device.state]
					ps = mem64[cmd + bt.Cmd.ops]
					ps += 256
					// Reject nested begin_pass & empty/invalid attachment counts
					t0:32 = mem32[ps + AdrenoPassState.in_pass]
					if t0:32 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[pass + bt.Pass.color_count]
					if t0:32 >u 4 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if t0:32 == 0 then
						t1 = mem64[pass + bt.Pass.depth_tex]
						if t1 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
					end
					// Reset pass state (preserving constants)
					t0 = 0
					mem64[ps + AdrenoPassState.color_gpu_va] = t0
					mem64[ps + AdrenoPassState.color_cpu_va] = t0
					mem64[ps + AdrenoPassState.depth_gpu_va] = t0
					mem64[ps + AdrenoPassState.depth_cpu_va] = t0
					mem64[ps + AdrenoPassState.last_pipe] = t0
					mem32[ps + AdrenoPassState.has_color] = t0:32
					mem32[ps + AdrenoPassState.has_depth] = t0:32
					mem32[ps + AdrenoPassState.draw_count] = t0:32
					t0 = -1
					mem32[ps + AdrenoPassState.color_swap] = t0:32

					// Resolve optional color attachment 0
					t0:32 = mem32[pass + bt.Pass.color_count]
					if t0:32 ~= 0 then
						a0 := st
						a1 = mem64[pass + bt.Pass.color + bt.Attach.tex]
						a2 = bt.ResKind.TEXTURE
						invoke core.table_get
						if r0 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						sl := r0
						t0 = mem64[sl + bt.ResSlot.va]
						mem64[ps + AdrenoPassState.color_gpu_va] = t0
						t0 = mem64[sl + bt.ResSlot.cpu_va]
						mem64[ps + AdrenoPassState.color_cpu_va] = t0
						t0 = mem64[sl + bt.ResSlot.aux0]
						t1:32 = t0:32
						t1:32 &= 0xffff
						mem32[ps + AdrenoPassState.width] = t1:32
						t1:32 = t0:32
						t1:32 >>= 16
						mem32[ps + AdrenoPassState.height] = t1:32
						t0 >>= 32
						mem32[ps + AdrenoPassState.color_pitch] = t0:32
						t0 = mem64[sl + bt.ResSlot.aux1]
						t0:32 &= 0xff
						t1 = 0
						if t0:32 == bt.Format.BGRA8 then
							t1 = 1
						end
						mem32[ps + AdrenoPassState.color_swap] = t1:32
						t1 = 1
						mem32[ps + AdrenoPassState.has_color] = t1:32

						// Clear color attachment if LOAD_CLEAR and CPU-mapped
						t0:32 = mem32[pass + bt.Pass.color + bt.Attach.load]
						if t0:32 == bt.LOAD_CLEAR then
							a0 = mem64[sl + bt.ResSlot.cpu_va]
							if a0 ~= 0 then
								a1 = mem64[sl + bt.ResSlot.size]
								invoke core._zero
							end
						end
					end

					// Resolve optional depth attachment
					a1 = mem64[pass + bt.Pass.depth_tex]
					if a1 ~= 0 then
						a0 := st
						a2 = bt.ResKind.TEXTURE
						invoke core.table_get
						if r0 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						sl := r0
						t0 = mem64[sl + bt.ResSlot.va]
						mem64[ps + AdrenoPassState.depth_gpu_va] = t0
						t0 = mem64[sl + bt.ResSlot.cpu_va]
						mem64[ps + AdrenoPassState.depth_cpu_va] = t0
						t0 = mem64[sl + bt.ResSlot.aux0]
						t1:32 = mem32[ps + AdrenoPassState.has_color]
						if t1:32 == 0 then
							t1:32 = t0:32
							t1:32 &= 0xffff
							mem32[ps + AdrenoPassState.width] = t1:32
							t1:32 = t0:32
							t1:32 >>= 16
							mem32[ps + AdrenoPassState.height] = t1:32
						end
						t0 >>= 32
						mem32[ps + AdrenoPassState.depth_pitch] = t0:32
						t1 = 1
						mem32[ps + AdrenoPassState.has_depth] = t1:32

						// Clear depth attachment to 1.0f (0x3f800000) if LOAD_CLEAR and CPU-mapped
						t0:32 = mem32[pass + bt.Pass.depth_load]
						if t0:32 == bt.LOAD_CLEAR then
							a0 = mem64[sl + bt.ResSlot.cpu_va]
							if a0 ~= 0 then
								a1 = mem64[sl + bt.ResSlot.size]
								a1 += a0
								movi @t0, 0x3f8000003f800000
								while a0 <u a1 do
									mem64[a0] = t0
									a0 += 8
								end
							end
						end
					end

					t0 = 1
					mem32[ps + AdrenoPassState.in_pass] = t0:32
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		// _adreno_draw(cmd, dr) -> Status
		// Fast pass-scoped dispatch:
		//   draw 0             -> gfx.emit_draw_ex (GFX_FLAG_NO_FLUSH: sets up pass once, NO post-flush!)
		//   same pipeline 1..N -> gfx.emit_draw_fast (~16..36 dwords, ZERO WFIs, ZERO flushes!)
		//   pipeline switch    -> gfx.emit_draw_ex (GFX_FLAG_NO_FLUSH | GFX_FLAG_NO_PRE)
		_adreno_draw:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let cmd @ abi.s0, dr @ abi.s1, ps @ abi.s2, gp @ abi.s3, st @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: pm4.Pm4Stream, gd: agfx.GfxDrawDesc, ext: agfx.GfxDrawExt), align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					cmd := a0
					dr := a1
					ps = mem64[cmd + bt.Cmd.ops]
					t0 = mem64[cmd + bt.Cmd.dev]
					t1:32 = mem32[t0 + bt.Device.lost]
					if t1:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					t1:32 = mem32[ps + 384 + AdrenoFaults.inject_mask]
					t1:32 &= FAULT_DRAW
					if t1:32 ~= 0 then
						t1:32 = mem32[ps + 384 + AdrenoFaults.faults_hit]
						t1:32 += 1
						mem32[ps + 384 + AdrenoFaults.faults_hit] = t1:32
						r0 = smem32[ps + 384 + AdrenoFaults.inject_err]
						if r0 == 0 then
							r0 = bt.Status.TIMEOUT
						end
						goto .done
					end
					ps += 256
					t0:32 = mem32[ps + AdrenoPassState.in_pass]
					if t0:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[dr + bt.Draw.vb_va]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[dr + bt.Draw.count]
					if t0:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[cmd + bt.Cmd.dev]
					st = mem64[t0 + bt.Device.state]
					t0 = mem64[dr + bt.Draw.pipeline]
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
					// Verify handle is a GFX pipeline (reject compute pipeline type confusion!)
					t0 = mem64[r0 + bt.ResSlot.aux1]
					movi @t1, ADRENO_GFX_TAG
					if t0 ~= t1 then
						r0 = bt.Status.INVALID
						goto .done
					end
					gp = mem64[r0 + bt.ResSlot.aux0]

					// Init Pm4Stream from cmd IB cursor
					t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
					mem64[stack + frame.stream + pm4.Pm4Stream.base] = t0
					t0 = mem64[cmd + bt.Cmd.cursor]
					t0 >>= 2
					mem64[stack + frame.stream + pm4.Pm4Stream.dwords] = t0
					t0 = mem64[cmd + bt.Cmd.ib_cap]
					t0 >>= 2
					mem64[stack + frame.stream + pm4.Pm4Stream.cap] = t0

					// Populate GfxDrawDesc (128B)
					addr_stack @a0, frame.gd
					a1 = agfx.GfxDrawDesc.SIZE
					invoke core._zero
					t0 = mem64[ps + AdrenoPassState.color_gpu_va]
					mem64[stack + frame.gd + agfx.GfxDrawDesc.color_gpu_va] = t0
					t0:32 = mem32[ps + AdrenoPassState.color_pitch]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.color_pitch] = t0:32
					t0:32 = mem32[ps + AdrenoPassState.width]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.width] = t0:32
					t0:32 = mem32[ps + AdrenoPassState.height]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.height] = t0:32
					t0 = mem64[ps + AdrenoPassState.depth_gpu_va]
					mem64[stack + frame.gd + agfx.GfxDrawDesc.depth_gpu_va] = t0
					t0:32 = mem32[ps + AdrenoPassState.depth_pitch]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.depth_pitch] = t0:32

					t0 = mem64[gp + AdrenoGfxPipe.vs_gpu_va]
					mem64[stack + frame.gd + agfx.GfxDrawDesc.vs_gpu_va] = t0
					t0:32 = mem32[gp + AdrenoGfxPipe.vs_instrlen]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.vs_instrlen] = t0:32
					t0:32 = mem32[gp + AdrenoGfxPipe.vs_full_regs]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.vs_full_regs] = t0:32
					t0:32 = mem32[gp + AdrenoGfxPipe.vs_const_vec4s]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.vs_const_vec4s] = t0:32

					t0 = mem64[gp + AdrenoGfxPipe.fs_gpu_va]
					mem64[stack + frame.gd + agfx.GfxDrawDesc.fs_gpu_va] = t0
					t0:32 = mem32[gp + AdrenoGfxPipe.fs_instrlen]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.fs_instrlen] = t0:32
					t0:32 = mem32[gp + AdrenoGfxPipe.fs_full_regs]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.fs_full_regs] = t0:32
					t0:32 = mem32[gp + AdrenoGfxPipe.fs_const_vec4s]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.fs_const_vec4s] = t0:32

					// Optional CPU constants from draw.push_ptr or bf.constants()
					t0 = mem64[dr + bt.Draw.push_ptr]
					t1:32 = mem32[dr + bt.Draw.push_bytes]
					if t0 == 0 then
						t0 = mem64[ps + AdrenoPassState.consts_ptr]
						t1:32 = mem32[ps + AdrenoPassState.consts_bytes]
					end
					if t0 ~= 0 then
						if t1:32 ~= 0 then
							t1:32 += 15
							t1:32 >>= 4                 // vec4 count
							mem64[stack + frame.gd + agfx.GfxDrawDesc.vs_consts_ptr] = t0
							mem32[stack + frame.gd + agfx.GfxDrawDesc.vs_const_upload_vec4s] = t1:32
							a0:32 = mem32[gp + AdrenoGfxPipe.fs_const_vec4s]
							if a0:32 ~= 0 then
								mem64[stack + frame.gd + agfx.GfxDrawDesc.fs_consts_ptr] = t0
								mem32[stack + frame.gd + agfx.GfxDrawDesc.fs_const_upload_vec4s] = t1:32
							end
						end
					end

					t0 = mem64[dr + bt.Draw.vb_va]
					mem64[stack + frame.gd + agfx.GfxDrawDesc.vb_gpu_va] = t0
					t0:32 = mem32[dr + bt.Draw.vb_stride]
					if t0:32 == 0 then
						t0:32 = mem32[gp + AdrenoGfxPipe.vb_stride]
					end
					mem32[stack + frame.gd + agfx.GfxDrawDesc.vb_stride] = t0:32
					t1:32 = mem32[dr + bt.Draw.count]
					mem32[stack + frame.gd + agfx.GfxDrawDesc.vertex_count] = t1:32
					// Conservative vb_size (count * stride, minimum 64B)
					t0 *= t1
					if t0 <u 64 then
						t0 = 64
					end
					mem32[stack + frame.gd + agfx.GfxDrawDesc.vb_size] = t0:32
					t0 = mem64[dr + bt.Draw.ib_va]
					mem64[stack + frame.gd + agfx.GfxDrawDesc.ib_gpu_va] = t0

					// Compose cull_mode + pass flags (NO_FLUSH always, IDX16 if u16)
					t0:32 = mem32[gp + AdrenoGfxPipe.cull_mode]
					t0:32 |= agfx.GFX_FLAG_NO_FLUSH
					t1:32 = mem32[dr + bt.Draw.idx_type]
					if t1:32 == bt.IndexType.U16 then
						t0:32 |= agfx.GFX_FLAG_IDX16
					end
					mem32[stack + frame.gd + agfx.GfxDrawDesc.cull_mode] = t0:32

					// Fast path: draw_count > 0 && same pipeline -> emit_draw_fast (~16..36 dwords, 0 stalls!)
					t1:32 = mem32[ps + AdrenoPassState.draw_count]
					if t1:32 ~= 0 then
						t0 = mem64[ps + AdrenoPassState.last_pipe]
						if t0 == gp then
							addr_stack @a0, frame.stream
							addr_stack @a1, frame.gd
							invoke agfx.emit_draw_fast
							goto .after_emit
						end
						// Mid-pass pipeline switch: omit pre-pass CCU/UCHE/HLSQ wipes!
						t0:32 = mem32[stack + frame.gd + agfx.GfxDrawDesc.cull_mode]
						t0:32 |= agfx.GFX_FLAG_NO_PRE
						mem32[stack + frame.gd + agfx.GfxDrawDesc.cull_mode] = t0:32
					end

					addr_stack @a0, frame.ext
					a1 = agfx.GfxDrawExt.SIZE
					invoke core._zero
					t0:32 = mem32[gp + AdrenoGfxPipe.num_varyings]
					mem32[stack + frame.ext + agfx.GfxDrawExt.num_varyings] = t0:32
					t0:32 = mem32[gp + AdrenoGfxPipe.num_attrs]
					mem32[stack + frame.ext + agfx.GfxDrawExt.num_attrs] = t0:32
					t0:32 = mem32[ps + AdrenoPassState.color_swap]
					mem32[stack + frame.ext + agfx.GfxDrawExt.color_swap] = t0:32
					addr_stack @a0, frame.stream
					addr_stack @a1, frame.gd
					addr_stack @a2, frame.ext
					invoke agfx.emit_draw_ex

					.after_emit:
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					t0 = mem64[stack + frame.stream + pm4.Pm4Stream.dwords]
					t0 <<= 2
					mem64[cmd + bt.Cmd.cursor] = t0
					mem64[ps + AdrenoPassState.last_pipe] = gp
					t0:32 = mem32[ps + AdrenoPassState.draw_count]
					t0:32 += 1
					mem32[ps + AdrenoPassState.draw_count] = t0:32
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		// _adreno_end_pass(cmd) -> Status (flushes RB CCU ONCE per entire render pass!)
		_adreno_end_pass:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let cmd @ abi.s0, ps @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, locals(stream: pm4.Pm4Stream), align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					cmd := a0
					ps = mem64[cmd + bt.Cmd.ops]
					ps += 256
					t0:32 = mem32[ps + AdrenoPassState.in_pass]
					if t0:32 == 0 then
						r0 = bt.Status.OK
						goto .done
					end
					t0:32 = mem32[ps + AdrenoPassState.draw_count]
					if t0:32 ~= 0 then
						t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
						mem64[stack + frame.stream + pm4.Pm4Stream.base] = t0
						t0 = mem64[cmd + bt.Cmd.cursor]
						t0 >>= 2
						mem64[stack + frame.stream + pm4.Pm4Stream.dwords] = t0
						t0 = mem64[cmd + bt.Cmd.ib_cap]
						t0 >>= 2
						mem64[stack + frame.stream + pm4.Pm4Stream.cap] = t0
						addr_stack @a0, frame.stream
						a1:32 = mem32[ps + AdrenoPassState.has_color]
						a2:32 = mem32[ps + AdrenoPassState.has_depth]
						invoke agfx.emit_end_pass
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
						t0 = mem64[stack + frame.stream + pm4.Pm4Stream.dwords]
						t0 <<= 2
						mem64[cmd + bt.Cmd.cursor] = t0
					end
					t0 = 0
					mem32[ps + AdrenoPassState.in_pass] = t0:32
					mem32[ps + AdrenoPassState.draw_count] = t0:32
					mem64[ps + AdrenoPassState.last_pipe] = t0
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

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

	faults_ptr:
		do
			let r0 @ abi.ret0
			r0 = 0
			ret
		end

	recover:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

	hw_exec_state:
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
	emit agfx.text
	emit dxgrt.text
	emit be.text
elseif_abi win64_a64
	emit gmem.text
	emit pm4.text
	emit adcs.text
	emit acmd.text
	emit agfx.text
	emit be.text
end
	emit text
end
