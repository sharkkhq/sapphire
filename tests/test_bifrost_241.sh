#!/usr/bin/env bash
# tests/test_bifrost_241.sh — Issue #241 Regression Verification:
#   1. Reverse-Z Pass.clear_depth == 0.0 clears to exact 0.0f (not silently overridden to 1.0f)
#   2. bf.wait(dev, fence, timeout_ns) treats finite timeout_ns as relative duration (saturating monotonic deadline)
#   3. std/bifrost/ergo_assets.asm retains `import "std/bifrost/types.asm" as bt` for `// hydro: *bt.*` struct fields
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_241.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Item 3: ergo_assets.asm Import Retention, 6-ABI Lint+Proof & Standalone Hydro Caller ==="
grep -q 'import "std/bifrost/types.asm" as bt' "$ROOT/std/bifrost/ergo_assets.asm"
for f in std/bifrost/driver_amd.asm std/bifrost/driver_adreno.asm std/bifrost/ergo_assets.asm; do
	"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,darwin_a64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f" >/dev/null
done
(cd "$ROOT" && "$HYDRO" compile --reproducible tools/bifrost/ergo_assets.hydro -o "$TMP/ergo_assets_repro.asm")
"$SAP" advise --target sysv_x64 --fmt --fix "$TMP/ergo_assets_repro.asm" >/dev/null
cmp "$ROOT/std/bifrost/ergo_assets.asm" "$TMP/ergo_assets_repro.asm"

# Standalone Hydro caller importing ONLY ergo_assets.asm (WITHOUT importing types.asm as bt!)
cat > "$TMP/standalone_caller.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/ergo_assets.asm" as ast

region text
export function touch_desc(w: u32, h: u32): u32
	local d: ast.MipTextureDesc = { width = w, height = h, ..0 }
	return d.width + d.height
end
end
EOF
"$HYDRO" check "$TMP/standalone_caller.hydro" >/dev/null
"$HYDRO" compile "$TMP/standalone_caller.hydro" -o "$TMP/standalone_caller.asm"
"$SAP" check --target sysv_x64,aapcs64 --check-unemitted --lint --fmt "$TMP/standalone_caller.asm" >/dev/null
echo "PASS Item 3: ergo_assets.asm emits 'import types.asm as bt', 6-ABI lint+proof clean, reproducible, standalone Hydro caller compiles!"

echo "=== 2. Items 1 & 2: Reverse-Z clear_depth=0.0 & Finite Relative bf.wait(5s / u64::MAX-1) ==="
cat > "$TMP/t241.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf

export struct Progs241
	vs: bt.Program
	fs: bt.Program
end

export struct Out241
	revz_px:   u32   // Compare.GREATER + clear_depth=0.0 + z=0.5 -> MUST draw green (0xFF00FF00)
	stdz_px:   u32   // Compare.LESS    + clear_depth=0.0 + z=0.5 -> MUST reject, stay blue (0xFF0000FF)
	wait_5s:   i32   // bf.wait(..., 5_000_000_000) -> MUST return bt.OK (0), not TIMEOUT
	wait_sat:  i32   // bf.wait(..., 0xFFFFFFFFFFFFFFFE) -> saturating add -> MUST return bt.OK (0)
	err_code:  i32
	_pad0:     u32
end

export struct State241
	dev: bt.Device
	cmd: bt.Cmd
	mem: [131072]u8
end

export shader vertex pass_vs
	input  pos: f32x4 @ in_pos
	output clip: f32x4 @ clip_pos
	clip = pos
end

export shader fragment green_fs
	mrt 0, rgba
	output out_col: f32x4 @ mrt0
	out_col = f32x4(0.0, 1.0, 0.0, 1.0)
end

region text

function read_px(base: u64, pitch: u32, x: u32, y: u32): u32
	local off: u64 = (y as u64) * (pitch as u64) + (x as u64) * 4
	local p = (base + off) as *const u32
	return p[0]
end

export function run_241(st: *State241, ops: *const bt.DriverOps, progs: *const Progs241, mode: u32, out: *Out241): i32
	out.revz_px = 0
	out.stdz_px = 0
	out.wait_5s = -99
	out.wait_sat = -99
	out.err_code = 0

	local ddesc: bt.DeviceDesc = {
		mem       = (&st.mem[0]) as u64,
		mem_bytes = 131072,
		power     = bt.POWER_LOW,
		flags     = bt.DEV_FLAG_REQUIRE_GFX,
		..0
	}
	if mode == 1 then
		ddesc.flags = ddesc.flags | bt.DEV_FLAG_VALIDATE_PM4
	elseif mode >= 2 then
		ddesc.power = bt.POWER_HIGH
		ddesc.flags = ddesc.flags | bt.DEV_FLAG_VALIDATE_PM4
	end
	local rc = bf.open_ops(&st.dev, &ddesc, ops)
	if rc ~= bt.OK then out.err_code = 1; return 1 end

	local slab: bt.Slab
	rc = bf.alloc_slab(&st.dev, 65536, bt.MEM_UPLOAD, &slab)
	if rc ~= bt.OK then bf.close(&st.dev); out.err_code = 2; return 2 end

	local ib_slab: bt.Slab
	rc = bf.alloc_slab(&st.dev, 262144, bt.MEM_UPLOAD, &ib_slab)
	if rc ~= bt.OK then bf.free_slab(&st.dev, &slab); bf.close(&st.dev); out.err_code = 3; return 3 end
	local ib_buf: bt.Buffer
	bf.slice_buffer(&ib_slab, 0, 262144, &ib_buf)

	// Fullscreen triangle at z = 0.5 (stride = 16 B, f32x4 pos)
	local vp = slab.cpu_va as *f32
	vp[0]  = -1.0; vp[1]  = -1.0; vp[2]  = 0.5; vp[3]  = 1.0
	vp[4]  =  3.0; vp[5]  = -1.0; vp[6]  = 0.5; vp[7]  = 1.0
	vp[8]  = -1.0; vp[9]  =  3.0; vp[10] = 0.5; vp[11] = 1.0

	local rt_col: bt.Texture
	local rt_dep: bt.Texture
	local td_rt: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	rc = bf.new_texture(&st.dev, &td_rt, &rt_col)
	if rc ~= bt.OK then out.err_code = 4; return 4 end
	local td_dep: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	rc = bf.new_texture(&st.dev, &td_dep, &rt_dep)
	if rc ~= bt.OK then out.err_code = 5; return 5 end

	// Pipeline 1: Reverse-Z (Compare.GREATER = 3)
	local p_revz: bt.Handle
	local gd: bt.GfxDesc = {
		vs = progs.vs, fs = progs.fs, color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_NONE, depth_cmp = 3, vb_stride = 16, ..0
	}
	gd.color_fmt[0] = bt.FMT_BGRA8
	rc = bf.new_gfx(&st.dev, &gd, &p_revz)
	if rc ~= bt.OK then out.err_code = 6; return 6 end

	// Pipeline 2: Standard-Z (Compare.LESS = 1)
	local p_stdz: bt.Handle
	gd.depth_cmp = 1
	rc = bf.new_gfx(&st.dev, &gd, &p_stdz)
	if rc ~= bt.OK then out.err_code = 7; return 7 end

	// Pass 1: clear_depth = 0.0 + GREATER -> z=0.5 > 0.0 MUST draw green (BGRA 0xFF00FF00)!
	rc = bf.begin(&st.dev, &st.cmd, &ib_buf)
	if rc ~= bt.OK then out.err_code = 8; return 8 end
	local pass: bt.Pass = {
		color_count = 1, depth_tex = rt_dep.handle, depth_load = bt.LOAD_CLEAR, clear_depth = 0.0,
		vp = { x = 0, y = 0, w = 64, h = 64 }, ..0
	}
	pass.color[0] = { tex = rt_col.handle, load = bt.LOAD_CLEAR, store = bt.STORE_KEEP, clear_r = 0.0, clear_g = 0.0, clear_b = 1.0, clear_a = 1.0 }
	rc = bf.begin_pass(&st.cmd, &pass)
	if rc ~= bt.OK then out.err_code = 9; return 9 end
	local dr: bt.Draw = { pipeline = p_revz, vb_va = slab.gpu_va, count = 3, instances = 1, vb_stride = 16, ..0 }
	rc = bf.draw(&st.cmd, &dr)
	if rc ~= bt.OK then out.err_code = 10; return 10 end
	bf.end_pass(&st.cmd)
	bf.barrier(&st.cmd, bt.BARRIER_TO_HOST)
	bf.finish(&st.cmd)
	local f1: bt.Fence
	rc = bf.submit(&st.dev, bt.QUEUE_GFX, &st.cmd, &f1)
	if rc ~= bt.OK then out.err_code = 11; return 11 end
	// Item 2: finite 5-second relative timeout MUST succeed (not return TIMEOUT!)
	out.wait_5s = bf.wait(&st.dev, &f1, 5000000000)
	if out.wait_5s ~= bt.OK then out.err_code = 12; return 12 end
	out.revz_px = read_px(rt_col.cpu_va, rt_col.pitch, 32, 32)

	// Pass 2: clear_depth = 0.0 + LESS -> z=0.5 < 0.0 MUST be rejected (stays blue clear, BGRA 0xFFFF0000? Wait: BGRA blue=(0,0,1,1) -> B=0xFF at byte 0 = 0xFF0000FF!)
	rc = bf.begin(&st.dev, &st.cmd, &ib_buf)
	if rc ~= bt.OK then out.err_code = 13; return 13 end
	rc = bf.begin_pass(&st.cmd, &pass)
	if rc ~= bt.OK then out.err_code = 14; return 14 end
	dr.pipeline = p_stdz
	rc = bf.draw(&st.cmd, &dr)
	if rc ~= bt.OK then out.err_code = 15; return 15 end
	bf.end_pass(&st.cmd)
	bf.barrier(&st.cmd, bt.BARRIER_TO_HOST)
	bf.finish(&st.cmd)
	local f2: bt.Fence
	rc = bf.submit(&st.dev, bt.QUEUE_GFX, &st.cmd, &f2)
	if rc ~= bt.OK then out.err_code = 16; return 16 end
	// Item 2 overflow guard: u64::MAX - 1 saturates to infinite instead of wrapping!
	out.wait_sat = bf.wait(&st.dev, &f2, 0xFFFFFFFFFFFFFFFE)
	if out.wait_sat ~= bt.OK then out.err_code = 17; return 17 end
	out.stdz_px = read_px(rt_col.cpu_va, rt_col.pitch, 32, 32)

	bf.free_pipeline(&st.dev, (p_stdz.id as u64) | ((p_stdz.gen as u64) << 32))
	bf.free_pipeline(&st.dev, (p_revz.id as u64) | ((p_revz.gen as u64) << 32))
	bf.free_texture(&st.dev, &rt_dep)
	bf.free_texture(&st.dev, &rt_col)
	bf.free_slab(&st.dev, &ib_slab)
	bf.free_slab(&st.dev, &slab)
	bf.close(&st.dev)

	if out.revz_px ~= 0xFF00FF00 then out.err_code = 18; return 18 end
	if out.stdz_px ~= 0xFF0000FF then out.err_code = 19; return 19 end
	return 0
end

end
EOF

"$HYDRO" compile "$TMP/t241.hydro" -o "$TMP/t241.asm"

cat > "$TMP/host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/driver_cpu.asm" as dcpu
import "std/bifrost/driver_amd.asm" as damd
import "$TMP/t241.asm" as t241

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

if_arch x86
	TEST_CPU_ISA = bt.ISA_CPU_AVX2
else
	TEST_CPU_ISA = bt.ISA_CPU_NEON
end

align 4
_fill_prog:
	do
		let dst @ abi.arg0, ptr @ abi.arg1, sz @ abi.arg2, fr @ abi.arg3, cv @ abi.arg4, isa @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		t1 = 0
		while t1 <u bt.Program.SIZE do
			mem64[dst + t1] = t0
			t1 += 8
		end
		mem64[dst + bt.Program.code_ptr] = ptr
		mem32[dst + bt.Program.code_bytes] = sz:32
		mem32[dst + bt.Program.full_regs] = fr:32
		mem32[dst + bt.Program.const_vec4s] = cv:32
		t0:32 = bt.ProgramKind.NATIVE
		mem32[dst + bt.Program.kind] = t0:32
		mem32[dst + bt.Program.isa_id] = isa:32
		ret
	end

align 4
_start:
	if_arch x86
		mov rdi, [rsp]
	end
	if_arch aarch64
		ldr x0, [sp]
	end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, mode @ abi.s0, ops_p @ abi.s1

		mode = 0
		if a0 == 2 then
			mode = 1
		elseif a0 >=u 3 then
			mode = 2
		end

		if mode ~= 0 then
			addr.near @a0, g_progs + t241.Progs241.vs
			addr.near @a1, s_vs_amd
			movi @a2, s_vs_amd.SIZE
			movi @a3, s_vs_amd.FULLREGS
			movi @a4, s_vs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog
			addr.near @a0, g_progs + t241.Progs241.fs
			addr.near @a1, s_fs_amd
			movi @a2, s_fs_amd.SIZE
			movi @a3, s_fs_amd.FULLREGS
			movi @a4, s_fs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog
		else
			addr.near @a0, g_progs + t241.Progs241.vs
			addr.near @a1, s_vs_cpu
			movi @a2, s_vs_cpu.SIZE
			movi @a3, s_vs_cpu.FULLREGS
			movi @a4, s_vs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog
			addr.near @a0, g_progs + t241.Progs241.fs
			addr.near @a1, s_fs_cpu
			movi @a2, s_fs_cpu.SIZE
			movi @a3, s_fs_cpu.FULLREGS
			movi @a4, s_fs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog
		end

		addr.near @a0, g_ops
		if mode ~= 0 then
			invoke damd.get_ops
		else
			invoke dcpu.get_ops
		end

		addr.near @a0, g_st
		addr.near @a1, g_ops
		addr.near @a2, g_progs
		a3 := mode
		addr.near @a4, g_out
		invoke t241.run_241
		a0 := r0
		invoke osproc.exit
	end

emit smem.text
emit osio.text
emit osproc.text
emit bfa.core
emit bf.swapchain
emit t241.text

align 16
s_vs_amd: emit t241.pass_vs as amd_rdna2
s_fs_amd: emit t241.green_fs as amd_rdna2
if_arch x86
	align 16
	s_vs_cpu: emit t241.pass_vs as cpu_x64_avx2
	s_fs_cpu: emit t241.green_fs as cpu_x64_avx2
else
	align 16
	s_vs_cpu: emit t241.pass_vs as cpu_a64_neon
	s_fs_cpu: emit t241.green_fs as cpu_a64_neon
end

align 4096
text_end:
region bss, address=text_end
	g_st:    reserve u8[t241.State241.SIZE], align=16
	g_ops:   reserve u8[bt.DriverOps.SIZE], align=16
	g_progs: reserve u8[t241.Progs241.SIZE], align=16
	g_out:   reserve u8[t241.Out241.SIZE], align=16
bss_end:
end
EOF

"$SAP" build --target sysv_x64 "$TMP/host.asm" -o "$TMP/host_x64"
chmod +x "$TMP/host_x64"
"$TMP/host_x64"
echo "  PASS: sysv_x64 CPU AVX2 Reverse-Z clear_depth=0.0 (GREATER draws green, LESS rejects)"

"$SAP" build --target aapcs64 "$TMP/host.asm" -o "$TMP/host_a64"
chmod +x "$TMP/host_a64"
if command -v qemu-aarch64 >/dev/null 2>&1; then
	qemu-aarch64 "$TMP/host_a64"
	echo "  PASS: aapcs64 QEMU CPU NEON Reverse-Z clear_depth=0.0"
fi

if [ -e /dev/dri/renderD128 ]; then
	"$TMP/host_x64" amd_low
	echo "  PASS: Live AMD POWER_LOW (Radeon 610M, VALIDATE_PM4): Reverse-Z clear_depth=0.0 + bf.wait(5s & u64::MAX-1) OK!"
	"$TMP/host_x64" amd_low amd_high
	echo "  PASS: Live AMD POWER_HIGH (RX 6700 XT, VALIDATE_PM4): Reverse-Z clear_depth=0.0 + bf.wait(5s & u64::MAX-1) OK!"
else
	echo "  SKIP: live AMD GPU (/dev/dri/renderD128 not present)"
fi

echo "ALL ISSUE #241 REGRESSION TESTS PASSED!"
