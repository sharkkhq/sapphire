// examples/gpu/bifrost_three_demo.asm — Thin ELF64 + GPU/CPU Shader Bundle Host for Three.js-Style Hydro Demo
// Bundles BOTH native hardware GPU shaders (AMD RDNA2 on x86-64, Adreno A7xx on AArch64)
// AND native AOT CPU SIMD shaders (`emit ... as cpu`: NEON on AArch64, SSE2 on x86-64)!
// Runs automatically on real GPU silicon when present, or falls back seamlessly to multi-core pure CPU!
// Build & run:
//   ./sapphire build --target aapcs64 examples/gpu/bifrost_three_demo.asm -o /tmp/opencode/bf_three && chmod +x /tmp/opencode/bf_three && /tmp/opencode/bf_three
//   ./sapphire build --target sysv_x64 examples/gpu/bifrost_three_demo.asm -o /tmp/opencode/bf_three_x64

import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/linux.asm" as lnx
import "std/os/wayland.asm" as wl
import "std/os/x11.asm" as x11c
import "std/os/linux_window.asm" as lwin
import "std/os/proc.asm" as osproc
import "std/os/window.asm" as oswin
import "std/gpu/cpu/abi.hydro" as cabi
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/core.asm" as core
import "std/bifrost/ergo_setup.hydro" as ergo
import "std/hash/fnv.hydro" as fnv
import "std/bifrost/window_present.asm" as wp
import "std/bifrost/scene.hydro" as three
import "std/bifrost/shaders.hydro" as sh
import "bifrost_three_demo.hydro" as app

if_arch aarch64
	HOST_CPU_ISA = cabi.CPU_ISA_NEON
else
	HOST_CPU_ISA = cabi.CPU_ISA_SSE2
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	if_abi sysv_x64
		mov rdi, [rsp]
		lea rdi, [rsp + rdi * 8 + 16]
		jmp host_main
	elseif_abi aapcs64
		ldr x0, [sp]
		add x0, x0, 2
		add x0, sp, x0, lsl 3
		b host_main
	end

host_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let envp @ abi.s0, dsh @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(dsh: app.DemoShaders, dmem: app.DemoMem), align 16
			envp := a0

			addr_stack @dsh, frame.dsh
			a0 := dsh
			movi @a1, app.DemoShaders.SIZE
			invoke core._zero

			addr_stack @a0, frame.dsh + app.DemoShaders.shaders
			addr.near @a1, native_stages
			a2 = 4
			invoke bf.bind_programs
			addr_stack @a0, frame.dsh + app.DemoShaders.software
			addr.near @a1, software_stages
			a2 = 4
			invoke bf.bind_programs

			addr.near @t0, wp.present_window
			mem64[dsh + app.DemoShaders.present_fn] = t0
			addr.near @t0, s_title
			mem64[dsh + app.DemoShaders.title_z] = t0

			// Populate caller-owned BSS pools
			addr_stack @a2, frame.dmem
			addr.near @t0, g_bf_arena
			mem64[a2 + app.DemoMem.bf_arena] = t0
			addr.near @t0, g_slots
			mem64[a2 + app.DemoMem.slots] = t0
			addr.near @t0, g_nodes
			mem64[a2 + app.DemoMem.nodes] = t0
			addr.near @t0, g_lights
			mem64[a2 + app.DemoMem.lights] = t0
			addr.near @t0, g_win_backend
			mem64[a2 + app.DemoMem.win_backend] = t0
			movi @t0, oswin.WIN_BACKEND_BYTES
			mem64[a2 + app.DemoMem.win_bytes] = t0
			addr.near @t0, g_evq
			mem64[a2 + app.DemoMem.evq] = t0

			a0 := envp
			a1 := dsh
			invoke app.run_three_demo
			a0 := r0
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
emit ergo.runtime
emit fnv.text
emit wp.text
emit app.text

// Hardware GPU shader bundle
align 256
if_arch aarch64
	k_std_vs: emit sh.standard_vs as adreno_a7xx
	align 256
	k_std_fs: emit sh.standard_fs as adreno_a7xx
	align 256
	k_bas_vs: emit sh.basic_vs as adreno_a7xx
	align 256
	k_bas_fs: emit sh.basic_fs as adreno_a7xx
else
	k_std_vs: emit sh.standard_vs as amd_rdna2
	align 256
	k_std_fs: emit sh.standard_fs as amd_rdna2
	align 256
	k_bas_vs: emit sh.basic_vs as amd_rdna2
	align 256
	k_bas_fs: emit sh.basic_fs as amd_rdna2
end

// Native AOT CPU SIMD shader bundle (NEON on AArch64, SSE2 on x86-64)
align 16
k_cpu_std_vs: emit sh.standard_vs as cpu
align 16
k_cpu_std_fs: emit sh.standard_fs as cpu
align 16
k_cpu_bas_vs: emit sh.basic_vs as cpu
align 16
k_cpu_bas_fs: emit sh.basic_fs as cpu

// First four slots of ShaderLibrary: standard and basic vertex/fragment pairs.
assert three.ShaderLibrary.pick_fs == 4 * bf.Program.SIZE
align 8
native_stages:
	qword 0
	qword k_std_vs - $, k_std_vs.SIZE
	dword 0, k_std_vs.FULLREGS, k_std_vs.CONSTVEC4S
	fill 28, 0
	qword 0
	qword k_std_fs - $, k_std_fs.SIZE
	dword 0, k_std_fs.FULLREGS, k_std_fs.CONSTVEC4S
	fill 28, 0
	qword 0
	qword k_bas_vs - $, k_bas_vs.SIZE
	dword 0, k_bas_vs.FULLREGS, k_bas_vs.CONSTVEC4S
	fill 28, 0
	qword 0
	qword k_bas_fs - $, k_bas_fs.SIZE
	dword 0, k_bas_fs.FULLREGS, k_bas_fs.CONSTVEC4S
	fill 28, 0
software_stages:
	dword 0, HOST_CPU_ISA
	qword k_cpu_std_vs - $
	fill 48, 0
	dword 0, HOST_CPU_ISA
	qword k_cpu_std_fs - $
	fill 48, 0
	dword 0, HOST_CPU_ISA
	qword k_cpu_bas_vs - $
	fill 48, 0
	dword 0, HOST_CPU_ISA
	qword k_cpu_bas_fs - $
	fill 48, 0

s_title: byte "Bifrost Three.js-Style PBR 3D (GPU + CPU SIMD)", 0

text_end:
align 4096
g_bf_arena:
g_slots       = g_bf_arena + 65536
g_nodes       = g_slots + 4096
g_lights      = g_nodes + 65536
g_evq         = g_lights + 4096
g_win_backend = g_evq + 4096
bss_end       = g_win_backend + 65536
