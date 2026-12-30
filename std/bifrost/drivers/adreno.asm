// std/bifrost/drivers/adreno.asm — Layer 2: Raw Qualcomm Adreno A7xx Bifrost Driver (/dev/dxg & Win32 D3DKMT)
// Targets: `aapcs64` (WSL2 /dev/dxg) & `win64_a64` (Windows 11 ARM64 D3DKMT); clean 0-byte stub elsewhere.
// Compute + full bare-metal A7xx 3D Hardware Rasterization (`gfx.asm` pass-scoped `emit_draw_ex` + `emit_draw_fast` + `emit_end_pass`)!

module_version 1, 0, 0

import "std/gpu/types.asm" as gt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "gpu_ops.asm" as br

if_abi aapcs64
	import "std/os/linux.asm" as linux
	import "std/os/vm.asm" as vm
	import "std/gpu/shader_ir.hydro" as shir
	import "std/gpu/adreno/ir3.hydro" as ir3
	import "std/gpu/mem.hydro" as gmem
	import "std/gpu/adreno/pm4_regs.asm" as pm4r
	import "std/gpu/adreno/pm4.hydro" as pm4
	import "std/gpu/adreno/compute.hydro" as adcs
	import "std/gpu/adreno/cmd.hydro" as acmd
	import "std/gpu/adreno/gfx.hydro" as agfx
	import "std/gpu/dxg/rt.asm" as dxgrt
	import "std/gpu/backend/adreno_dxg.asm" as be
elseif_abi win64_a64
	import "std/gpu/shader_ir.hydro" as shir
	import "std/gpu/mem.hydro" as gmem
	import "std/gpu/adreno/pm4_regs.asm" as pm4r
	import "std/gpu/adreno/pm4.hydro" as pm4
	import "std/gpu/adreno/compute.hydro" as adcs
	import "std/gpu/adreno/cmd.hydro" as acmd
	import "std/gpu/adreno/gfx.hydro" as agfx
	import "std/gpu/backend/adreno_win32.asm" as be
end

if_abi aapcs64
	CAP_FLAGS = bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CAP_DRAW_INDIRECT | bt.CapFlags.TIMESTAMPS | bt.CapFlags.GFX | bt.CapFlags.BCN | bt.CapFlags.ASTC | bt.CapFlags.HOST_WC
else
	CAP_FLAGS = bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CAP_DRAW_INDIRECT | bt.CapFlags.TIMESTAMPS | bt.CapFlags.GFX | bt.CapFlags.BCN | bt.CapFlags.ASTC
end

// Adreno A7xx Graphics Pipeline Record (64 bytes; stored inside gt.GpuPipeline[88] slot)
struct AdrenoGfxPipe, layout=c
	vs_gpu_va:      u64    // +0
	fs_gpu_va:      u64    // +8
	vs_instrlen:    u32    // +16
	vs_full_regs:   u32    // +20
	vs_const_vec4s: u32    // +24
	fs_instrlen:    u32    // +28
	fs_full_regs:   u32    // +32
	fs_const_vec4s: u32    // +36
	vb_stride:      u32    // +40
	cull_mode:      u8     // +44
	num_varyings:   u8     // +45 4..16 scalar VPC varyings (v8..v23 -> r5..r8)
	num_attrs:      u8     // +46
	blend:          u8     // +47
	depth_cmp:      u8     // +48
	depth_write:    u8     // +49
	color_count:    u8     // +50
	depth_fmt:      u8     // +51
	color_fmt:      u8[4]  // +52
	vs_user_cbase:  u32    // +56
	_pad0:          u32    // +60
end
assert AdrenoGfxPipe.SIZE == 64
assert AdrenoGfxPipe.SIZE <= gt.GpuPipeline.SIZE

// Active Render Pass State (128 bytes; carved at ops_p + 256 per device — 100% reentrant!)
struct AdrenoPassState, layout=c
	color_gpu_va:     u64 // +0
	color_cpu_va:     u64 // +8
	depth_gpu_va:     u64 // +16
	depth_cpu_va:     u64 // +24
	last_pipe:        u64 // +32
	vs_consts_ptr:    u64 // +40
	fs_consts_ptr:    u64 // +48
	vs_buf_gpu_va:    u64 // +56
	last_consts_pipe: u64 // +64
	color_pitch:      u32 // +72
	depth_pitch:      u32 // +76
	width:            u32 // +80
	height:           u32 // +84
	color_swap:       u32 // +88 (0=RGBA8, 1=BGRA8, 3=R32U, -1=depth-only)
	has_color:        u32 // +92
	has_depth:        u32 // +96
	in_pass:          u32 // +100
	draw_count:       u32 // +104
	vs_consts_bytes:  u32 // +108
	fs_consts_bytes:  u32 // +112
	vs_buf_bytes:     u32 // +116
	vs_consts_dirty:  u8  // +120
	fs_consts_dirty:  u8  // +121
	vs_buf_dirty:     u8  // +122
	_pad0:            u8  // +123
	_pad1:            u32 // +124
end
assert AdrenoPassState.SIZE == 128

// Safe VAPOR fault-injection & recovery state (48 bytes; carved at ops_p + 384 per device)
// Never submits corrupt PM4 or invalid GPU VAs to hardware — zero desktop/WDDM TDR risk!
GFX_TAG   = 0x47465831
FAULT_ALLOC      = 1 << 0
FAULT_TEXTURE    = 1 << 1
FAULT_GFX        = 1 << 2
FAULT_DRAW       = 1 << 3
FAULT_SUBMIT     = 1 << 4
EXT_OFF   = 448
SLABS_OFF = 576
SLAB_CAP  = 64
HDR_BYTES = 2112
TEX_DESC_SCRATCH_BYTES = 1280 // 16 textures * (16B sampler + 64B memobj)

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

// Extended Render Pass & TPL1 Scratch State (128 bytes; carved at ops_p + 448 per device)
struct AdrenoExtState, layout=c
	mrt1_gpu_va:     u64 // +0
	mrt1_cpu_va:     u64 // +8
	tex_desc_cpu_va: u64 // +16
	tex_desc_gpu_va: u64 // +24
	mrt1_pitch:      u32 // +32
	mrt1_fmt:        u32 // +36
	color_count:     u32 // +40
	vp_x:            u32 // +44
	vp_y:            u32 // +48
	vp_w:            u32 // +52
	vp_h:            u32 // +56
	sc_x:            i32 // +60
	sc_y:            i32 // +64
	sc_w:            u32 // +68
	sc_h:            u32 // +72
	_pad0:           u32 // +76
	last_vb_va:      u64 // +80
	last_vb_size:    u32 // +88
	last_vb_stride:  u32 // +92
	vp_sc_dirty:     u32 // +96
	_pad2:           u32 // +100
	_pad1:           u64[3] // +104..128
end
assert AdrenoExtState.SIZE == 128

// GPU VA -> CPU VA Slab Lookup Entry (24 bytes; 64 entries = 1536 bytes at ops_p + 576)
struct AdrenoSlabEntry, layout=c
	gpu_va: u64 // +0
	cpu_va: u64 // +8
	size:   u64 // +16
end
assert AdrenoSlabEntry.SIZE == 24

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
		alias close = core.close
		alias caps = br.caps
		alias sync_host = br.sync_host
		alias free_buffer = br.free_buffer
		alias free_pipeline = br.free_pipeline
		alias begin = br.begin
		alias finish = br.finish
		alias bind = br.bind
		alias dispatch = br.dispatch
		alias dispatch_indirect = core.dispatch_indirect
		alias barrier = br.barrier
		alias timestamp = br.timestamp
		alias submit_batch = core.submit_batch
		alias wait = br.wait
		alias poll = br.poll

		contract _adreno_slab_track
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _adreno_slab_untrack
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _adreno_find_cpu
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract free_slab
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 384
			stack_net 0
		end

		contract new_buffer
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract new_texture
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract free_texture
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract _adreno_lower_ir
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 1792
			stack_net 0
		end

		contract _adreno_free_ir_scr
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
			stack_net 0
		end

		contract new_compute
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 2048
			stack_net 0
		end

		contract new_gfx
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 2304
			stack_net 0
		end

		contract constants
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
			stack_net 0
		end

		contract _adreno_f32_to_f16
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.arg0, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _adreno_emit_gpu_fill_seed
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 256
			stack_net 0
		end

		contract _adreno_emit_gpu_fill_u32
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 320
			stack_net 0
		end

		contract _adreno_prepare_clear_2d
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 256
			stack_net 0
		end

		contract begin_pass
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 640
			stack_net 0
		end

		contract viewport
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract scissor
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract draw
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 2304
			stack_net 0
		end

		contract draw_indirect
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 2560
			stack_net 0
		end

		contract end_pass
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 256
			stack_net 0
		end

		contract copy
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract alloc_slab
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract submit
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
					t0 = 2
					mem32[out + br.BridgeCfg.max_mrts] = t0:32
					t0 = be.GpuDevice.SIZE
					mem32[out + br.BridgeCfg.dev_bytes] = t0:32
					t0 = be.GpuDevice.info
					mem32[out + br.BridgeCfg.info_offset] = t0:32
					t0 = 0
					mem32[out + br.BridgeCfg.poll_takes_dev] = t0:32
					movi @t0, CAP_FLAGS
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
					movi @t0, HDR_BYTES
					if r0 <u t0 then
						r0 = bt.Status.OOM
						goto .done
					end
					ops_p = mem64[desc + bt.DeviceDesc.mem]
					a0 := ops_p
					invoke br.get_ops
					// Wire hardened Adreno A7xx alloc/submit + native 3D Graphics verbs onto DriverOps!
					addr.near @t0, alloc_slab
					mem64[ops_p + bt.DriverOps.alloc_slab] = t0
					addr.near @t0, free_slab
					mem64[ops_p + bt.DriverOps.free_slab] = t0
					addr.near @t0, new_buffer
					mem64[ops_p + bt.DriverOps.new_buffer] = t0
					addr.near @t0, submit
					mem64[ops_p + bt.DriverOps.submit] = t0
					addr.near @t0, new_texture
					mem64[ops_p + bt.DriverOps.new_texture] = t0
					addr.near @t0, free_texture
					mem64[ops_p + bt.DriverOps.free_texture] = t0
					addr.near @t0, new_compute
					mem64[ops_p + bt.DriverOps.new_compute] = t0
					addr.near @t0, new_gfx
					mem64[ops_p + bt.DriverOps.new_gfx] = t0
					addr.near @t0, constants
					mem64[ops_p + bt.DriverOps.constants] = t0
					addr.near @t0, begin_pass
					mem64[ops_p + bt.DriverOps.begin_pass] = t0
					addr.near @t0, viewport
					mem64[ops_p + bt.DriverOps.viewport] = t0
					addr.near @t0, scissor
					mem64[ops_p + bt.DriverOps.scissor] = t0
					addr.near @t0, draw
					mem64[ops_p + bt.DriverOps.draw] = t0
					addr.near @t0, draw_indirect
					mem64[ops_p + bt.DriverOps.draw_indirect] = t0
					addr.near @t0, end_pass
					mem64[ops_p + bt.DriverOps.end_pass] = t0
					addr.near @t0, copy
					mem64[ops_p + bt.DriverOps.copy] = t0
					// Zero AdrenoPassState + AdrenoFaults + AdrenoExtState + AdrenoSlabEntry[64]
					a0 = ops_p
					a0 += 256
					movi @a1, HDR_BYTES - 256
					invoke core._zero
					addr_stack @a0, frame.cfg
					invoke fill_cfg
					addr_stack @a0, frame.dcopy
					a1 := desc
					a2 = bt.DeviceDesc.SIZE
					invoke core._copy
					t0 = mem64[desc + bt.DeviceDesc.mem]
					movi @r0, HDR_BYTES
					t0 += r0
					addr_stack @a1, frame.dcopy
					mem64[a1 + bt.DeviceDesc.mem] = t0
					t0 = mem64[desc + bt.DeviceDesc.mem_bytes]
					t0 -= r0
					mem64[a1 + bt.DeviceDesc.mem_bytes] = t0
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
					addr @st, be.exec_state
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
					mem64[ops_p + 256 + AdrenoPassState.last_consts_pipe] = t0
					mem32[ops_p + 384 + AdrenoFaults.inject_mask] = t0:32
					mem32[ops_p + 384 + AdrenoFaults.inject_err] = t0:32
					mem32[ops_p + 384 + AdrenoFaults.crash_at_submit] = t0:32
					t0 = 1
					mem8[ops_p + 256 + AdrenoPassState.vs_consts_dirty] = t0:32
					mem8[ops_p + 256 + AdrenoPassState.fs_consts_dirty] = t0:32
					mem8[ops_p + 256 + AdrenoPassState.vs_buf_dirty] = t0:32
					t0:32 = mem32[ops_p + 384 + AdrenoFaults.recover_count]
					t0:32 += 1
					mem32[ops_p + 384 + AdrenoFaults.recover_count] = t0:32
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		// _adreno_slab_track(ops_p, gpu_va, cpu_va, size) — records (gpu_va, cpu_va, size) in slab lookup table
		_adreno_slab_track:
			do
				let ops_p @ abi.arg0, gva @ abi.arg1, cva @ abi.arg2, sz @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1
				if ops_p == 0 then
					ret
				end
				if gva == 0 then
					ret
				end
				if cva == 0 then
					ret
				end
				if sz == 0 then
					ret
				end
				ops_p += SLABS_OFF
				t0 = 0
				while t0 <u SLAB_CAP do
					t1 = mem64[ops_p + AdrenoSlabEntry.size]
					if t1 ~= 0 then
						t1 = mem64[ops_p + AdrenoSlabEntry.gpu_va]
						if t1 == gva then
							mem64[ops_p + AdrenoSlabEntry.cpu_va] = cva
							mem64[ops_p + AdrenoSlabEntry.size] = sz
							ret
						end
					end
					ops_p += AdrenoSlabEntry.SIZE
					t0 += 1
				end
				// Rewind to start of slab table and claim first free slot
				movi @t0, SLAB_CAP * AdrenoSlabEntry.SIZE
				ops_p -= t0
				t0 = 0
				while t0 <u SLAB_CAP do
					t1 = mem64[ops_p + AdrenoSlabEntry.size]
					if t1 == 0 then
						mem64[ops_p + AdrenoSlabEntry.gpu_va] = gva
						mem64[ops_p + AdrenoSlabEntry.cpu_va] = cva
						mem64[ops_p + AdrenoSlabEntry.size] = sz
						ret
					end
					ops_p += AdrenoSlabEntry.SIZE
					t0 += 1
				end
				ret
			end

		// _adreno_slab_untrack(ops_p, gpu_va) — removes matching slab entry
		_adreno_slab_untrack:
			do
				let ops_p @ abi.arg0, gva @ abi.arg1, i @ abi.arg2
				let t0 @ abi.t0, t1 @ abi.t1
				if ops_p == 0 then
					ret
				end
				if gva == 0 then
					ret
				end
				ops_p += SLABS_OFF
				i = 0
				while i <u SLAB_CAP do
					t0 = mem64[ops_p + AdrenoSlabEntry.size]
					if t0 ~= 0 then
						t1 = mem64[ops_p + AdrenoSlabEntry.gpu_va]
						if t1 == gva then
							t0 = 0
							mem64[ops_p + AdrenoSlabEntry.gpu_va] = t0
							mem64[ops_p + AdrenoSlabEntry.cpu_va] = t0
							mem64[ops_p + AdrenoSlabEntry.size] = t0
							ret
						end
					end
					ops_p += AdrenoSlabEntry.SIZE
					i += 1
				end
				ret
			end

		// _adreno_find_cpu(ops_p, va) -> translated CPU VA if va falls inside a tracked GPU slab, else 0
		_adreno_find_cpu:
			do
				let ops_p @ abi.arg0, va @ abi.arg1, p @ abi.arg2, i @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				if ops_p == 0 then
					r0 = 0
					ret
				end
				if va == 0 then
					r0 = 0
					ret
				end
				p := ops_p
				p += SLABS_OFF
				i = 0
				while i <u SLAB_CAP do
					t0 = mem64[p + AdrenoSlabEntry.size]
					if t0 ~= 0 then
						t1 = mem64[p + AdrenoSlabEntry.gpu_va]
						if va >=u t1 then
							r0 := va
							r0 -= t1
							if r0 <u t0 then
								t1 = mem64[p + AdrenoSlabEntry.cpu_va]
								r0 += t1
								ret
							end
						end
					end
					p += AdrenoSlabEntry.SIZE
					i += 1
				end
				r0 = 0
				ret
			end

		// alloc_slab(dev, bytes, mem, out_slab) -> Status (guards Device.lost & FAULT_ALLOC, tracks slab VA->CPU!)
		alloc_slab:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let dev @ abi.s0, out @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, align 16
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
					out := a3
					t0:32 = mem32[dev + bt.Device.lost]
					if t0:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					t0 = mem64[dev + bt.Device.ops]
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
					if r0 == bt.Status.OK then
						a0 = mem64[dev + bt.Device.ops]
						a1 = mem64[out + bt.Slab.gpu_va]
						a2 = mem64[out + bt.Slab.cpu_va]
						a3 = mem64[out + bt.Slab.size]
						invoke _adreno_slab_track
						r0 = bt.Status.OK
					end
					.done:
				end
				ret
			end

		// free_slab(dev, slab) -> Status (untracks slab VA->CPU and frees via br.free_slab)
		free_slab:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let dev @ abi.s0, slab @ abi.s1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					dev := a0
					slab := a1
					a0 = mem64[dev + bt.Device.ops]
					a1 = mem64[slab + bt.Slab.gpu_va]
					invoke _adreno_slab_untrack
					a0 := dev
					a1 := slab
					invoke br.free_slab
					.done:
				end
				ret
			end

		// new_buffer(dev, desc, out_buf) -> Status (tracks standalone buffer VA->CPU mapping!)
		new_buffer:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let dev @ abi.s0, out @ abi.s1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, align 16
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a2 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					dev := a0
					out := a2
					invoke br.new_buffer
					if r0 == bt.Status.OK then
						a0 = mem64[dev + bt.Device.ops]
						a1 = mem64[out + bt.Buffer.gpu_va]
						a2 = mem64[out + bt.Buffer.cpu_va]
						a3 = mem64[out + bt.Buffer.size]
						invoke _adreno_slab_track
						r0 = bt.Status.OK
					end
					.done:
				end
				ret
			end

		// submit(dev, queue, cmd, out_fence) -> Status
		// Guards Device.lost, unclosed render pass, crash_at_submit (safe software LOST latch!), & FAULT_SUBMIT!
		submit:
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

		// new_texture(dev, desc, out_tex) -> Status
		// Supports RGBA8/BGRA8 (64B-aligned linear pitch) and D32F (TILE6_3: 256B-aligned pitch, 16-aligned height, 4096B base).
		new_texture:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, pitch @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sl: bt.Slab, h: bt.Handle, bytes: u64, owned: u32, fmt: u32, mips: u32), align 16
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
					a0:32 = mem32[desc + bt.TextureDesc.width]
					a1:32 = mem32[desc + bt.TextureDesc.height]
					a2:32 = mem32[desc + bt.TextureDesc.mip_levels]
					invoke core.resolve_mip_levels
					mem32[stack + frame.mips] = r0:32

					a0 := desc
					a1 = bt.BackendKind.ADRENO
					invoke core.validate_texture
					if r0 ~= bt.Status.OK then
						goto .done
					end
					a0:32 = mem32[desc + bt.TextureDesc.format]
					mem32[stack + frame.fmt] = a0:32
					invoke core.format_info
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					pitch:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
					t1:32 = mem32[stack + frame.fmt]
					if t1:32 == bt.Format.D32F then
						t0:32 = mem32[stack + frame.mips]
						if t0:32 >u 1 then
							r0 = bt.Status.UNSUPPORTED
							goto .done
						end
						// TILE6_3 macrotiled Z32_FLOAT: pitch = align_up(w, 64) * 4, height = align_up(h, 16)
						t0:32 = mem32[desc + bt.TextureDesc.width]
						pitch:32 = t0:32
						pitch:32 += 63
						pitch:32 &= 0xffffffc0
						pitch:32 <<= 2
						t1:32 = mem32[desc + bt.TextureDesc.height]
						t1:32 += 15
						t1:32 &= 0xfffffff0
						t0 = pitch
						t0 *= t1
						mem64[stack + frame.bytes] = t0
					else
						r0:32 = mem8[r0 + bt.FormatInfo.block_width]
						r0:32 -= 1
						if r0 ~= 0 then
							// Linear 64B-aligned 4x4 block format (BC1..BC7, ASTC_4X4)
							t0:32 = mem32[desc + bt.TextureDesc.width]
							t0 += 3
							t0 >>= 2
							pitch *= t0
							pitch += 63
							pitch &= -64
							t1:32 = mem32[desc + bt.TextureDesc.height]
							t1 += 3
							t1 >>= 2
						else
							t0:32 = mem32[desc + bt.TextureDesc.width]
							pitch *= t0
							pitch += 63
							pitch &= -64
							t1:32 = mem32[desc + bt.TextureDesc.height]
						end
						t0:32 = mem32[stack + frame.mips]
						if t0:32 >u 1 then
							a0:32 = mem32[stack + frame.fmt]
							a1:32 = mem32[desc + bt.TextureDesc.width]
							a2:32 = mem32[desc + bt.TextureDesc.height]
							a3 := t0
							a3 <<= 32
							a3 |= 64
							invoke core.linear_mip_total_bytes
							if r0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
							mem64[stack + frame.bytes] = r0
						else
							t0 = pitch
							t0 *= t1
							mem64[stack + frame.bytes] = t0
						end
					end

					// Use caller-supplied slab if provided (e.g. swapchain), else allocate GPU slab!
					t0 = mem64[desc + bt.TextureDesc.slab]
					if t0 ~= 0 then
						a0 = mem64[t0 + bt.Slab.gpu_va]
						mem64[stack + frame.sl + bt.Slab.gpu_va] = a0
						a0 = mem64[t0 + bt.Slab.cpu_va]
						mem64[stack + frame.sl + bt.Slab.cpu_va] = a0
						a0 = mem64[stack + frame.bytes]
						mem64[stack + frame.sl + bt.Slab.size] = a0
						a0:32 = mem32[t0 + bt.Slab.mem]
						mem32[stack + frame.sl + bt.Slab.mem] = a0:32
						t1:32 = 0
						mem32[stack + frame.sl + bt.Slab.handle] = t1:32
						mem32[stack + frame.owned] = t1:32
					else
						a0 := dev
						a1 = mem64[stack + frame.bytes]
						a2:32 = mem32[desc + bt.TextureDesc.mem]
						if a2:32 == 0 then
							a2:32 = bt.Mem.GPU | bt.Mem.UPLOAD | bt.Mem.READBACK
						end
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
					t0:32 = mem32[stack + frame.sl + bt.Slab.mem]
					mem32[out + bt.Texture.mem] = t0:32
					t0:32 = mem32[stack + frame.mips]
					mem32[out + bt.Texture.mip_levels] = t0:32
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		free_texture:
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

		// _adreno_free_ir_scr(ptr: arg0) — frees 64 KiB lowering scratch allocated by _adreno_lower_ir
		if_abi aapcs64
			_adreno_free_ir_scr:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1
					frame save abi.lr, align 16
						if a0 ~= 0 then
							movi @a1, 65536
							invoke vm.free
						end
					end
					ret
				end
		else
			_adreno_free_ir_scr:
				do
					ret
				end
		end

		// _adreno_lower_ir(prog: arg0, stage: arg1, out_prog: arg2) -> Status
		// Lowers portable ProgramKind.SHADER_IR on-device into a 64 KiB vm.alloc_rw scratch buffer.
		// Caller MUST call _adreno_free_ir_scr(out_prog.code_ptr) after uploading into GPU shader_arena.
		if_abi aapcs64
			_adreno_lower_ir:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let prog @ abi.s0, stage @ abi.s1, out @ abi.s2, scr @ abi.s3
					let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ir: shir.ShaderIr, art: shir.ShaderArtifact), align 16
						if a0 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						if a2 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						prog := a0
						stage:32 = a1:32
						out := a2
						t0 = mem64[prog + bt.Program.code_ptr]
						t1 = mem64[prog + bt.Program.code_bytes]
						if t0 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						if t1 <u 8 then
							r0 = bt.Status.INVALID
							goto .done
						end
						movi @a0, 65536
						invoke vm.alloc_rw
						if r0 == 0 then
							r0 = bt.Status.OOM
							goto .done
						end
						scr := r0

						addr_stack @a0, frame.ir
						a1 = shir.ShaderIr.SIZE
						invoke core._zero
						t0 = mem64[prog + bt.Program.code_ptr]
						mem64[stack + frame.ir + shir.ShaderIr.ops] = t0
						t0 = mem64[prog + bt.Program.code_bytes]
						t0 >>= 3
						mem64[stack + frame.ir + shir.ShaderIr.count] = t0
						mem64[stack + frame.ir + shir.ShaderIr.cap] = t0
						t0:32 = mem32[prog + bt.Program.local_x]
						if t0:32 == 0 then
							t0 = 1
						end
						mem32[stack + frame.ir + shir.ShaderIr.local_x] = t0:32
						t0:32 = mem32[prog + bt.Program.local_y]
						if t0:32 == 0 then
							t0 = 1
						end
						mem32[stack + frame.ir + shir.ShaderIr.local_y] = t0:32
						t0:32 = mem32[prog + bt.Program.local_z]
						if t0:32 == 0 then
							t0 = 1
						end
						mem32[stack + frame.ir + shir.ShaderIr.local_z] = t0:32
						t0:32 = mem32[prog + bt.Program.num_bufs]
						t0:32 &= 0xff
						t1:32 = stage:32
						t1:32 <<= 8
						t0:32 |= t1:32
						mem32[stack + frame.ir + shir.ShaderIr.num_bufs] = t0:32

						addr_stack @a0, frame.ir
						a1 := scr
						movi @a2, 65536 >> 3
						addr_stack @a3, frame.art
						invoke ir3.lower
						if r0 == 0 then
							a0 := scr
							movi @a1, 65536
							invoke vm.free
							r0 = bt.Status.INVALID
							goto .done
						end

						t0 = bt.ProgramKind.NATIVE
						mem32[out + bt.Program.kind] = t0:32
						t0 = bt.IsaId.ADRENO_A7XX
						mem32[out + bt.Program.isa_id] = t0:32
						mem64[out + bt.Program.code_ptr] = scr
						t0 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
						mem64[out + bt.Program.code_bytes] = t0
						t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
						mem32[out + bt.Program.instr_units] = t0:32
						t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
						mem32[out + bt.Program.full_regs] = t0:32
						t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
						mem32[out + bt.Program.const_vec4s] = t0:32
						t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.buf_cbase]
						mem32[out + bt.Program.buf_cbase] = t0:32
						t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.user_cbase]
						mem32[out + bt.Program.user_cbase] = t0:32
						t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
						if stage:32 ~= shir.SH_STAGE_COMPUTE then
							t0:32 &= 0x7f
						end
						mem32[out + bt.Program.branchstack] = t0:32
						t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_x]
						mem32[out + bt.Program.local_x] = t0:32
						t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_y]
						mem32[out + bt.Program.local_y] = t0:32
						t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_z]
						mem32[out + bt.Program.local_z] = t0:32
						t0:32 = mem32[stack + frame.ir + shir.ShaderIr.num_bufs]
						t0:32 &= 0xff
						mem32[out + bt.Program.num_bufs] = t0:32
						r0 = bt.Status.OK
						.done:
					end
					ret
				end
		else
			_adreno_lower_ir:
				do
					let r0 @ abi.ret0
					r0 = bt.Status.UNSUPPORTED
					ret
				end
		end

		// new_compute(dev, desc, out_handle) -> Status
		// Resolves ProgramKind.BUNDLE (ADRENO_A7XX -> SHADER_IR fallback) and auto-lowers ProgramKind.SHADER_IR on-device.
		new_compute:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let dev @ abi.s0, desc @ abi.s1, out @ abi.s2
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cdesc: bt.ComputeDesc, low_scr: u64, ret_v: i64), align 16
					t0 = 0
					mem64[stack + frame.low_scr] = t0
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

					a0 = desc
					a0 += bt.ComputeDesc.prog
					a1 = bt.IsaId.ADRENO_A7XX
					a2 = 0
					invoke core.resolve_program
					if r0 == 0 then
						a0 = desc
						a0 += bt.ComputeDesc.prog
						a1 = bt.IsaId.SHADER_IR
						a2 = 0
						invoke core.resolve_program
						if r0 == 0 then
							r0 = bt.Status.UNSUPPORTED
							goto .done
						end
					end
					t0:32 = mem32[r0 + bt.Program.kind]
					t1:32 = mem32[r0 + bt.Program.isa_id]
					if t0:32 == bt.ProgramKind.SHADER_IR then
						goto .lower_cs
					elseif t1:32 == bt.IsaId.SHADER_IR then
						.lower_cs:
						a0 := r0
						a1 = shir.SH_STAGE_COMPUTE
						addr_stack @a2, frame.cdesc
						a2 += bt.ComputeDesc.prog
						invoke _adreno_lower_ir
						if r0 ~= bt.Status.OK then
							goto .done
						end
						t0 = mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_ptr]
						mem64[stack + frame.low_scr] = t0
						t0:32 = mem32[desc + bt.ComputeDesc.flags]
						mem32[stack + frame.cdesc + bt.ComputeDesc.flags] = t0:32
						t0:32 = 0
						mem32[stack + frame.cdesc + bt.ComputeDesc._pad0] = t0:32
						a0 := dev
						addr_stack @a1, frame.cdesc
						a2 := out
						invoke br.new_compute
						goto .done
					end
					t0 = desc
					t0 += bt.ComputeDesc.prog
					if r0 ~= t0 then
						a1 := r0
						addr_stack @a0, frame.cdesc
						a0 += bt.ComputeDesc.prog
						a2 = bt.Program.SIZE
						invoke core._copy
						t0:32 = mem32[desc + bt.ComputeDesc.flags]
						mem32[stack + frame.cdesc + bt.ComputeDesc.flags] = t0:32
						t0:32 = 0
						mem32[stack + frame.cdesc + bt.ComputeDesc._pad0] = t0:32
						a0 := dev
						addr_stack @a1, frame.cdesc
						a2 := out
						invoke br.new_compute
						goto .done
					end
					a0 := dev
					a1 := desc
					a2 := out
					invoke br.new_compute
					.done:
					t0 = mem64[stack + frame.low_scr]
					if t0 ~= 0 then
						mem64[stack + frame.ret_v] = r0
						a0 := t0
						invoke _adreno_free_ir_scr
						r0 = mem64[stack + frame.ret_v]
					end
				end
				ret
			end

		// new_gfx(dev, desc, out_handle) -> Status
		// Resolves ProgramKind.BUNDLE for ADRENO_A7XX (with SHADER_IR auto-lowering fallback), uploads VS + FS IR3 binaries (128B aligned),
		// and stores full pipeline state (MRT formats, blend, depth_cmp, depth_write) in AdrenoGfxPipe.
		new_gfx:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
				let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, gp @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vbuf: gt.GpuBuffer, fbuf: gt.GpuBuffer, h: bt.Handle, vs_p: u64, fs_p: u64, vs_low: bt.Program, fs_low: bt.Program, vs_scr: u64, fs_scr: u64, ret_v: i64), align 16
					t0 = 0
					mem64[stack + frame.vs_scr] = t0
					mem64[stack + frame.fs_scr] = t0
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
					t0:32 = mem32[a1 + bt.GfxDesc.topology]
					if t0:32 >u bt.Topology.POINTS then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					t0:32 = mem32[a1 + bt.GfxDesc.flags]
					movi @t1:32, bt.GfxFlags.VRS_2X2 | bt.GFX_COLOR_MASK_BITS | bt.GFX_BLEND_BITS | bt.GFX_EQUATION_BITS | bt.GFX_FLAG_CUSTOM_BLEND | bt.GFX_FLAG_LOGIC
					t0:32 &= t1:32
					if t0:32 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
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

					// Check Device.lost & FAULT_GFX before resolving/uploading shaders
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

					// Resolve ProgramKind.BUNDLE (or pass through native / auto-lower SHADER_IR) for ADRENO_A7XX
					a0 = desc
					a0 += bt.GfxDesc.vs
					a1 = bt.IsaId.ADRENO_A7XX
					a2 = 0
					invoke core.resolve_program
					if r0 == 0 then
						a0 = desc
						a0 += bt.GfxDesc.vs
						a1 = bt.IsaId.SHADER_IR
						a2 = 0
						invoke core.resolve_program
						if r0 == 0 then
							r0 = bt.Status.UNSUPPORTED
							goto .done
						end
					end
					t0:32 = mem32[r0 + bt.Program.kind]
					t1:32 = mem32[r0 + bt.Program.isa_id]
					if t0:32 == bt.ProgramKind.SHADER_IR then
						goto .lower_vs
					elseif t1:32 == bt.IsaId.SHADER_IR then
						.lower_vs:
						a0 := r0
						a1 = shir.SH_STAGE_VERTEX
						addr_stack @a2, frame.vs_low
						invoke _adreno_lower_ir
						if r0 ~= bt.Status.OK then
							goto .done
						end
						t0 = mem64[stack + frame.vs_low + bt.Program.code_ptr]
						mem64[stack + frame.vs_scr] = t0
						addr_stack @r0, frame.vs_low
					end
					mem64[stack + frame.vs_p] = r0

					a0 = desc
					a0 += bt.GfxDesc.fs
					a1 = bt.IsaId.ADRENO_A7XX
					a2 = 0
					invoke core.resolve_program
					if r0 == 0 then
						a0 = desc
						a0 += bt.GfxDesc.fs
						a1 = bt.IsaId.SHADER_IR
						a2 = 0
						invoke core.resolve_program
						if r0 == 0 then
							r0 = bt.Status.UNSUPPORTED
							goto .done
						end
					end
					t0:32 = mem32[r0 + bt.Program.kind]
					t1:32 = mem32[r0 + bt.Program.isa_id]
					if t0:32 == bt.ProgramKind.SHADER_IR then
						goto .lower_fs
					elseif t1:32 == bt.IsaId.SHADER_IR then
						.lower_fs:
						a0 := r0
						a1 = shir.SH_STAGE_FRAGMENT
						addr_stack @a2, frame.fs_low
						invoke _adreno_lower_ir
						if r0 ~= bt.Status.OK then
							goto .done
						end
						t0 = mem64[stack + frame.fs_low + bt.Program.code_ptr]
						mem64[stack + frame.fs_scr] = t0
						addr_stack @r0, frame.fs_low
					end
					mem64[stack + frame.fs_p] = r0

					// Validate resolved VS & FS programs
					t1 = mem64[stack + frame.vs_p]
					t0 = mem64[t1 + bt.Program.code_ptr]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[t1 + bt.Program.full_regs]
					if t0:32 >u 48 then
						r0 = bt.Status.INVALID
						goto .done
					end
					a1 = mem64[t1 + bt.Program.code_bytes]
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

					t1 = mem64[stack + frame.fs_p]
					t0 = mem64[t1 + bt.Program.code_ptr]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[t1 + bt.Program.full_regs]
					if t0:32 >u 48 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[t1 + bt.Program.code_bytes]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 &= 127
					if t0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end

					// Upload VS IR3 code (128B aligned)
					a0 = st
					a0 += br.BridgeState.shader_arena
					a2 = 128
					a3 = gt.GPU_MEM_SHADER_CODE
					addr_stack @a4, frame.vbuf
					invoke gmem.arena_alloc
					if r0 ~= 0 then
						r0 = bt.Status.OOM
						goto .done
					end
					t1 = mem64[stack + frame.vs_p]
					a0 = mem64[stack + frame.vbuf + gt.GpuBuffer.cpu_va]
					a1 = mem64[t1 + bt.Program.code_ptr]
					a2 = mem64[t1 + bt.Program.code_bytes]
					invoke core._copy

					// Upload FS IR3 code (128B aligned)
					t1 = mem64[stack + frame.fs_p]
					a0 = st
					a0 += br.BridgeState.shader_arena
					a1 = mem64[t1 + bt.Program.code_bytes]
					a2 = 128
					a3 = gt.GPU_MEM_SHADER_CODE
					addr_stack @a4, frame.fbuf
					invoke gmem.arena_alloc
					if r0 ~= 0 then
						r0 = bt.Status.OOM
						goto .done
					end
					t1 = mem64[stack + frame.fs_p]
					a0 = mem64[stack + frame.fbuf + gt.GpuBuffer.cpu_va]
					a1 = mem64[t1 + bt.Program.code_ptr]
					a2 = mem64[t1 + bt.Program.code_bytes]
					invoke core._copy

					// Populate AdrenoGfxPipe inside gp[0..63]
					t0 = mem64[stack + frame.vbuf + gt.GpuBuffer.gpu_va]
					mem64[gp + AdrenoGfxPipe.vs_gpu_va] = t0
					t0 = mem64[stack + frame.fbuf + gt.GpuBuffer.gpu_va]
					mem64[gp + AdrenoGfxPipe.fs_gpu_va] = t0
					a0 = mem64[stack + frame.vs_p]
					t0:32 = mem32[a0 + bt.Program.instr_units]
					if t0:32 == 0 then
						t0 = mem64[a0 + bt.Program.code_bytes]
						t0 >>= 7
					end
					mem32[gp + AdrenoGfxPipe.vs_instrlen] = t0:32
					t0:32 = mem32[a0 + bt.Program.full_regs]
					t1:32 = mem32[a0 + bt.Program.branchstack]
					t1:32 &= 0x7f
					t1:32 <<= 16
					t0:32 |= t1:32
					mem32[gp + AdrenoGfxPipe.vs_full_regs] = t0:32
					t0:32 = mem32[a0 + bt.Program.const_vec4s]
					mem32[gp + AdrenoGfxPipe.vs_const_vec4s] = t0:32
					t0:32 = mem32[a0 + bt.Program.user_cbase]
					mem32[gp + AdrenoGfxPipe.vs_user_cbase] = t0:32

					a0 = mem64[stack + frame.fs_p]
					t0:32 = mem32[a0 + bt.Program.instr_units]
					if t0:32 == 0 then
						t0 = mem64[a0 + bt.Program.code_bytes]
						t0 >>= 7
					end
					mem32[gp + AdrenoGfxPipe.fs_instrlen] = t0:32
					t0:32 = mem32[a0 + bt.Program.full_regs]
					t1:32 = mem32[a0 + bt.Program.branchstack]
					t1:32 &= 0x7f
					t1:32 <<= 16
					t0:32 |= t1:32
					mem32[gp + AdrenoGfxPipe.fs_full_regs] = t0:32
					t0:32 = mem32[a0 + bt.Program.const_vec4s]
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
					mem8[gp + AdrenoGfxPipe.cull_mode] = t0:32
					t0 = 4
					t1:32 = mem32[gp + AdrenoGfxPipe.vb_stride]
					if t1:32 >=u 48 then
						t0 = 8
					end
					// Also honor VS allocation, including saved VFD vertex and instance IDs.
					a1:32 = mem32[gp + AdrenoGfxPipe.vs_full_regs]
					a1:32 &= 0xffff
					if a1:32 >u 6 then
						a1:32 -= 6
						a1:32 <<= 2
						if a1:32 >u 16 then
							a1:32 = 16
						end
						if a1:32 >u t0:32 then
							t0:32 = a1:32
						end
					end
					mem8[gp + AdrenoGfxPipe.num_varyings] = t0:32
					t0 = 2
					if t1:32 >=u 48 then
						t0 = 3
					end
					mem8[gp + AdrenoGfxPipe.num_attrs] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 0]
					mem8[gp + AdrenoGfxPipe.color_fmt + 0] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 4]
					mem8[gp + AdrenoGfxPipe.color_fmt + 1] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 8]
					mem8[gp + AdrenoGfxPipe.color_fmt + 2] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 12]
					mem8[gp + AdrenoGfxPipe.color_fmt + 3] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.color_count]
					mem8[gp + AdrenoGfxPipe.color_count] = t0:32
					t0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
					mem8[gp + AdrenoGfxPipe.depth_fmt] = t0:32
					t1:32 = mem32[desc + bt.GfxDesc.blend]
					if t1:32 >u 3 then
						t1 = 0
					end
					mem8[gp + AdrenoGfxPipe.blend] = t1:32
					t1:32 = mem32[desc + bt.GfxDesc.depth_cmp]
					if t1:32 >u 7 then
						t1 = 0
					end
					mem8[gp + AdrenoGfxPipe.depth_cmp] = t1:32
					// Resolve depth_write: ON when depth_fmt != NONE && depth_write != OFF && !(flags & DEPTH_NO_WRITE)
					t1 = bt.DepthWrite.OFF
					if t0:32 ~= bt.Format.NONE then
						t0:32 = mem32[desc + bt.GfxDesc.depth_write]
						if t0:32 ~= bt.DepthWrite.OFF then
							t0:32 = mem32[desc + bt.GfxDesc.flags]
							t0:32 &= bt.GfxFlags.DEPTH_NO_WRITE
							if t0:32 == 0 then
								t1 = bt.DepthWrite.ON
							end
						end
					end
					mem8[gp + AdrenoGfxPipe.depth_write] = t1:32
					t0 = 0
					mem64[gp + AdrenoGfxPipe._pad0] = t0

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
					movi @t0, GFX_TAG
					mem64[r0 + bt.ResSlot.aux1] = t0
					t0:32 = mem32[st + br.BridgeState.pipe_next]
					t0:32 += 1
					mem32[st + br.BridgeState.pipe_next] = t0:32
					t0 = mem64[stack + frame.h]
					mem64[out] = t0
					r0 = bt.Status.OK
					.done:
					mem64[stack + frame.ret_v] = r0
					t0 = mem64[stack + frame.vs_scr]
					if t0 ~= 0 then
						a0 := t0
						invoke _adreno_free_ir_scr
					end
					t0 = mem64[stack + frame.fs_scr]
					if t0 ~= 0 then
						a0 := t0
						invoke _adreno_free_ir_scr
					end
					r0 = mem64[stack + frame.ret_v]
				end
				ret
			end

		constants:
			do
				let cmd @ abi.arg0, stages @ abi.arg1, data @ abi.arg2, bytes @ abi.arg3
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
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
				t1:32 = stages:32
				t1:32 &= bt.Stage.VS_BUF
				if t1:32 ~= 0 then
					mem64[t0 + AdrenoPassState.vs_buf_gpu_va] = data
					mem32[t0 + AdrenoPassState.vs_buf_bytes] = bytes:32
					t1 = 1
					mem8[t0 + AdrenoPassState.vs_buf_dirty] = t1:32
				end
				t1:32 = stages:32
				t1:32 &= bt.Stage.VERTEX
				if stages:32 == 0 then
					t1 = 1
				end
				if t1:32 ~= 0 then
					mem64[t0 + AdrenoPassState.vs_consts_ptr] = data
					mem32[t0 + AdrenoPassState.vs_consts_bytes] = bytes:32
					t1 = 1
					mem8[t0 + AdrenoPassState.vs_consts_dirty] = t1:32
				end
				t1:32 = stages:32
				t1:32 &= bt.Stage.FRAGMENT
				if stages:32 == 0 then
					t1 = 1
				end
				if t1:32 ~= 0 then
					mem64[t0 + AdrenoPassState.fs_consts_ptr] = data
					mem32[t0 + AdrenoPassState.fs_consts_bytes] = bytes:32
					t1 = 1
					mem8[t0 + AdrenoPassState.fs_consts_dirty] = t1:32
				end
				r0 = bt.Status.OK
				ret
			end

		viewport:
			do
				let cmd @ abi.arg0, vp @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				if cmd == 0 then
					r0 = bt.Status.INVALID
					ret
				end
				if vp == 0 then
					r0 = bt.Status.INVALID
					ret
				end
				t0 = mem64[cmd + bt.Cmd.ops]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					ret
				end
				t1 = 0
				mem64[t0 + 256 + AdrenoPassState.last_pipe] = t1
				t0 += EXT_OFF
				t1 = 1
				mem32[t0 + AdrenoExtState.vp_sc_dirty] = t1:32
				t1:32 = mem32[vp + bt.Viewport.x]
				mem32[t0 + AdrenoExtState.vp_x] = t1:32
				t1:32 = mem32[vp + bt.Viewport.y]
				mem32[t0 + AdrenoExtState.vp_y] = t1:32
				t1:32 = mem32[vp + bt.Viewport.w]
				mem32[t0 + AdrenoExtState.vp_w] = t1:32
				t1:32 = mem32[vp + bt.Viewport.h]
				mem32[t0 + AdrenoExtState.vp_h] = t1:32
				r0 = bt.Status.OK
				ret
			end

		scissor:
			do
				let cmd @ abi.arg0, rect @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				if cmd == 0 then
					r0 = bt.Status.INVALID
					ret
				end
				if rect == 0 then
					r0 = bt.Status.INVALID
					ret
				end
				t0 = mem64[cmd + bt.Cmd.ops]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					ret
				end
				t1 = 0
				mem64[t0 + 256 + AdrenoPassState.last_pipe] = t1
				t0 += EXT_OFF
				t1 = 1
				mem32[t0 + AdrenoExtState.vp_sc_dirty] = t1:32
				t1:32 = mem32[rect + bt.Rect.x]
				mem32[t0 + AdrenoExtState.sc_x] = t1:32
				t1:32 = mem32[rect + bt.Rect.y]
				mem32[t0 + AdrenoExtState.sc_y] = t1:32
				t1:32 = mem32[rect + bt.Rect.w]
				mem32[t0 + AdrenoExtState.sc_w] = t1:32
				t1:32 = mem32[rect + bt.Rect.h]
				mem32[t0 + AdrenoExtState.sc_h] = t1:32
				r0 = bt.Status.OK
				ret
			end

		// _adreno_f32_to_f16(u32 f32_bits) -> u16 f16_bits (portable IEEE-754 finite/inf/zero conversion)
		_adreno_f32_to_f16:
			do
				let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				t0:32 = a0:32
				t0:32 >>= 16
				t0:32 &= 0x8000 // sign bit
				t1:32 = a0:32
				t1:32 >>= 23
				t1:32 &= 0xff // exp
				if t1:32 <=u 112 then
					r0:32 = t0:32
					ret
				end
				if t1:32 >=u 143 then
					t0:32 |= 0x7c00
					if t1:32 == 255 then
						t1:32 = a0:32
						t1:32 &= 0x7fffff
						if t1:32 ~= 0 then
							t0:32 |= 0x0200 // preserve qNaN
						end
					end
					r0:32 = t0:32
					ret
				end
				t1:32 -= 112
				t1:32 <<= 10
				t0:32 |= t1:32
				t1:32 = a0:32
				t1:32 >>= 13
				t1:32 &= 0x3ff
				t0:32 |= t1:32
				r0:32 = t0:32
				ret
			end

		// _adreno_emit_gpu_fill_seed(stream_ptr, dst_gpu_va, total_dwords, seed_dwords) -> 1 ok / 0 overflow
		// Doubles an already-seeded prefix [dst .. dst + seed_dwords*4) across total_dwords using
		// <= 0x40000-dword (1 MiB) CP_MEMCPY chunks + CP_WAIT_MEM_WRITES (firmware-safe at 1080p/4K).
		_adreno_emit_gpu_fill_seed:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let strm @ abi.s0, dst @ abi.s1, dwords @ abi.s2, y @ abi.s3, seed @ abi.s4
				let t0 @ abi.t0, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					if a3 == 0 then
						r0 = 0
						goto .done
					end
					strm := a0
					dst := a1
					dwords := a2
					seed := a3
					a0 := strm
					invoke pm4.emit_wait_mem_writes
					if r0 == 0 then
						goto .done
					end
					a0 := strm
					invoke pm4.emit_wait_for_me
					if r0 == 0 then
						goto .done
					end
					y := seed
					while y <u dwords do
						a3 := dwords
						a3 -= y
						if a3 >u y then
							a3 := y
						end
						// Cap single CP_MEMCPY to 0x40000 dwords (1 MiB, divisible by 1/2/4 seed dwords)
						movi @t0, 0x40000
						if a3 >u t0 then
							a3 := t0
						end
						a0 := strm
						t0 := y
						t0 <<= 2
						a1 := dst
						a1 += t0
						a2 := dst
						y += a3
						invoke agfx.emit_memcpy
						if r0 == 0 then
							goto .done
						end
						a0 := strm
						invoke pm4.emit_wait_mem_writes
						if r0 == 0 then
							goto .done
						end
						a0 := strm
						invoke pm4.emit_wait_for_me
						if r0 == 0 then
							goto .done
						end
					end
					r0 = 1
					.done:
				end
				ret
			end

		// _adreno_emit_gpu_fill_u32(stream_ptr, dst_gpu_va, byte_len, fill_u32) -> 1 ok / 0 overflow
		// O(log N) GPU clear/fill: CP_MEM_WRITE seed + WMW + 1 MiB-capped doubling CP_MEMCPY + WMW
		_adreno_emit_gpu_fill_u32:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let strm @ abi.s0, dst @ abi.s1, dwords @ abi.s2, val @ abi.s3
				let t0 @ abi.t0, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					if a0 == 0 then
						r0 = 0
						goto .done
					end
					if a1 == 0 then
						r0 = 0
						goto .done
					end
					t0 := a1
					t0 &= 3
					if t0 ~= 0 then
						r0 = 0
						goto .done
					end
					dwords := a2
					dwords >>= 2
					if dwords == 0 then
						r0 = 1
						goto .done
					end
					strm := a0
					dst := a1
					val:32 = a3:32
					a0 := strm
					a1 := dst
					a2:32 = val:32
					invoke pm4.emit_mem_write32
					if r0 == 0 then
						goto .done
					end
					a0 := strm
					a1 := dst
					a2 := dwords
					a3 = 1
					invoke _adreno_emit_gpu_fill_seed
					.done:
				end
				ret
			end

		// (desc, slot, color attachment or 0 for depth, clear_depth) -> 0 selects CP fill.
		_adreno_prepare_clear_2d:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let desc @ abi.s0, att @ abi.s1, fmt @ abi.s2
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					desc := a0
					att := a2
					t0 = mem64[a1 + bt.ResSlot.va]
					mem64[desc + agfx.GfxClear2dDesc.dst_gpu_va] = t0
					t0 &= 63
					if t0 ~= 0 then
						goto .fallback
					end
					t0 = mem64[a1 + bt.ResSlot.aux0]
					t1:32 = t0:32
					t1:32 &= 0xffff
					if t1:32 == 0 then
						goto .fallback
					end
					mem32[desc + agfx.GfxClear2dDesc.width] = t1:32
					t1:32 = t0:32
					t1:32 >>= 16
					if t1:32 == 0 then
						goto .fallback
					end
					mem32[desc + agfx.GfxClear2dDesc.height] = t1:32
					t0 >>= 32
					if t0 <u 64 then
						goto .fallback
					end
					mem32[desc + agfx.GfxClear2dDesc.pitch] = t0:32
					t0 &= 63
					if t0 ~= 0 then
						goto .fallback
					end
					mem32[desc + agfx.GfxClear2dDesc.color_swap] = t0:32
					mem32[desc + agfx.GfxClear2dDesc.tile_mode] = t0:32
					mem32[desc + agfx.GfxClear2dDesc.clear_dw1] = t0:32
					mem32[desc + agfx.GfxClear2dDesc.clear_dw2] = t0:32
					mem32[desc + agfx.GfxClear2dDesc.clear_dw3] = t0:32
					fmt = mem64[a1 + bt.ResSlot.aux1]
					fmt:32 &= 0xff
					if att == 0 then
						if fmt:32 ~= bt.Format.D32F then
							goto .fallback
						end
						t0 = mem64[desc + agfx.GfxClear2dDesc.dst_gpu_va]
						t0 &= 4095
						if t0 ~= 0 then
							goto .fallback
						end
						t0:32 = mem32[desc + agfx.GfxClear2dDesc.pitch]
						t0:32 &= 255
						if t0:32 ~= 0 then
							goto .fallback
						end
						t0 = 3 // TILE6_3
						mem32[desc + agfx.GfxClear2dDesc.tile_mode] = t0:32
						mem32[desc + agfx.GfxClear2dDesc.clear_dw0] = a3:32
						t0 = agfx.FMT6_32_FLOAT
					elseif fmt:32 == bt.Format.R32U then
						t0:32 = mem32[att + bt.Attach.clear_r]
						mem32[desc + agfx.GfxClear2dDesc.clear_dw0] = t0:32
						t0 = agfx.FMT6_32_UINT
					elseif fmt:32 == bt.Format.RGBA32F then
						t0 = mem64[att + bt.Attach.clear_r]
						mem64[desc + agfx.GfxClear2dDesc.clear_dw0] = t0
						t0 = mem64[att + bt.Attach.clear_b]
						mem64[desc + agfx.GfxClear2dDesc.clear_dw2] = t0
						t0 = agfx.FMT6_32_32_32_32_FLOAT
					elseif fmt:32 == bt.Format.RG16F then
						t0 = agfx.FMT6_16_16_FLOAT
						goto .half_rg
					elseif fmt:32 == bt.Format.RGBA16F then
						a0:32 = mem32[att + bt.Attach.clear_b]
						invoke _adreno_f32_to_f16
						mem32[desc + agfx.GfxClear2dDesc.clear_dw2] = r0:32
						a0:32 = mem32[att + bt.Attach.clear_a]
						invoke _adreno_f32_to_f16
						mem32[desc + agfx.GfxClear2dDesc.clear_dw3] = r0:32
						t0 = agfx.FMT6_16_16_16_16_FLOAT
						.half_rg:
						mem32[desc + agfx.GfxClear2dDesc.color_fmt] = t0:32
						a0:32 = mem32[att + bt.Attach.clear_r]
						invoke _adreno_f32_to_f16
						mem32[desc + agfx.GfxClear2dDesc.clear_dw0] = r0:32
						a0:32 = mem32[att + bt.Attach.clear_g]
						invoke _adreno_f32_to_f16
						mem32[desc + agfx.GfxClear2dDesc.clear_dw1] = r0:32
						goto .ready
					else
						if fmt:32 == bt.Format.BGRA8 then
							t0 = 1
							mem32[desc + agfx.GfxClear2dDesc.color_swap] = t0:32
						elseif fmt:32 ~= bt.Format.RGBA8 then
							goto .fallback
						end
						// Unpack the native pixel (including legacy raw clears) into RGBA before RB swap.
						a0:32 = fmt:32
						a1 := att
						invoke core.pack_clear_color
						t0:32 = r0:32
						t0:32 &= 0xff
						r0:32 >>= 8
						t1:32 = r0:32
						t1:32 &= 0xff
						mem32[desc + agfx.GfxClear2dDesc.clear_dw1] = t1:32
						r0:32 >>= 8
						t1:32 = r0:32
						t1:32 &= 0xff
						r0:32 >>= 8
						mem32[desc + agfx.GfxClear2dDesc.clear_dw3] = r0:32
						if fmt:32 == bt.Format.BGRA8 then
							mem32[desc + agfx.GfxClear2dDesc.clear_dw0] = t1:32
							mem32[desc + agfx.GfxClear2dDesc.clear_dw2] = t0:32
						else
							mem32[desc + agfx.GfxClear2dDesc.clear_dw0] = t0:32
							mem32[desc + agfx.GfxClear2dDesc.clear_dw2] = t1:32
						end
						t0 = 0x30 // FMT6_8_8_8_8_UNORM
					end
					mem32[desc + agfx.GfxClear2dDesc.color_fmt] = t0:32
					.ready:
					r0 = 1
					goto .done
					.fallback:
					r0 = 0
					.done:
				end
				ret
			end

		// begin_pass(cmd, pass) -> Status
		begin_pass:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let cmd @ abi.s0, pass @ abi.s1, st @ abi.s2, ps @ abi.s3, sl @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: pm4.Pm4Stream, idx: u32, cnt: u32, cleared_2d: u32, cleared_cp: u32, ex: u64, att_p: u64, c2d: agfx.GfxClear2dDesc), align 16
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
					t0:32 = mem32[pass + bt.Pass.flags]
					t0:32 &= bt.PASS_FLAG_MRT8
					if t0:32 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					t0 = mem64[cmd + bt.Cmd.dev]
					t1:32 = mem32[t0 + bt.Device.lost]
					if t1:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					st = mem64[t0 + bt.Device.state]
					ps = mem64[cmd + bt.Cmd.ops]
					t0 := ps
					t0 += EXT_OFF
					mem64[stack + frame.ex] = t0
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
					mem32[stack + frame.cnt] = t0:32
					// Reset pass state (preserving constants & cached tex_desc scratch)
					t0 = 0
					mem64[ps + AdrenoPassState.color_gpu_va] = t0
					mem64[ps + AdrenoPassState.color_cpu_va] = t0
					mem64[ps + AdrenoPassState.depth_gpu_va] = t0
					mem64[ps + AdrenoPassState.depth_cpu_va] = t0
					mem64[ps + AdrenoPassState.last_pipe] = t0
					t1 = 1
					mem8[ps + AdrenoPassState.vs_consts_dirty] = t1:32
					mem8[ps + AdrenoPassState.fs_consts_dirty] = t1:32
					mem8[ps + AdrenoPassState.vs_buf_dirty] = t1:32
					mem64[ps + AdrenoPassState.last_consts_pipe] = t0
					mem32[ps + AdrenoPassState.has_color] = t0:32
					mem32[ps + AdrenoPassState.has_depth] = t0:32
					mem32[ps + AdrenoPassState.draw_count] = t0:32
					t1 = -1
					mem32[ps + AdrenoPassState.color_swap] = t1:32
					t1 = mem64[stack + frame.ex]
					mem64[t1 + AdrenoExtState.mrt1_gpu_va] = t0
					mem64[t1 + AdrenoExtState.mrt1_cpu_va] = t0
					mem32[t1 + AdrenoExtState.mrt1_pitch] = t0:32
					mem32[t1 + AdrenoExtState.mrt1_fmt] = t0:32
					a0:32 = mem32[stack + frame.cnt]
					mem32[t1 + AdrenoExtState.color_count] = a0:32
					a0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.x]
					mem32[t1 + AdrenoExtState.vp_x] = a0:32
					a0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.y]
					mem32[t1 + AdrenoExtState.vp_y] = a0:32
					a0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.w]
					mem32[t1 + AdrenoExtState.vp_w] = a0:32
					a0:32 = mem32[pass + bt.Pass.vp + bt.Viewport.h]
					mem32[t1 + AdrenoExtState.vp_h] = a0:32
					mem32[t1 + AdrenoExtState.sc_x] = t0:32
					mem32[t1 + AdrenoExtState.sc_y] = t0:32
					mem32[t1 + AdrenoExtState.sc_w] = t0:32
					mem32[t1 + AdrenoExtState.sc_h] = t0:32
					mem64[t1 + AdrenoExtState.last_vb_va] = t0
					mem32[t1 + AdrenoExtState.last_vb_size] = t0:32
					mem32[t1 + AdrenoExtState.last_vb_stride] = t0:32
					mem32[t1 + AdrenoExtState.vp_sc_dirty] = t0:32

					// Init Pm4Stream from cmd IB cursor for GPU LOAD_CLEAR fills
					t1 = mem64[cmd + bt.Cmd.ib_cpu_va]
					if t1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					mem64[stack + frame.stream + pm4.Pm4Stream.base] = t1
					t1 = mem64[cmd + bt.Cmd.cursor]
					t1 >>= 2
					mem64[stack + frame.stream + pm4.Pm4Stream.dwords] = t1
					t1 = mem64[cmd + bt.Cmd.ib_cap]
					t1 >>= 2
					mem64[stack + frame.stream + pm4.Pm4Stream.cap] = t1
					mem32[stack + frame.cleared_cp] = t0:32
					mem32[stack + frame.cleared_2d] = t0:32

					// Resolve and clear each active color attachment.
					mem32[stack + frame.idx] = t0:32
					.col_lp:
					t0:32 = mem32[stack + frame.idx]
					t1:32 = mem32[stack + frame.cnt]
					if t0:32 <u t1:32 then
						t1 = t0
						t1 <<= 5 // * bt.Attach.SIZE (32)
						t1 += pass
						t1 += bt.Pass.color
						mem64[stack + frame.att_p] = t1
						a0 := st
						a1 = mem64[t1 + bt.Attach.tex]
						a2 = bt.ResKind.TEXTURE
						invoke core.table_get
						if r0 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						sl := r0
						t0:32 = mem32[stack + frame.idx]
						if t0:32 == 0 then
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
							elseif t0:32 == bt.Format.R32U then
								t1 = 3
							end
							mem32[ps + AdrenoPassState.color_swap] = t1:32
							t1 = 1
							mem32[ps + AdrenoPassState.has_color] = t1:32
						elseif t0:32 == 1 then
							t1 = mem64[stack + frame.ex]
							t0 = mem64[sl + bt.ResSlot.va]
							mem64[t1 + AdrenoExtState.mrt1_gpu_va] = t0
							t0 = mem64[sl + bt.ResSlot.cpu_va]
							mem64[t1 + AdrenoExtState.mrt1_cpu_va] = t0
							t0 = mem64[sl + bt.ResSlot.aux0]
							t0 >>= 32
							mem32[t1 + AdrenoExtState.mrt1_pitch] = t0:32
							t0 = mem64[sl + bt.ResSlot.aux1]
							t0:32 &= 0xff
							mem32[t1 + AdrenoExtState.mrt1_fmt] = t0:32
						end

						// GPU-clear color attachment if LOAD_CLEAR (format-exact for RGBA8/BGRA8/R8/R32U/R32F/RG16F/RGBA16F/RGBA32F!)
						t1 = mem64[stack + frame.att_p]
						t0:32 = mem32[t1 + bt.Attach.load]
						if t0:32 == bt.LOAD_CLEAR then
							a0 = mem64[sl + bt.ResSlot.va]
							a1 = mem64[sl + bt.ResSlot.size]
							a1 &= -4
							if a0 ~= 0 then
								if a1 >=u 4 then
									addr_stack @a0, frame.c2d
									a1 := sl
									a2 := t1
									a3 = 0
									invoke _adreno_prepare_clear_2d
									if r0 ~= 0 then
										goto .clear_2d
									end
									t1 = mem64[stack + frame.att_p]
									a0 = mem64[sl + bt.ResSlot.aux1]
									a0:32 &= 0xff
									if a0:32 == bt.Format.RGBA32F then
										// 16 B/px: seed 4 dwords (clear_r..clear_a) then double from seed=4
										a2 = mem64[sl + bt.ResSlot.size]
										a2 &= -16
										if a2 >=u 16 then
											addr_stack @a0, frame.stream
											a1 = mem64[sl + bt.ResSlot.va]
											t1 = mem64[stack + frame.att_p]
											a2:32 = mem32[t1 + bt.Attach.clear_r]
											invoke pm4.emit_mem_write32
											if r0 == 0 then
												r0 = bt.Status.OVERFLOW
												goto .done
											end
											addr_stack @a0, frame.stream
											a1 = mem64[sl + bt.ResSlot.va]
											a1 += 4
											t1 = mem64[stack + frame.att_p]
											a2:32 = mem32[t1 + bt.Attach.clear_g]
											invoke pm4.emit_mem_write32
											if r0 == 0 then
												r0 = bt.Status.OVERFLOW
												goto .done
											end
											addr_stack @a0, frame.stream
											a1 = mem64[sl + bt.ResSlot.va]
											a1 += 8
											t1 = mem64[stack + frame.att_p]
											a2:32 = mem32[t1 + bt.Attach.clear_b]
											invoke pm4.emit_mem_write32
											if r0 == 0 then
												r0 = bt.Status.OVERFLOW
												goto .done
											end
											addr_stack @a0, frame.stream
											a1 = mem64[sl + bt.ResSlot.va]
											a1 += 12
											t1 = mem64[stack + frame.att_p]
											a2:32 = mem32[t1 + bt.Attach.clear_a]
											invoke pm4.emit_mem_write32
											if r0 == 0 then
												r0 = bt.Status.OVERFLOW
												goto .done
											end
											addr_stack @a0, frame.stream
											a1 = mem64[sl + bt.ResSlot.va]
											a2 = mem64[sl + bt.ResSlot.size]
											a2 &= -16
											a2 >>= 2
											a3 = 4
											invoke _adreno_emit_gpu_fill_seed
											if r0 == 0 then
												r0 = bt.Status.OVERFLOW
												goto .done
											end
											t0 = 1
											mem32[stack + frame.cleared_cp] = t0:32
										end
									elseif a0:32 == bt.Format.RGBA16F then
										// 8 B/px: seed 2 dwords (f16(r)|f16(g)<<16, f16(b)|f16(a)<<16) then double from seed=2
										a2 = mem64[sl + bt.ResSlot.size]
										a2 &= -8
										if a2 >=u 8 then
											t1 = mem64[stack + frame.att_p]
											a0:32 = mem32[t1 + bt.Attach.clear_g]
											invoke _adreno_f32_to_f16
											a2:32 = r0:32
											a2:32 <<= 16
											t1 = mem64[stack + frame.att_p]
											a0:32 = mem32[t1 + bt.Attach.clear_r]
											invoke _adreno_f32_to_f16
											a2:32 |= r0:32
											addr_stack @a0, frame.stream
											a1 = mem64[sl + bt.ResSlot.va]
											invoke pm4.emit_mem_write32
											if r0 == 0 then
												r0 = bt.Status.OVERFLOW
												goto .done
											end
											t1 = mem64[stack + frame.att_p]
											a0:32 = mem32[t1 + bt.Attach.clear_a]
											invoke _adreno_f32_to_f16
											a2:32 = r0:32
											a2:32 <<= 16
											t1 = mem64[stack + frame.att_p]
											a0:32 = mem32[t1 + bt.Attach.clear_b]
											invoke _adreno_f32_to_f16
											a2:32 |= r0:32
											addr_stack @a0, frame.stream
											a1 = mem64[sl + bt.ResSlot.va]
											a1 += 4
											invoke pm4.emit_mem_write32
											if r0 == 0 then
												r0 = bt.Status.OVERFLOW
												goto .done
											end
											addr_stack @a0, frame.stream
											a1 = mem64[sl + bt.ResSlot.va]
											a2 = mem64[sl + bt.ResSlot.size]
											a2 &= -8
											a2 >>= 2
											a3 = 2
											invoke _adreno_emit_gpu_fill_seed
											if r0 == 0 then
												r0 = bt.Status.OVERFLOW
												goto .done
											end
											t0 = 1
											mem32[stack + frame.cleared_cp] = t0:32
										end
									elseif a0:32 == bt.Format.RG16F then
										// 4 B/px: f16(r) | (f16(g) << 16)
										t1 = mem64[stack + frame.att_p]
										a0:32 = mem32[t1 + bt.Attach.clear_g]
										invoke _adreno_f32_to_f16
										a3:32 = r0:32
										a3:32 <<= 16
										t1 = mem64[stack + frame.att_p]
										a0:32 = mem32[t1 + bt.Attach.clear_r]
										invoke _adreno_f32_to_f16
										a3:32 |= r0:32
										addr_stack @a0, frame.stream
										a1 = mem64[sl + bt.ResSlot.va]
										a2 = mem64[sl + bt.ResSlot.size]
										a2 &= -4
										invoke _adreno_emit_gpu_fill_u32
										if r0 == 0 then
											r0 = bt.Status.OVERFLOW
											goto .done
										end
										t0 = 1
										mem32[stack + frame.cleared_cp] = t0:32
									else
										a1 := t1
										invoke core.pack_clear_color
										a3:32 = r0:32
										addr_stack @a0, frame.stream
										a1 = mem64[sl + bt.ResSlot.va]
										a2 = mem64[sl + bt.ResSlot.size]
										a2 &= -4
										invoke _adreno_emit_gpu_fill_u32
										if r0 == 0 then
											r0 = bt.Status.OVERFLOW
											goto .done
										end
										t0 = 1
										mem32[stack + frame.cleared_cp] = t0:32
									end
								end
							end
						end

						.next_color:
						t0:32 = mem32[stack + frame.idx]
						t0:32 += 1
						mem32[stack + frame.idx] = t0:32
						goto .col_lp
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

						// GPU-clear depth attachment to exact pass.clear_depth when LOAD_CLEAR (works for pure MEM_GPU!)
						t0:32 = mem32[pass + bt.Pass.depth_load]
						if t0:32 == bt.LOAD_CLEAR then
							a1 = mem64[sl + bt.ResSlot.va]
							a2 = mem64[sl + bt.ResSlot.size]
							a2 &= -4
							if a1 ~= 0 then
								if a2 >=u 4 then
									addr_stack @a0, frame.c2d
									a1 := sl
									a2 = 0
									a3:32 = mem32[pass + bt.Pass.clear_depth]
									invoke _adreno_prepare_clear_2d
									if r0 ~= 0 then
										goto .clear_2d
									end
									addr_stack @a0, frame.stream
									a1 = mem64[sl + bt.ResSlot.va]
									a2 = mem64[sl + bt.ResSlot.size]
									a2 &= -4
									a3:32 = mem32[pass + bt.Pass.clear_depth]
									invoke _adreno_emit_gpu_fill_u32
									if r0 == 0 then
										r0 = bt.Status.OVERFLOW
										goto .done
									end
									t0 = 1
									mem32[stack + frame.cleared_cp] = t0:32
								end
							end
						end
					end

					goto .sync_clears

					.clear_2d:
					t0:32 = mem32[stack + frame.cleared_2d]
					if t0:32 == 0 then
						addr_stack @a0, frame.stream
						invoke agfx.emit_clear_2d_init
						if r0 == 0 then
							goto .clear_overflow
						end
					end
					addr_stack @a0, frame.stream
					addr_stack @a1, frame.c2d
					invoke agfx.emit_clear_2d
					if r0 == 0 then
						goto .clear_overflow
					end
					t0 = 1
					mem32[stack + frame.cleared_2d] = t0:32
					t0:32 = mem32[stack + frame.idx]
					t1:32 = mem32[stack + frame.cnt]
					if t0:32 <u t1:32 then
						goto .next_color
					end

					.sync_clears:
					t0:32 = mem32[stack + frame.cleared_2d]
					if t0:32 ~= 0 then
						// Publish RB writes even for depth-only and zero-draw passes.
						addr_stack @a0, frame.stream
						a1 = pm4r.CCU_FLUSH_COLOR
						invoke pm4.emit_event_write7_bare
						if r0 == 0 then
							goto .clear_overflow
						end
						addr_stack @a0, frame.stream
						invoke pm4.emit_wait_for_idle
						if r0 == 0 then
							goto .clear_overflow
						end
					end
					t0:32 = mem32[stack + frame.cleared_cp]
					if t0:32 ~= 0 then
						// Drain CP_MEMCPY clear writes and invalidate RB CCU color/depth caches
						addr_stack @a0, frame.stream
						invoke pm4.emit_wait_for_idle
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
						t0:32 = mem32[ps + AdrenoPassState.has_color]
						if t0:32 ~= 0 then
							addr_stack @a0, frame.stream
							a1 = pm4r.CCU_INVALIDATE_COLOR
							invoke pm4.emit_event_write7_bare
							if r0 == 0 then
								r0 = bt.Status.OVERFLOW
								goto .done
							end
						end
						t0:32 = mem32[ps + AdrenoPassState.has_depth]
						if t0:32 ~= 0 then
							addr_stack @a0, frame.stream
							a1 = pm4r.CCU_INVALIDATE_DEPTH
							invoke pm4.emit_event_write7_bare
							if r0 == 0 then
								r0 = bt.Status.OVERFLOW
								goto .done
							end
						end
						addr_stack @a0, frame.stream
						invoke pm4.emit_wait_for_idle
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
					end
					t0:32 = mem32[stack + frame.cleared_cp]
					t1:32 = mem32[stack + frame.cleared_2d]
					t0:32 |= t1:32
					if t0:32 ~= 0 then
						t0 = mem64[stack + frame.stream + pm4.Pm4Stream.dwords]
						t0 <<= 2
						mem64[cmd + bt.Cmd.cursor] = t0
					end
					t0 = 1
					mem32[ps + AdrenoPassState.in_pass] = t0:32
					r0 = bt.Status.OK
					goto .done
					.clear_overflow:
					r0 = bt.Status.OVERFLOW
					.done:
				end
				ret
			end

		// draw(cmd, dr) -> Status
		// Fast pass-scoped dispatch:
		//   draw 0             -> gfx.emit_draw_ex2 (GFX_FLAG_NO_FLUSH: sets up pass once, NO post-flush!)
		//   same pipeline 1..N -> gfx.emit_draw_fast (~16..36 dwords, ZERO WFIs, ZERO flushes!) when tex_table_va == 0
		//   pipeline switch    -> gfx.emit_draw_ex2 (reuse pass-invariant state)
		draw:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
				let cmd @ abi.s0, dr @ abi.s1, ps @ abi.s2, gp @ abi.s3, st @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: pm4.Pm4Stream, gd: agfx.GfxDrawDesc, ext: agfx.GfxDrawExt, st_ext: agfx.GfxDrawState, tbuf: gt.GpuBuffer, vs_cbuf: u32[72], ops_p: u64, c_src: u64, c_bytes: u32, is_push: u32, vs_up: u32, fs_up: u32), align 16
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
					mem64[stack + frame.ops_p] = ps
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
					t0:32 = mem32[dr + bt.Draw.idx_type]
					if t0:32 == bt.IndexType.U8 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					if t0:32 >u bt.IndexType.U8 then
						r0 = bt.Status.INVALID
						goto .done
					end
					// The VFD path currently programs a zero index offset.
					if t0:32 == bt.IndexType.NONE then
						t1:32 = mem32[dr + bt.Draw.first_vertex]
					else
						t1:32 = mem32[dr + bt.Draw.vertex_offset]
					end
					if t1:32 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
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
					movi @t1, GFX_TAG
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

					// Independent VS/FS constants + Stage.VS_BUF (accepts both GPU VAs via slab table and host CPU pointers)
					a0 = 0
					mem32[stack + frame.c_bytes] = a0:32
					mem32[stack + frame.vs_up] = a0:32
					mem32[stack + frame.fs_up] = a0:32
					mem32[stack + frame.is_push] = a0:32
					t0 = mem64[dr + bt.Draw.push_ptr]
					t1:32 = mem32[dr + bt.Draw.push_bytes]
					if t0 ~= 0 then
						if t1:32 ~= 0 then
							// Per-draw push constants upload to both VS and FS and dirty pass constants
							a0 = 1
							mem32[stack + frame.is_push] = a0:32
							mem8[ps + AdrenoPassState.vs_consts_dirty] = a0:32
							mem8[ps + AdrenoPassState.fs_consts_dirty] = a0:32
							mem32[stack + frame.c_bytes] = t1:32
							a0 = mem64[stack + frame.ops_p]
							a1 := t0
							invoke _adreno_find_cpu
							if r0 ~= 0 then
								t0 := r0
							else
								t0 = mem64[dr + bt.Draw.push_ptr]
							end
							mem64[stack + frame.c_src] = t0
							// VS push constants (combine Stage.VS_BUF at c[0..1] when vs_user_cbase >= 2)
							a0:32 = mem32[gp + AdrenoGfxPipe.vs_const_vec4s]
							if a0:32 ~= 0 then
								a0:32 += 3
								a0:32 &= -4
								if a0:32 >u 128 then
									a0:32 = 128
								end
								t0 = mem64[ps + AdrenoPassState.vs_buf_gpu_va]
								t1:32 = mem32[gp + AdrenoGfxPipe.vs_user_cbase]
								if t0 ~= 0 then
									if t1:32 >=u 2 then
										if t1:32 >u 16 then
											t1:32 = 16
										end
										addr_stack @a0, frame.vs_cbuf
										a1 = 288
										invoke core._zero
										t0 = mem64[ps + AdrenoPassState.vs_buf_gpu_va]
										mem32[stack + frame.vs_cbuf + 0] = t0:32
										t0 >>= 32
										mem32[stack + frame.vs_cbuf + 4] = t0:32
										t1:32 = mem32[gp + AdrenoGfxPipe.vs_user_cbase]
										if t1:32 >u 16 then
											t1:32 = 16
										end
										a2:32 = 72
										a2:32 -= t1:32
										a2:32 <<= 2
										a1:32 = mem32[stack + frame.c_bytes]
										if a1:32 >u a2:32 then
											a1:32 = a2:32
										end
										mem32[stack + frame.c_bytes] = a1:32
										addr_stack @a0, frame.vs_cbuf
										t0 := t1
										t0 <<= 2
										a0 += t0
										a2 := a1
										a1 = mem64[stack + frame.c_src]
										invoke core._copy
										t1:32 = mem32[gp + AdrenoGfxPipe.vs_user_cbase]
										if t1:32 >u 16 then
											t1:32 = 16
										end
										a1:32 = mem32[stack + frame.c_bytes]
										a1:32 += 3
										a1:32 >>= 2
										a1:32 += t1:32
										a1:32 += 3
										a1:32 >>= 2
										a0:32 = mem32[gp + AdrenoGfxPipe.vs_const_vec4s]
										a0:32 += 3
										a0:32 &= -4
										if a0:32 >u 128 then
											a0:32 = 128
										end
										if a1:32 >u a0:32 then
											a1:32 = a0:32
										end
										addr_stack @t0, frame.vs_cbuf
										mem64[stack + frame.gd + agfx.GfxDrawDesc.vs_consts_ptr] = t0
										mem32[stack + frame.gd + agfx.GfxDrawDesc.vs_const_upload_vec4s] = a1:32
										goto .push_fs
									end
								end
								a1:32 = mem32[stack + frame.c_bytes]
								a1:32 += 15
								a1:32 >>= 4
								if a1:32 >u a0:32 then
									a1:32 = a0:32
								end
								t0 = mem64[stack + frame.c_src]
								mem64[stack + frame.gd + agfx.GfxDrawDesc.vs_consts_ptr] = t0
								mem32[stack + frame.gd + agfx.GfxDrawDesc.vs_const_upload_vec4s] = a1:32
							end
							.push_fs:
							// FS push constants
							a0:32 = mem32[gp + AdrenoGfxPipe.fs_const_vec4s]
							if a0:32 ~= 0 then
								a0:32 += 3
								a0:32 &= -4
								if a0:32 >u 128 then
									a0:32 = 128
								end
								a1:32 = mem32[dr + bt.Draw.push_bytes]
								a1:32 += 15
								a1:32 >>= 4
								if a1:32 >u a0:32 then
									a1:32 = a0:32
								end
								t0 = mem64[stack + frame.c_src]
								mem64[stack + frame.gd + agfx.GfxDrawDesc.fs_consts_ptr] = t0
								mem32[stack + frame.gd + agfx.GfxDrawDesc.fs_const_upload_vec4s] = a1:32
							end
							goto .consts_done
						end
					end

					// Pass-level VS constants & Stage.VS_BUF (independent of FS constants!)
					a0:32 = mem32[gp + AdrenoGfxPipe.vs_const_vec4s]
					if a0:32 ~= 0 then
						t0:32 = mem8[ps + AdrenoPassState.vs_consts_dirty]
						t1:32 = mem8[ps + AdrenoPassState.vs_buf_dirty]
						t0:32 |= t1:32
						if t0:32 == 0 then
							a0 = mem64[ps + AdrenoPassState.last_consts_pipe]
							if a0 ~= gp then
								t0 = 1
							end
						end
						if t0:32 ~= 0 then
							t0 = mem64[ps + AdrenoPassState.vs_consts_ptr]
							t1:32 = mem32[ps + AdrenoPassState.vs_consts_bytes]
							a0 = 0
							mem64[stack + frame.c_src] = a0
							mem32[stack + frame.c_bytes] = a0:32
							if t0 ~= 0 then
								if t1:32 ~= 0 then
									mem32[stack + frame.c_bytes] = t1:32
									a0 = mem64[stack + frame.ops_p]
									a1 := t0
									invoke _adreno_find_cpu
									if r0 ~= 0 then
										mem64[stack + frame.c_src] = r0
									else
										t0 = mem64[ps + AdrenoPassState.vs_consts_ptr]
										mem64[stack + frame.c_src] = t0
									end
								end
							end
							// Check if Stage.VS_BUF needs packing at c[0..1]
							t0 = mem64[ps + AdrenoPassState.vs_buf_gpu_va]
							t1:32 = mem32[gp + AdrenoGfxPipe.vs_user_cbase]
							a0 = 0
							if t0 ~= 0 then
								if t1:32 >=u 2 then
									a0 = 1
								else
									a1 = mem64[stack + frame.c_src]
									if a1 == 0 then
										a0 = 1
									end
								end
							end
							if a0:32 ~= 0 then
								addr_stack @a0, frame.vs_cbuf
								a1 = 288
								invoke core._zero
								t0 = mem64[ps + AdrenoPassState.vs_buf_gpu_va]
								mem32[stack + frame.vs_cbuf + 0] = t0:32
								t0 >>= 32
								mem32[stack + frame.vs_cbuf + 4] = t0:32
								t1:32 = mem32[gp + AdrenoGfxPipe.vs_user_cbase]
								if t1:32 <u 2 then
									t1:32 = 2
								elseif t1:32 >u 16 then
									t1:32 = 16
								end
								a1 = mem64[stack + frame.c_src]
								a2:32 = mem32[stack + frame.c_bytes]
								if a1 ~= 0 then
									if a2:32 ~= 0 then
										a0:32 = 72
										a0:32 -= t1:32
										a0:32 <<= 2
										if a2:32 >u a0:32 then
											a2:32 = a0:32
										end
										mem32[stack + frame.c_bytes] = a2:32
										addr_stack @a0, frame.vs_cbuf
										t0 := t1
										t0 <<= 2
										a0 += t0
										invoke core._copy
										t1:32 = mem32[gp + AdrenoGfxPipe.vs_user_cbase]
										if t1:32 <u 2 then
											t1:32 = 2
										elseif t1:32 >u 16 then
											t1:32 = 16
										end
										a1:32 = mem32[stack + frame.c_bytes]
										a1:32 += 3
										a1:32 >>= 2
										a1:32 += t1:32
									else
										a1:32 = t1:32
									end
								else
									a1:32 = t1:32
								end
								a1:32 += 3
								a1:32 >>= 2
								a0:32 = mem32[gp + AdrenoGfxPipe.vs_const_vec4s]
								a0:32 += 3
								a0:32 &= -4
								if a0:32 >u 128 then
									a0:32 = 128
								end
								if a1:32 >u a0:32 then
									a1:32 = a0:32
								end
								addr_stack @t0, frame.vs_cbuf
								mem64[stack + frame.gd + agfx.GfxDrawDesc.vs_consts_ptr] = t0
								mem32[stack + frame.gd + agfx.GfxDrawDesc.vs_const_upload_vec4s] = a1:32
								a0 = 1
								mem32[stack + frame.vs_up] = a0:32
							else
								t0 = mem64[stack + frame.c_src]
								t1:32 = mem32[stack + frame.c_bytes]
								if t0 ~= 0 then
									if t1:32 ~= 0 then
										a1:32 = t1:32
										a1:32 += 15
										a1:32 >>= 4
										a0:32 = mem32[gp + AdrenoGfxPipe.vs_const_vec4s]
										a0:32 += 3
										a0:32 &= -4
										if a0:32 >u 128 then
											a0:32 = 128
										end
										if a1:32 >u a0:32 then
											a1:32 = a0:32
										end
										mem64[stack + frame.gd + agfx.GfxDrawDesc.vs_consts_ptr] = t0
										mem32[stack + frame.gd + agfx.GfxDrawDesc.vs_const_upload_vec4s] = a1:32
										a0 = 1
										mem32[stack + frame.vs_up] = a0:32
									end
								end
							end
						end
					end

					// Pass-level FS constants (independent of VS constants!)
					a0:32 = mem32[gp + AdrenoGfxPipe.fs_const_vec4s]
					if a0:32 ~= 0 then
						t0:32 = mem8[ps + AdrenoPassState.fs_consts_dirty]
						if t0:32 == 0 then
							a0 = mem64[ps + AdrenoPassState.last_consts_pipe]
							if a0 ~= gp then
								t0 = 1
							end
						end
						if t0:32 ~= 0 then
							t0 = mem64[ps + AdrenoPassState.fs_consts_ptr]
							t1:32 = mem32[ps + AdrenoPassState.fs_consts_bytes]
							if t0 ~= 0 then
								if t1:32 ~= 0 then
									mem32[stack + frame.c_bytes] = t1:32
									a0 = mem64[stack + frame.ops_p]
									a1 := t0
									invoke _adreno_find_cpu
									if r0 ~= 0 then
										t0 := r0
									else
										t0 = mem64[ps + AdrenoPassState.fs_consts_ptr]
									end
									a1:32 = mem32[stack + frame.c_bytes]
									a1:32 += 15
									a1:32 >>= 4
									a0:32 = mem32[gp + AdrenoGfxPipe.fs_const_vec4s]
									a0:32 += 3
									a0:32 &= -4
									if a0:32 >u 128 then
										a0:32 = 128
									end
									if a1:32 >u a0:32 then
										a1:32 = a0:32
									end
									mem64[stack + frame.gd + agfx.GfxDrawDesc.fs_consts_ptr] = t0
									mem32[stack + frame.gd + agfx.GfxDrawDesc.fs_const_upload_vec4s] = a1:32
									a0 = 1
									mem32[stack + frame.fs_up] = a0:32
								end
							end
						end
					end
					.consts_done:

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
					if t0 ~= 0 then
						t1:32 = mem32[dr + bt.Draw.idx_type]
						if t1:32 ~= 0 then
							a0:32 = mem32[dr + bt.Draw.first_index]
							if a0:32 ~= 0 then
								if t1:32 == bt.IndexType.U32 then
									a0 <<= 2
								else
									a0 <<= 1
								end
								t0 += a0
							end
						end
					end
					mem64[stack + frame.gd + agfx.GfxDrawDesc.ib_gpu_va] = t0

					// Compose cull_mode + pass flags (NO_FLUSH always, IDX16 if u16)
					t0:32 = mem8[gp + AdrenoGfxPipe.cull_mode]
					t0:32 |= agfx.GFX_FLAG_NO_FLUSH
					t1:32 = mem32[dr + bt.Draw.idx_type]
					if t1:32 == bt.IndexType.U16 then
						t0:32 |= agfx.GFX_FLAG_IDX16
					end
					mem32[stack + frame.gd + agfx.GfxDrawDesc.cull_mode] = t0:32

					t1:32 = mem32[ps + AdrenoPassState.draw_count]
					if t1:32 ~= 0 then
						a1 = mem64[stack + frame.ops_p]
						a1 += EXT_OFF
						t1 = mem64[a1 + AdrenoExtState.last_vb_va]
						if t1 ~= 0 then
							a2 = mem64[stack + frame.gd + agfx.GfxDrawDesc.vb_gpu_va]
							if t1 == a2 then
								t1:32 = mem32[a1 + AdrenoExtState.last_vb_size]
								a2:32 = mem32[stack + frame.gd + agfx.GfxDrawDesc.vb_size]
								if t1:32 == a2:32 then
									t1:32 = mem32[a1 + AdrenoExtState.last_vb_stride]
									a2:32 = mem32[stack + frame.gd + agfx.GfxDrawDesc.vb_stride]
									if t1:32 == a2:32 then
										t0:32 |= agfx.GFX_FLAG_SKIP_VB
										mem32[stack + frame.gd + agfx.GfxDrawDesc.cull_mode] = t0:32
									end
								end
							end
						end
						t0 = mem64[dr + bt.Draw.tex_table_va]
						if t0 == 0 then
							t0 = mem64[ps + AdrenoPassState.last_pipe]
							if t0 == gp then
								addr_stack @a0, frame.stream
								addr_stack @a1, frame.gd
								invoke agfx.emit_draw_fast
								goto .after_emit
							end
						end
						// Mid-pass pipeline/state switch: omit pre-pass CCU/UCHE/HLSQ wipes!
						t0:32 = mem32[stack + frame.gd + agfx.GfxDrawDesc.cull_mode]
						t0:32 |= agfx.GFX_FLAG_NO_PRE
						t0:32 |= agfx.GFX_FLAG_PIPE_SWITCH
						t1:32 = mem32[a1 + AdrenoExtState.vp_sc_dirty]
						if t1:32 == 0 then
							t0:32 |= agfx.GFX_FLAG_SKIP_VP_SC
						end
						mem32[stack + frame.gd + agfx.GfxDrawDesc.cull_mode] = t0:32
					end

					addr_stack @a0, frame.ext
					a1 = agfx.GfxDrawExt.SIZE
					invoke core._zero
					t0:32 = mem8[gp + AdrenoGfxPipe.num_varyings]
					mem32[stack + frame.ext + agfx.GfxDrawExt.num_varyings] = t0:32
					t0:32 = mem8[gp + AdrenoGfxPipe.num_attrs]
					mem32[stack + frame.ext + agfx.GfxDrawExt.num_attrs] = t0:32
					t0:32 = mem32[ps + AdrenoPassState.color_swap]
					mem32[stack + frame.ext + agfx.GfxDrawExt.color_swap] = t0:32

					// Optional Draw.tex_table_va -> GfxDrawExt.tex_ptr + 64B-aligned 1280B GPU descriptor scratch
					t0 = mem64[dr + bt.Draw.tex_table_va]
					if t0 ~= 0 then
						a0 = mem64[stack + frame.ops_p]
						a1 := t0
						invoke _adreno_find_cpu
						if r0 == 0 then
							r0 = mem64[dr + bt.Draw.tex_table_va]
						end
						mem64[stack + frame.ext + agfx.GfxDrawExt.tex_ptr] = r0
						// Count active GfxTexDesc[0..15] entries (non-zero gpu_va)
						t0 = 0
						while t0 <u 16 do
							t1 := t0
							t1 <<= 5 // * 32B GfxTexDesc
							a1 = mem64[r0 + t1]
							if a1 == 0 then
								break
							end
							t0 += 1
						end
						if t0 >u 0 then
							mem32[stack + frame.ext + agfx.GfxDrawExt.tex_count] = t0:32
							a1 = mem64[stack + frame.ops_p]
							a1 += EXT_OFF
							t0 = mem64[a1 + AdrenoExtState.tex_desc_cpu_va]
							if t0 == 0 then
								a0 = st
								a0 += br.BridgeState.shader_arena
								movi @a1, TEX_DESC_SCRATCH_BYTES
								a2 = 64
								a3 = gt.GPU_MEM_SHADER_CODE
								addr_stack @a4, frame.tbuf
								invoke gmem.arena_alloc
								if r0 == 0 then
									a1 = mem64[stack + frame.ops_p]
									a1 += EXT_OFF
									t0 = mem64[stack + frame.tbuf + gt.GpuBuffer.cpu_va]
									mem64[a1 + AdrenoExtState.tex_desc_cpu_va] = t0
									t1 = mem64[stack + frame.tbuf + gt.GpuBuffer.gpu_va]
									mem64[a1 + AdrenoExtState.tex_desc_gpu_va] = t1
								end
							end
							a1 = mem64[stack + frame.ops_p]
							a1 += EXT_OFF
							t0 = mem64[a1 + AdrenoExtState.tex_desc_cpu_va]
							t1 = mem64[a1 + AdrenoExtState.tex_desc_gpu_va]
							mem64[stack + frame.ext + agfx.GfxDrawExt.desc_cpu_va] = t0
							mem64[stack + frame.ext + agfx.GfxDrawExt.desc_gpu_va] = t1
						end
					end

					// Populate GfxDrawState (blend, depth_cmp, depth_write, MRT1, viewport, scissor)
					addr_stack @a0, frame.st_ext
					a1 = agfx.GfxDrawState.SIZE
					invoke core._zero
					t0:32 = mem8[gp + AdrenoGfxPipe.blend]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.blend] = t0:32
					t0:32 = mem8[gp + AdrenoGfxPipe.depth_cmp]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.depth_cmp] = t0:32
					t0:32 = mem8[gp + AdrenoGfxPipe.depth_write]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.depth_write] = t0:32
					a1 = mem64[stack + frame.ops_p]
					a1 += EXT_OFF
					t0:32 = mem32[a1 + AdrenoExtState.mrt1_fmt]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.mrt1_fmt] = t0:32
					t0 = mem64[a1 + AdrenoExtState.mrt1_gpu_va]
					mem64[stack + frame.st_ext + agfx.GfxDrawState.mrt1_gpu_va] = t0
					t0:32 = mem32[a1 + AdrenoExtState.mrt1_pitch]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.mrt1_pitch] = t0:32
					t0:32 = mem32[a1 + AdrenoExtState.vp_x]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.vp_x] = t0:32
					t0:32 = mem32[a1 + AdrenoExtState.vp_y]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.vp_y] = t0:32
					t0:32 = mem32[a1 + AdrenoExtState.vp_w]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.vp_w] = t0:32
					t0:32 = mem32[a1 + AdrenoExtState.vp_h]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.vp_h] = t0:32
					t0:32 = mem32[a1 + AdrenoExtState.sc_x]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.sc_x] = t0:32
					t0:32 = mem32[a1 + AdrenoExtState.sc_y]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.sc_y] = t0:32
					t0:32 = mem32[a1 + AdrenoExtState.sc_w]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.sc_w] = t0:32
					t0:32 = mem32[a1 + AdrenoExtState.sc_h]
					mem32[stack + frame.st_ext + agfx.GfxDrawState.sc_h] = t0:32

					addr_stack @a0, frame.stream
					addr_stack @a1, frame.gd
					addr_stack @a2, frame.ext
					addr_stack @a3, frame.st_ext
					invoke agfx.emit_draw_ex2

					.after_emit:
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					a1 = mem64[stack + frame.ops_p]
					a1 += EXT_OFF
					t0 = mem64[stack + frame.gd + agfx.GfxDrawDesc.vb_gpu_va]
					mem64[a1 + AdrenoExtState.last_vb_va] = t0
					t0:32 = mem32[stack + frame.gd + agfx.GfxDrawDesc.vb_size]
					mem32[a1 + AdrenoExtState.last_vb_size] = t0:32
					t0:32 = mem32[stack + frame.gd + agfx.GfxDrawDesc.vb_stride]
					mem32[a1 + AdrenoExtState.last_vb_stride] = t0:32
					t0 = 0
					mem32[a1 + AdrenoExtState.vp_sc_dirty] = t0:32
					// Mark pass UBO resident for this pipe only after emit succeeds (non-push draws)
					t0:32 = mem32[stack + frame.is_push]
					if t0:32 == 0 then
						t0:32 = mem32[stack + frame.vs_up]
						t1:32 = mem32[stack + frame.fs_up]
						if t0:32 ~= 0 then
							a0 = 0
							mem8[ps + AdrenoPassState.vs_consts_dirty] = a0:32
							mem8[ps + AdrenoPassState.vs_buf_dirty] = a0:32
						end
						if t1:32 ~= 0 then
							a0 = 0
							mem8[ps + AdrenoPassState.fs_consts_dirty] = a0:32
						end
						t0:32 |= t1:32
						if t0:32 ~= 0 then
							mem64[ps + AdrenoPassState.last_consts_pipe] = gp
						end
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

		// draw_indirect(cmd, desc) -> Status (honors IndirectDraw.vb_va, tex_table_va, vb_stride)
		draw_indirect:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let cmd @ abi.s0, desc @ abi.s1, args_p @ abi.s2, cnt @ abi.s3, idx @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dr: bt.Draw, stride: u64), align 16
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
					t0 = mem64[desc + bt.IndirectDraw.args_va]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[desc + bt.IndirectDraw.idx_type]
					if t0:32 == bt.IndexType.U8 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					if t0:32 >u bt.IndexType.U8 then
						r0 = bt.Status.INVALID
						goto .done
					end
					cnt:32 = mem32[desc + bt.IndirectDraw.max_draws]
					if cnt:32 == 0 then
						r0 = bt.Status.OK
						goto .done
					end
					a0 = mem64[cmd + bt.Cmd.ops]
					a1 := t0
					invoke _adreno_find_cpu
					if r0 ~= 0 then
						args_p := r0
					else
						args_p = mem64[desc + bt.IndirectDraw.args_va]
					end
					t0 = mem64[desc + bt.IndirectDraw.count_va]
					if t0 ~= 0 then
						a0 = mem64[cmd + bt.Cmd.ops]
						a1 := t0
						invoke _adreno_find_cpu
						if r0 == 0 then
							r0 = mem64[desc + bt.IndirectDraw.count_va]
						end
						t1:32 = mem32[r0]
						if t1:32 <u cnt:32 then
							cnt:32 = t1:32
						end
					end
					t0:32 = mem32[desc + bt.IndirectDraw.stride]
					if t0:32 == 0 then
						t0 = bt.IndirectDrawCmd.SIZE
					end
					mem64[stack + frame.stride] = t0
					idx = 0
					while idx:32 <u cnt:32 do
						t0 = mem64[stack + frame.stride]
						t0 *= idx
						t0 += args_p
						t1:32 = mem32[t0 + bt.IndirectDrawCmd.index_count]
						if t1:32 ~= 0 then
							r0:32 = mem32[t0 + bt.IndirectDrawCmd.instance_count]
							if r0:32 ~= 0 then
								addr_stack @a0, frame.dr
								a1 = bt.Draw.SIZE
								invoke core._zero
								t0 = mem64[stack + frame.stride]
								t0 *= idx
								t0 += args_p
								t1 = mem64[desc + bt.IndirectDraw.pipeline]
								mem64[stack + frame.dr + bt.Draw.pipeline] = t1
								t1 = mem64[desc + bt.IndirectDraw.vb_va]
								mem64[stack + frame.dr + bt.Draw.vb_va] = t1
								t1 = mem64[desc + bt.IndirectDraw.ib_va]
								if t1 ~= 0 then
									a0:32 = mem32[t0 + bt.IndirectDrawCmd.first_index]
									a1:32 = mem32[desc + bt.IndirectDraw.idx_type]
									if a1:32 == bt.IndexType.U16 then
										a0 <<= 1
									else
										a0 <<= 2
									end
									t1 += a0
								else
									a0:32 = mem32[t0 + bt.IndirectDrawCmd.first_index]
									mem32[stack + frame.dr + bt.Draw.first_vertex] = a0:32
								end
								mem64[stack + frame.dr + bt.Draw.ib_va] = t1
								t1:32 = mem32[desc + bt.IndirectDraw.idx_type]
								mem32[stack + frame.dr + bt.Draw.idx_type] = t1:32
								t1:32 = mem32[t0 + bt.IndirectDrawCmd.index_count]
								mem32[stack + frame.dr + bt.Draw.count] = t1:32
								t1:32 = mem32[t0 + bt.IndirectDrawCmd.instance_count]
								mem32[stack + frame.dr + bt.Draw.instances] = t1:32
								t1:32 = mem32[t0 + bt.IndirectDrawCmd.vertex_offset]
								mem32[stack + frame.dr + bt.Draw.vertex_offset] = t1:32
								t1:32 = mem32[t0 + bt.IndirectDrawCmd.first_instance]
								mem32[stack + frame.dr + bt.Draw.first_instance] = t1:32
								t1:32 = mem32[desc + bt.IndirectDraw.vb_stride]
								mem32[stack + frame.dr + bt.Draw.vb_stride] = t1:32
								t1:32 = mem32[desc + bt.IndirectDraw.flags]
								mem32[stack + frame.dr + bt.Draw.flags] = t1:32
								t1 = mem64[desc + bt.IndirectDraw.tex_table_va]
								mem64[stack + frame.dr + bt.Draw.tex_table_va] = t1
								a0 := cmd
								addr_stack @a1, frame.dr
								invoke draw
								if r0 ~= bt.Status.OK then
									goto .done
								end
							end
						end
						idx:32 += 1
					end
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		// copy(cmd, desc) -> Status (BUF_TO_BUF, BUF_TO_TEX, TEX_TO_BUF, FILL_U32; CPU UMA fast-copy or PM4 CP_MEMCPY)
		copy:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let cmd @ abi.s0, desc @ abi.s1, src_c @ abi.s2, dst_c @ abi.s3, y @ abi.s4
				let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: pm4.Pm4Stream, ops_p: u64, row_b: u64, h: u32, _p0: u32), align 16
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
					t1:32 = mem32[t0 + bt.Device.lost]
					if t1:32 ~= 0 then
						r0 = bt.Status.LOST
						goto .done
					end
					t0 = mem64[cmd + bt.Cmd.ops]
					mem64[stack + frame.ops_p] = t0

					a0 := t0
					a1 = mem64[desc + bt.Copy.dst_va]
					invoke _adreno_find_cpu
					dst_c := r0

					t0:32 = mem32[desc + bt.Copy.kind]
					if t0:32 == bt.CopyKind.FILL_U32 then
						t1 = mem64[desc + bt.Copy.bytes]
						if t1 == 0 then
							r0 = bt.Status.OK
							goto .done
						end
						t0 = mem64[desc + bt.Copy.dst_va]
						if t0 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						t0 |= t1
						t0 &= 3
						if t0 ~= 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						if dst_c ~= 0 then
							t0 = mem64[cmd + bt.Cmd.cursor]
							if t0 == 0 then
								t0:32 = mem32[desc + bt.Copy.src_va]
								t1 >>= 2
								y = 0
								while y <u t1 do
									a0 := y
									a0 <<= 2
									mem32[dst_c + a0] = t0:32
									y += 1
								end
								r0 = bt.Status.OK
								goto .done
							end
						end
						// GPU FILL_U32 via O(log N) CP_MEM_WRITE seed + CP_MEMCPY doubling + WMW
						t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
						mem64[stack + frame.stream + pm4.Pm4Stream.base] = t0
						t0 = mem64[cmd + bt.Cmd.cursor]
						t0 >>= 2
						mem64[stack + frame.stream + pm4.Pm4Stream.dwords] = t0
						t0 = mem64[cmd + bt.Cmd.ib_cap]
						t0 >>= 2
						mem64[stack + frame.stream + pm4.Pm4Stream.cap] = t0
						addr_stack @a0, frame.stream
						a1 = mem64[desc + bt.Copy.dst_va]
						a2 = mem64[desc + bt.Copy.bytes]
						a3:32 = mem32[desc + bt.Copy.src_va]
						invoke _adreno_emit_gpu_fill_u32
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
						t0 = mem64[stack + frame.stream + pm4.Pm4Stream.dwords]
						t0 <<= 2
						mem64[cmd + bt.Cmd.cursor] = t0
						r0 = bt.Status.OK
						goto .done
					end

					a0 = mem64[stack + frame.ops_p]
					a1 = mem64[desc + bt.Copy.src_va]
					invoke _adreno_find_cpu
					src_c := r0

					t0:32 = mem32[desc + bt.Copy.kind]
					if t0:32 == bt.CopyKind.BUF_TO_BUF then
						a2 = mem64[desc + bt.Copy.bytes]
						if a2 == 0 then
							r0 = bt.Status.OK
							goto .done
						end
						if src_c ~= 0 then
							if dst_c ~= 0 then
								t0 = mem64[cmd + bt.Cmd.cursor]
								if t0 == 0 then
									a0 := dst_c
									a1 := src_c
									invoke core._copy
									r0 = bt.Status.OK
									goto .done
								end
							end
						end
						// GPU BUF_TO_BUF via PM4 CP_MEMCPY + WMW
						t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
						mem64[stack + frame.stream + pm4.Pm4Stream.base] = t0
						t0 = mem64[cmd + bt.Cmd.cursor]
						t0 >>= 2
						mem64[stack + frame.stream + pm4.Pm4Stream.dwords] = t0
						t0 = mem64[cmd + bt.Cmd.ib_cap]
						t0 >>= 2
						mem64[stack + frame.stream + pm4.Pm4Stream.cap] = t0
						a1 = mem64[desc + bt.Copy.dst_va]
						a2 = mem64[desc + bt.Copy.src_va]
						a3 = mem64[desc + bt.Copy.bytes]
						t0 = a1
						t0 |= a2
						t0 |= a3
						t0 &= 3
						if t0 ~= 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						if a3 == 0 then
							r0 = bt.Status.OK
							goto .done
						end
						// Chunk CP_MEMCPY into <= 0x40000-dword (1 MiB) transfers (firmware-safe)
						dst_c := a1
						src_c := a2
						y := a3
						y >>= 2
						while y >u 0 do
							a3 := y
							movi @t0, 0x40000
							if a3 >u t0 then
								a3 := t0
							end
							addr_stack @a0, frame.stream
							a1 := dst_c
							a2 := src_c
							t0 := a3
							t0 <<= 2
							dst_c += t0
							src_c += t0
							y -= a3
							invoke agfx.emit_memcpy
							if r0 == 0 then
								r0 = bt.Status.OVERFLOW
								goto .done
							end
							addr_stack @a0, frame.stream
							invoke pm4.emit_wait_mem_writes
							if r0 == 0 then
								r0 = bt.Status.OVERFLOW
								goto .done
							end
						end
						t0 = mem64[stack + frame.stream + pm4.Pm4Stream.dwords]
						t0 <<= 2
						mem64[cmd + bt.Cmd.cursor] = t0
						r0 = bt.Status.OK
						goto .done
					end

					// 2D pitch copy: BUF_TO_TEX or TEX_TO_BUF
					t0:32 = mem32[desc + bt.Copy.height]
					if t0:32 == 0 then
						t0 = 1
					end
					mem32[stack + frame.h] = t0:32
					t1:32 = mem32[desc + bt.Copy.width]
					if t1:32 == 0 then
						t1:32 = mem32[desc + bt.Copy.src_pitch]
					end
					mem64[stack + frame.row_b] = t1
					if src_c ~= 0 then
						if dst_c ~= 0 then
							t1 = mem64[cmd + bt.Cmd.cursor]
							if t1 == 0 then
								y = 0
								while y:32 <u t0:32 do
									t1:32 = mem32[desc + bt.Copy.dst_pitch]
									t1 *= y
									a0 := dst_c
									a0 += t1
									t1:32 = mem32[desc + bt.Copy.src_pitch]
									t1 *= y
									a1 := src_c
									a1 += t1
									a2 = mem64[stack + frame.row_b]
									invoke core._copy
									y:32 += 1
									t0:32 = mem32[stack + frame.h]
								end
								r0 = bt.Status.OK
								goto .done
							end
						end
					end
					// GPU 2D copy via per-row PM4 CP_MEMCPY + WMW (requires 4-byte aligned addresses, pitches & row_b)
					a1 = mem64[desc + bt.Copy.dst_va]
					a2 = mem64[desc + bt.Copy.src_va]
					a3 = mem64[stack + frame.row_b]
					if a3 == 0 then
						r0 = bt.Status.OK
						goto .done
					end
					t0 = a1
					t0 |= a2
					t0 |= a3
					t1:32 = mem32[desc + bt.Copy.dst_pitch]
					t0 |= t1
					t1:32 = mem32[desc + bt.Copy.src_pitch]
					t0 |= t1
					t0 &= 3
					if t0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
					mem64[stack + frame.stream + pm4.Pm4Stream.base] = t0
					t0 = mem64[cmd + bt.Cmd.cursor]
					t0 >>= 2
					mem64[stack + frame.stream + pm4.Pm4Stream.dwords] = t0
					t0 = mem64[cmd + bt.Cmd.ib_cap]
					t0 >>= 2
					mem64[stack + frame.stream + pm4.Pm4Stream.cap] = t0
					y = 0
					t0:32 = mem32[stack + frame.h]
					while y:32 <u t0:32 do
						addr_stack @a0, frame.stream
						t1:32 = mem32[desc + bt.Copy.dst_pitch]
						t1 *= y
						a1 = mem64[desc + bt.Copy.dst_va]
						a1 += t1
						t1:32 = mem32[desc + bt.Copy.src_pitch]
						t1 *= y
						a2 = mem64[desc + bt.Copy.src_va]
						a2 += t1
						a3 = mem64[stack + frame.row_b]
						a3 >>= 2
						invoke agfx.emit_memcpy
						if r0 == 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
						y:32 += 1
						t0:32 = mem32[stack + frame.h]
					end
					addr_stack @a0, frame.stream
					invoke pm4.emit_wait_mem_writes
					if r0 == 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					t0 = mem64[stack + frame.stream + pm4.Pm4Stream.dwords]
					t0 <<= 2
					mem64[cmd + bt.Cmd.cursor] = t0
					r0 = bt.Status.OK
					.done:
				end
				ret
			end

		// end_pass(cmd) -> Status (flushes RB CCU ONCE per entire render pass!)
		end_pass:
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

region core, exec, align=16
if_abi aapcs64
	emit_once linux.text
	emit_once br.core
	emit_once gmem.text
	emit_once vm.text
	emit_once ir3.text
	emit pm4.text
	emit adcs.text
	emit acmd.text
	emit agfx.text
	emit dxgrt.text
	emit be.text
elseif_abi win64_a64
	emit_once br.core
	emit_once gmem.text
	emit pm4.text
	emit adcs.text
	emit acmd.text
	emit agfx.text
	emit be.text
end
	emit text
end

// Composable Win64 ARM64 PE32+ import regions (0 bytes on all non-win64_a64 ABIs)
region pe_iat, align=8
if_abi win64_a64
	emit be.iat
end
end

region pe_idt, align=4
if_abi win64_a64
	emit be.idt
end
end

region pe_rdata, align=8
if_abi win64_a64
	emit be.rdata
end
end
