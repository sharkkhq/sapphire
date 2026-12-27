// std/gpu/rhi/backend_d3d12.asm — Layer 2: Direct3D 12 SM 6.6 Bindless Backend Adapter
// Targets: `win64_x64` & `win64_a64`.
// Dependencies: std/gpu/rhi/device.asm, std/abi/d3d12.asm, std/gpu/d3d12/rt.asm.
// Uses literal 0x400 | 0x800 for SM 6.6 bindless root signature flags (zero edits to d3d12.asm).
// Zero hidden mutable globals (caller owns D3d12BackendCtx). Emits 0 bytes on import.
// Pin-safe (never touches r15/x28/x18), <= 4 GP args, // hydro: annotated.

module_version 1, 0, 0

import "std/gpu/rhi/device.asm" as gd
import "std/abi/d3d12.asm" as d3d
import "std/gpu/d3d12/rt.hydro" as d12rt

// ---- Direct3D 12 Shader Model 6.6 Bindless Root Signature & Resource State Constants ----
D3D12_ROOT_SIG_FLAG_CBV_SRV_UAV_DIRECTLY_INDEXED = 0x400
D3D12_ROOT_SIG_FLAG_SAMPLER_DIRECTLY_INDEXED     = 0x800
D3D12_ROOT_SIG_FLAG_BINDLESS_SM66                = 0x400 | 0x800
D3D12_STATE_COMMON                               = 0
D3D12_STATE_GENERIC_READ                         = 0xAC3
D3D12_MAX_RESOURCES                              = 32

// ---- Caller-Owned Direct3D 12 Backend Context (352 bytes) ----
struct D3d12BackendCtx, layout=c
	device:         u64 // +0  ID3D12Device*
	queue:          u64 // +8  ID3D12CommandQueue*
	cmdlist:        u64 // +16 ID3D12GraphicsCommandList*
	fence:          u64 // +24 ID3D12Fence*
	fence_ev:       u64 // +32 HANDLE
	fence_val:      u64 // +40 u64
	srv_heap:       u64 // +48 ID3D12DescriptorHeap* (SM 6.6 bindless CBV/SRV/UAV heap)
	cur_res:        u64 // +56 ID3D12Resource*
	root_sig_flags: u32 // +64 D3D12_ROOT_SIG_FLAG_BINDLESS_SM66
	width:          u32 // +68
	height:         u32 // +72
	res_count:      u32 // +76
	wait_event_fn:  u64 // +80 WaitForSingleObject ptr
	_pad0:          u64 // +88
	resources:      u64[D3D12_MAX_RESOURCES] // +96..351 (256B persistent ID3D12Resource* table)
end
assert D3d12BackendCtx.SIZE == 352
assert D3d12BackendCtx.resources == 96

if_abi win64

	contract cb_d12_4
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 256
			stack_net 0
		end

		if_arch aarch64
			contract cb_d12_a64_5
				callback
					inputs    x0, x1, x2, x3, x4
					outputs   x0
					clobbers  abi.volatile, flags
					stack_max 256
					stack_net 0
				end
			end

			// ---- Public Contracts (<= 4 GP args, pin-safe on win64_x64 & win64_a64) ----

			// hydro: function get_ops(out_ops: *gd.GfxBackendOps)
			contract get_ops
				inputs    abi.arg0
				clobbers  abi.t0, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function dev_init(dev: *gd.GfxDevice, desc: *const gd.GfxDeviceDesc): i32
			contract dev_init
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function dev_close(dev: *gd.GfxDevice): i32
			contract dev_close
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function buf_create(dev: *gd.GfxDevice, desc: *const gd.GfxBufferDesc, out_h: *gd.GfxHandle): i32
			contract buf_create
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 384
				stack_net 0
			end

			// hydro: function buf_destroy(dev: *gd.GfxDevice, handle: u64): i32
			contract buf_destroy
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function buf_upload(dev: *gd.GfxDevice, handle: u64, src: *const u8, len: usize): i32
			contract buf_upload
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function buf_readback(dev: *gd.GfxDevice, handle: u64, dst: *u8, len: usize): i32
			contract buf_readback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function tex_create(dev: *gd.GfxDevice, desc: *const gd.GfxTexDesc, out_h: *gd.GfxHandle): i32
			contract tex_create
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 384
				stack_net 0
			end

			// hydro: function tex_destroy(dev: *gd.GfxDevice, handle: u64): i32
			contract tex_destroy
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function tex_readback(dev: *gd.GfxDevice, handle: u64, dst: *u8, dst_cap: usize): i32
			contract tex_readback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function pipe_create(dev: *gd.GfxDevice, desc: *const gd.GfxPipelineDesc, out_h: *gd.GfxHandle): i32
			contract pipe_create
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function pipe_destroy(dev: *gd.GfxDevice, handle: u64): i32
			contract pipe_destroy
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_begin(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
			contract cmd_begin
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_end(cmd: *gd.GfxCmdBuf): i32
			contract cmd_end
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_submit(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
			contract cmd_submit
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_wait(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
			contract cmd_wait
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_dispatch(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDispatchDesc): i32
			contract cmd_dispatch
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_begin_pass(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxPassDesc): i32
			contract cmd_begin_pass
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_draw(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDrawDesc): i32
			contract cmd_draw
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_end_pass(cmd: *gd.GfxCmdBuf): i32
			contract cmd_end_pass
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function cmd_barrier(cmd: *gd.GfxCmdBuf, flags: u32): i32
			contract cmd_barrier
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 320
				stack_net 0
			end

			// hydro: function swap_init(dev: *gd.GfxDevice, sc: *gd.GfxSwapchain, desc: *const gd.GfxSwapchainDesc): i32
			contract swap_init
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function swap_acquire(sc: *gd.GfxSwapchain, out_tex: *gd.GfxHandle): i32
			contract swap_acquire
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function swap_present(sc: *gd.GfxSwapchain, tex: u64): i32
			contract swap_present
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function swap_resize(sc: *gd.GfxSwapchain, width: u32, height: u32): i32
			contract swap_resize
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function swap_destroy(sc: *gd.GfxSwapchain): i32
			contract swap_destroy
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			region text, align=16

			get_ops:
				do
					let out @ abi.arg0, fn_p @ abi.t0
					if out == 0 then
						ret
					end
					addr.near @fn_p, dev_init
					mem64[out + gd.GfxBackendOps.dev_init] = fn_p
					addr.near @fn_p, dev_close
					mem64[out + gd.GfxBackendOps.dev_close] = fn_p
					addr.near @fn_p, buf_create
					mem64[out + gd.GfxBackendOps.buf_create] = fn_p
					addr.near @fn_p, buf_destroy
					mem64[out + gd.GfxBackendOps.buf_destroy] = fn_p
					addr.near @fn_p, buf_upload
					mem64[out + gd.GfxBackendOps.buf_upload] = fn_p
					addr.near @fn_p, buf_readback
					mem64[out + gd.GfxBackendOps.buf_readback] = fn_p
					addr.near @fn_p, tex_create
					mem64[out + gd.GfxBackendOps.tex_create] = fn_p
					addr.near @fn_p, tex_destroy
					mem64[out + gd.GfxBackendOps.tex_destroy] = fn_p
					addr.near @fn_p, tex_readback
					mem64[out + gd.GfxBackendOps.tex_readback] = fn_p
					addr.near @fn_p, pipe_create
					mem64[out + gd.GfxBackendOps.pipe_create] = fn_p
					addr.near @fn_p, pipe_destroy
					mem64[out + gd.GfxBackendOps.pipe_destroy] = fn_p
					addr.near @fn_p, cmd_begin
					mem64[out + gd.GfxBackendOps.cmd_begin] = fn_p
					addr.near @fn_p, cmd_end
					mem64[out + gd.GfxBackendOps.cmd_end] = fn_p
					addr.near @fn_p, cmd_submit
					mem64[out + gd.GfxBackendOps.cmd_submit] = fn_p
					addr.near @fn_p, cmd_wait
					mem64[out + gd.GfxBackendOps.cmd_wait] = fn_p
					addr.near @fn_p, cmd_dispatch
					mem64[out + gd.GfxBackendOps.cmd_dispatch] = fn_p
					addr.near @fn_p, cmd_begin_pass
					mem64[out + gd.GfxBackendOps.cmd_begin_pass] = fn_p
					addr.near @fn_p, cmd_draw
					mem64[out + gd.GfxBackendOps.cmd_draw] = fn_p
					addr.near @fn_p, cmd_end_pass
					mem64[out + gd.GfxBackendOps.cmd_end_pass] = fn_p
					addr.near @fn_p, cmd_barrier
					mem64[out + gd.GfxBackendOps.cmd_barrier] = fn_p
					addr.near @fn_p, swap_init
					mem64[out + gd.GfxBackendOps.swap_init] = fn_p
					addr.near @fn_p, swap_acquire
					mem64[out + gd.GfxBackendOps.swap_acquire] = fn_p
					addr.near @fn_p, swap_present
					mem64[out + gd.GfxBackendOps.swap_present] = fn_p
					addr.near @fn_p, swap_resize
					mem64[out + gd.GfxBackendOps.swap_resize] = fn_p
					addr.near @fn_p, swap_destroy
					mem64[out + gd.GfxBackendOps.swap_destroy] = fn_p
					ret
				end

			dev_init:
				do
					let dev @ abi.arg0, desc @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
					if dev == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					if desc == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					t0 = mem64[desc + gd.GfxDeviceDesc.native_ctx]
					if t0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					mem64[dev + gd.GfxDevice.backend_state] = t0
					mem64[dev + gd.GfxDevice.native_ctx] = t0
					t1 = D3D12_ROOT_SIG_FLAG_BINDLESS_SM66
					mem32[t0 + D3d12BackendCtx.root_sig_flags] = t1
					t1 = gd.GFX_BACKEND_D3D12
					mem32[dev + gd.GfxDevice.backend_kind] = t1
					r0 = gd.GFX_OK
					ret
				end

			dev_close:
				do
					let dev @ abi.arg0, z @ abi.t0, r0 @ abi.ret0
					if dev == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					z = 0
					mem64[dev + gd.GfxDevice.backend_state] = z
					r0 = gd.GFX_OK
					ret
				end

			// buf_create: calls d12rt.create_buffer(dev, size, heap_type, init_state, &ctx.resources[slot])
			// and verifies HRESULT >= 0 before persisting handle.
			buf_create:
				if_arch x86_64
					frame save rbx, rsi, rdi, r12, outargs 48, align 16
						test rcx, rcx
						jz .bc_inval
						test rdx, rdx
						jz .bc_inval
						test r8, r8
						jz .bc_inval
						mov rbx, [rcx + gd.GfxDevice.backend_state]
						test rbx, rbx
						jz .bc_inval
						mov esi, [rbx + D3d12BackendCtx.res_count]
						cmp esi, D3D12_MAX_RESOURCES
						jae .bc_oom
						mov rdi, r8                 // out_h
						mov r12, rdx                // desc
						mov rcx, [rbx + D3d12BackendCtx.device]
						test rcx, rcx
						jz .bc_commit
						mov rdx, [r12 + gd.GfxBufferDesc.size]
						test rdx, rdx
						jz .bc_inval
						mov eax, [r12 + gd.GfxBufferDesc.usage]
						test eax, gd.GFX_BUF_HOST_VISIBLE
						jz .bc_default
						mov r8d, d3d.D3D12_HEAP_TYPE_UPLOAD
						mov r9d, D3D12_STATE_GENERIC_READ
						jmp .bc_call
					.bc_default:
						mov r8d, d3d.D3D12_HEAP_TYPE_DEFAULT
						xor r9d, r9d
					.bc_call:
						lea rax, [rbx + D3d12BackendCtx.resources + rsi * 8]
						mov [rsp + 32], rax
						call d12rt.create_buffer
						test eax, eax
						js .bc_oom
					.bc_commit:
						add esi, 1
						mov [rbx + D3d12BackendCtx.res_count], esi
						mov [rdi + gd.GfxHandle.id], esi
						mov dword [rdi + gd.GfxHandle.gen], 1
						xor eax, eax
						jmp .bc_done
					.bc_inval:
						mov eax, gd.GFX_ERR_INVAL
						jmp .bc_done
					.bc_oom:
						mov eax, gd.GFX_ERR_OOM
					.bc_done:
					end
					ret
				elseif_arch aarch64
					frame save x19, x20, x21, x22, x29, x30, align 16
						cbz x0, .bc_inval
						cbz x1, .bc_inval
						cbz x2, .bc_inval
						ldr x19, [x0, gd.GfxDevice.backend_state]
						cbz x19, .bc_inval
						ldr w20, [x19, D3d12BackendCtx.res_count]
						cmp w20, D3D12_MAX_RESOURCES
						b.hs .bc_oom
						mov x21, x2                 // out_h
						mov x22, x1                 // desc
						ldr x0, [x19, D3d12BackendCtx.device]
						cbz x0, .bc_commit
						ldr x1, [x22, gd.GfxBufferDesc.size]
						cbz x1, .bc_inval
						ldr w9, [x22, gd.GfxBufferDesc.usage]
						tst w9, gd.GFX_BUF_HOST_VISIBLE
						b.eq .bc_default
						mov w2, d3d.D3D12_HEAP_TYPE_UPLOAD
						mov w3, D3D12_STATE_GENERIC_READ
						b .bc_call
					.bc_default:
						mov w2, d3d.D3D12_HEAP_TYPE_DEFAULT
						mov w3, D3D12_STATE_COMMON
					.bc_call:
						add x4, x19, D3d12BackendCtx.resources
						add x4, x4, x20, lsl 3
						adr x9, d12rt.create_buffer
						blr x9 // advise:contract cb_d12_a64_5
						tbnz w0, 31, .bc_oom
					.bc_commit:
						add w20, w20, 1
						str w20, [x19, D3d12BackendCtx.res_count]
						str w20, [x21, gd.GfxHandle.id]
						mov w9, 1
						str w9, [x21, gd.GfxHandle.gen]
						mov x0, gd.GFX_OK
						b .bc_done
					.bc_inval:
						mov x0, gd.GFX_ERR_INVAL
						b .bc_done
					.bc_oom:
						mov x0, gd.GFX_ERR_OOM
					.bc_done:
					end
					ret
				end

			buf_destroy:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			buf_upload:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			buf_readback:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			tex_create:
				do
					let ctx_s @ abi.s0, out_h @ abi.s1, slot_s @ abi.s2
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let t0 @ abi.t0, r0 @ abi.ret0
					frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
						if a0 == 0 then
							r0 = gd.GFX_ERR_INVAL
							goto .done
						end
						if a1 == 0 then
							r0 = gd.GFX_ERR_INVAL
							goto .done
						end
						if a2 == 0 then
							r0 = gd.GFX_ERR_INVAL
							goto .done
						end
						ctx_s = mem64[a0 + gd.GfxDevice.backend_state]
						if ctx_s == 0 then
							r0 = gd.GFX_ERR_INVAL
							goto .done
						end
						slot_s = mem32[ctx_s + D3d12BackendCtx.res_count]
						if slot_s >=u D3D12_MAX_RESOURCES then
							r0 = gd.GFX_ERR_OOM
							goto .done
						end
						out_h := a2
						a0 = mem64[ctx_s + D3d12BackendCtx.device]
						if a0 ~= 0 then
							a2 = mem32[a1 + gd.GfxTexDesc.format]
							if a2 == gd.GFX_FMT_D32_FLOAT then
								a2 = mem32[a1 + gd.GfxTexDesc.height]
								a1 = mem32[a1 + gd.GfxTexDesc.width]
								a3 := slot_s
								a3 <<= 3
								a3 += D3d12BackendCtx.resources
								a3 += ctx_s
								addr @t0, d12rt.create_depth_texture
								invoke_ind @t0 // advise:contract cb_d12_4
								if r0:32 <s 0 then
									r0 = gd.GFX_ERR_OOM
									goto .done
								end
							end
						end
						slot_s += 1
						mem32[ctx_s + D3d12BackendCtx.res_count] = slot_s
						mem32[out_h + gd.GfxHandle.id] = slot_s
						t0 = 1
						mem32[out_h + gd.GfxHandle.gen] = t0
						r0 = gd.GFX_OK
						.done:
					end
					ret
				end

			tex_destroy:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			tex_readback:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			pipe_create:
				do
					let a0 @ abi.arg0, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					if a2 == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					t0 = mem64[a0 + gd.GfxDevice.backend_state]
					if t0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					t1 = mem32[t0 + D3d12BackendCtx.res_count]
					if t1 >=u D3D12_MAX_RESOURCES then
						r0 = gd.GFX_ERR_OOM
						ret
					end
					t1 += 1
					mem32[t0 + D3d12BackendCtx.res_count] = t1
					mem32[a2 + gd.GfxHandle.id] = t1
					t1 = 1
					mem32[a2 + gd.GfxHandle.gen] = t1
					r0 = gd.GFX_OK
					ret
				end

			pipe_destroy:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			cmd_begin:
				do
					let dev @ abi.arg0, cmd @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
					if dev == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					if cmd == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					mem64[cmd + gd.GfxCmdBuf.dev] = dev
					t0 = 1
					mem32[cmd + gd.GfxCmdBuf.in_recording] = t0
					r0 = gd.GFX_OK
					ret
				end

			cmd_end:
				do
					let cmd @ abi.arg0, z @ abi.t0, r0 @ abi.ret0
					if cmd == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					z = 0
					mem32[cmd + gd.GfxCmdBuf.in_recording] = z
					r0 = gd.GFX_OK
					ret
				end

			cmd_submit:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					if a1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					r0 = gd.GFX_OK
					ret
				end

			cmd_wait:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					if a1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					r0 = gd.GFX_OK
					ret
				end

			cmd_dispatch:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			cmd_begin_pass:
				do
					let cmd @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
					if cmd == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					t0 = 1
					mem32[cmd + gd.GfxCmdBuf.in_pass] = t0
					r0 = gd.GFX_OK
					ret
				end

			cmd_draw:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			cmd_end_pass:
				do
					let cmd @ abi.arg0, z @ abi.t0, r0 @ abi.ret0
					if cmd == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					z = 0
					mem32[cmd + gd.GfxCmdBuf.in_pass] = z
					r0 = gd.GFX_OK
					ret
				end

			cmd_barrier:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let t0 @ abi.t0, r0 @ abi.ret0
					frame save abi.lr, align 16
						if a0 == 0 then
							r0 = gd.GFX_ERR_INVAL
							goto .done
						end
						t0 = mem64[a0 + gd.GfxCmdBuf.dev]
						if t0 ~= 0 then
							t0 = mem64[t0 + gd.GfxDevice.backend_state]
							if t0 ~= 0 then
								a0 = mem64[t0 + D3d12BackendCtx.cmdlist]
								a1 = mem64[t0 + D3d12BackendCtx.cur_res]
								if a0 ~= 0 then
									if a1 ~= 0 then
										a2 = d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
										a3 = d3d.D3D12_RESOURCE_STATE_COPY_SOURCE
										addr @t0, d12rt.transition_resource
										invoke_ind @t0 // advise:contract cb_d12_4
									end
								end
							end
						end
						r0 = gd.GFX_OK
						.done:
					end
					ret
				end

			swap_init:
				do
					let dev @ abi.arg0, sc @ abi.arg1, desc @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
					if dev == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					if sc == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					if desc == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					mem64[sc + gd.GfxSwapchain.dev] = dev
					t0 = mem64[desc + gd.GfxSwapchainDesc.win_handle]
					mem64[sc + gd.GfxSwapchain.win_handle] = t0
					t0 = mem32[desc + gd.GfxSwapchainDesc.width]
					mem32[sc + gd.GfxSwapchain.width] = t0
					t0 = mem32[desc + gd.GfxSwapchainDesc.height]
					mem32[sc + gd.GfxSwapchain.height] = t0
					r0 = gd.GFX_OK
					ret
				end

			swap_acquire:
				do
					let sc @ abi.arg0, out_t @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
					if sc == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					if out_t == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					t0 = mem32[sc + gd.GfxSwapchain.cur_index]
					t0 += 1
					mem32[out_t + gd.GfxHandle.id] = t0
					t0 = 1
					mem32[out_t + gd.GfxHandle.gen] = t0
					r0 = gd.GFX_OK
					ret
				end

			swap_present:
				do
					let sc @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
					if sc == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					t0 = mem32[sc + gd.GfxSwapchain.cur_index]
					t0 += 1
					mem32[sc + gd.GfxSwapchain.cur_index] = t0
					r0 = gd.GFX_OK
					ret
				end

			swap_resize:
				do
					let sc @ abi.arg0, nw @ abi.arg1, nh @ abi.arg2, r0 @ abi.ret0
					if sc == 0 then
						r0 = gd.GFX_ERR_INVAL
						ret
					end
					mem32[sc + gd.GfxSwapchain.width] = nw
					mem32[sc + gd.GfxSwapchain.height] = nh
					r0 = gd.GFX_OK
					ret
				end

			swap_destroy:
				do
					let r0 @ abi.ret0
					r0 = gd.GFX_OK
					ret
				end

			end

		end
