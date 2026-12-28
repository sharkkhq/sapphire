// examples/gpu/bifrost_triangle.asm — Bare-Metal Bifrost 3D Hardware-Rasterized Triangle Window
// Zero libc, zero Mesa, zero Vulkan, zero OpenGL!
// Opens the highest-scoring hardware GPU automatically via Bifrost (`bfa.open`), creates a 3-slot
// Mailbox Swapchain (`bf.new_swapchain`), renders a 512x512 RGB triangle with hardware perspective
// barycentric interpolation (`BGRA8` for zero-copy Wayland XRGB8888 presentation!), and presents
// directly to a cross-OS desktop window (`std/os/window.asm` + `std/bifrost/window_present.asm`).
//
// Build & run:
//   ./sapphire build --target sysv_x64 examples/gpu/bifrost_triangle.asm -o /tmp/opencode/bf_tri && chmod +x /tmp/opencode/bf_tri && /tmp/opencode/bf_tri

import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/linux.asm" as lnx
import "std/os/wayland.asm" as wl
import "std/os/x11.asm" as x11c
import "std/os/linux_window.asm" as lwin
import "std/os/proc.asm" as osproc
import "std/abi/window.asm" as wabi
import "std/os/window.asm" as oswin
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/window_present.asm" as wp

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

WIN_W    = 512
WIN_H    = 512
BG_BGRA  = 0xff141822

shader vertex tri_vs
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let cr @ v8, cg @ v9, cb @ v10, ca @ v11
	cr = in_col.x
	cg = in_col.y
	cb = in_col.z
	ca = in_col.w
	ox = in_pos.x
	oy = in_pos.y
	oz = in_pos.z
	ow = in_pos.w
	end_shader
end

shader fragment tri_fs
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

_start:
	// Capture Linux envp from initial stack BEFORE opening frame!
	// rsp -> argc, rsp+8 -> argv[0], envp = rsp + (argc + 2) * 8
	if_abi sysv_x64
		mov rdi, [rsp]
		lea rdi, [rsp + rdi * 8 + 16]
		jmp app_main
	elseif_abi aapcs64
		ldr x0, [sp]
		add x0, x0, 2
		add x0, sp, x0, lsl 3
		b app_main
	end

app_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let envp @ abi.s0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, locals(cfg: wabi.WinConfig, win: wabi.Window, ev: wabi.InputEvent, dev: bt.Device, ddesc: bt.DeviceDesc, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, gdesc: bt.GfxDesc, pipe: bt.Handle, sc: bt.Swapchain, scd: bt.SwapchainDesc, cmd: bt.Cmd, pass: bt.Pass, dr: bt.Draw, bb: bt.Backbuffer), align 16
			envp := a0

			// 1. Open desktop window (512x512 Wayland/X11)
			addr_stack @a0, frame.cfg
			a1 = wabi.WinConfig.SIZE
			invoke core._zero
			t0 = wabi.WinConfig.SIZE
			mem32[stack + frame.cfg + wabi.WinConfig.size] = t0:32
			t0 = WIN_W
			mem32[stack + frame.cfg + wabi.WinConfig.width] = t0:32
			t0 = WIN_H
			mem32[stack + frame.cfg + wabi.WinConfig.height] = t0:32
			addr.near @t0, s_title
			mem64[stack + frame.cfg + wabi.WinConfig.title_utf8_z] = t0
			mem64[stack + frame.cfg + wabi.WinConfig.platform_ctx] = envp

			addr_stack @a0, frame.win
			a1 = wabi.Window.SIZE
			invoke core._zero
			addr.near @t0, g_win_backend
			mem64[stack + frame.win + wabi.Window.backend_storage] = t0
			movi @t0, oswin.WIN_BACKEND_BYTES
			mem64[stack + frame.win + wabi.Window.backend_bytes] = t0

			addr_stack @a0, frame.win
			addr_stack @a1, frame.cfg
			addr.near @a2, g_evq
			invoke oswin.open
			if r0 <s 0 then
				a0 = 1
				invoke osproc.exit
			end

			// 2. Open highest-scoring hardware GPU via Bifrost AUTO selector
			addr_stack @a0, frame.ddesc
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AUTO
			mem32[stack + frame.ddesc + bt.DeviceDesc.kind] = t0:32
			t0 = bt.Power.HIGH
			mem32[stack + frame.ddesc + bt.DeviceDesc.power] = t0:32
			addr.near @t0, g_bf_arena
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.ddesc
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				a0 = 2
				invoke osproc.exit
			end

			// 3. Allocate GPU slab for IB + RGB triangle vertex buffer
			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				a0 = 3
				invoke osproc.exit
			end
			addr_stack @a0, frame.slab
			a1 = 0
			movi @a2, 65536
			addr_stack @a3, frame.ib
			invoke bf.slice_buffer
			addr_stack @a0, frame.slab
			movi @a1, 65536
			movi @a2, 4096
			addr_stack @a3, frame.vb
			invoke bf.slice_buffer
			a0 = mem64[stack + frame.vb + bt.Buffer.cpu_va]
			addr.near @a1, rgb_tri_verts
			a2 = 96
			invoke core._copy

			// 4. Create 3D hardware GFX pipeline (BGRA8 for direct XRGB8888 scanout)
			addr_stack @a0, frame.gdesc
			a1 = bt.GfxDesc.SIZE
			invoke core._zero
			addr.near @t0, k_vs
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			movi @t0, k_vs.SIZE
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			movi @t0, k_vs.FULLREGS
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.full_regs] = t0:32
			movi @t0, k_vs.CONSTVEC4S
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.const_vec4s] = t0:32
			addr.near @t0, k_fs
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			movi @t0, k_fs.SIZE
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			movi @t0, k_fs.FULLREGS
			mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.full_regs] = t0:32
			t0 = 1
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.BGRA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt] = t0:32
			t0 = 32
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				a0 = 4
				invoke osproc.exit
			end

			// 5. Create 3-slot Mailbox Swapchain & bind zero-copy desktop window presenter
			addr_stack @a0, frame.scd
			a1 = bt.SwapchainDesc.SIZE
			invoke core._zero
			addr_stack @t0, frame.win
			mem64[stack + frame.scd + bt.SwapchainDesc.win] = t0
			addr.near @t0, g_slots
			mem64[stack + frame.scd + bt.SwapchainDesc.slots_ptr] = t0
			t0 = 3
			mem32[stack + frame.scd + bt.SwapchainDesc.slot_count] = t0:32
			t0 = WIN_W
			mem32[stack + frame.scd + bt.SwapchainDesc.width] = t0:32
			t0 = WIN_H
			mem32[stack + frame.scd + bt.SwapchainDesc.height] = t0:32
			t0 = bt.Format.BGRA8
			mem32[stack + frame.scd + bt.SwapchainDesc.format] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.sc
			addr_stack @a2, frame.scd
			invoke bf.new_swapchain
			if r0 ~= bt.Status.OK then
				a0 = 5
				invoke osproc.exit
			end
			addr_stack @a0, frame.sc
			addr.near @a1, wp.present_window
			invoke bf.set_presenter

			// 6. Main render loop until window close requested
			.frame_lp:
			addr_stack @a0, frame.win
			invoke oswin.pump
			addr_stack @a0, frame.win
			invoke oswin.state
			t0:32 = r0:32
			t0:32 &= wabi.WIN_STATE_CLOSE_REQUESTED
			if t0:32 ~= 0 then
				goto .quit
			end

			addr_stack @a0, frame.sc
			addr_stack @a1, frame.bb
			invoke bf.acquire
			if r0 ~= bt.Status.OK then
				goto .frame_lp
			end

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin

			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke core._zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.bb + bt.Backbuffer.tex]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			movi @t0, BG_BGRA
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass

			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw

			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			addr_stack @a0, frame.cmd
			invoke bf.finish

			addr_stack @a0, frame.sc
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.bb
			invoke bf.present
			goto .frame_lp

			.quit:
			addr_stack @a0, frame.sc
			invoke bf.free_swapchain
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			invoke bf.free_slab
			addr_stack @a0, frame.dev
			invoke bf.close
			addr_stack @a0, frame.win
			invoke oswin.close
			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit smem.text
emit lnx.text
emit lnx.ipc
emit lnx.net
emit wl.text
emit x11c.text
emit lwin.text
emit osproc.text
emit oswin.text
emit bfa.core
emit bf.swapchain
emit wp.text

align 256
k_vs: emit tri_vs as amd_rdna2
align 256
k_fs: emit tri_fs as amd_rdna2

// Colorful RGB triangle (top=red, bottom-left=green, bottom-right=blue)
align 16
rgb_tri_verts:
	// v0: (0.0, 0.72, 0.5, 1.0), color=(1.0, 0.15, 0.25, 1.0)
	dword 0x00000000, 0x3f3851ec, 0x3f000000, 0x3f800000
	dword 0x3f800000, 0x3e19999a, 0x3e800000, 0x3f800000
	// v1: (-0.72, -0.65, 0.5, 1.0), color=(0.15, 0.95, 0.35, 1.0)
	dword 0xbf3851ec, 0xbf266666, 0x3f000000, 0x3f800000
	dword 0x3e19999a, 0x3f733333, 0x3eb33333, 0x3f800000
	// v2: (0.72, -0.65, 0.5, 1.0), color=(0.20, 0.45, 1.0, 1.0)
	dword 0x3f3851ec, 0xbf266666, 0x3f000000, 0x3f800000
	dword 0x3e4ccccd, 0x3ee66666, 0x3f800000, 0x3f800000

s_title: byte "Bifrost Bare-Metal 3D", 0

text_end:
align 4096
g_bf_arena:
g_slots       = g_bf_arena + 65536
g_evq         = g_slots + 4096
g_win_backend = g_evq + 4096
bss_end       = g_win_backend + 65536
