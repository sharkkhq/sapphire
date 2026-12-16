// std/bifrost/window_present.asm — Layer 2: Cross-OS Desktop Window Presenter for Bifrost Swapchain
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Connects Bifrost `Swapchain` directly to Sapphire's unified `std/os/window.asm` (Wayland, X11, Win32, macOS).
// Zero hidden globals, 0 bytes emitted on import, pin-safe, <= 4 GP args, // hydro: annotated.

module_version 1, 0, 0

import "../abi/window.asm" as wabi
import "../os/window.asm" as oswin
import "types.asm" as bt

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function present_window(win: *wabi.Window, bb: *const bt.Backbuffer): i32
contract present_window
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 640
	stack_net 0
end

// hydro: function present_window_packed(win: *wabi.Window, bb: *const bt.Backbuffer, scratch_tight: *u8, scratch_cap: u64): i32
contract present_window_packed
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 800
	stack_net 0
end

region text, align=16

// present_window(win: arg0, bb: arg1) -> Status.OK / -err
// Zero-copy presentation when Backbuffer.pitch == width * 4 (e.g. width is multiple of 64px).
// Compatible directly with `bf.set_presenter(&sc, &wp.present_window)`!
present_window:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, locals(surf: wabi.Surface), align 16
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
			mem64[stack + frame.surf + wabi.Surface.pixels] = t0
			t0:32 = mem32[a1 + bt.Backbuffer.width]
			mem32[stack + frame.surf + wabi.Surface.width] = t0:32
			t1:32 = mem32[a1 + bt.Backbuffer.height]
			mem32[stack + frame.surf + wabi.Surface.height] = t1:32
			t0:32 = mem32[a1 + bt.Backbuffer.pitch]
			mem32[stack + frame.surf + wabi.Surface.stride_bytes] = t0:32
			t0 *= t1
			mem64[stack + frame.surf + wabi.Surface.byte_len] = t0
			t0 = 0
			mem32[stack + frame.surf + wabi.Surface._reserved] = t0:32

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

// present_window_packed(win, bb, scratch_tight, scratch_cap) -> Status.OK / -err
// Packs 256B-aligned GPU rows into tight (width * 4) rows when pitch > width * 4, then presents.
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
				r0 = bt.Status.INVALID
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
				// Copy row_b bytes from src to dst using 64-bit qwords (2x faster!) + 4B tail
				t0 = mem64[stack + frame.src]
				a1 = row_b
				a1 &= -8
				a0 = 0
				while a0 <u a1 do
					t1 = mem64[t0 + a0]
					mem64[dst + a0] = t1
					a0 += 8
				end
				if a0 <u row_b then
					t1:32 = mem32[t0 + a0]
					mem32[dst + a0] = t1:32
				end
				t1:32 = mem32[stack + frame.pitch]
				t0 += t1
				mem64[stack + frame.src] = t0
				dst += row_b
				row:32 += 1
				goto .rlp
			end

			// Present packed tight surface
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

end
