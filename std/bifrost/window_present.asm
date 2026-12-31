// std/bifrost/window_present.asm — Layer 2: Cross-OS Desktop Window Presenter for Bifrost Swapchain
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Connects Bifrost `Swapchain` directly to Sapphire's unified `std/os/window.asm` (Wayland, X11, Win32, macOS).
// Supports arbitrary non-64px-aligned widths natively (zero extra copy), CSD vertical offset (`chrome_h`),
// HiDPI `backing_scale`, automatic `sync_window` resize, and zero-copy Wayland `zwp_linux_dmabuf_v1` presentation.
// Zero hidden globals, 0 bytes emitted on import, pin-safe, <= 4 GP args, // hydro: annotated.

module_version 1, 0, 0

import "../abi/window.asm" as wabi
import "../os/window.asm" as oswin
import "types.asm" as bt
import "core.asm" as core
import "bifrost.asm" as bf
import "swapchain.asm" as sw
if_abi linux
	import "../os/linux_window.asm" as lwin
end

DRM_FORMAT_XRGB8888 = 0x34325258
DRM_FORMAT_ARGB8888 = 0x34325241
DRM_FORMAT_ABGR8888 = 0x34324241

// Optional DMA-BUF exporter callback: export_cb(dev: arg0, slab: arg1, out_fd: arg2) -> Status.OK / -err
contract cb_export_dmabuf
	callback
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_net 0
	end

	// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

	// hydro: function present_window(win: *wabi.Window, bb: *const bt.Backbuffer): i32
	contract present_window
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 832
		stack_net 0
	end

	// hydro: function present_window_offset(win: *wabi.Window, bb: *const bt.Backbuffer, y_off: u32): i32
	contract present_window_offset
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end

	// hydro: function present_window_packed(win: *wabi.Window, bb: *const bt.Backbuffer, scratch_tight: *u8, scratch_cap: u64): i32
	contract present_window_packed
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end

	// hydro: function backing_scale(win: *const wabi.Window): u32
	contract backing_scale
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function sync_window(sc: *bt.Swapchain, win: *const wabi.Window): i32
	contract sync_window
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	// hydro: function attach_dmabuf(sc: *bt.Swapchain, export_cb: u64): i32
	contract attach_dmabuf
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 640
		stack_net 0
	end

	// hydro: function detach_dmabuf(sc: *bt.Swapchain): i32
	contract detach_dmabuf
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 480
		stack_net 0
	end

	// hydro: function present_swapchain(sc: *bt.Swapchain, cmd: *bt.Cmd, bb: *const bt.Backbuffer): i32
	contract present_swapchain
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 896
		stack_net 0
	end

	// Internal: stream WC-mapped backbuffer rows into the active Wayland wl_shm backbuffer
	// using the 64B NEON/SSE2 copy_wc_to_wb helper, then commit the wl_buffer.
	contract _present_wl_wc
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 640
		stack_net 0
	end

	region text, align=16

	if_abi linux
		_present_wl_wc:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let win @ abi.s0, bb @ abi.s1, yoff @ abi.s2, lw @ abi.s3, src @ abi.s4
				let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst: u64, row_b: u64, pitch: u64, h: u32, row: u32), align 16
					win := a0
					bb := a1
					yoff:32 = a2:32
					if win == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if bb == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[bb + bt.Backbuffer.cpu_va]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					src := t0
					lw = mem64[win + wabi.Window.backend_storage]
					if lw == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0:32 = mem32[bb + bt.Backbuffer.width]
					if t0:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					movi @t1:32, 16384
					if t0:32 >u t1:32 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t1:32 = mem32[win + wabi.Window.client_w]
					if t0:32 ~= t1:32 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t1:32 = mem32[bb + bt.Backbuffer.height]
					if t1:32 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					mem32[stack + frame.h] = t1:32
					a3 = yoff
					a3 += t1
					t1:32 = mem32[win + wabi.Window.client_h]
					if a3 >u t1 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 <<= 2
					mem64[stack + frame.row_b] = t0
					t1:32 = mem32[bb + bt.Backbuffer.pitch]
					if t1:32 <u t0:32 then
						r0 = bt.Status.INVALID
						goto .done
					end
					mem64[stack + frame.pitch] = t1
					a0 := lw
					invoke lwin.backbuf_ptr
					if r0 == 0 then
						r0 = bt.Status.IO
						goto .done
					end
					mem64[stack + frame.dst] = r0
					t0 = yoff
					t1 = mem64[stack + frame.row_b]
					t0 *= t1
					t1 = mem64[stack + frame.dst]
					t1 += t0
					mem64[stack + frame.dst] = t1
					t0 = 0
					mem32[stack + frame.row] = t0:32
					.row_lp:
					t0:32 = mem32[stack + frame.row]
					t1:32 = mem32[stack + frame.h]
					if t0:32 >=u t1:32 then
						goto .rows_done
					end
					a0 = mem64[stack + frame.dst]
					a1 := src
					a2 = mem64[stack + frame.row_b]
					invoke bf.copy_wc_to_wb
					t0 = mem64[stack + frame.pitch]
					src += t0
					t0 = mem64[stack + frame.row_b]
					t1 = mem64[stack + frame.dst]
					t1 += t0
					mem64[stack + frame.dst] = t1
					t0:32 = mem32[stack + frame.row]
					t0:32 += 1
					mem32[stack + frame.row] = t0:32
					goto .row_lp
					.rows_done:
					a0 := lw
					invoke lwin.commit_backbuf
					if r0 <s 0 then
						r0 = bt.Status.IO
					else
						r0 = bt.Status.OK
					end
					.done:
				end
				ret
			end
	else
		_present_wl_wc:
			do
				let r0 @ abi.ret0
				r0 = bt.Status.UNSUPPORTED
				ret
			end
	end

	// present_window(win: arg0, bb: arg1) -> Status.OK / -err
	// Stride-aware across Wayland, X11, Win32, and macOS (handles arbitrary non-64px-aligned widths natively!).
	// Compatible directly with `bf.set_presenter(&sc, &wp.present_window)`!
	present_window:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			frame save abi.lr, align 16
				a2 = 0
				invoke present_window_offset
			end
			ret
		end

	// present_window_offset(win: arg0, bb: arg1, y_off: arg2) -> Status.OK / -err
	// Presents Backbuffer with optional vertical offset `y_off` (e.g., Swapchain.chrome_h = 28px CSD titlebar).
	present_window_offset:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, locals(surf: wabi.Surface, dmg: wabi.DamageRect), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[a1 + bt.Backbuffer.cpu_va]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				// Host-WC CPU-mapped swapchain surface -> wl_shm: use 64B NEON/SSE2 streaming copy
				t1:32 = mem32[a1 + bt.Backbuffer.flags]
				t1:32 &= bt.CAP_HOST_WC
				if t1:32 ~= 0 then
					t1:32 = mem32[a0 + wabi.Window.backend_id]
					if t1:32 == wabi.WIN_BACKEND_WAYLAND then
						invoke _present_wl_wc
						goto .done
					end
				end
				mem64[stack + frame.surf + wabi.Surface.pixels] = t0
				t0:32 = mem32[a1 + bt.Backbuffer.width]
				mem32[stack + frame.surf + wabi.Surface.width] = t0:32
				mem32[stack + frame.dmg + wabi.DamageRect.w] = t0:32
				t1:32 = mem32[a1 + bt.Backbuffer.height]
				mem32[stack + frame.surf + wabi.Surface.height] = t1:32
				mem32[stack + frame.dmg + wabi.DamageRect.h] = t1:32
				t0:32 = mem32[a1 + bt.Backbuffer.pitch]
				mem32[stack + frame.surf + wabi.Surface.stride_bytes] = t0:32
				t0 *= t1
				mem64[stack + frame.surf + wabi.Surface.byte_len] = t0
				t0 = 0
				mem32[stack + frame.surf + wabi.Surface._reserved] = t0:32
				mem32[stack + frame.dmg + wabi.DamageRect.x] = t0:32
				mem32[stack + frame.dmg + wabi.DamageRect.y] = a2:32

				addr_stack @a1, frame.surf
				if a2:32 ~= 0 then
					addr_stack @a2, frame.dmg
				else
					a2 = 0
				end
				a3 = 0
				invoke oswin.present
				if r0 <s 0 then
					r0 = bt.Status.IO
				else
					r0 = bt.Status.OK
				end
				.done:
			end
			ret
		end

	// present_window_packed(win, bb, scratch_tight, scratch_cap) -> Status.OK / -err
	// Legacy compatibility helper: packs 256B-aligned rows into scratch_tight when provided, or calls
	// stride-aware present_window directly when pitch == width * 4 or scratch_tight == 0.
	present_window_packed:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let win @ abi.s0, bb @ abi.s1, dst @ abi.s2, row @ abi.s3, row_b @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(surf: wabi.Surface, src: u64, h: u32, pitch: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				win := a0
				bb := a1
				dst := a2

				row_b:32 = mem32[bb + bt.Backbuffer.width]
				row_b <<= 2
				t0:32 = mem32[bb + bt.Backbuffer.pitch]
				if t0:32 == row_b:32 then
					a0 := win
					a1 := bb
					invoke present_window
					goto .done
				end
				if dst == 0 then
					a0 := win
					a1 := bb
					invoke present_window
					goto .done
				end
				t1:32 = mem32[bb + bt.Backbuffer.height]
				mem32[stack + frame.h] = t1:32
				mem32[stack + frame.pitch] = t0:32
				t0 = row_b
				t0 *= t1
				if t0 >u a3 then
					r0 = bt.Status.OOM
					goto .done
				end

				t0 = mem64[bb + bt.Backbuffer.cpu_va]
				mem64[stack + frame.src] = t0
				row = 0
				.rlp:
				t0:32 = mem32[stack + frame.h]
				if row:32 <u t0:32 then
					t0 = mem64[stack + frame.src]
					a0 := dst
					a1 := t0
					a2 := row_b
					invoke bf.copy_wc_to_wb
					t1:32 = mem32[stack + frame.pitch]
					t0 = mem64[stack + frame.src]
					t0 += t1
					mem64[stack + frame.src] = t0
					dst += row_b
					row:32 += 1
					goto .rlp
				end

				t0 = row_b
				t1:32 = mem32[stack + frame.h]
				t0 *= t1
				dst -= t0
				mem64[stack + frame.surf + wabi.Surface.pixels] = dst
				t1:32 = mem32[bb + bt.Backbuffer.width]
				mem32[stack + frame.surf + wabi.Surface.width] = t1:32
				t1:32 = mem32[stack + frame.h]
				mem32[stack + frame.surf + wabi.Surface.height] = t1:32
				mem32[stack + frame.surf + wabi.Surface.stride_bytes] = row_b:32
				mem64[stack + frame.surf + wabi.Surface.byte_len] = t0
				t0 = 0
				mem32[stack + frame.surf + wabi.Surface._reserved] = t0:32
				a0 := win
				addr_stack @a1, frame.surf
				a2 = 0
				a3 = 0
				invoke oswin.present
				if r0 <s 0 then
					r0 = bt.Status.IO
				else
					r0 = bt.Status.OK
				end
				.done:
			end
			ret
		end

	// backing_scale(win: arg0) -> Q24.8 HiDPI scale (256 = 1.0x, 512 = 2.0x)
	backing_scale:
		do
			frame save abi.lr, align 16
				invoke oswin.backing_scale
			end
			ret
		end

	// sync_window(sc: arg0, win: arg1) -> 1 if resized, 0 if unchanged, < 0 on error
	// Swapchain and chrome_h are backing pixels; AppKit reports client dimensions in points.
	sync_window:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				let chain @ abi.s0, window @ abi.s1
				chain := a0
				window := a1
				t0:32 = mem32[window + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_MACOS then
					a0 := window
					invoke oswin.backing_scale
					t0:32 = mem32[window + wabi.Window.client_w]
					t1:32 = mem32[window + wabi.Window.client_h]
					t0 *= r0
					t1 *= r0
					t0 += 128
					t1 += 128
					t0 >>= 8
					t1 >>= 8
					a0 := chain
				else
					t0:32 = mem32[window + wabi.Window.client_w]
					t1:32 = mem32[window + wabi.Window.client_h]
				end
				if t0:32 == 0 then
					r0 = 0
					goto .done
				end
				if t1:32 == 0 then
					r0 = 0
					goto .done
				end
				a2:32 = mem32[a0 + bt.Swapchain.chrome_h]
				if t1:32 >u a2:32 then
					t1:32 -= a2:32
				else
					t1:32 = 1
				end
				a2:32 = mem32[a0 + bt.Swapchain.width]
				if t0:32 == a2:32 then
					a2:32 = mem32[a0 + bt.Swapchain.height]
					if t1:32 == a2:32 then
						r0 = 0
						goto .done
					end
				end
				a1:32 = t0:32
				a2:32 = t1:32
				invoke sw.resize
				if r0 == bt.Status.OK then
					r0 = 1
				end
				.done:
			end
			ret
		end

	// attach_dmabuf(sc: arg0, export_cb: arg1) -> Status.OK (zero-copy active) or Status.UNSUPPORTED (SHM fallback)
	// Exports each SwapSlot slab via export_cb(dev, &slot.slab, &fd) and creates Wayland zwp_linux_dmabuf_v1 buffers.
	// Note: disabled automatically when chrome_h != 0 (CSD titlebar requires SHM compositing).
	attach_dmabuf:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let sc @ abi.s0, exp_fn @ abi.s1, win @ abi.s2, idx @ abi.s3, sl @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dmabuf_fd: i32, _p0: u32, ddesc: oswin.DmabufDesc), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				sc := a0
				exp_fn := a1
				win = mem64[sc + bt.Swapchain.win]
				if win == 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				t0:32 = mem32[sc + bt.Swapchain.chrome_h]
				if t0:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				a0 := win
				invoke oswin.has_dmabuf
				if r0 == 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end

				idx = 0
				.lp:
				t0:32 = mem32[sc + bt.Swapchain.slot_count]
				if idx:32 >=u t0:32 then
					t0:32 = 1
					mem32[sc + bt.Swapchain.use_dmabuf] = t0:32
					r0 = bt.Status.OK
					goto .done
				end
				movi @t1, bt.SwapSlot.SIZE
				sl := idx
				sl *= t1
				t1 = mem64[sc + bt.Swapchain.slots]
				sl += t1

				movi @t0:32, -1
				mem32[stack + frame.dmabuf_fd] = t0:32
				a0 = mem64[sc + bt.Swapchain.dev]
				a1 := sl
				addr_stack @a2, frame.dmabuf_fd
				invoke_ind @exp_fn // advise:contract cb_export_dmabuf
				if r0 ~= bt.Status.OK then
					goto .rollback
				end
				t0:32 = mem32[stack + frame.dmabuf_fd]
				if t0:32 <s 0 then
					goto .rollback
				end
				mem32[sl + bt.SwapSlot.dmabuf_fd] = t0:32
				mem32[stack + frame.ddesc + oswin.DmabufDesc.fd] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.width]
				mem32[stack + frame.ddesc + oswin.DmabufDesc.width] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.height]
				mem32[stack + frame.ddesc + oswin.DmabufDesc.height] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.gpu_w]
				mem32[stack + frame.ddesc + oswin.DmabufDesc.stride] = t0:32
				t0:32 = mem32[sc + bt.Swapchain.format]
				if t0:32 == bt.Format.BGRA8 then
					movi @t1:32, DRM_FORMAT_XRGB8888
				else
					movi @t1:32, DRM_FORMAT_ABGR8888
				end
				mem32[stack + frame.ddesc + oswin.DmabufDesc.fourcc] = t1:32
				t0:32 = 0
				mem32[stack + frame.ddesc + oswin.DmabufDesc._pad0] = t0:32

				a0 := win
				addr_stack @a1, frame.ddesc
				invoke oswin.create_dmabuf_buffer
				if r0:32 == 0 then
					goto .rollback
				end
				mem32[sl + bt.SwapSlot.wl_buf_id] = r0:32
				idx += 1
				goto .lp

				.rollback:
				a0 := sc
				invoke detach_dmabuf
				r0 = bt.Status.UNSUPPORTED
				.done:
			end
			ret
		end

	// detach_dmabuf(sc: arg0) -> Status.OK
	detach_dmabuf:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let sc @ abi.s0, win @ abi.s1, idx @ abi.s2, sl @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sc := a0
				win = mem64[sc + bt.Swapchain.win]
				t0:32 = 0
				mem32[sc + bt.Swapchain.use_dmabuf] = t0:32
				idx = 0
				.lp:
				t0:32 = mem32[sc + bt.Swapchain.slot_count]
				if idx:32 >=u t0:32 then
					r0 = bt.Status.OK
					goto .done
				end
				movi @t1, bt.SwapSlot.SIZE
				sl := idx
				sl *= t1
				t1 = mem64[sc + bt.Swapchain.slots]
				sl += t1
				t0:32 = mem32[sl + bt.SwapSlot.wl_buf_id]
				if t0:32 ~= 0 then
					if win ~= 0 then
						a0 := win
						a1:32 = t0:32
						invoke oswin.destroy_dmabuf_buffer
					end
					t0:32 = 0
					mem32[sl + bt.SwapSlot.wl_buf_id] = t0:32
				end
				idx += 1
				goto .lp
				.done:
			end
			ret
		end

	// present_swapchain(sc: arg0, cmd: arg1, bb: arg2) -> Status.OK / -err
	// Unified presenter: uses zero-copy Wayland DMA-BUF when attached (skipping CPU wait/readback!),
	// falling back automatically to stride- and chrome_h-aware oswin.present on CPU/X11/Win32/macOS.
	present_swapchain:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let sc @ abi.s0, cmd @ abi.s1, bb @ abi.s2, sl @ abi.s3, win @ abi.s4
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
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sc := a0
				cmd := a1
				bb := a2
				win = mem64[sc + bt.Swapchain.win]
				t0:32 = mem32[bb + bt.Backbuffer.slot]
				t1:32 = mem32[sc + bt.Swapchain.slot_count]
				if t0:32 >=u t1:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @t1, bt.SwapSlot.SIZE
				sl := t0
				sl *= t1
				t1 = mem64[sc + bt.Swapchain.slots]
				sl += t1

				// Zero-copy DMA-BUF path: submit without blocking CPU readback, attach wl_buffer directly!
				t0:32 = mem32[sc + bt.Swapchain.use_dmabuf]
				if t0:32 ~= 0 then
					t1:32 = mem32[sl + bt.SwapSlot.wl_buf_id]
					if t1:32 ~= 0 then
						if win ~= 0 then
							a0 = mem64[sc + bt.Swapchain.dev]
							a1 = bt.Queue.GFX
							a2 := cmd
							a3 := sl
							a3 += bt.SwapSlot.fence
							invoke core.submit
							if r0 ~= bt.Status.OK then
								goto .done
							end
							t0:32 = bt.SwapSlotState.IN_FLIGHT
							mem32[sl + bt.SwapSlot.state] = t0:32
							a0 := win
							a1:32 = mem32[sl + bt.SwapSlot.wl_buf_id]
							invoke oswin.present_dmabuf_buffer
							if r0 <s 0 then
								r0 = bt.Status.IO
							else
								r0 = bt.Status.OK
							end
							goto .done
						end
					end
				end

				// SHM / GDI / Cocoa fallback: submit, wait, and present with stride + chrome_h awareness
				a0 = mem64[sc + bt.Swapchain.dev]
				a1 = bt.Queue.GFX
				a2 := cmd
				a3 := sl
				a3 += bt.SwapSlot.fence
				invoke core.submit
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0:32 = bt.SwapSlotState.IN_FLIGHT
				mem32[sl + bt.SwapSlot.state] = t0:32
				a0 = mem64[sc + bt.Swapchain.dev]
				a1 := sl
				a1 += bt.SwapSlot.fence
				movi @a2, 5000000000
				invoke core.wait
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0:32 = bt.SwapSlotState.FREE
				mem32[sl + bt.SwapSlot.state] = t0:32
				if win ~= 0 then
					a0 := win
					a1 := bb
					a2:32 = mem32[sc + bt.Swapchain.chrome_h]
					invoke present_window_offset
				else
					r0 = bt.Status.OK
				end
				.done:
			end
			ret
		end

	end
