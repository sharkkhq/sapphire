// std/gpu/rhi/backend_ruby.asm — Layer 2: Ruby Bare-Metal / Porygon Swapchain Pluggable Adapter
// Targets: `sysv_x64` & `aapcs64` (portable do ... end, zero hardcoded --gpu selector).
// Dependencies: std/gpu/rhi/device.asm, std/gpu/types.asm.
// Composes with std/gpu/swapchain.asm via caller-provided RubyBackendHooks.
// Zero hidden mutable globals. Emits 0 bytes on import. Pin-safe, <= 4 GP args, // hydro: annotated.

module_version 1, 0, 0

import "std/gpu/rhi/device.asm" as gd

// ---- Caller-Provided Ruby / Porygon / GpuSwapchain Callback Table (80 bytes, 10 slots) ----
struct RubyBackendHooks, layout=c
	slab_alloc:   u64 // +0  (gpu_dev, size, flags, out_slab) -> i32
	slab_free:    u64 // +8  (gpu_dev, slab) -> i32
	submit_cmd:   u64 // +16 (gpu_dev, cmd_buf) -> i32
	wait_fence:   u64 // +24 (gpu_dev, fence) -> i32
	swap_acquire: u64 // +32 (gpu_sw, gpu_dev) -> i32 (slot index or -err)
	swap_present: u64 // +40 (gpu_sw, gpu_dev, slot_idx) -> i32
	swap_resize:  u64 // +48 (gpu_sw, width, height) -> i32
	swap_destroy: u64 // +56 (gpu_sw, gpu_dev, win) -> i32
	dispatch_cb:  u64 // +64 (cmd, desc) -> i32
	draw_cb:      u64 // +72 (cmd, desc) -> i32
end
assert RubyBackendHooks.SIZE == 80

// ---- Caller-Owned Ruby Bare-Metal Backend Context (48 bytes) ----
struct RubyBackendCtx, layout=c
	hooks:    u64 // +0  const RubyBackendHooks*
	gpu_dev:  u64 // +8  GpuDevice*
	gpu_sw:   u64 // +16 GpuSwapchain*
	win_ptr:  u64 // +24 LinuxWindow*
	next_id:  u32 // +32
	flags:    u32 // +36
	_pad0:    u64 // +40
end
assert RubyBackendCtx.SIZE == 48

// ---- Typed Callback Contracts ----

contract cb_ruby_2
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract cb_ruby_3
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		// ---- Public Contracts (<= 4 GP args, pin-safe) ----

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
			clobbers  abi.volatile, flags
			stack_max 0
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
			clobbers  abi.volatile, flags
			stack_max 0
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
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
			stack_net 0
		end

		// hydro: function cmd_wait(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
		contract cmd_wait
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
			stack_net 0
		end

		// hydro: function cmd_dispatch(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDispatchDesc): i32
		contract cmd_dispatch
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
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
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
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
			clobbers  abi.volatile, flags
			stack_max 0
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
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
			stack_net 0
		end

		// hydro: function swap_present(sc: *gd.GfxSwapchain, tex: u64): i32
		contract swap_present
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
			stack_net 0
		end

		// hydro: function swap_resize(sc: *gd.GfxSwapchain, width: u32, height: u32): i32
		contract swap_resize
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
			stack_net 0
		end

		// hydro: function swap_destroy(sc: *gd.GfxSwapchain): i32
		contract swap_destroy
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 64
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
				let dev @ abi.arg0, desc @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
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
				t0 = gd.GFX_BACKEND_RUBY
				mem32[dev + gd.GfxDevice.backend_kind] = t0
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

		buf_create:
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
				t1 = mem32[t0 + RubyBackendCtx.next_id]
				t1 += 1
				mem32[t0 + RubyBackendCtx.next_id] = t1
				mem32[a2 + gd.GfxHandle.id] = t1
				t1 = 1
				mem32[a2 + gd.GfxHandle.gen] = t1
				r0 = gd.GFX_OK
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
				t1 = mem32[t0 + RubyBackendCtx.next_id]
				t1 += 1
				mem32[t0 + RubyBackendCtx.next_id] = t1
				mem32[a2 + gd.GfxHandle.id] = t1
				t1 = 1
				mem32[a2 + gd.GfxHandle.gen] = t1
				r0 = gd.GFX_OK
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
				t1 = mem32[t0 + RubyBackendCtx.next_id]
				t1 += 1
				mem32[t0 + RubyBackendCtx.next_id] = t1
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
				let a0 @ abi.arg0, a1 @ abi.arg1, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					if a1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[a0 + gd.GfxDevice.backend_state]
					if t1 ~= 0 then
						fn_p = mem64[t1 + RubyBackendCtx.hooks]
						if fn_p ~= 0 then
							fn_p = mem64[fn_p + RubyBackendHooks.submit_cmd]
							if fn_p ~= 0 then
								a0 = mem64[t1 + RubyBackendCtx.gpu_dev]
								invoke_ind @fn_p // advise:contract cb_ruby_2
								goto .done
							end
						end
					end
					r0 = gd.GFX_OK
					.done:
				end
				ret
			end

		cmd_wait:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					if a1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[a0 + gd.GfxDevice.backend_state]
					if t1 ~= 0 then
						fn_p = mem64[t1 + RubyBackendCtx.hooks]
						if fn_p ~= 0 then
							fn_p = mem64[fn_p + RubyBackendHooks.wait_fence]
							if fn_p ~= 0 then
								a0 = mem64[t1 + RubyBackendCtx.gpu_dev]
								a1 = mem64[a1 + gd.GfxCmdBuf.submitted_fence]
								invoke_ind @fn_p // advise:contract cb_ruby_2
								goto .done
							end
						end
					end
					r0 = gd.GFX_OK
					.done:
				end
				ret
			end

		cmd_dispatch:
			do
				let a0 @ abi.arg0, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[a0 + gd.GfxCmdBuf.dev]
					if t1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[t1 + gd.GfxDevice.backend_state]
					if t1 ~= 0 then
						fn_p = mem64[t1 + RubyBackendCtx.hooks]
						if fn_p ~= 0 then
							fn_p = mem64[fn_p + RubyBackendHooks.dispatch_cb]
							if fn_p ~= 0 then
								invoke_ind @fn_p // advise:contract cb_ruby_2
								goto .done
							end
						end
					end
					r0 = gd.GFX_OK
					.done:
				end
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
				let a0 @ abi.arg0, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[a0 + gd.GfxCmdBuf.dev]
					if t1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[t1 + gd.GfxDevice.backend_state]
					if t1 ~= 0 then
						fn_p = mem64[t1 + RubyBackendCtx.hooks]
						if fn_p ~= 0 then
							fn_p = mem64[fn_p + RubyBackendHooks.draw_cb]
							if fn_p ~= 0 then
								invoke_ind @fn_p // advise:contract cb_ruby_2
								goto .done
							end
						end
					end
					r0 = gd.GFX_OK
					.done:
				end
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
				let r0 @ abi.ret0
				r0 = gd.GFX_OK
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
				t0 = mem64[dev + gd.GfxDevice.backend_state]
				if t0 ~= 0 then
					t0 = mem64[t0 + RubyBackendCtx.gpu_sw]
					mem64[sc + gd.GfxSwapchain.native_sc] = t0
				end
				t0 = mem32[desc + gd.GfxSwapchainDesc.width]
				mem32[sc + gd.GfxSwapchain.width] = t0
				t0 = mem32[desc + gd.GfxSwapchainDesc.height]
				mem32[sc + gd.GfxSwapchain.height] = t0
				r0 = gd.GFX_OK
				ret
			end

		swap_acquire:
			do
				let out_s @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.s0, abi.lr, align 16
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					if a1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					out_s := a1
					t1 = mem64[a0 + gd.GfxSwapchain.dev]
					if t1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[t1 + gd.GfxDevice.backend_state]
					if t1 ~= 0 then
						fn_p = mem64[t1 + RubyBackendCtx.hooks]
						if fn_p ~= 0 then
							fn_p = mem64[fn_p + RubyBackendHooks.swap_acquire]
							if fn_p ~= 0 then
								a0 = mem64[t1 + RubyBackendCtx.gpu_sw]
								a1 = mem64[t1 + RubyBackendCtx.gpu_dev]
								invoke_ind @fn_p // advise:contract cb_ruby_2
								if r0:32 <s 0 then
									goto .done
								end
								r0 += 1
								mem32[out_s + gd.GfxHandle.id] = r0
								r0 = 1
								mem32[out_s + gd.GfxHandle.gen] = r0
								r0 = gd.GFX_OK
								goto .done
							end
						end
					end
					t1 = 1
					mem32[out_s + gd.GfxHandle.id] = t1
					mem32[out_s + gd.GfxHandle.gen] = t1
					r0 = gd.GFX_OK
					.done:
				end
				ret
			end

		swap_present:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[a0 + gd.GfxSwapchain.dev]
					if t1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[t1 + gd.GfxDevice.backend_state]
					if t1 ~= 0 then
						fn_p = mem64[t1 + RubyBackendCtx.hooks]
						if fn_p ~= 0 then
							fn_p = mem64[fn_p + RubyBackendHooks.swap_present]
							if fn_p ~= 0 then
								a2:32 := a1:32
								if a2:32 >u 0 then
									a2 -= 1
								end
								a0 = mem64[t1 + RubyBackendCtx.gpu_sw]
								a1 = mem64[t1 + RubyBackendCtx.gpu_dev]
								invoke_ind @fn_p // advise:contract cb_ruby_3
								goto .done
							end
						end
					end
					r0 = gd.GFX_OK
					.done:
				end
				ret
			end

		swap_resize:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					mem32[a0 + gd.GfxSwapchain.width] = a1
					mem32[a0 + gd.GfxSwapchain.height] = a2
					t1 = mem64[a0 + gd.GfxSwapchain.dev]
					if t1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[t1 + gd.GfxDevice.backend_state]
					if t1 ~= 0 then
						fn_p = mem64[t1 + RubyBackendCtx.hooks]
						if fn_p ~= 0 then
							fn_p = mem64[fn_p + RubyBackendHooks.swap_resize]
							if fn_p ~= 0 then
								a0 = mem64[t1 + RubyBackendCtx.gpu_sw]
								invoke_ind @fn_p // advise:contract cb_ruby_3
								goto .done
							end
						end
					end
					r0 = gd.GFX_OK
					.done:
				end
				ret
			end

		swap_destroy:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[a0 + gd.GfxSwapchain.dev]
					if t1 == 0 then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					t1 = mem64[t1 + gd.GfxDevice.backend_state]
					if t1 ~= 0 then
						fn_p = mem64[t1 + RubyBackendCtx.hooks]
						if fn_p ~= 0 then
							fn_p = mem64[fn_p + RubyBackendHooks.swap_destroy]
							if fn_p ~= 0 then
								a0 = mem64[t1 + RubyBackendCtx.gpu_sw]
								a1 = mem64[t1 + RubyBackendCtx.gpu_dev]
								a2 = mem64[t1 + RubyBackendCtx.win_ptr]
								invoke_ind @fn_p // advise:contract cb_ruby_3
								goto .done
							end
						end
					end
					r0 = gd.GFX_OK
					.done:
				end
				ret
			end

		end
