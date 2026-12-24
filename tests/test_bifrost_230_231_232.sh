#!/usr/bin/env bash
# tests/test_bifrost_230_231_232.sh — Dual-Arch + Live AMD Verification for Issues #232, #231, #230
#   #232: GfxFlags.ALPHA_KILL -> DB_SHADER_CONTROL.KILL_ENABLE (PM4 verified + CPU/AMD cutout render)
#   #231: Stage.VS_BUF portable VS storage buffer (buf0) + AMD .slow_state SPI_SHADER_USER_DATA_VS_6..7
#   #230: Ergo separate VS/FS custom uniforms, scene_set_sky_custom, Geometry.first_index, Material.alpha_cutoff -> PsoCache ALPHA_KILL
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_230_231_232.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI Pin-Safe Proof Gate on Modified Modules ==="
for f in std/bifrost/types.asm std/bifrost/drivers/amd.asm std/bifrost/drivers/cpu.asm std/bifrost/drivers/metal.asm std/bifrost/drivers/adreno.asm; do
	"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,darwin_a64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f" >/dev/null
done
echo "PASS: types, driver_amd, driver_cpu, driver_metal, driver_adreno PROVEN across all 6 ABIs (0 findings)."

echo "=== 2. Generate Portable Hydro Test Suite (CPU + Live AMD) ==="
cat > "$TMP/t230.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/scene.asm" as sc

export struct TestProgs
	cutout_vs: bt.Program
	cutout_fs: bt.Program
	skin_vs:   bt.Program
	solid_fs:  bt.Program
	sep_vs:    bt.Program
	sep_fs:    bt.Program
	sky_vs:    bt.Program
	sky_fs:    bt.Program
	pass_vs:   bt.Program
end

struct UvLink
	uv_x: f32
	uv_y: f32
end

struct ColLink
	r: f32
	g: f32
	b: f32
	a: f32
end

struct ShiftUbo
	dx: f32
	dy: f32
	_p0: f32
	_p1: f32
end

struct ColorUbo
	r: f32
	g: f32
	b: f32
	a: f32
end

export shader vertex cutout_vs
	input  pos: f32x4 @ in_pos
	input  uv:  f32x4 @ in_uv
	output clip: f32x4 @ clip_pos
	output v: UvLink @ varyings
	clip = pos
	v.uv_x = uv.x
	v.uv_y = uv.y
end

export shader fragment cutout_fs
	texture tex0: texture2d @ 0
	mrt 0, rgba
	input  v: UvLink @ varyings
	output out_col: f32x4 @ mrt0
	local c: f32x4 = sample2d(tex0, v.uv_x, v.uv_y)
	if c.w < 0.5 then
		discard()
	end
	out_col = c
end

export shader vertex skin_vs
	buffer readonly b0: [f32] @ 0
	input  pos: f32x4 @ in_pos
	output clip: f32x4 @ clip_pos
	output v: ColLink @ varyings
	local dx: f32 = b0[0]
	local dy: f32 = b0[1]
	clip.x = pos.x + dx
	clip.y = pos.y + dy
	clip.z = pos.z
	clip.w = pos.w
	v.r = b0[2]
	v.g = b0[3]
	v.b = b0[4]
	v.a = b0[5]
end

export shader vertex pass_vs
	input  pos: f32x4 @ in_pos
	input  col: f32x4 @ in_col
	output clip: f32x4 @ clip_pos
	output v: ColLink @ varyings
	clip = pos
	v.r = col.x
	v.g = col.y
	v.b = col.z
	v.a = col.w
end

export shader fragment solid_fs
	mrt 0, rgba
	input  v: ColLink @ varyings
	output out_col: f32x4 @ mrt0
	out_col.x = v.r
	out_col.y = v.g
	out_col.z = v.b
	out_col.w = v.a
end

export shader vertex sep_vs
	uniform u: ShiftUbo @ 0
	input  pos: f32x4 @ in_pos
	input  uv:  f32x4 @ in_uv
	output clip: f32x4 @ clip_pos
	output v: UvLink @ varyings
	clip.x = pos.x + u.dx
	clip.y = pos.y + u.dy
	clip.z = 0.25
	clip.w = 1.0
	v.uv_x = uv.x
	v.uv_y = uv.y
end

export shader fragment sep_fs
	uniform u: ColorUbo @ 0
	mrt 0, rgba
	input  v: UvLink @ varyings
	output out_col: f32x4 @ mrt0
	local _z: f32 = v.uv_x * 0.0
	out_col.x = u.r + _z
	out_col.y = u.g
	out_col.z = u.b
	out_col.w = u.a
end

export shader vertex sky_vs
	input  pos: f32x4 @ in_pos
	input  uv:  f32x4 @ in_uv
	output clip: f32x4 @ clip_pos
	output v: UvLink @ varyings
	clip.x = pos.x
	clip.y = pos.y
	clip.z = 0.9999
	clip.w = 1.0
	v.uv_x = uv.x
	v.uv_y = uv.y
end

export shader fragment sky_fs
	uniform u: ColorUbo @ 0
	texture tex0: texture2d @ 0
	mrt 0, rgba
	input  v: UvLink @ varyings
	output out_col: f32x4 @ mrt0
	local s: f32x4 = sample2d(tex0, v.uv_x, v.uv_y)
	out_col.x = s.x * u.r
	out_col.y = s.y * u.g
	out_col.z = s.z * u.b
	out_col.w = 1.0
end

export struct TestOut
	err_code:          i32
	is_amd:            u32
	cutout_center:     u32
	cutout_border:     u32
	skin_left:         u32
	skin_mid:          u32
	skin_right:        u32
	ergo_sep_px:       u32
	ergo_sky_px:       u32
	ergo_sub_left:     u32
	ergo_sub_right:    u32
	pso_count:         u32
	pm4_kill_on:       u32
	pm4_kill_off:      u32
	pm4_vs_tex_slow:   u32
	pm4_vs_buf_bound:  u32
	hash:              u64
end

export struct MyState
	dev:      bt.Device
	cmd:      bt.Cmd
	renderer: sc.Renderer
	scene:    sc.Scene
	slib:     sc.ShaderLibrary
	pcache:   sc.PsoCache
	cam:      sc.Camera
	fctx:     sc.FrameCtx
	rcfg:     sc.RendererConfigEx
	fence:    bt.Fence
	nodes:    [16]sc.SceneNode
	lights:   [4]sc.Light
	psos:     [16]sc.PsoEntry
	mem:      [131072]u8
	cmd_buf:  [65536]u8
	draw_mem: [16384]u8
end

region text

function fnv_u32(h: u64, v: u32): u64
	return (h ^ (v as u64)) * 0x100000001B3
end

function read_px(cpu_va: u64, pitch: u32, x: u32, y: u32): u32
	local p = (cpu_va + (y as u64) * (pitch as u64) + (x as u64) * 4) as *const u32
	return p.*
end

function write_v48_pos(dst: *f32, x: f32, y: f32, z: f32, u: f32, v: f32)
	dst[0] = x; dst[1] = y; dst[2] = z; dst[3] = 1.0
	dst[8] = u; dst[9] = v; dst[10] = 0.0; dst[11] = 0.0
end

function write_v48_col(dst: *f32, r: f32, g: f32, b: f32, a: f32)
	dst[4] = r; dst[5] = g; dst[6] = b; dst[7] = a
end

// Scan AMD PM4 command buffer for DB_SHADER_CONTROL.KILL_ENABLE and SPI_SHADER_USER_DATA_VS_6..9
function scan_amd_pm4(ib_cpu: u64, bytes: u64, exp_tex_va: u64, exp_buf_va: u64, out: *TestOut)
	local dwords: u64 = bytes >> 2
	local base = ib_cpu as *const u32
	local i: u64 = 0
	local kill_seen: u32 = 0
	while i < dwords do
		local hdr: u32 = base[i as usize]
		local ptype: u32 = hdr >> 30
		if ptype ~= 3 then
			i = i + 1
			continue
		end
		local cnt: u32 = ((hdr >> 16) & 0x3FFF) + 2
		local op: u32 = (hdr >> 8) & 0xFF
		if i + (cnt as u64) > dwords then
			break
		end
		// PKT3_SET_CONTEXT_REG (0x69): reg_off = (0x2880c - 0x28000) >> 2 = 0x203 (DB_SHADER_CONTROL)
		if op == 0x69 and cnt >= 3 then
			local reg0: u32 = base[(i + 1) as usize] & 0xFFFF
			local nregs: u32 = cnt - 2
			if reg0 <= 0x203 and reg0 + nregs > 0x203 then
				local val: u32 = base[(i + 2 + ((0x203 - reg0) as u64)) as usize]
				if (val & 0x40) ~= 0 then
					if kill_seen == 0 then
						out.pm4_kill_on = 1
					end
					kill_seen = kill_seen + 1
				else
					if kill_seen > 0 then
						out.pm4_kill_off = 1
					end
				end
			end
		end
		// PKT3_SET_SH_REG (0x76): SI_SH_REG_OFFSET = 0xb000
		//   SPI_SHADER_USER_DATA_VS_6 = ((0xb130 + 24) - 0xb000) >> 2 = 0x52
		//   SPI_SHADER_USER_DATA_VS_8 = ((0xb130 + 32) - 0xb000) >> 2 = 0x54
		if op == 0x76 and cnt >= 4 then
			local reg0: u32 = base[(i + 1) as usize] & 0xFFFF
			local nregs: u32 = cnt - 2
			if reg0 == 0x52 and nregs >= 2 then
				local lo: u64 = base[(i + 2) as usize] as u64
				local hi: u64 = base[(i + 3) as usize] as u64
				if (lo | (hi << 32)) == exp_tex_va then
					out.pm4_vs_tex_slow = 1
				end
			end
			if reg0 == 0x54 and nregs >= 2 then
				local lo: u64 = base[(i + 2) as usize] as u64
				local hi: u64 = base[(i + 3) as usize] as u64
				if (lo | (hi << 32)) == exp_buf_va then
					out.pm4_vs_buf_bound = 1
				end
			end
		end
		i = i + (cnt as u64)
	end
end

export function run_tests(st: *MyState, progs: *const TestProgs, ops: *const bt.DriverOps, want_amd: u32, out: *TestOut): i32
	out.* = { ..0 }
	out.is_amd = want_amd

	local ddesc: bt.DeviceDesc = {
		mem       = (&st.mem[0]) as u64,
		mem_bytes = 131072,
		power     = bt.POWER_LOW,
		flags     = bt.DEV_FLAG_REQUIRE_GFX,
		..0
	}
	if want_amd ~= 0 then
		ddesc.flags = ddesc.flags | bt.DEV_FLAG_VALIDATE_PM4
	end
	local rc = bf.open_ops(&st.dev, &ddesc, ops)
	if rc ~= bt.OK then
		out.err_code = 1
		return 1
	end

	// Allocate shared upload slab (64 KiB)
	local slab: bt.Slab
	rc = bf.alloc_slab(&st.dev, 65536, bt.MEM_UPLOAD, &slab)
	if rc ~= bt.OK then out.err_code = 2; return 2 end

	// Allocate 64x64 BGRA8 color RT + D32F depth RT + 4x4 cutout texture + 2x2 sky texture
	local rt_col: bt.Texture
	local rt_dep: bt.Texture
	local tex_cut: bt.Texture
	local tex_sky: bt.Texture
	local td_rt: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	rc = bf.new_texture(&st.dev, &td_rt, &rt_col)
	if rc ~= bt.OK then out.err_code = 3; return 3 end
	local td_dep: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	rc = bf.new_texture(&st.dev, &td_dep, &rt_dep)
	if rc ~= bt.OK then out.err_code = 4; return 4 end
	local td_cut: bt.TextureDesc = { width = 4, height = 4, format = bt.FMT_BGRA8, mem = bt.MEM_UPLOAD, ..0 }
	rc = bf.new_texture(&st.dev, &td_cut, &tex_cut)
	if rc ~= bt.OK then out.err_code = 5; return 5 end
	local td_sky: bt.TextureDesc = { width = 2, height = 2, format = bt.FMT_BGRA8, mem = bt.MEM_UPLOAD, ..0 }
	rc = bf.new_texture(&st.dev, &td_sky, &tex_sky)
	if rc ~= bt.OK then out.err_code = 6; return 6 end

	// Populate 4x4 cutout texture: border = opaque green (BGRA 0xFF00FF00), center 2x2 = transparent (0x00000000)
	for y in 0 ..< 4 do
		local row = (tex_cut.cpu_va + (y as u64) * (tex_cut.pitch as u64)) as *u32
		for x in 0 ..< 4 do
			if x >= 1 and x <= 2 and y >= 1 and y <= 2 then
				row[x as usize] = 0x00000000
			else
				row[x as usize] = 0xFF00FF00
			end
		end
	end
	// Populate 2x2 sky texture: solid cyan-white (BGRA: B=200, G=200, R=100, A=255 -> 0xFF64C8C8)
	for y in 0 ..< 2 do
		local row = (tex_sky.cpu_va + (y as u64) * (tex_sky.pitch as u64)) as *u32
		for x in 0 ..< 2 do
			row[x as usize] = 0xFF64C8C8
		end
	end

	local qv = (slab.cpu_va + 0x0000) as *f32
	write_v48_pos(&qv[0],  -1.0, -1.0, 0.5, 0.0, 0.0); write_v48_col(&qv[0],  1.0, 1.0, 1.0, 1.0)
	write_v48_pos(&qv[12],  1.0, -1.0, 0.5, 1.0, 0.0); write_v48_col(&qv[12], 1.0, 1.0, 1.0, 1.0)
	write_v48_pos(&qv[24],  1.0,  1.0, 0.5, 1.0, 1.0); write_v48_col(&qv[24], 1.0, 1.0, 1.0, 1.0)
	write_v48_pos(&qv[36], -1.0, -1.0, 0.5, 0.0, 0.0); write_v48_col(&qv[36], 1.0, 1.0, 1.0, 1.0)
	write_v48_pos(&qv[48],  1.0,  1.0, 0.5, 1.0, 1.0); write_v48_col(&qv[48], 1.0, 1.0, 1.0, 1.0)
	write_v48_pos(&qv[60], -1.0,  1.0, 0.5, 0.0, 1.0); write_v48_col(&qv[60], 1.0, 1.0, 1.0, 1.0)

	local sv = (slab.cpu_va + 0x0200) as *f32
	write_v48_pos(&sv[0],  -0.3, -0.3, 0.5, 0.0, 0.0); write_v48_col(&sv[0],  1.0, 1.0, 1.0, 1.0)
	write_v48_pos(&sv[12],  0.3, -0.3, 0.5, 1.0, 0.0); write_v48_col(&sv[12], 1.0, 1.0, 1.0, 1.0)
	write_v48_pos(&sv[24],  0.0,  0.3, 0.5, 0.5, 1.0); write_v48_col(&sv[24], 1.0, 1.0, 1.0, 1.0)

	local ba = (slab.cpu_va + 0x0400) as *f32
	ba[0] = -0.5; ba[1] = 0.0; ba[2] = 1.0; ba[3] = 0.0; ba[4] = 0.0; ba[5] = 1.0
	local bb = (slab.cpu_va + 0x0440) as *f32
	bb[0] =  0.5; bb[1] = 0.0; bb[2] = 1.0; bb[3] = 1.0; bb[4] = 0.0; bb[5] = 1.0

	local tbl_cut_buf: bt.Buffer = { gpu_va = slab.gpu_va + 0x0500, cpu_va = slab.cpu_va + 0x0500, size = 256, ..0 }
	local tb_cut: bt.TexBinding = { tex = (&tex_cut) as u64, filter = bt.FILTER_NEAREST, wrap = 1, ..0 }
	rc = bf.write_tex_table(&st.dev, &tbl_cut_buf, &tb_cut, 1)
	if rc ~= bt.OK then out.err_code = 7; return 7 end
	local tbl_sky_buf: bt.Buffer = { gpu_va = slab.gpu_va + 0x0600, cpu_va = slab.cpu_va + 0x0600, size = 256, ..0 }
	local tb_sky: bt.TexBinding = { tex = (&tex_sky) as u64, filter = bt.FILTER_NEAREST, wrap = 1, ..0 }
	rc = bf.write_tex_table(&st.dev, &tbl_sky_buf, &tb_sky, 1)
	if rc ~= bt.OK then out.err_code = 8; return 8 end

	local sep_vs_u = (slab.cpu_va + 0x0700) as *f32
	sep_vs_u[0] = 0.0; sep_vs_u[1] = 0.55; sep_vs_u[2] = 0.0; sep_vs_u[3] = 0.0
	local sep_fs_u = (slab.cpu_va + 0x0800) as *f32
	sep_fs_u[0] = 1.0; sep_fs_u[1] = 0.0; sep_fs_u[2] = 1.0; sep_fs_u[3] = 1.0
	local sky_u = (slab.cpu_va + 0x0900) as *f32
	sky_u[0] = 1.0; sky_u[1] = 0.5; sky_u[2] = 0.5; sky_u[3] = 1.0

	local smv = (slab.cpu_va + 0x0A00) as *f32
	// Submesh 0 (left red tri, indices 0..2)
	write_v48_pos(&smv[0],  -0.9, -0.4, 0.5, 0.0, 0.0); write_v48_col(&smv[0],  1.0, 0.0, 0.0, 1.0)
	write_v48_pos(&smv[12], -0.2, -0.4, 0.5, 1.0, 0.0); write_v48_col(&smv[12], 1.0, 0.0, 0.0, 1.0)
	write_v48_pos(&smv[24], -0.55, 0.4, 0.5, 0.5, 1.0); write_v48_col(&smv[24], 1.0, 0.0, 0.0, 1.0)
	// Submesh 1 (right blue tri, indices 3..5)
	write_v48_pos(&smv[36],  0.2, -0.4, 0.5, 0.0, 0.0); write_v48_col(&smv[36], 0.0, 0.0, 1.0, 1.0)
	write_v48_pos(&smv[48],  0.9, -0.4, 0.5, 1.0, 0.0); write_v48_col(&smv[48], 0.0, 0.0, 1.0, 1.0)
	write_v48_pos(&smv[60],  0.55, 0.4, 0.5, 0.5, 1.0); write_v48_col(&smv[60], 0.0, 0.0, 1.0, 1.0)
	local smi = (slab.cpu_va + 0x0C00) as *u32
	smi[0] = 0; smi[1] = 1; smi[2] = 2; smi[3] = 3; smi[4] = 4; smi[5] = 5

	// Command IB slab (64 KiB upload)
	local ib_slab: bt.Slab
	rc = bf.alloc_slab(&st.dev, 65536, bt.MEM_UPLOAD, &ib_slab)
	if rc ~= bt.OK then out.err_code = 43; return 43 end
	local ib_buf: bt.Buffer
	bf.slice_buffer(&ib_slab, 0, 65536, &ib_buf)

	// Pipelines
	local p_cut: bt.Handle
	local p_opq: bt.Handle
	local p_skin: bt.Handle
	local p_sep: bt.Handle
	local p_sky: bt.Handle
	local p_pass: bt.Handle

	local gd: bt.GfxDesc = {
		vs = progs.cutout_vs, fs = progs.cutout_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_NONE, blend = bt.BLEND_OPAQUE,
		depth_write = bt.DEPTH_WRITE_ON, vb_stride = 48,
		flags = bt.GFX_FLAG_ALPHA_KILL, ..0
	}
	gd.color_fmt[0] = bt.FMT_BGRA8
	rc = bf.new_gfx(&st.dev, &gd, &p_cut)
	if rc ~= bt.OK then out.err_code = 9; return 9 end

	gd.vs = progs.skin_vs; gd.fs = progs.solid_fs; gd.flags = 0
	rc = bf.new_gfx(&st.dev, &gd, &p_skin)
	if rc ~= bt.OK then out.err_code = 10; return 10 end

	gd.vs = progs.pass_vs; gd.fs = progs.solid_fs; gd.flags = 0
	rc = bf.new_gfx(&st.dev, &gd, &p_opq)
	if rc ~= bt.OK then out.err_code = 11; return 11 end
	p_pass = p_opq

	gd.vs = progs.sep_vs; gd.fs = progs.sep_fs; gd.flags = 0
	rc = bf.new_gfx(&st.dev, &gd, &p_sep)
	if rc ~= bt.OK then out.err_code = 12; return 12 end

	gd.vs = progs.sky_vs; gd.fs = progs.sky_fs; gd.depth_write = bt.DEPTH_WRITE_OFF; gd.depth_cmp = 6 // Compare.ALWAYS
	rc = bf.new_gfx(&st.dev, &gd, &p_sky)
	if rc ~= bt.OK then out.err_code = 13; return 13 end

	// =========================================================================
	// Test A (#232 + #231): Alpha-Kill Cutout + PM4 KILL_ENABLE & VS_6..7 Check
	// =========================================================================
	rc = bf.begin(&st.dev, &st.cmd, &ib_buf)
	if rc ~= bt.OK then out.err_code = 14; return 14 end

	local pass: bt.Pass = {
		color_count = 1, depth_tex = rt_dep.handle, depth_load = bt.LOAD_CLEAR, clear_depth = 1.0,
		vp = { x = 0, y = 0, w = 64, h = 64 }, ..0
	}
	pass.color[0] = { tex = rt_col.handle, load = bt.LOAD_CLEAR, store = bt.STORE_KEEP, clear_r = 0.0, clear_g = 0.0, clear_b = 1.0, clear_a = 1.0 }
	rc = bf.begin_pass(&st.cmd, &pass)
	if rc ~= bt.OK then out.err_code = 15; return 15 end

	// First draw on .slow_state with tex_table_va != 0 + ALPHA_KILL pipe!
	local dr: bt.Draw = {
		pipeline = p_cut, vb_va = slab.gpu_va + 0x0000, count = 6, instances = 1,
		vb_stride = 48, tex_table_va = slab.gpu_va + 0x0500, ..0
	}
	rc = bf.draw(&st.cmd, &dr)
	if rc ~= bt.OK then out.err_code = 16; return 16 end

	// Switch to opaque pipe (flags=0) and draw off-screen degenerate tri with VS_BUF bound to verify KILL_ENABLE clears & VS_BUF binds!
	local offv = (slab.cpu_va + 0x0D00) as *f32
	write_v48_pos(&offv[0],  2.0, 2.0, 0.5, 0.0, 0.0); write_v48_col(&offv[0],  0.0, 0.0, 0.0, 1.0)
	write_v48_pos(&offv[12], 2.5, 2.0, 0.5, 0.0, 0.0); write_v48_col(&offv[12], 0.0, 0.0, 0.0, 1.0)
	write_v48_pos(&offv[24], 2.0, 2.5, 0.5, 0.0, 0.0); write_v48_col(&offv[24], 0.0, 0.0, 0.0, 1.0)
	bf.constants(&st.cmd, bt.STAGE_VS_BUF, (slab.gpu_va + 0x0400) as *const u8, 32)
	local dr2: bt.Draw = {
		pipeline = p_opq, vb_va = slab.gpu_va + 0x0D00, count = 3, instances = 1, vb_stride = 48, ..0
	}
	rc = bf.draw(&st.cmd, &dr2)
	if rc ~= bt.OK then out.err_code = 17; return 17 end

	bf.end_pass(&st.cmd)
	bf.barrier(&st.cmd, bt.BARRIER_TO_HOST)
	bf.finish(&st.cmd)
	if want_amd ~= 0 then
		scan_amd_pm4(st.cmd.ib_cpu_va, st.cmd.cursor, slab.gpu_va + 0x0500, slab.gpu_va + 0x0400, out)
	end
	local f1: bt.Fence
	rc = bf.submit(&st.dev, bt.QUEUE_GFX, &st.cmd, &f1)
	if rc ~= bt.OK then out.err_code = 18; return 18 end
	bf.wait(&st.dev, &f1, 0xFFFFFFFFFFFFFFFF)

	out.cutout_center = read_px(rt_col.cpu_va, rt_col.pitch, 32, 32)
	out.cutout_border = read_px(rt_col.cpu_va, rt_col.pitch, 4, 4)
	// Center must be blue clear (0xFF0000FF), border must be green (0xFF00FF00)
	if out.cutout_center ~= 0xFF0000FF then out.err_code = 19; return 19 end
	if out.cutout_border ~= 0xFF00FF00 then out.err_code = 20; return 20 end

	// =========================================================================
	// Test B (#231): Portable VS Storage Buffer Binding (Stage.VS_BUF -> buf0)
	// =========================================================================
	rc = bf.begin(&st.dev, &st.cmd, &ib_buf)
	if rc ~= bt.OK then out.err_code = 21; return 21 end
	pass.color[0].clear_b = 0.0
	rc = bf.begin_pass(&st.cmd, &pass)
	if rc ~= bt.OK then out.err_code = 22; return 22 end

	// Draw 1: buf0 = A (shift left -0.5, red)
	rc = bf.constants(&st.cmd, bt.STAGE_VS_BUF, (slab.gpu_va + 0x0400) as *const u8, 32)
	if rc ~= bt.OK then out.err_code = 23; return 23 end
	local dr_s: bt.Draw = {
		pipeline = p_skin, vb_va = slab.gpu_va + 0x0200, count = 3, instances = 1, vb_stride = 48, ..0
	}
	rc = bf.draw(&st.cmd, &dr_s)
	if rc ~= bt.OK then out.err_code = 24; return 24 end

	// Draw 2: buf0 = B (shift right +0.5, yellow)
	rc = bf.constants(&st.cmd, bt.STAGE_VS_BUF, (slab.gpu_va + 0x0440) as *const u8, 32)
	if rc ~= bt.OK then out.err_code = 25; return 25 end
	rc = bf.draw(&st.cmd, &dr_s)
	if rc ~= bt.OK then out.err_code = 26; return 26 end

	bf.end_pass(&st.cmd)
	bf.barrier(&st.cmd, bt.BARRIER_TO_HOST)
	bf.finish(&st.cmd)
	local f2: bt.Fence
	rc = bf.submit(&st.dev, bt.QUEUE_GFX, &st.cmd, &f2)
	if rc ~= bt.OK then out.err_code = 27; return 27 end
	bf.wait(&st.dev, &f2, 0xFFFFFFFFFFFFFFFF)

	out.skin_left  = read_px(rt_col.cpu_va, rt_col.pitch, 16, 32)
	out.skin_mid   = read_px(rt_col.cpu_va, rt_col.pitch, 32, 32)
	out.skin_right = read_px(rt_col.cpu_va, rt_col.pitch, 48, 32)
	// Left = red (0xFFFF0000), mid = black (0xFF000000), right = yellow (0xFFFFFF00)
	if out.skin_left  ~= 0xFFFF0000 then out.err_code = 28; return 28 end
	if out.skin_mid   ~= 0xFF000000 then out.err_code = 29; return 29 end
	if out.skin_right ~= 0xFFFFFF00 then out.err_code = 30; return 30 end

	// =========================================================================
	// Test C (#230): Ergo Scene (separate VS/FS unif, sky custom, first_index, PsoCache ALPHA_KILL)
	// =========================================================================
	st.rcfg = {
		standard_pipe  = p_pass,
		basic_pipe     = p_pass,
		depth_tex      = rt_dep.handle,
		ib_bytes       = 65536,
		ubo_bytes      = 65536,
		geo_slab_bytes = 65536,
		clear_bgra     = 0xFF000000,
		sky_pipe       = p_sky,
		color_fmt      = bt.FMT_BGRA8,
		depth_fmt      = bt.FMT_D32F,
		ring_slots     = 1,
		..0
	}
	rc = st.renderer:init_ex(&st.dev, nil, &st.rcfg)
	if rc ~= bt.OK then out.err_code = 31; return 31 end

	st.slib = {
		std_vs   = progs.pass_vs,
		std_fs   = progs.solid_fs,
		basic_vs = progs.pass_vs,
		basic_fs = progs.solid_fs,
		..0
	}
	rc = sc.pso_cache_init(&st.pcache, &st.dev, &st.slib, &st.psos[0], 16)
	if rc ~= bt.OK then out.err_code = 32; return 32 end
	st.renderer:set_pso_cache(&st.pcache)

	rc = st.scene:init(&st.nodes[0], 16, &st.lights[0], 4)
	if rc ~= bt.OK then out.err_code = 33; return 33 end

	// 1. Custom Sky Dome (custom UBO + custom texture table!)
	sc.scene_set_sky(&st.scene, 1, 0x000000, 0x000000)
	sc.scene_set_sky_custom(&st.scene, slab.gpu_va + 0x0900, slab.gpu_va + 0x0600)

	// 2. Separate VS & FS custom uniforms on MAT_SHADER
	local g_tri: sc.Geometry = {
		vb_va = slab.gpu_va + 0x0200, vb_cpu = slab.cpu_va + 0x0200,
		vert_count = 3, vb_stride = 48, bound_radius = 10.0, ..0
	}
	local m_sep: sc.Material
	sc.material_shader((p_sep.id as u64) | ((p_sep.gen as u64) << 32), slab.gpu_va + 0x0700, &m_sep)
	m_sep.cull = bt.CULL_NONE
	sc.mat_set_custom_fs_unif(&m_sep, slab.gpu_va + 0x0800)
	local h_sep = st.scene:add_mesh(&g_tri, &m_sep)
	if h_sep == 0 then out.err_code = 34; return 34 end

	// 3. Shared IB submesh via Geometry.first_index (only draw indices 3..5 = right blue tri!)
	local g_sub: sc.Geometry = {
		vb_va = slab.gpu_va + 0x0A00, vb_cpu = slab.cpu_va + 0x0A00,
		ib_va = slab.gpu_va + 0x0C00, ib_cpu = slab.cpu_va + 0x0C00,
		vert_count = 6, idx_count = 6, vb_stride = 48, idx_type = bt.IDX_U32,
		bound_radius = 10.0, first_index = 0
	}
	sc.geo_set_submesh(&g_sub, 3, 3)
	local m_opq: sc.Material
	sc.material_basic(0xFFFFFF, &m_opq)
	m_opq.cull = bt.CULL_NONE
	local h_sub = st.scene:add_mesh(&g_sub, &m_opq)
	if h_sub == 0 then out.err_code = 35; return 35 end

	// 4. Cutout material with alpha_cutoff = 0.5 -> distinct PsoCache entry with GFX_FLAG_ALPHA_KILL!
	local m_ak: sc.Material
	sc.material_basic(0xFFFFFF, &m_ak)
	m_ak.cull = bt.CULL_NONE
	m_ak.alpha_cutoff = 0.5
	local g_off: sc.Geometry = {
		vb_va = slab.gpu_va + 0x0D00, vb_cpu = slab.cpu_va + 0x0D00,
		vert_count = 3, vb_stride = 48, bound_radius = 10.0, ..0
	}
	local h_ak = st.scene:add_mesh(&g_off, &m_ak)
	if h_ak == 0 then out.err_code = 36; return 36 end

	st.cam:perspective(60.0, 1.0, 0.1, 100.0)
	st.cam:set_position(0.0, 0.0, 3.0)
	st.cam:look_at(0.0, 0.0, 0.0)
	st.cam:update()

	local rt_desc: sc.RenderTargetDesc = {
		color_tex   = rt_col.handle,
		depth_tex   = rt_dep.handle,
		vp_w        = 64,
		vp_h        = 64,
		clear_flags = sc.CLEAR_COLOR | sc.CLEAR_DEPTH,
		..0
	}
	rc = st.renderer:begin_offscreen(&st.cmd, &rt_desc, &st.fctx)
	if rc ~= bt.OK then out.err_code = 37; return 37 end
	rc = st.renderer:record_scene(&st.scene, &st.cam, &st.fctx)
	if rc ~= bt.OK then out.err_code = 44; return 44 end
	rc = st.renderer:end_offscreen(&st.fctx, &st.fence)
	if rc ~= bt.OK then out.err_code = 45; return 45 end
	bf.wait(&st.dev, &st.fence, 0xFFFFFFFFFFFFFFFF)

	// Verify all 4 Ergo #230 behaviors!
	out.ergo_sky_px    = read_px(rt_col.cpu_va, rt_col.pitch, 4, 4)
	out.ergo_sub_left  = read_px(rt_col.cpu_va, rt_col.pitch, 14, 38)
	out.ergo_sub_right = read_px(rt_col.cpu_va, rt_col.pitch, 50, 38)
	out.ergo_sep_px    = read_px(rt_col.cpu_va, rt_col.pitch, 32, 16)
	out.pso_count      = st.pcache.count

	local sb: u32 = out.ergo_sky_px & 0xFF
	local sg: u32 = (out.ergo_sky_px >> 8) & 0xFF
	local sr: u32 = (out.ergo_sky_px >> 16) & 0xFF
	if sb < 96 or sb > 104 or sg < 96 or sg > 104 or sr < 96 or sr > 104 then
		out.err_code = 38; return 38
	end
	if out.ergo_sub_left ~= out.ergo_sky_px then out.err_code = 39; return 39 end
	if out.ergo_sub_right ~= 0xFF0000FF then out.err_code = 40; return 40 end
	if out.ergo_sep_px ~= 0xFFFF00FF then out.err_code = 41; return 41 end
	if out.pso_count ~= 2 then out.err_code = 42; return 42 end

	local h: u64 = 0xCBF29CE484222325
	h = fnv_u32(h, out.cutout_center)
	h = fnv_u32(h, out.cutout_border)
	h = fnv_u32(h, out.skin_left)
	h = fnv_u32(h, out.skin_mid)
	h = fnv_u32(h, out.skin_right)
	h = fnv_u32(h, out.ergo_sky_px)
	h = fnv_u32(h, out.ergo_sub_left)
	h = fnv_u32(h, out.ergo_sub_right)
	h = fnv_u32(h, out.ergo_sep_px)
	h = fnv_u32(h, out.pso_count)
	out.hash = h

	sc.pso_cache_destroy(&st.pcache)
	st.renderer:destroy()
	bf.free_pipeline(&st.dev, (p_cut.id as u64) | ((p_cut.gen as u64) << 32))
	bf.free_pipeline(&st.dev, (p_opq.id as u64) | ((p_opq.gen as u64) << 32))
	bf.free_pipeline(&st.dev, (p_skin.id as u64) | ((p_skin.gen as u64) << 32))
	bf.free_pipeline(&st.dev, (p_sep.id as u64) | ((p_sep.gen as u64) << 32))
	bf.free_pipeline(&st.dev, (p_sky.id as u64) | ((p_sky.gen as u64) << 32))
	bf.free_texture(&st.dev, &tex_cut)
	bf.free_texture(&st.dev, &tex_sky)
	bf.free_texture(&st.dev, &rt_dep)
	bf.free_texture(&st.dev, &rt_col)
	bf.free_slab(&st.dev, &ib_slab)
	bf.free_slab(&st.dev, &slab)
	bf.close(&st.dev)
	return 0
end

end
EOF

"$HYDRO" compile "$TMP/t230.hydro" -o "$TMP/t230.asm"

cat > "$TMP/host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/fmt.asm" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/cpu.asm" as dcpu
import "std/bifrost/drivers/amd.asm" as damd
import "std/bifrost/scene.asm" as sc
import "$TMP/t230.asm" as t230

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

if_arch x86
	TEST_CPU_ISA = bt.ISA_CPU_AVX2
else
	TEST_CPU_ISA = bt.ISA_CPU_NEON
end

// _fill_prog(dst: arg0, code_ptr: arg1, code_bytes: arg2, full_regs: arg3, const_vec4s: arg4, num_bufs: arg5)
align 4
_fill_prog:
	do
		let dst @ abi.arg0, ptr @ abi.arg1, sz @ abi.arg2, fr @ abi.arg3, cv @ abi.arg4, nb @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		// Zero 64B bt.Program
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
		mem32[dst + bt.Program.num_bufs] = nb:32
		t0:32 = bt.ProgramKind.NATIVE
		mem32[dst + bt.Program.kind] = t0:32
		t0:32 = TEST_CPU_ISA
		mem32[dst + bt.Program.isa_id] = t0:32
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
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let argc @ abi.s0, want_amd @ abi.s1, p @ abi.s2, outp @ abi.s3

		argc := a0
		want_amd = 0
		if argc >u 1 then
			want_amd = 1
		end
		addr.near @outp, g_out

		if want_amd ~= 0 then
			addr.near @a0, g_progs + t230.TestProgs.cutout_vs
			addr.near @a1, s_cutout_vs_amd
			movi @a2, s_cutout_vs_amd.SIZE
			movi @a3, s_cutout_vs_amd.FULLREGS
			movi @a4, s_cutout_vs_amd.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.cutout_fs
			addr.near @a1, s_cutout_fs_amd
			movi @a2, s_cutout_fs_amd.SIZE
			movi @a3, s_cutout_fs_amd.FULLREGS
			movi @a4, s_cutout_fs_amd.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.skin_vs
			addr.near @a1, s_skin_vs_amd
			movi @a2, s_skin_vs_amd.SIZE
			movi @a3, s_skin_vs_amd.FULLREGS
			movi @a4, s_skin_vs_amd.CONSTVEC4S
			a5 = 1
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.solid_fs
			addr.near @a1, s_solid_fs_amd
			movi @a2, s_solid_fs_amd.SIZE
			movi @a3, s_solid_fs_amd.FULLREGS
			movi @a4, s_solid_fs_amd.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.sep_vs
			addr.near @a1, s_sep_vs_amd
			movi @a2, s_sep_vs_amd.SIZE
			movi @a3, s_sep_vs_amd.FULLREGS
			movi @a4, s_sep_vs_amd.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.sep_fs
			addr.near @a1, s_sep_fs_amd
			movi @a2, s_sep_fs_amd.SIZE
			movi @a3, s_sep_fs_amd.FULLREGS
			movi @a4, s_sep_fs_amd.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.sky_vs
			addr.near @a1, s_sky_vs_amd
			movi @a2, s_sky_vs_amd.SIZE
			movi @a3, s_sky_vs_amd.FULLREGS
			movi @a4, s_sky_vs_amd.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.sky_fs
			addr.near @a1, s_sky_fs_amd
			movi @a2, s_sky_fs_amd.SIZE
			movi @a3, s_sky_fs_amd.FULLREGS
			movi @a4, s_sky_fs_amd.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.pass_vs
			addr.near @a1, s_pass_vs_amd
			movi @a2, s_pass_vs_amd.SIZE
			movi @a3, s_pass_vs_amd.FULLREGS
			movi @a4, s_pass_vs_amd.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
		else
			addr.near @a0, g_progs + t230.TestProgs.cutout_vs
			addr.near @a1, s_cutout_vs_cpu
			movi @a2, s_cutout_vs_cpu.SIZE
			movi @a3, s_cutout_vs_cpu.FULLREGS
			movi @a4, s_cutout_vs_cpu.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.cutout_fs
			addr.near @a1, s_cutout_fs_cpu
			movi @a2, s_cutout_fs_cpu.SIZE
			movi @a3, s_cutout_fs_cpu.FULLREGS
			movi @a4, s_cutout_fs_cpu.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.skin_vs
			addr.near @a1, s_skin_vs_cpu
			movi @a2, s_skin_vs_cpu.SIZE
			movi @a3, s_skin_vs_cpu.FULLREGS
			movi @a4, s_skin_vs_cpu.CONSTVEC4S
			a5 = 1
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.solid_fs
			addr.near @a1, s_solid_fs_cpu
			movi @a2, s_solid_fs_cpu.SIZE
			movi @a3, s_solid_fs_cpu.FULLREGS
			movi @a4, s_solid_fs_cpu.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.sep_vs
			addr.near @a1, s_sep_vs_cpu
			movi @a2, s_sep_vs_cpu.SIZE
			movi @a3, s_sep_vs_cpu.FULLREGS
			movi @a4, s_sep_vs_cpu.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.sep_fs
			addr.near @a1, s_sep_fs_cpu
			movi @a2, s_sep_fs_cpu.SIZE
			movi @a3, s_sep_fs_cpu.FULLREGS
			movi @a4, s_sep_fs_cpu.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.sky_vs
			addr.near @a1, s_sky_vs_cpu
			movi @a2, s_sky_vs_cpu.SIZE
			movi @a3, s_sky_vs_cpu.FULLREGS
			movi @a4, s_sky_vs_cpu.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.sky_fs
			addr.near @a1, s_sky_fs_cpu
			movi @a2, s_sky_fs_cpu.SIZE
			movi @a3, s_sky_fs_cpu.FULLREGS
			movi @a4, s_sky_fs_cpu.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
			addr.near @a0, g_progs + t230.TestProgs.pass_vs
			addr.near @a1, s_pass_vs_cpu
			movi @a2, s_pass_vs_cpu.SIZE
			movi @a3, s_pass_vs_cpu.FULLREGS
			movi @a4, s_pass_vs_cpu.CONSTVEC4S
			a5 = 0
			invoke _fill_prog
		end

		addr.near @a0, g_ops
		if want_amd ~= 0 then
			invoke damd.get_ops
		else
			invoke dcpu.get_ops
		end

		addr.near @a0, g_state
		addr.near @a1, g_progs
		addr.near @a2, g_ops
		a3 := want_amd
		addr.near @a4, g_out
		invoke t230.run_tests
		if r0 ~= 0 then
			addr.near @p, g_line
			a0 := p
			addr.near @a1, s_err
			a2 = 4
			invoke _copy_str
			p := r0
			a0 := p
			a1 = 32
			a2 = smem32[outp + t230.TestOut.err_code]
			invoke fmt.i64_dec
			p += r0
			t0 = 10
			mem8[p] = t0
			p += 1
			a0 = 1
			addr.near @a1, g_line
			a2 := p
			a2 -= a1
			invoke osio.write
			a0 = smem32[outp + t230.TestOut.err_code]
			invoke osproc.exit
		end

		addr.near @p, g_line
		a0 := p
		addr.near @a1, s_ok
		a2 = 8
		invoke _copy_str
		p := r0
		a0 := p
		a1 = 32
		a2 = mem64[outp + t230.TestOut.hash]
		invoke fmt.u64_hex
		p += r0
		a0 := p
		addr.near @a1, s_pso
		a2 = 5
		invoke _copy_str
		p := r0
		a0 := p
		a1 = 16
		a2:32 = mem32[outp + t230.TestOut.pso_count]
		invoke fmt.u64_dec
		p += r0
		a0 := p
		addr.near @a1, s_pm4
		a2 = 5
		invoke _copy_str
		p := r0
		a0 := p
		a1 = 8
		a2:32 = mem32[outp + t230.TestOut.pm4_kill_on]
		invoke fmt.u64_dec
		p += r0
		a0 := p
		a1 = 8
		a2:32 = mem32[outp + t230.TestOut.pm4_kill_off]
		invoke fmt.u64_dec
		p += r0
		a0 := p
		a1 = 8
		a2:32 = mem32[outp + t230.TestOut.pm4_vs_tex_slow]
		invoke fmt.u64_dec
		p += r0
		a0 := p
		a1 = 8
		a2:32 = mem32[outp + t230.TestOut.pm4_vs_buf_bound]
		invoke fmt.u64_dec
		p += r0
		t0 = 10
		mem8[p] = t0
		p += 1

		a0 = 1
		addr.near @a1, g_line
		a2 := p
		a2 -= a1
		invoke osio.write

		a0 = 0
		invoke osproc.exit
	end

align 4
_copy_str:
	do
		let d @ abi.arg0, s @ abi.arg1, n @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		while n >u 0 do
			t0:32 = mem8[s]
			mem8[d] = t0
			d += 1
			s += 1
			n -= 1
		end
		r0 := d
		ret
	end

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit sc.text
emit t230.text

// ---- Shader Binaries (AMD RDNA2 + Native CPU AOT AVX2 / NEON) ----
align 16
s_cutout_vs_amd:  emit t230.cutout_vs as amd_rdna2
s_cutout_fs_amd:  emit t230.cutout_fs as amd_rdna2
s_skin_vs_amd:    emit t230.skin_vs   as amd_rdna2
s_solid_fs_amd:   emit t230.solid_fs  as amd_rdna2
s_sep_vs_amd:     emit t230.sep_vs    as amd_rdna2
s_sep_fs_amd:     emit t230.sep_fs    as amd_rdna2
s_sky_vs_amd:     emit t230.sky_vs    as amd_rdna2
s_sky_fs_amd:     emit t230.sky_fs    as amd_rdna2
s_pass_vs_amd:    emit t230.pass_vs   as amd_rdna2

if_arch x86
	align 16
	s_cutout_vs_cpu: emit t230.cutout_vs as cpu_x64_avx2
	s_cutout_fs_cpu: emit t230.cutout_fs as cpu_x64_avx2
	s_skin_vs_cpu:   emit t230.skin_vs   as cpu_x64_avx2
	s_solid_fs_cpu:  emit t230.solid_fs  as cpu_x64_avx2
	s_sep_vs_cpu:    emit t230.sep_vs    as cpu_x64_avx2
	s_sep_fs_cpu:    emit t230.sep_fs    as cpu_x64_avx2
	s_sky_vs_cpu:    emit t230.sky_vs    as cpu_x64_avx2
	s_sky_fs_cpu:    emit t230.sky_fs    as cpu_x64_avx2
	s_pass_vs_cpu:   emit t230.pass_vs   as cpu_x64_avx2
else
	align 16
	s_cutout_vs_cpu: emit t230.cutout_vs as cpu_a64_neon
	s_cutout_fs_cpu: emit t230.cutout_fs as cpu_a64_neon
	s_skin_vs_cpu:   emit t230.skin_vs   as cpu_a64_neon
	s_solid_fs_cpu:  emit t230.solid_fs  as cpu_a64_neon
	s_sep_vs_cpu:    emit t230.sep_vs    as cpu_a64_neon
	s_sep_fs_cpu:    emit t230.sep_fs    as cpu_a64_neon
	s_sky_vs_cpu:    emit t230.sky_vs    as cpu_a64_neon
	s_sky_fs_cpu:    emit t230.sky_fs    as cpu_a64_neon
	s_pass_vs_cpu:   emit t230.pass_vs   as cpu_a64_neon
end

s_ok:  byte "OK HASH="
s_pso: byte " PSO="
s_pm4: byte " PM4="
s_err: byte "ERR="

text_end:
align 4096
region bss, nobits
	g_ops:   reserve bt.DriverOps
	g_progs: reserve t230.TestProgs
	g_out:   reserve t230.TestOut
	g_line:  reserve 128
	align 64
	g_state: reserve t230.MyState
end
emit bss
bss_end:
EOF

echo "=== 3. Build & Run Dual-Arch CPU Verification (sysv_x64 AVX2 + aapcs64 NEON) ==="
"$SAP" build --target sysv_x64 "$TMP/host.asm" -o "$TMP/test_x64"
"$SAP" build --target aapcs64  "$TMP/host.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_x64" "$TMP/test_a64"

OUT_X64="$(run_x64 "$TMP/test_x64")"
OUT_A64="$(run_a64 "$TMP/test_a64")"
echo "  sysv_x64 (AVX2): $OUT_X64"
echo "  aapcs64  (NEON): $OUT_A64"
if [[ "$OUT_X64" != "$OUT_A64" ]]; then
	echo "FAIL: sysv_x64 and aapcs64 outputs differ!"
	exit 1
fi
echo "PASS: Bit-identical #230/#231/#232 CPU verification across sysv_x64 AVX2 and aapcs64 NEON!"

if ls /dev/dri/renderD* >/dev/null 2>&1; then
	echo "=== 4. Live AMD Silicon + PM4 Verification (POWER_LOW + VALIDATE_PM4) ==="
	OUT_AMD="$(run_x64 "$TMP/test_x64" --amd)"
	echo "  driver_amd (live): $OUT_AMD"
	if [[ "$OUT_AMD" != *"PM4=1111"* ]]; then
		echo "FAIL: Expected PM4=1111 (kill_on=1, kill_off=1, vs_tex_slow=1, vs_buf_bound=1), got: $OUT_AMD"
		exit 1
	fi
	echo "PASS: Live AMD cutout + VS buf0 + PM4 (DB_SHADER_CONTROL.KILL_ENABLE on/off, VS_6..7 slow_state, VS_8..9 buf0) + Ergo #230 verified!"
else
	echo "SKIP: No /dev/dri/renderD* device present for live AMD run."
fi

echo "ALL #230 / #231 / #232 TESTS PASSED!"
