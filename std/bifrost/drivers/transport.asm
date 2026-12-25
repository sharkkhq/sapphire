// std/bifrost/drivers/transport.asm — Layer 2: Cross-Platform Adapter Discovery & OS Transport Seam
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/bifrost/types.asm (Layer 0), std/bifrost/core.asm (Layer 1),
//               std/abi/linux.asm + std/abi/drm.asm (Layer 0, Linux only).
// Zero libc, zero libdrm, zero hidden globals, 0 bytes on import, pin-safe, <= 4 GP args.

module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core

if_abi linux
	import "std/abi/linux.asm" as lsys
	import "std/abi/drm.asm" as drm
	if_abi aapcs64
		import "std/abi/dxg.asm" as dxg
	end
elseif_abi win64_a64
	import "std/abi/dxg.asm" as dxg
	import "std/gpu/dxg/win32.asm" as dxgw
end

GFX10_3 = (10 << 8) | 3
AMD_FLAGS = bt.CAP_SLOT_BLEND | bt.CAP_CUSTOM_BLEND | bt.CAP_LOGIC | bt.CAP_COLOR_MASK | bt.CAP_INDEPENDENT_BLEND | bt.CAP_BLEND_EQUATIONS | bt.CAP_INDEXED | bt.CAP_INDEX_U8 | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CAP_DRAW_INDIRECT | bt.CAP_DISPATCH_INDIRECT | bt.CAP_DEVICE_DRAW_COUNT | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.HDR16F | bt.CapFlags.DMABUF | bt.CapFlags.TIMESTAMPS | bt.CapFlags.GFX | bt.CapFlags.BCN

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function drm_render_path(node_index: u32, out_buf: *u8, cap: u32): i32
contract drm_render_path
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function adapters(out_buf: *bt.Adapter, cap: u32, power: u32, out_count: *u32): i32
contract adapters
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1344
	stack_net 0
end

contract _probe_platform
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, abi.syscall_clobbers, flags
	stack_max 1248
	stack_net 0
end

if_abi linux
	contract _probe_drm_node
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, abi.syscall_clobbers, flags
		stack_max 960
		stack_net 0
	end
elseif_abi win64_a64
	contract _cb_dxg_enum3
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0, abi.ret1
			clobbers  abi.volatile, flags
			stack_net 0
		end

		contract _cb_dxg_qtype
			callback
				inputs    abi.arg0
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile, flags
				stack_net 0
			end

			contract _cb_dxg_close
				callback
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_net 0
				end
			end

			contract _sort_adapters
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.volatile, abi.lr, flags
				stack_max 192
				stack_net 0
			end

			// ============================================================================
			// Implementation
			// ============================================================================

			region text, align=16

			// drm_render_path(node_index: 0..63, out_buf, cap >= 20) -> Status.OK / Status.INVALID
			drm_render_path:
				do
					let idx @ abi.arg0, dst @ abi.arg1, cap @ abi.arg2, n @ abi.arg3
					let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
					if dst == 0 then
						r0 = bt.Status.INVALID
						ret
					end
					if cap:32 <u 20 then
						r0 = bt.Status.INVALID
						ret
					end
					if idx:32 >u 63 then
						r0 = bt.Status.INVALID
						ret
					end
					addr.near @t0, _s_render_pfx
					n = 0
					while n <u 16 do
						t1 = mem8[t0 + n]
						mem8[dst + n] = t1:32
						n += 1
					end
					n:32 = idx:32
					n:32 += 128
					t0 = 49
					mem8[dst + 16] = t0:32
					n:32 -= 100
					t0 = 0
					while n:32 >=u 10 do
						n:32 -= 10
						t0 += 1
					end
					t0 += 48
					mem8[dst + 17] = t0:32
					n:32 += 48
					mem8[dst + 18] = n:32
					t0 = 0
					mem8[dst + 19] = t0:32
					r0 = bt.Status.OK
					ret
				end

			// _sort_adapters(buf: arg0, count: arg1) — descending insertion sort by Adapter.score
			_sort_adapters:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let buf @ abi.s0, cnt @ abi.s1, i @ abi.s2, j @ abi.s3, key_sc @ abi.s4
					let t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: bt.Adapter), align 16
						buf := a0
						cnt:32 = a1:32
						i = 1
						while i:32 <u cnt:32 do
							t0 = i
							t0 <<= 6
							t0 += buf
							key_sc:32 = mem32[t0 + bt.Adapter.score]
							addr_stack @a0, frame.tmp
							a1 := t0
							a2 = bt.Adapter.SIZE
							invoke core._copy
							j := i
							.inner:
							if j:32 >u 0 then
								t0 = j
								t0 -= 1
								t0 <<= 6
								t0 += buf
								t1:32 = mem32[t0 + bt.Adapter.score]
								if t1:32 <u key_sc:32 then
									a0 = j
									a0 <<= 6
									a0 += buf
									a1 := t0
									a2 = bt.Adapter.SIZE
									invoke core._copy
									j:32 -= 1
									goto .inner
								end
							end
							a0 = j
							a0 <<= 6
							a0 += buf
							addr_stack @a1, frame.tmp
							a2 = bt.Adapter.SIZE
							invoke core._copy
							i:32 += 1
						end
					end
					ret
				end

			if_abi linux

				// _probe_drm_node(node_index: arg0, power: arg1, out: arg2) -> 1 found / 0 absent
				_probe_drm_node:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
						let nidx @ abi.s0, pwr @ abi.s1, out @ abi.s2, fd @ abi.s3, kind @ abi.s4
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u8[24], ver: drm.DrmVersion, dname: u8[32], info: drm.DrmAmdgpuInfo, memi: drm.DrmAmdgpuMemoryInfo, devi: drm.DrmAmdgpuInfoDevice), align 16
							nidx:32 = a0:32
							pwr:32 = a1:32
							out := a2

							a0 := nidx
							addr_stack @a1, frame.path
							a2 = 24
							invoke drm_render_path
							if r0 ~= bt.Status.OK then
								r0 = 0
								goto .done
							end

							a0 = lsys.AT_FDCWD
							addr_stack @a1, frame.path
							movi @a2, lsys.O_RDWR | lsys.O_CLOEXEC
							a3 = 0
							sys_trap lsys.SYS_OPENAT
							if r0 <s 0 then
								r0 = 0
								goto .done
							end
							fd := r0

							addr_stack @a0, frame.ver
							a1 = drm.DrmVersion.SIZE
							invoke core._zero
							addr_stack @a0, frame.dname
							a1 = 32
							invoke core._zero
							addr_stack @t0, frame.ver
							t1 = 31
							mem64[t0 + drm.DrmVersion.name_len] = t1
							addr_stack @t1, frame.dname
							mem64[t0 + drm.DrmVersion.name] = t1

							a0 := fd
							movi @a1, drm.DRM_IOCTL_VERSION
							addr_stack @a2, frame.ver
							sys_trap lsys.SYS_IOCTL
							if r0 <s 0 then
								goto .close_miss
							end

							t0:32 = mem32[stack + frame.dname]
							kind = 0
							movi @t1, 0x67646d61 // "amdg"
							if t0:32 == t1:32 then
								kind = bt.BackendKind.AMD
							end
							movi @t1, 0x35313969 // "i915"
							if t0:32 == t1:32 then
								kind = bt.BackendKind.INTEL
							end
							movi @t1, 0x00006578 // "xe\0\0"
							if t0:32 == t1:32 then
								kind = bt.BackendKind.INTEL
							end
							movi @t1, 0x76756f6e // "nouv"
							if t0:32 == t1:32 then
								kind = bt.BackendKind.NVIDIA
							end
							movi @t1, 0x006d736d // "msm\0"
							if t0:32 == t1:32 then
								kind = bt.BackendKind.ADRENO
							end
							movi @t1, 0x74726976 // "virt"
							if t0:32 == t1:32 then
								kind = bt.BackendKind.FALLBACK
							end
							if kind == 0 then
								goto .close_miss
							end

							a0 := out
							a1 = bt.Adapter.SIZE
							invoke core._zero
							mem32[out + bt.Adapter.kind] = kind:32
							mem32[out + bt.Adapter.node_index] = nidx:32

							a0 = out
							a0 += bt.Adapter.name
							addr_stack @a1, frame.dname
							a2 = 31
							invoke core._copy

							t0 = 1000
							mem32[out + bt.Adapter.score] = t0:32
							if kind == bt.BackendKind.AMD then
								t0 = 0x1002
								mem32[out + bt.Adapter.vendor_id] = t0:32
								// Query AMDGPU_INFO_MEMORY for exact vram_bytes
								addr_stack @a0, frame.info
								a1 = drm.DrmAmdgpuInfo.SIZE
								invoke core._zero
								addr_stack @a0, frame.memi
								a1 = drm.DrmAmdgpuMemoryInfo.SIZE
								invoke core._zero
								addr_stack @t0, frame.info
								addr_stack @t1, frame.memi
								mem64[t0] = t1
								t1 = drm.DrmAmdgpuMemoryInfo.SIZE
								mem32[t0 + 8] = t1:32
								t1 = drm.AMDGPU_INFO_MEMORY
								mem32[t0 + 12] = t1:32
								a0 := fd
								movi @a1, drm.DRM_IOCTL_AMDGPU_INFO
								addr_stack @a2, frame.info
								sys_trap lsys.SYS_IOCTL
								if r0 >=s 0 then
									t0 = mem64[stack + frame.memi]
									mem64[out + bt.Adapter.vram_bytes] = t0
								end
								// Query AMDGPU_INFO_DEV_INFO for device_id & discrete vs APU (ids_flags & 1)
								addr_stack @a0, frame.info
								a1 = drm.DrmAmdgpuInfo.SIZE
								invoke core._zero
								addr_stack @a0, frame.devi
								a1 = drm.DrmAmdgpuInfoDevice.SIZE
								invoke core._zero
								addr_stack @t0, frame.info
								addr_stack @t1, frame.devi
								mem64[t0] = t1
								t1 = drm.DrmAmdgpuInfoDevice.SIZE
								mem32[t0 + 8] = t1:32
								t1 = drm.AMDGPU_INFO_DEV_INFO
								mem32[t0 + 12] = t1:32
								a0 := fd
								movi @a1, drm.DRM_IOCTL_AMDGPU_INFO
								addr_stack @a2, frame.info
								sys_trap lsys.SYS_IOCTL
								if r0 >=s 0 then
									t0:32 = mem32[stack + frame.devi + drm.DrmAmdgpuInfoDevice.device_id]
									mem32[out + bt.Adapter.device_id] = t0:32
									t0 = mem64[stack + frame.devi + drm.DrmAmdgpuInfoDevice.ids_flags]
									t0 &= 1
									movi @t1, AMD_FLAGS
									if t0 == 0 then
										t1 |= bt.CapFlags.DISCRETE
									end
									mem32[out + bt.Adapter.flags] = t1:32
									t1 = 1000
									if t0 == 0 then
										if pwr:32 == bt.Power.HIGH then
											t1 += 500
										end
									else
										if pwr:32 == bt.Power.LOW then
											t1 += 500
										end
									end
									t0 = mem64[out + bt.Adapter.vram_bytes]
									t0 >>= 28
									if t0 >u 400 then
										t0 = 400
									end
									t1 += t0
									mem32[out + bt.Adapter.score] = t1:32
								else
									goto .close_miss
								end
								// Reuse the device-info output storage; fixed VRS uses a GFX10.3-only register.
								addr_stack @a0, frame.devi
								a1 = drm.DrmAmdgpuInfoHwIp.SIZE
								invoke core._zero
								addr_stack @a2, frame.info
								t0 = drm.DrmAmdgpuInfoHwIp.SIZE
								mem32[a2 + drm.DrmAmdgpuInfo.return_size] = t0:32
								t0 = drm.AMDGPU_INFO_HW_IP_INFO
								mem32[a2 + drm.DrmAmdgpuInfo.query] = t0:32
								t0 = drm.AMDGPU_HW_IP_GFX
								mem32[a2 + drm.DrmAmdgpuInfo.param0] = t0:32
								a0 := fd
								movi @a1, drm.DRM_IOCTL_AMDGPU_INFO
								sys_trap lsys.SYS_IOCTL
								if r0 >=s 0 then
									t0:32 = mem32[stack + frame.devi + drm.DrmAmdgpuInfoHwIp.ip_discovery_version]
									t0:32 >>= 8
									if t0:32 == 0 then
										t0:32 = mem32[stack + frame.devi + drm.DrmAmdgpuInfoHwIp.hw_ip_version_major]
										t0:32 <<= 8
										t1:32 = mem32[stack + frame.devi + drm.DrmAmdgpuInfoHwIp.hw_ip_version_minor]
										t0:32 |= t1:32
									end
									if t0:32 == GFX10_3 then
										t0:32 = mem32[out + bt.Adapter.flags]
										t0:32 |= bt.CAP_VRS
										t0:32 |= bt.CAP_RASTER_MODES
										t0:32 |= bt.CAP_SAMPLER_STATE
										mem32[out + bt.Adapter.flags] = t0:32
									end
								end
							elseif kind == bt.BackendKind.INTEL then
								t0 = 0x8086
								mem32[out + bt.Adapter.vendor_id] = t0:32
								movi @t1, bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.DMABUF | bt.CapFlags.TIMESTAMPS
								mem32[out + bt.Adapter.flags] = t1:32
							elseif kind == bt.BackendKind.NVIDIA then
								t0 = 0x10de
								mem32[out + bt.Adapter.vendor_id] = t0:32
								movi @t1, bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.DMABUF | bt.CapFlags.TIMESTAMPS | bt.CapFlags.DISCRETE
								mem32[out + bt.Adapter.flags] = t1:32
							elseif kind == bt.BackendKind.ADRENO then
								t0 = 0x5143
								mem32[out + bt.Adapter.vendor_id] = t0:32
								movi @t1, bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CAP_DRAW_INDIRECT | bt.CapFlags.TIMESTAMPS | bt.CapFlags.GFX | bt.CapFlags.BCN | bt.CapFlags.ASTC
								mem32[out + bt.Adapter.flags] = t1:32
							end

							a0 := fd
							sys_trap lsys.SYS_CLOSE
							r0 = 1
							goto .done

							.close_miss:
							a0 := fd
							sys_trap lsys.SYS_CLOSE
							r0 = 0
							.done:
						end
						ret
					end

				if_abi aapcs64
					_probe_platform:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let out @ abi.s0, cap @ abi.s1, pwr @ abi.s2, cnt @ abi.s3, idx @ abi.s4
							let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(adps: dxg.D3dkmtAdapterInfo[8], enum_req: dxg.D3dkmtEnumAdapters3, qai: dxg.D3dkmtQueryAdapterInfo, close_req: dxg.D3dkmtCloseAdapter, atype: u32, found: u32, handle: u32, fd: u32, n_enum: u32), align 16
								out := a0
								cap:32 = a1:32
								pwr:32 = a2:32
								cnt = 0
								idx = 0
								while idx:32 <u 8 do
									if cnt:32 <u cap:32 then
										a0:32 = idx:32
										a1:32 = pwr:32
										a2 = cnt
										a2 <<= 6
										a2 += out
										invoke _probe_drm_node
										if r0 ~= 0 then
											cnt:32 += 1
										end
									end
									idx:32 += 1
								end
								// Probe /dev/dxg (WSL2) via direct ioctls (0 external text dependencies)
								if cnt:32 <u cap:32 then
									movi @a0, lsys.AT_FDCWD
									addr.near @a1, _s_dxg_path
									a2 = lsys.O_RDWR
									a3 = 0
									sys_trap lsys.SYS_OPENAT
									if r0 <s 0 then
										goto .done_cnt
									end
									mem32[stack + frame.fd] = r0:32
									t0 = 0
									mem64[stack + frame.enum_req + dxg.D3dkmtEnumAdapters3.filter] = t0
									t0 = 8
									mem32[stack + frame.enum_req + dxg.D3dkmtEnumAdapters3.adapter_count] = t0:32
									t0 = 0
									mem32[stack + frame.enum_req + dxg.D3dkmtEnumAdapters3.reserved] = t0:32
									addr_stack @t0, frame.adps
									mem64[stack + frame.enum_req + dxg.D3dkmtEnumAdapters3.adapters] = t0
									a0:32 = mem32[stack + frame.fd]
									movi @a1, dxg.LX_DXENUMADAPTERS3
									addr_stack @a2, frame.enum_req
									sys_trap lsys.SYS_IOCTL
									if r0 <s 0 then
										goto .close_cnt
									end
									t0:32 = mem32[stack + frame.enum_req + dxg.D3dkmtEnumAdapters3.adapter_count]
									if t0:32 == 0 then
										goto .close_cnt
									end
									if t0:32 >u 8 then
										t0 = 8
									end
									mem32[stack + frame.n_enum] = t0:32
									t0 = 0
									mem32[stack + frame.found] = t0:32
									idx = 0
									.dxg_lp:
									t0:32 = mem32[stack + frame.n_enum]
									if idx:32 >=u t0:32 then
										goto .dxg_done
									end
									movi @t0, dxg.D3dkmtAdapterInfo.SIZE
									t0 *= idx
									addr_stack @t1, frame.adps
									t1 += t0
									t0:32 = mem32[t1 + dxg.D3dkmtAdapterInfo.adapter_handle]
									if t0:32 ~= 0 then
										mem32[stack + frame.handle] = t0:32
										t1:32 = mem32[stack + frame.found]
										if t1:32 == 0 then
											t1 = 0
											mem32[stack + frame.atype] = t1:32
											mem32[stack + frame.qai + dxg.D3dkmtQueryAdapterInfo.adapter] = t0:32
											t1 = dxg.KMTQAITYPE_ADAPTERTYPE
											mem32[stack + frame.qai + dxg.D3dkmtQueryAdapterInfo.type] = t1:32
											addr_stack @t1, frame.atype
											mem64[stack + frame.qai + dxg.D3dkmtQueryAdapterInfo.private_data] = t1
											t1 = 4
											mem32[stack + frame.qai + dxg.D3dkmtQueryAdapterInfo.private_data_size] = t1:32
											t1 = 0
											mem32[stack + frame.qai + dxg.D3dkmtQueryAdapterInfo._pad0] = t1:32
											a0:32 = mem32[stack + frame.fd]
											movi @a1, dxg.LX_DXQUERYADAPTERINFO
											addr_stack @a2, frame.qai
											sys_trap lsys.SYS_IOCTL
											if r0 >=s 0 then
												t0:32 = mem32[stack + frame.atype]
												t0:32 &= dxg.ADAPTERTYPE_RENDER_SUPPORTED
												if t0:32 ~= 0 then
													t0:32 = mem32[stack + frame.atype]
													movi @t1:32, dxg.ADAPTERTYPE_COMPUTE_ONLY | dxg.ADAPTERTYPE_SOFTWARE_DEVICE
													t0:32 &= t1:32
													if t0:32 == 0 then
														t0 = 1
														mem32[stack + frame.found] = t0:32
													end
												end
											end
										end
										t0:32 = mem32[stack + frame.handle]
										mem32[stack + frame.close_req + dxg.D3dkmtCloseAdapter.adapter_handle] = t0:32
										a0:32 = mem32[stack + frame.fd]
										movi @a1, dxg.LX_DXCLOSEADAPTER
										addr_stack @a2, frame.close_req
										sys_trap lsys.SYS_IOCTL
									end
									idx:32 += 1
									goto .dxg_lp
									.dxg_done:
									t0:32 = mem32[stack + frame.found]
									if t0:32 == 0 then
										goto .close_cnt
									end
									a0:32 = mem32[stack + frame.fd]
									sys_trap lsys.SYS_CLOSE
									t0 = cnt
									t0 <<= 6
									a0 = out
									a0 += t0
									a1 = bt.Adapter.SIZE
									invoke core._zero
									t0 = cnt
									t0 <<= 6
									t0 += out
									t1 = bt.BackendKind.ADRENO
									mem32[t0 + bt.Adapter.kind] = t1:32
									t1 = 0x5143
									mem32[t0 + bt.Adapter.vendor_id] = t1:32
									movi @t1, bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CAP_DRAW_INDIRECT | bt.CapFlags.TIMESTAMPS | bt.CapFlags.GFX | bt.CapFlags.BCN | bt.CapFlags.ASTC | bt.CapFlags.HOST_WC
									mem32[t0 + bt.Adapter.flags] = t1:32
									t1 = 1000
									mem32[t0 + bt.Adapter.score] = t1:32
									a0 = t0
									a0 += bt.Adapter.name
									addr.near @a1, _s_adreno_dxg_name
									a2 = 12
									invoke core._copy
									cnt:32 += 1
									goto .done_cnt
									.close_cnt:
									a0:32 = mem32[stack + frame.fd]
									sys_trap lsys.SYS_CLOSE
								end
								.done_cnt:
								r0 := cnt
							end
							ret
						end
				else
					_probe_platform:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
							let out @ abi.s0, cap @ abi.s1, pwr @ abi.s2, cnt @ abi.s3, idx @ abi.s4
							let r0 @ abi.ret0
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
								out := a0
								cap:32 = a1:32
								pwr:32 = a2:32
								cnt = 0
								idx = 0
								while idx:32 <u 8 do
									if cnt:32 <u cap:32 then
										a0:32 = idx:32
										a1:32 = pwr:32
										a2 = cnt
										a2 <<= 6
										a2 += out
										invoke _probe_drm_node
										if r0 ~= 0 then
											cnt:32 += 1
										end
									end
									idx:32 += 1
								end
								r0 := cnt
							end
							ret
						end
				end

			elseif_abi darwin

				_probe_platform:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let out @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, align 16
							if a1:32 == 0 then
								r0 = 0
								goto .done
							end
							out := a0
							a1 = bt.Adapter.SIZE
							invoke core._zero
							t0 = bt.BackendKind.METAL
							mem32[out + bt.Adapter.kind] = t0:32
							t0 = 0x106b
							mem32[out + bt.Adapter.vendor_id] = t0:32
							movi @t0, bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CapFlags.HDR16F | bt.CapFlags.TIMESTAMPS | bt.CapFlags.GFX | bt.CAP_DRAW_INDIRECT
							mem32[out + bt.Adapter.flags] = t0:32
							t0 = 1000
							mem32[out + bt.Adapter.score] = t0:32
							a0 = out
							a0 += bt.Adapter.name
							addr.near @a1, _s_metal_name
							a2 = 12
							invoke core._copy
							r0 = 1
							.done:
						end
						ret
					end

			elseif_abi win64_a64

				_probe_platform:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let out @ abi.s0, cnt @ abi.s1, idx @ abi.s2, found @ abi.s3, fn_p @ abi.s4
						let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
						frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dxg_adps: dxg.D3dkmtAdapterInfo[8]), align 16
							if a1:32 == 0 then
								r0 = 0
								goto .done
							end
							out := a0
							a0 = 0
							addr_stack @a1, frame.dxg_adps
							a2 = 8
							addr @fn_p, dxgw.enum_adapters3
							invoke_ind @fn_p // advise:contract _cb_dxg_enum3
							if r1 <s 0 then
								r0 = 0
								goto .done
							end
							cnt:32 = r0:32
							if cnt:32 == 0 then
								r0 = 0
								goto .done
							end
							if cnt:32 >u 8 then
								cnt = 8
							end
							found = 0
							idx = 0
							while idx:32 <u cnt:32 do
								movi @t0, dxg.D3dkmtAdapterInfo.SIZE
								t0 *= idx
								addr_stack @t1, frame.dxg_adps
								t1 += t0
								a0:32 = mem32[t1 + dxg.D3dkmtAdapterInfo.adapter_handle]
								if a0:32 ~= 0 then
									if found:32 == 0 then
										addr @fn_p, dxgw.query_adapter_type
										invoke_ind @fn_p // advise:contract _cb_dxg_qtype
										if r1 >=s 0 then
											t0:32 = r0:32
											t0:32 &= dxg.ADAPTERTYPE_RENDER_SUPPORTED
											if t0:32 ~= 0 then
												t0:32 = r0:32
												movi @t1:32, dxg.ADAPTERTYPE_COMPUTE_ONLY | dxg.ADAPTERTYPE_SOFTWARE_DEVICE
												t0:32 &= t1:32
												if t0:32 == 0 then
													found = 1
												end
											end
										end
									end
									movi @t0, dxg.D3dkmtAdapterInfo.SIZE
									t0 *= idx
									addr_stack @t1, frame.dxg_adps
									t1 += t0
									a0:32 = mem32[t1 + dxg.D3dkmtAdapterInfo.adapter_handle]
									addr @fn_p, dxgw.close_adapter
									invoke_ind @fn_p // advise:contract _cb_dxg_close
								end
								idx:32 += 1
							end
							if found:32 == 0 then
								r0 = 0
								goto .done
							end
							a0 := out
							a1 = bt.Adapter.SIZE
							invoke core._zero
							t0 = bt.BackendKind.ADRENO
							mem32[out + bt.Adapter.kind] = t0:32
							t0 = 0x5143
							mem32[out + bt.Adapter.vendor_id] = t0:32
							movi @t0, bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CAP_DRAW_INDIRECT | bt.CapFlags.TIMESTAMPS | bt.CapFlags.GFX | bt.CapFlags.BCN | bt.CapFlags.ASTC
							mem32[out + bt.Adapter.flags] = t0:32
							t0 = 1000
							mem32[out + bt.Adapter.score] = t0:32
							a0 = out
							a0 += bt.Adapter.name
							addr.near @a1, _s_adreno_name
							a2 = 12
							invoke core._copy
							r0 = 1
							.done:
						end
						ret
					end

			elseif_abi win64

				_probe_platform:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1
						let out @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, abi.s0, align 16
							if a1:32 == 0 then
								r0 = 0
								goto .done
							end
							out := a0
							a1 = bt.Adapter.SIZE
							invoke core._zero
							t0 = bt.BackendKind.FALLBACK
							mem32[out + bt.Adapter.kind] = t0:32
							t0 = 900
							mem32[out + bt.Adapter.score] = t0:32
							r0 = 1
							.done:
						end
						ret
					end

			else

				_probe_platform:
					do
						let r0 @ abi.ret0
						r0 = 0
						ret
					end

			end

			// adapters(out_buf, cap, power, out_count) -> Status.OK / Status.INVALID
			adapters:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let out @ abi.s0, cap @ abi.s1, out_n @ abi.s2, cnt @ abi.s3
					let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
						if a3 == 0 then
							r0 = bt.Status.INVALID
							goto .done
						end
						if a1:32 >u 0 then
							if a0 == 0 then
								r0 = bt.Status.INVALID
								goto .done
							end
						end
						out := a0
						cap:32 = a1:32
						out_n := a3

						// Probe OS-native hardware adapters first
						a0 := out
						a1:32 = cap:32
						invoke _probe_platform
						cnt:32 = r0:32

						// Always append built-in multi-core SIMD CPU renderer (score = 100, above SIM=10, below real GPUs=900+)
						if cnt:32 <u cap:32 then
							a0 = cnt
							a0 <<= 6
							a0 += out
							a1 = bt.Adapter.SIZE
							invoke core._zero
							t0 = cnt
							t0 <<= 6
							t0 += out
							t1 = bt.BackendKind.CPU
							mem32[t0 + bt.Adapter.kind] = t1:32
							movi @t1, 0x53415048
							mem32[t0 + bt.Adapter.vendor_id] = t1:32
							movi @t1, bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CAP_DRAW_INDIRECT | bt.CAP_DISPATCH_INDIRECT | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.HDR16F | bt.CapFlags.TIMESTAMPS | bt.CapFlags.SW_EXEC | bt.CapFlags.GFX
							mem32[t0 + bt.Adapter.flags] = t1:32
							t1 = 100
							mem32[t0 + bt.Adapter.score] = t1:32
							a0 = t0
							a0 += bt.Adapter.name
							addr.near @a1, _s_cpu_name
							a2 = 12
							invoke core._copy
							cnt:32 += 1
						end

						// Always append built-in deterministic SIM adapter as universal fallback (score = 10)
						if cnt:32 <u cap:32 then
							a0 = cnt
							a0 <<= 6
							a0 += out
							a1 = bt.Adapter.SIZE
							invoke core._zero
							t0 = cnt
							t0 <<= 6
							t0 += out
							t1 = bt.BackendKind.SIM
							mem32[t0 + bt.Adapter.kind] = t1:32
							movi @t1, 0x53415048
							mem32[t0 + bt.Adapter.vendor_id] = t1:32
							movi @t1, bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CAP_DRAW_INDIRECT | bt.CAP_DISPATCH_INDIRECT | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.HDR16F | bt.CapFlags.TIMESTAMPS | bt.CapFlags.SW_EXEC
							mem32[t0 + bt.Adapter.flags] = t1:32
							t1 = 10
							mem32[t0 + bt.Adapter.score] = t1:32
							a0 = t0
							a0 += bt.Adapter.name
							addr.near @a1, _s_sim_name
							a2 = 12
							invoke core._copy
							cnt:32 += 1
						end

						if cnt:32 >u 1 then
							a0 := out
							a1:32 = cnt:32
							invoke _sort_adapters
						end
						mem32[out_n] = cnt:32
						r0 = bt.Status.OK
						.done:
					end
					ret
				end

			_s_render_pfx:  byte "/dev/dri/renderD"
			_s_cpu_name:    byte "bifrost-cpu", 0
			_s_sim_name:    byte "bifrost-sim", 0
			_s_metal_name:  byte "apple-metal", 0
			_s_adreno_name: byte "adreno-wddm", 0
			_s_adreno_dxg_name: byte "adreno-dxg", 0, 0
			_s_dxg_path:    byte "/dev/dxg", 0

			end
