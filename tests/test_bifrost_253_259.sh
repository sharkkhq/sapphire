#!/usr/bin/env bash
# tests/test_bifrost_253_259.sh — Permanent Regression & Execution Proof Suite for Issues #253-#259
# Proves with REAL execution (zero mocked assertions):
#   Section 1 (#255, #256):
#     - Single-import Hydro facade (`import "std/bifrost/ergo.asm" as ergo` only — ZERO scene/ergo_assets/ui2d/ergo_post)
#     - Fine-grained region split size savings > 90 KiB on both sysv_x64 and aapcs64
#     - `emit_once` collision-free composition (`ergo.core` + `ergo.assets` + host `std/json.asm` + `std/parse.asm`)
#     - Single-import Sapphire `.asm` consumer (`locals(t: ergo.Texture2D)`, `ergo.Texture2D.anisotropy`,
#       `ergo.Frustum.SIZE`, `ergo.CLAMP_TO_EDGE_WRAPPING`) on sysv_x64 & aapcs64
#   Section 2 (#253, #254, #257, #258, #259):
#     - #258: `vertex_set_argb_pick` byte-identical `(nw, cr, cg)` to `vertex_set_rgba_pick`
#     - #259: `Caps.max_anisotropy` (1 on CPU, 16 on AMD), auto-clamp without mutating caller `Texture2D.anisotropy`,
#       and >16 chunked `texture2d_bind_table` (count=20, 48-byte stride verified at slot 0 & slot 19)
#     - #257: `tex_mip_scratch_bytes` exact vectors + `tex_create_and_bind` 32x32 4-mip positive & negative
#       error paths (ERR_OOM, ERR_INVALID, ERR_OVERFLOW with zero resource leak)
#     - #253: `game_tex_vs` + `game_tex_fs` + 2-MRT `game_tex_pick_fs` with `MAT_FLG_ALPHA_KILL` + `alpha_cutoff=0.5`
#       on sysv_x64 (AVX2), aapcs64 (QEMU NEON, bit-identical color & pick hashes!), and Live AMD GPU (Radeon 610M)
#     - #254: On-demand 2x2 scissored CPU picking (`set_pick_pipeline`, `pick_on_demand == 1`, 1-MRT main pass,
#       `renderer_pick_at`, `renderer_pick_query`, `snap_hash` invariant, `dev.res_alive == 0`)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_253_259.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# ============================================================================
# Section 1 — Issue #255 & #256: Single-Import Facade, Region Split & emit_once
# ============================================================================
echo "=== Section 1: Issue #255 & #256 (Single-Import Facade, Region Split >90 KiB, emit_once) ==="

cat > "$TMP/s1_facade.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ergo.asm" as ergo

export struct S1State
	dev:     bt.Device
	mem:     [65536]u8
	rgba:    [256]u8
	scratch: [1024]u8
end

region text

function verify_type_surface(): u32
	local t2d: ergo.Texture2D
	local mtd: ergo.MipTextureDesc
	local cbd: ergo.TexCreateBindDesc
	local fru: ergo.Frustum
	local m4:  ergo.Mat4
	local vtx: ergo.Vertex
	local rnd: ergo.Renderer
	local scn: ergo.Scene
	local cam: ergo.Camera
	local uib: ergo.Ui2dBatcher

	t2d.wrap = ergo.CLAMP_TO_EDGE_WRAPPING
	t2d.anisotropy = 4
	mtd.width = 8
	cbd.width = 8
	m4.m[0] = 1.0
	vtx.pw = 1.0
	rnd.pick_on_demand = 0
	scn.node_alive = 0
	cam.fov_deg = 60.0
	uib.batch_count = 0
	fru.p[0].d = 0.0

	local tm = ergo.TonemapMode.ACES
	if tm ~= ergo.TonemapMode.ACES then return 1 end
	if t2d.wrap ~= ergo.CLAMP_TO_EDGE_WRAPPING then return 2 end
	return 0
end

export function run_s1_facade(st: *S1State, ops: *const bt.DriverOps): i32
	if verify_type_surface() ~= 0 then return 1 end

	local cam: ergo.Camera
	cam:perspective(60.0, 1.0, 0.1, 100.0)
	cam:set_position(0.0, 0.0, 3.0)
	cam:look_at(0.0, 0.0, 0.0)
	cam:update()

	local fru: ergo.Frustum
	ergo.frustum_from_vp(&fru, &cam.vp)
	if not ergo.frustum_test_sphere(&fru, 0.0, 0.0, 0.0, 0.5) then return 2 end
	if ergo.frustum_test_sphere(&fru, 0.0, 0.0, 20.0, 0.5) then return 3 end

	local v1: ergo.Vertex
	local v2: ergo.Vertex
	ergo.vertex_set_argb_pick(&v1, 0xFFE04020, 0x1234)
	ergo.vertex_set_rgba_pick(&v2, 0xFF2040E0, 0x1234)
	if v1.nw ~= v2.nw or v1.cr ~= v2.cr or v1.cg ~= v2.cg then return 4 end

	if ergo.tex_mip_scratch_bytes(64, 64, 0) ~= 8192 then return 5 end

	local dd: bt.DeviceDesc = {
		mem       = (&st.mem[0]) as u64,
		mem_bytes = 65536,
		flags     = bt.DEV_FLAG_REQUIRE_GFX,
		..0
	}
	if bf.open_ops(&st.dev, &dd, ops) ~= bt.OK then return 6 end

	for i in 0 ..< 256 do
		st.rgba[i] = 255
	end
	local tbl_slab: bt.Slab
	if bf.alloc_slab(&st.dev, 4096, bt.MEM_UPLOAD, &tbl_slab) ~= bt.OK then
		bf.close(&st.dev)
		return 7
	end
	local tbl_buf: bt.Buffer
	bf.slice_buffer(&tbl_slab, 0, 4096, &tbl_buf)

	local tex: bt.Texture
	local t2d: ergo.Texture2D
	local cbd: ergo.TexCreateBindDesc = {
		dev         = &st.dev,
		src_rgba8   = &st.rgba[0],
		width       = 8,
		height      = 8,
		format      = bt.FMT_RGBA8,
		mip_levels  = 4,
		mem_flags   = bt.MEM_UPLOAD | bt.MEM_GPU,
		filter      = bt.FILTER_NEAREST_MIPMAP_NEAREST,
		wrap        = ergo.CLAMP_TO_EDGE_WRAPPING,
		anisotropy  = 4,
		scratch     = &st.scratch[0],
		scratch_cap = 1024,
		out_tex     = &tex,
		out_t2d     = &t2d,
		tex_tbl_buf = &tbl_buf
	}
	if ergo.tex_create_and_bind(&cbd) ~= bt.OK then
		bf.free_slab(&st.dev, &tbl_slab)
		bf.close(&st.dev)
		return 8
	end
	if tex.mip_levels ~= 4 then
		bf.free_texture(&st.dev, &tex)
		bf.free_slab(&st.dev, &tbl_slab)
		bf.close(&st.dev)
		return 9
	end

	bf.free_texture(&st.dev, &tex)
	bf.free_slab(&st.dev, &tbl_slab)
	if st.dev.res_alive ~= 0 then
		bf.close(&st.dev)
		return 10
	end
	bf.close(&st.dev)
	return 0
end

end
EOF

"$HYDRO" compile "$TMP/s1_facade.hydro" -o "$TMP/s1_facade.asm"

# Lightweight binary: emits ONLY ergo.math + ergo.tex2d + ergo.tex
cat > "$TMP/s1_light.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/cpu.asm" as dcpu
import "std/bifrost/ergo.asm" as ergo
import "$TMP/s1_facade.asm" as fac

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		addr.near @a0, g_ops
		invoke dcpu.get_ops
		addr.near @a0, g_st
		addr.near @a1, g_ops
		invoke fac.run_s1_facade
		a0 := r0
		invoke osproc.exit
	end

emit smem.text
emit osio.text
emit osproc.text
emit bfa.core
emit bf.swapchain
emit ergo.math
emit ergo.tex2d
emit ergo.tex
emit fac.text

align 4096
text_end:
region bss, address=text_end
	g_st:  reserve u8[fac.S1State.SIZE], align=16
	g_ops: reserve u8[bt.DriverOps.SIZE], align=16
	align 4096
	bss_end:
end
EOF

# Full binary: emits ergo.core + ergo.assets + host std/json.asm + std/parse.asm (tests emit_once!)
cat > "$TMP/s1_full.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/parse.asm" as prs
import "std/json.asm" as json
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/cpu.asm" as dcpu
import "std/bifrost/ergo.asm" as ergo
import "$TMP/s1_facade.asm" as fac

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		addr.near @a0, g_ops
		invoke dcpu.get_ops
		addr.near @a0, g_st
		addr.near @a1, g_ops
		invoke fac.run_s1_facade
		a0 := r0
		invoke osproc.exit
	end

emit smem.text
emit osio.text
emit osproc.text
emit bfa.core
emit bf.swapchain
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit ergo.core
emit ergo.assets
emit fac.text

align 4096
text_end:
region bss, address=text_end
	g_st:  reserve u8[fac.S1State.SIZE], align=16
	g_ops: reserve u8[bt.DriverOps.SIZE], align=16
	align 4096
	bss_end:
end
EOF

for abi in sysv_x64 aapcs64; do
	"$SAP" build --target "$abi" "$TMP/s1_light.asm" -o "$TMP/s1_light_${abi}"
	"$SAP" build --target "$abi" "$TMP/s1_full.asm"  -o "$TMP/s1_full_${abi}"
	chmod +x "$TMP/s1_light_${abi}" "$TMP/s1_full_${abi}"
	light_sz="$(wc -c < "$TMP/s1_light_${abi}")"
	full_sz="$(wc -c < "$TMP/s1_full_${abi}")"
	saved="$((full_sz - light_sz))"
	echo "  [${abi}] light=${light_sz} B, full=${full_sz} B, saved=${saved} B ($((saved / 1024)) KiB)"
	if [ "$saved" -le 92160 ]; then
		echo "FAIL: expected > 92160 B (>90 KiB) size savings on $abi, got $saved B"
		exit 1
	fi
done

run_x64 "$TMP/s1_light_sysv_x64"
run_x64 "$TMP/s1_full_sysv_x64"
run_a64 "$TMP/s1_light_aapcs64"
run_a64 "$TMP/s1_full_aapcs64"
echo "PASS 1a: Single-import Hydro facade + >90 KiB region split savings + emit_once collision-free composition verified on sysv_x64 & aapcs64!"

# Single-import Sapphire .asm consumer verification
cat > "$TMP/s1_asm_consumer.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/bifrost/ergo.asm" as ergo

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(t: ergo.Texture2D), align 16
			t0:32 = 4
			mem32[stack + frame.t + ergo.Texture2D.anisotropy] = t0:32
			t1:32 = ergo.CLAMP_TO_EDGE_WRAPPING
			mem32[stack + frame.t + ergo.Texture2D.wrap] = t1:32
			t0:32 = mem32[stack + frame.t + ergo.Texture2D.anisotropy]
			if t0:32 ~= 4 then
				a0 = 1
				invoke osproc.exit
			end
			t1:32 = mem32[stack + frame.t + ergo.Texture2D.wrap]
			if t1:32 ~= ergo.CLAMP_TO_EDGE_WRAPPING then
				a0 = 2
				invoke osproc.exit
			end
			movi @t0, ergo.Frustum.SIZE
			if t0 ~= 96 then
				a0 = 3
				invoke osproc.exit
			end
			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
align 4096
text_end:
region bss, address=text_end
	align 4096
	bss_end:
end
EOF

"$SAP" build --target sysv_x64 "$TMP/s1_asm_consumer.asm" -o "$TMP/s1_asm_x64"
"$SAP" build --target aapcs64  "$TMP/s1_asm_consumer.asm" -o "$TMP/s1_asm_a64"
chmod +x "$TMP/s1_asm_x64" "$TMP/s1_asm_a64"
run_x64 "$TMP/s1_asm_x64"
run_a64 "$TMP/s1_asm_a64"
echo "PASS 1b: Single-import Sapphire .asm consumer (locals(t: ergo.Texture2D), .anisotropy, Frustum.SIZE, CLAMP_TO_EDGE_WRAPPING) verified on sysv_x64 & aapcs64!"

# ============================================================================
# Section 2 — Issues #253, #254, #257, #258, #259 (CPU AVX2 == NEON + Live AMD)
# ============================================================================
echo "=== Section 2: Issues #253, #254, #257, #258, #259 (Dual-Arch CPU + Live AMD GPU) ==="

cat > "$TMP/s2_rt.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ergo.asm" as ergo

export struct Progs253
	game_tex_vs:      bt.Program
	game_tex_fs:      bt.Program
	game_tex_pick_fs: bt.Program
	pick_only_fs:     bt.Program
	pick_only_tex_fs: bt.Program
end

export struct Report253
	color_hash:      u64
	pick_hash:       u64
	front_bgra:      u32
	front_pick:      u32
	cutout_bgra:     u32
	cutout_pick:     u32
	bg_pick:         u32
	ondemand_front:  u32
	ondemand_back:   u32
	ondemand_cutout: u32
	ondemand_miss:   u32
	max_aniso:       u32
	res_alive:       u32
end

export struct State253
	dev:         bt.Device
	renderer:    ergo.Renderer
	scene:       ergo.Scene
	cam:         ergo.Camera
	nodes:       [16]ergo.SceneNode
	lights:      [8]ergo.Light
	t2ds:        [20]ergo.Texture2D
	mem:         [131072]u8
	cutout_rgba: [4096]u8   // 32x32x4
	opaque_rgba: [4096]u8   // 32x32x4
	mip_scratch: [4096]u8
end

region text

function pack_handle(h: *const bt.Handle): u64
	return (h.id as u64) | ((h.gen as u64) << 32)
end

function fnv1a_u32(h: u64, v: u32): u64
	return (h ^ (v as u64)) * 0x100000001B3
end

function hash_tex_u32(base: u64, pitch: u32, w: u32, h: u32): u64
	local acc: u64 = 0xCBF29CE484222325
	for y in 0 ..< h do
		local row = base + (y as u64) * (pitch as u64)
		for x in 0 ..< w do
			local p = (row + (x as u64) * 4) as *const u32
			acc = fnv1a_u32(acc, p.*)
		end
	end
	return acc
end

function read_px(base: u64, pitch: u32, x: u32, y: u32): u32
	local p = (base + (y as u64) * (pitch as u64) + (x as u64) * 4) as *const u32
	return p.*
end

function f32_to_u32_bits(p: *const f32): u32
	local up = p as *const u32
	return up.*
end

function write_tex_quad_vert(v: *ergo.Vertex, px: f32, py: f32, u: f32, tv: f32, argb: u32)
	v.px = px
	v.py = py
	v.pz = 0.0
	v.pw = 1.0
	v.nx = 0.0
	v.ny = 0.0
	v.nz = 1.0
	v.u  = u
	v.v  = tv
	ergo.vertex_set_argb_pick(v, argb, 0)
end

function fill_tex_quad(geo: *const ergo.Geometry, half_s: f32, z: f32, argb: u32)
	local vs = geo.vb_cpu as *ergo.Vertex
	local is = geo.ib_cpu as *u32
	write_tex_quad_vert(&vs[0], -half_s, -half_s, 0.0, 0.0, argb)
	write_tex_quad_vert(&vs[1],  half_s, -half_s, 1.0, 0.0, argb)
	write_tex_quad_vert(&vs[2],  half_s,  half_s, 1.0, 1.0, argb)
	write_tex_quad_vert(&vs[3], -half_s,  half_s, 0.0, 1.0, argb)
	vs[0].pz = z; vs[1].pz = z; vs[2].pz = z; vs[3].pz = z
	is[0] = 0; is[1] = 1; is[2] = 2
	is[3] = 0; is[4] = 2; is[5] = 3
end

export function run_253_259(st: *State253, ops: *const bt.DriverOps, progs: *const Progs253, is_amd: u32, rep: *Report253): i32
	rep.* = { ..0 }

	// ---- Issue #258: vertex_set_argb_pick byte-identical to vertex_set_rgba_pick ----
	local v1: ergo.Vertex
	local v2: ergo.Vertex
	ergo.vertex_set_argb_pick(&v1, 0xFFE04020, 0x1234)
	ergo.vertex_set_rgba_pick(&v2, 0xFF2040E0, 0x1234)
	if f32_to_u32_bits(&v1.nw) ~= f32_to_u32_bits(&v2.nw) then return 10 end
	if f32_to_u32_bits(&v1.cr) ~= f32_to_u32_bits(&v2.cr) then return 11 end
	if f32_to_u32_bits(&v1.cg) ~= f32_to_u32_bits(&v2.cg) then return 12 end
	// Also verify exact decoded values: nw = 0xE0 + 0x40*256 = 16608, cr = 0x20 + 0xFF*256 = 65312, cg = 4660
	if v1.nw ~= 16608.0 or v1.cr ~= 65312.0 or v1.cg ~= 4660.0 then return 13 end

	// ---- Issue #257: tex_mip_scratch_bytes exact vectors ----
	if ergo.tex_mip_scratch_bytes(0, 64, 0) ~= 0 then return 20 end
	if ergo.tex_mip_scratch_bytes(64, 64, 1) ~= 0 then return 21 end
	if ergo.tex_mip_scratch_bytes(64, 64, 0) ~= 8192 then return 22 end
	if ergo.tex_mip_scratch_bytes(1024, 1024, 4) ~= 2097152 then return 23 end
	// Adversarial overflow sentinel check (no u64 wraparound!)
	if ergo.tex_mip_scratch_bytes(0xFFFFFFFF, 0xFFFFFFFF, 0) ~= 0xFFFFFFFFFFFFFFFF then return 24 end

	// ---- Open device ----
	local dd: bt.DeviceDesc = {
		mem       = (&st.mem[0]) as u64,
		mem_bytes = 131072,
		power     = bt.POWER_LOW,
		flags     = bt.DEV_FLAG_REQUIRE_GFX | bt.DEV_FLAG_REQUIRE_MRT,
		..0
	}
	if is_amd ~= 0 then
		dd.flags = dd.flags | bt.DEV_FLAG_VALIDATE_PM4
	end
	if bf.open_ops(&st.dev, &dd, ops) ~= bt.OK then return 30 end

	// ---- Issue #259: Caps.max_anisotropy ----
	local caps: bt.Caps
	if bf.caps(&st.dev, &caps) ~= bt.OK then bf.close(&st.dev); return 31 end
	rep.max_aniso = caps.max_anisotropy
	if is_amd == 0 then
		if caps.max_anisotropy ~= 1 then bf.close(&st.dev); return 32 end
	else
		if caps.max_anisotropy ~= 16 then bf.close(&st.dev); return 33 end
	end

	// Build 32x32 cutout texture (outer = solid white A=255, center [10..22)x[10..22) = transparent A=0)
	// and 32x32 opaque cyan-blue texture (R=40, G=200, B=240, A=255)
	for y in 0 ..< 32 do
		for x in 0 ..< 32 do
			local off: usize = ((y * 32 + x) as usize) * 4
			if x >= 10 and x < 22 and y >= 10 and y < 22 then
				st.cutout_rgba[off + 0] = 0
				st.cutout_rgba[off + 1] = 0
				st.cutout_rgba[off + 2] = 0
				st.cutout_rgba[off + 3] = 0
			else
				st.cutout_rgba[off + 0] = 255
				st.cutout_rgba[off + 1] = 255
				st.cutout_rgba[off + 2] = 255
				st.cutout_rgba[off + 3] = 255
			end
			st.opaque_rgba[off + 0] = 40
			st.opaque_rgba[off + 1] = 200
			st.opaque_rgba[off + 2] = 240
			st.opaque_rgba[off + 3] = 255
		end
	end

	// Allocate descriptor table slab (cutout @ 0, opaque at the exact slab end, 20-slot table @ 1024)
	local tbl_slab: bt.Slab
	if bf.alloc_slab(&st.dev, 8192, bt.MEM_UPLOAD, &tbl_slab) ~= bt.OK then
		bf.close(&st.dev)
		return 34
	end
	local cutout_tbl: bt.Buffer
	local opaque_tbl: bt.Buffer
	local tbl20_buf:  bt.Buffer
	local zero_buf:   bt.Buffer
	bf.slice_buffer(&tbl_slab, 0,    256,  &cutout_tbl)
	bf.slice_buffer(&tbl_slab, tbl_slab.size - 48, 48, &opaque_tbl)
	bf.slice_buffer(&tbl_slab, 1024, 2048, &tbl20_buf)
	zero_buf = {
		gpu_va = cutout_tbl.gpu_va,
		cpu_va = cutout_tbl.cpu_va,
		size   = 0,
		offset = 0,
		handle = cutout_tbl.handle,
		mem    = cutout_tbl.mem,
		_pad0  = 0
	}

	// ---- Issue #257: Negative error cases for tex_create_and_bind (zero leaks!) ----
	local alive_before: u32 = st.dev.res_alive
	local neg_tex: bt.Texture
	local neg_t2d: ergo.Texture2D

	// 1. Undersized scratch -> ERR_OOM
	local cbd_neg: ergo.TexCreateBindDesc = {
		dev         = &st.dev,
		src_rgba8   = &st.cutout_rgba[0],
		width       = 32,
		height      = 32,
		format      = bt.FMT_RGBA8,
		mip_levels  = 4,
		mem_flags   = bt.MEM_UPLOAD | bt.MEM_GPU,
		filter      = bt.FILTER_NEAREST_MIPMAP_NEAREST,
		wrap        = ergo.CLAMP_TO_EDGE_WRAPPING,
		anisotropy  = 4,
		scratch     = &st.mip_scratch[0],
		scratch_cap = 16,
		out_tex     = &neg_tex,
		out_t2d     = &neg_t2d,
		tex_tbl_buf = &cutout_tbl
	}
	if ergo.tex_create_and_bind(&cbd_neg) ~= bt.ERR_OOM then return 40 end
	if st.dev.res_alive ~= alive_before then return 41 end

	// 2. NULL src_rgba8 -> ERR_INVALID
	cbd_neg.scratch_cap = 4096
	cbd_neg.src_rgba8 = nil
	if ergo.tex_create_and_bind(&cbd_neg) ~= bt.ERR_INVALID then return 42 end
	if st.dev.res_alive ~= alive_before then return 43 end

	// 3. Zero-size bind buffer -> ERR_OVERFLOW with zero texture leak!
	cbd_neg.src_rgba8 = &st.cutout_rgba[0]
	cbd_neg.tex_tbl_buf = &zero_buf
	if ergo.tex_create_and_bind(&cbd_neg) ~= bt.ERR_OVERFLOW then return 44 end
	if st.dev.res_alive ~= alive_before then return 45 end

	// 4. Non-4Bpp format (BC1 / R8) -> ERR_INVALID with zero texture leak!
	cbd_neg.tex_tbl_buf = &cutout_tbl
	cbd_neg.format = bt.FMT_BC1
	if ergo.tex_create_and_bind(&cbd_neg) ~= bt.ERR_INVALID then return 46 end
	if st.dev.res_alive ~= alive_before then return 47 end
	cbd_neg.format = bt.FMT_R8
	if ergo.tex_create_and_bind(&cbd_neg) ~= bt.ERR_INVALID then return 48 end
	if st.dev.res_alive ~= alive_before then return 49 end

	// ---- Issue #257: Positive tex_create_and_bind (32x32 4-mip cutout + opaque) ----
	local cutout_tex: bt.Texture
	local cutout_t2d: ergo.Texture2D
	local cbd_cut: ergo.TexCreateBindDesc = {
		dev         = &st.dev,
		src_rgba8   = &st.cutout_rgba[0],
		width       = 32,
		height      = 32,
		format      = bt.FMT_RGBA8,
		mip_levels  = 4,
		mem_flags   = bt.MEM_UPLOAD | bt.MEM_GPU,
		filter      = bt.FILTER_NEAREST_MIPMAP_NEAREST,
		wrap        = ergo.CLAMP_TO_EDGE_WRAPPING,
		anisotropy  = 4,
		scratch     = &st.mip_scratch[0],
		scratch_cap = 4096,
		out_tex     = &cutout_tex,
		out_t2d     = &cutout_t2d,
		tex_tbl_buf = &cutout_tbl
	}
	local probe = cbd_cut
	probe.anisotropy = 1
	probe.filter = 0x100 // MAG value without override
	if ergo.tex_create_and_bind(&probe) ~= bt.ERR_INVALID then return 106 end
	probe.filter = bt.FILTER_MAG_LINEAR
	if ergo.tex_create_and_bind(&probe) ~= bt.OK then return 107 end
	if cutout_t2d.min_filter ~= ergo.NEAREST_FILTER or cutout_t2d.mag_filter ~= ergo.LINEAR_FILTER then return 108 end
	bf.free_texture(&st.dev, &cutout_tex)
	probe.filter = 0
	if ergo.tex_create_and_bind(&probe) ~= bt.OK then return 101 end
	if cutout_t2d.min_filter ~= ergo.LINEAR_MIPMAP_LINEAR_FILTER or cutout_t2d.mag_filter ~= ergo.LINEAR_FILTER then return 102 end
	bf.free_texture(&st.dev, &cutout_tex)
	probe.filter = ergo.NEAREST_FILTER
	if ergo.tex_create_and_bind(&probe) ~= bt.OK then return 103 end
	if cutout_t2d.min_filter ~= ergo.NEAREST_FILTER or cutout_t2d.mag_filter ~= ergo.NEAREST_FILTER then return 104 end
	local binding: bt.TexBinding
	ergo.texture2d_to_binding(&cutout_t2d, &binding)
	if binding.filter ~= bt.FILTER_NEAREST then return 105 end
	bf.free_texture(&st.dev, &cutout_tex)
	if ergo.tex_create_and_bind(&cbd_cut) ~= bt.OK then return 46 end
	if cutout_tex.mip_levels ~= 4 then return 47 end
	if cutout_t2d.anisotropy ~= 4 or cutout_t2d.generate_mipmaps ~= 1 then return 48 end

	local opaque_tex: bt.Texture
	local opaque_t2d: ergo.Texture2D
	local cbd_opq: ergo.TexCreateBindDesc = {
		dev         = &st.dev,
		src_rgba8   = &st.opaque_rgba[0],
		width       = 32,
		height      = 32,
		format      = bt.FMT_RGBA8,
		mip_levels  = 4,
		mem_flags   = bt.MEM_UPLOAD | bt.MEM_GPU,
		filter      = bt.FILTER_NEAREST_MIPMAP_NEAREST,
		wrap        = ergo.CLAMP_TO_EDGE_WRAPPING,
		anisotropy  = 4,
		scratch     = &st.mip_scratch[0],
		scratch_cap = 4096,
		out_tex     = &opaque_tex,
		out_t2d     = &opaque_t2d,
		tex_tbl_buf = &opaque_tbl
	}
	if ergo.tex_create_and_bind(&cbd_opq) ~= bt.OK then return 49 end

	// ---- Issue #259: Bind 20 Texture2D entries (count=20 > 16!) with anisotropy=4 ----
	for i in 0 ..< 20 do
		ergo.texture2d_init(&cutout_tex, &st.t2ds[i])
		st.t2ds[i].anisotropy = 4
	end
	if ergo.texture2d_bind_table(&st.dev, &tbl20_buf, &st.t2ds[0], 20) ~= bt.OK then return 50 end
	// Caller's Texture2D.anisotropy must stay unmutated (4)
	if st.t2ds[0].anisotropy ~= 4 or st.t2ds[19].anisotropy ~= 4 then return 51 end

	local s0_base: u64 = tbl20_buf.cpu_va
	local view: bt.Buffer
	if bf.binding_view(&st.dev, &tbl20_buf, 19, 1, &view) ~= bt.OK then return 151 end
	if view.size ~= 48 or view.offset ~= tbl20_buf.offset + 19 * 48 then return 152 end
	if bf.binding_view(&st.dev, &view, 1, 1, &view) ~= bt.ERR_OVERFLOW then return 153 end
	if view.cpu_va ~= tbl20_buf.cpu_va + 19 * 48 then return 154 end
	local s19_base = view.cpu_va
	if is_amd == 0 then
		// CPU CpuTexDesc (48B): +0 = cpu_va, +24 = flags (bits [6:4] = aniso -> clamped to 0!)
		local s0_va_p  = s0_base as *const u64
		local s19_va_p = s19_base as *const u64
		local s0_fl_p  = (s0_base + 24) as *const u32
		local s19_fl_p = (s19_base + 24) as *const u32
		if s0_va_p.* ~= cutout_tex.cpu_va then return 52 end
		if s19_va_p.* ~= cutout_tex.cpu_va then return 53 end
		if ((s0_fl_p.* >> 4) & 7) ~= 0 then return 54 end
		if ((s19_fl_p.* >> 4) & 7) ~= 0 then return 55 end
	else
		// AMD GFX10.3 (48B): +0 = rsrc[0] (gpu_va>>8), +32 = samp[0] (bits [11:9] = MAX_ANISO_RATIO == 2 for 4x!)
		local exp_r0: u32 = ((cutout_tex.gpu_va >> 8) & 0xFFFFFFFF) as u32
		local s0_r0_p  = s0_base as *const u32
		local s19_r0_p = s19_base as *const u32
		local s0_sp_p  = (s0_base + 32) as *const u32
		local s19_sp_p = (s19_base + 32) as *const u32
		if s0_r0_p.* ~= exp_r0 then return 56 end
		if s19_r0_p.* ~= exp_r0 then return 57 end
		if ((s0_sp_p.* >> 9) & 7) ~= 2 then return 58 end
		if ((s19_sp_p.* >> 9) & 7) ~= 2 then return 59 end
	end

	// ---- Allocate 64x64 BGRA8 color + D32F depth + R32U pick render targets ----
	local col_tex:   bt.Texture
	local depth_tex: bt.Texture
	local pick_tex:  bt.Texture

	local td_col: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&st.dev, &td_col, &col_tex) ~= bt.OK then return 60 end
	local storage: bt.Buffer
	if bf.storage_view(&caps, &col_tex, &storage) ~= bt.OK then return 155 end
	if storage.gpu_va ~= col_tex.gpu_va or storage.size ~= (col_tex.pitch as u64) * (col_tex.height as u64) then return 156 end
	if bf.storage_view(&caps, &cutout_tex, &storage) ~= bt.ERR_UNSUPPORTED then return 157 end
	local bad_image = col_tex
	bad_image.pitch = 1
	if bf.storage_view(&caps, &bad_image, &storage) ~= bt.ERR_INVALID then return 158 end
	if storage.gpu_va ~= col_tex.gpu_va then return 159 end

	local depth_mem: u32 = bt.MEM_GPU
	if is_amd == 0 then
		depth_mem = bt.MEM_GPU | bt.MEM_READBACK
	end
	local td_dep: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_D32F, mem = depth_mem, ..0 }
	if bf.new_texture(&st.dev, &td_dep, &depth_tex) ~= bt.OK then return 61 end

	local td_pck: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_R32U, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(&st.dev, &td_pck, &pick_tex) ~= bt.OK then return 62 end

	local image: bt.StorageImage
	if bf.storage_image(&caps, &pick_tex, bt.FMT_R32U, &image) ~= bt.OK then return 160 end
	if image.gpu_va ~= pick_tex.gpu_va or image.stride * 4 ~= pick_tex.pitch then return 161 end
	if bf.storage_image(&caps, &pick_tex, bt.FMT_R32F, &image) ~= bt.ERR_INVALID then return 162 end
	if bf.storage_image(&caps, &col_tex, bt.FMT_BGRA8, &image) ~= bt.ERR_UNSUPPORTED then return 163 end
	if image.gpu_va ~= pick_tex.gpu_va then return 164 end
	bad_image = pick_tex
	bad_image.format = bt.FMT_RGBA32F
	bad_image.width = 3
	bad_image.pitch = 68
	if bf.storage_image(&caps, &bad_image, bt.FMT_RGBA32F, &image) ~= bt.ERR_INVALID then return 165 end
	// The final texel ends at 4 GiB; only the last row's padding exceeds it.
	bad_image.width = 4
	bad_image.pitch = 96
	bad_image.height = 44739243
	if bf.storage_image(&caps, &bad_image, bt.FMT_RGBA32F, &image) ~= bt.OK or image.stride ~= 6 then return 166 end
	bad_image.height = bad_image.height + 1
	if bf.storage_image(&caps, &bad_image, bt.FMT_RGBA32F, &image) ~= bt.ERR_OVERFLOW then return 167 end

	// ---- Pipelines: 1-MRT game_tex_fs, 2-MRT game_tex_pick_fs, 1-MRT R32U pick_only_fs & pick_only_tex_fs ----
	local pipe_tex:           bt.Handle
	local pipe_tex_pick:      bt.Handle
	local pipe_pick_only:     bt.Handle
	local pipe_pick_only_tex: bt.Handle

	local gd: bt.GfxDesc = {
		vs = progs.game_tex_vs, fs = progs.game_tex_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_NONE, depth_cmp = 1, depth_write = 1,
		vb_stride = ergo.VERTEX_STRIDE,
		flags = bt.GFX_FLAG_ALPHA_KILL, ..0
	}
	gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&st.dev, &gd, &pipe_tex) ~= bt.OK then return 63 end

	gd = {
		vs = progs.game_tex_vs, fs = progs.game_tex_pick_fs,
		color_count = 2, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_NONE, depth_cmp = 1, depth_write = 1,
		vb_stride = ergo.VERTEX_STRIDE,
		flags = bt.GFX_FLAG_ALPHA_KILL, ..0
	}
	gd.color_fmt[0] = bt.FMT_BGRA8
	gd.color_fmt[1] = bt.FMT_R32U
	if bf.new_gfx(&st.dev, &gd, &pipe_tex_pick) ~= bt.OK then return 64 end

	gd = {
		vs = progs.game_tex_vs, fs = progs.pick_only_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_NONE, depth_cmp = 1, depth_write = 1,
		vb_stride = ergo.VERTEX_STRIDE, ..0
	}
	gd.color_fmt[0] = bt.FMT_R32U
	if bf.new_gfx(&st.dev, &gd, &pipe_pick_only) ~= bt.OK then return 65 end

	gd = {
		vs = progs.game_tex_vs, fs = progs.pick_only_tex_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_NONE, depth_cmp = 1, depth_write = 1,
		vb_stride = ergo.VERTEX_STRIDE,
		flags = bt.GFX_FLAG_ALPHA_KILL, ..0
	}
	gd.color_fmt[0] = bt.FMT_R32U
	if bf.new_gfx(&st.dev, &gd, &pipe_pick_only_tex) ~= bt.OK then return 67 end

	// ---- Init Renderer & Scene ----
	local rcfg: ergo.RendererConfigEx = {
		standard_pipe  = pipe_tex,
		basic_pipe     = pipe_tex,
		depth_tex      = depth_tex.handle,
		ib_bytes       = 65536,
		ubo_bytes      = 32768,
		geo_slab_bytes = 65536,
		clear_bgra     = 0xFF101820,
		pick_pipe      = pipe_tex_pick,
		max_mrts       = 2,
		color_fmt      = bt.FMT_BGRA8,
		depth_fmt      = bt.FMT_D32F,
		ring_slots     = 2,
		..0
	}
	if st.renderer:init_ex(&st.dev, nil, &rcfg) ~= bt.OK then return 66 end

	st.scene:init(&st.nodes[0], 16, &st.lights[0], 8)
	st.scene:set_background(0x101820)
	st.scene:add_ambient_light(0xFFFFFF, 0.5)
	st.scene:add_directional_light(0.0, 0.0, -1.0, 0xFFFFFF, 0.5)

	st.cam:perspective(60.0, 1.0, 0.1, 100.0)
	st.cam:set_position(0.0, 0.0, 3.0)
	st.cam:look_at(0.0, 0.0, 0.0)
	st.cam:update()

	// Front quad (z=0.0, half_s=0.8 -> covers ~[18..46, 18..46], alpha cutout center hole around (32,32))
	// Vertex color = 0xFFFF8040 (R=255, G=128, B=64, A=255), pick_id = 0x00100001
	local front_geo: ergo.Geometry = {
		vb_va        = tbl_slab.gpu_va + 4096,
		vb_cpu       = tbl_slab.cpu_va + 4096,
		ib_va        = tbl_slab.gpu_va + 4352,
		ib_cpu       = tbl_slab.cpu_va + 4352,
		vert_count   = 4,
		idx_count    = 6,
		vb_stride    = ergo.VERTEX_STRIDE,
		idx_type     = bt.IDX_U32,
		bound_radius = 1.5,
		..0
	}
	fill_tex_quad(&front_geo, 0.8, 0.0, 0xFFFF8040)

	local front_mat: ergo.Material
	ergo.material_basic(0xFFFFFF, &front_mat)
	front_mat.cull = bt.CULL_NONE
	front_mat.tex_table_va = cutout_tbl.gpu_va
	front_mat.flags = ergo.MAT_FLG_ALPHA_KILL
	front_mat.alpha_cutoff = 0.5

	local front_id = st.scene:add_mesh(&front_geo, &front_mat)
	ergo.node_set_pick_id(&st.scene, front_id, 0x00100001)

	// Back quad (z=-1.0, half_s=1.6 -> covers ~[10..54, 10..54], opaque cyan-blue R=40, G=200, B=240)
	// Vertex color = 0xFFFFFFFF, pick_id = 0x00200002
	local back_geo: ergo.Geometry = {
		vb_va        = tbl_slab.gpu_va + 4608,
		vb_cpu       = tbl_slab.cpu_va + 4608,
		ib_va        = tbl_slab.gpu_va + 4864,
		ib_cpu       = tbl_slab.cpu_va + 4864,
		vert_count   = 4,
		idx_count    = 6,
		vb_stride    = ergo.VERTEX_STRIDE,
		idx_type     = bt.IDX_U32,
		bound_radius = 2.5,
		..0
	}
	fill_tex_quad(&back_geo, 1.6, -1.0, 0xFFFFFFFF)

	local back_mat: ergo.Material
	ergo.material_basic(0xFFFFFF, &back_mat)
	back_mat.cull = bt.CULL_NONE
	back_mat.tex_table_va = opaque_tbl.gpu_va

	local back_id = st.scene:add_mesh(&back_geo, &back_mat)
	ergo.node_set_pick_id(&st.scene, back_id, 0x00200002)

	// ---- Issue #253 Pass A: 1-MRT game_tex_vs + game_tex_fs (no pick target bound) ----
	local fence: bt.Fence
	if st.renderer:render_to_target(&st.scene, &st.cam, pack_handle(&col_tex.handle), &fence) ~= bt.OK then return 70 end
	if bf.wait(&st.dev, &fence, 5000000000) ~= bt.OK then return 71 end

	local p1_front  = read_px(col_tex.cpu_va, col_tex.pitch, 20, 20)
	local p1_cutout = read_px(col_tex.cpu_va, col_tex.pitch, 32, 32)
	rep.front_bgra  = p1_front
	rep.cutout_bgra = p1_cutout
	// Solid front texel (20,20): warm orange-red (BGRA8: B=[7:0], G=[15:8], R=[23:16])
	local f1_b: u32 = p1_front & 255
	local f1_g: u32 = (p1_front >> 8) & 255
	local f1_r: u32 = (p1_front >> 16) & 255
	if f1_r < 200 or f1_g < 90 or f1_g > 165 or f1_b < 30 or f1_b > 95 then return 72 end
	// Cutout center texel (32,32): alpha-killed front -> back cyan-blue (R~40, G~200, B~240)
	local c1_b: u32 = p1_cutout & 255
	local c1_g: u32 = (p1_cutout >> 8) & 255
	local c1_r: u32 = (p1_cutout >> 16) & 255
	if c1_r > 80 or c1_g < 170 or c1_b < 200 then return 73 end

	// ---- Issue #253 Pass B: 2-MRT game_tex_vs + game_tex_pick_fs ----
	st.renderer:set_pick_target(pack_handle(&pick_tex.handle), pick_tex.cpu_va, pick_tex.pitch, (64 as u64) | ((64 as u64) << 32))
	if st.renderer:render_to_target(&st.scene, &st.cam, pack_handle(&col_tex.handle), &fence) ~= bt.OK then return 74 end
	if bf.wait(&st.dev, &fence, 5000000000) ~= bt.OK then return 75 end

	rep.front_bgra  = read_px(col_tex.cpu_va, col_tex.pitch, 20, 20)
	rep.cutout_bgra = read_px(col_tex.cpu_va, col_tex.pitch, 32, 32)
	rep.front_pick  = read_px(pick_tex.cpu_va, pick_tex.pitch, 20, 20)
	rep.cutout_pick = read_px(pick_tex.cpu_va, pick_tex.pitch, 32, 32)
	rep.bg_pick     = read_px(pick_tex.cpu_va, pick_tex.pitch, 2, 2)
	rep.color_hash  = hash_tex_u32(col_tex.cpu_va, col_tex.pitch, 64, 64)
	rep.pick_hash   = hash_tex_u32(pick_tex.cpu_va, pick_tex.pitch, 64, 64)

	if rep.front_bgra ~= p1_front then return 76 end
	if rep.cutout_bgra ~= p1_cutout then return 77 end
	if rep.front_pick ~= 0x00100001 then return 78 end
	if rep.cutout_pick ~= 0x00200002 then return 79 end
	if rep.bg_pick ~= 0 then return 80 end

	// ---- Issue #254: On-demand 2x2 scissored CPU picking (BACKEND_CPU only) ----
	if is_amd == 0 then
		// Two opaque draws, exactly two uniform slots for both passes together.
		local slot_bytes = st.renderer.ubo_slot_bytes
		st.renderer.ubo_slot_bytes = 2 * ergo.UBO_STRIDE
		st.renderer.max_mrts = 1
		st.renderer.pick_pipe = pipe_pick_only_tex
		if st.renderer:render_to_target(&st.scene, &st.cam, pack_handle(&col_tex.handle), &fence) ~= bt.OK then return 101 end
		if bf.wait(&st.dev, &fence, 5000000000) ~= bt.OK then return 102 end
		if hash_tex_u32(pick_tex.cpu_va, pick_tex.pitch, 64, 64) ~= rep.pick_hash then return 103 end
		st.renderer.ubo_slot_bytes = slot_bytes
		st.renderer.max_mrts = 2
		st.renderer.pick_pipe = pipe_tex_pick

		// Clear pick_tex to prove main pass runs 1-MRT BGRA8 only!
		for y in 0 ..< 64 do
			local row = (pick_tex.cpu_va + (y as u64) * (pick_tex.pitch as u64)) as *u32
			for x in 0 ..< 64 do
				row[x as usize] = 0
			end
		end

		st.renderer:set_pick_pipeline(pack_handle(&pipe_pick_only), depth_tex.cpu_va, depth_tex.pitch)
		st.renderer:set_textured_pick_pipeline(pack_handle(&pipe_pick_only_tex))
		if st.renderer.pick_on_demand ~= 1 then return 81 end

		if st.renderer:render_to_target(&st.scene, &st.cam, pack_handle(&col_tex.handle), &fence) ~= bt.OK then return 82 end
		if bf.wait(&st.dev, &fence, 5000000000) ~= bt.OK then return 83 end

		// Main pass must NOT have written pick_tex!
		if read_px(pick_tex.cpu_va, pick_tex.pitch, 20, 20) ~= 0 then return 84 end

		local h_before = st.renderer:snap_hash(&st.scene)
		rep.ondemand_front  = ergo.renderer_pick_at(&st.renderer, &st.scene, &st.cam, 20, 20)
		rep.ondemand_back   = ergo.renderer_pick_at(&st.renderer, &st.scene, &st.cam, 12, 32)
		rep.ondemand_cutout = ergo.renderer_pick_at(&st.renderer, &st.scene, &st.cam, 32, 32)
		rep.ondemand_miss   = ergo.renderer_pick_query(&st.renderer, &st.scene, &st.cam, (2 as u64) | ((2 as u64) << 32))

		if rep.ondemand_front  ~= 0x00100001 then return 85 end
		if rep.ondemand_back   ~= 0x00200002 then return 86 end
		if rep.ondemand_cutout ~= 0x00200002 then return 89 end
		if rep.ondemand_miss   ~= 0 then return 87 end

		local h_after = st.renderer:snap_hash(&st.scene)
		if h_after ~= h_before then return 88 end
	end

	// ---- Clean teardown & assert dev.res_alive == 0 ----
	st.renderer:destroy()
	bf.free_pipeline(&st.dev, pack_handle(&pipe_pick_only_tex))
	bf.free_pipeline(&st.dev, pack_handle(&pipe_pick_only))
	bf.free_pipeline(&st.dev, pack_handle(&pipe_tex_pick))
	bf.free_pipeline(&st.dev, pack_handle(&pipe_tex))
	bf.free_texture(&st.dev, &pick_tex)
	bf.free_texture(&st.dev, &depth_tex)
	bf.free_texture(&st.dev, &col_tex)
	bf.free_texture(&st.dev, &opaque_tex)
	bf.free_texture(&st.dev, &cutout_tex)
	bf.free_slab(&st.dev, &tbl_slab)

	rep.res_alive = st.dev.res_alive
	if st.dev.res_alive ~= 0 then
		bf.close(&st.dev)
		return 90
	end
	bf.close(&st.dev)
	return 0
end

end
EOF

"$HYDRO" compile "$TMP/s2_rt.hydro" -o "$TMP/s2_rt.asm"

cat > "$TMP/s2_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/fmt.asm" as sfmt
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/cpu.asm" as dcpu
import "std/bifrost/drivers/amd.asm" as damd
import "std/bifrost/shaders.asm" as sh
import "std/bifrost/ergo.asm" as ergo
import "$TMP/s2_rt.asm" as rt253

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

// _print_kv(lbl_ptr: arg0, lbl_len: arg1, val: arg2)
align 4
_print_kv:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(num: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = 1
			a1 := lp
			a2 := ll
			invoke osio.write_all
			addr_stack @a0, frame.num
			a1 = 32
			a2 := val
			invoke sfmt.u64_hex
			a2 := r0
			a0 = 1
			addr_stack @a1, frame.num
			invoke osio.write_all
			a0 = 1
			addr.near @a1, str_nl
			a2 = 1
			invoke osio.write_all
		end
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
		let r0 @ abi.ret0, is_amd @ abi.s0, rc @ abi.s1

		is_amd = 0
		if a0 >=u 2 then
			is_amd = 1
		end

		if is_amd ~= 0 then
			addr.near @a0, g_progs + rt253.Progs253.game_tex_vs
			addr.near @a1, s_gt_vs_amd
			movi @a2, s_gt_vs_amd.SIZE
			movi @a3, s_gt_vs_amd.FULLREGS
			movi @a4, s_gt_vs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog

			addr.near @a0, g_progs + rt253.Progs253.game_tex_fs
			addr.near @a1, s_gt_fs_amd
			movi @a2, s_gt_fs_amd.SIZE
			movi @a3, s_gt_fs_amd.FULLREGS
			movi @a4, s_gt_fs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog

			addr.near @a0, g_progs + rt253.Progs253.game_tex_pick_fs
			addr.near @a1, s_gtp_fs_amd
			movi @a2, s_gtp_fs_amd.SIZE
			movi @a3, s_gtp_fs_amd.FULLREGS
			movi @a4, s_gtp_fs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog

			addr.near @a0, g_progs + rt253.Progs253.pick_only_fs
			addr.near @a1, s_po_fs_amd
			movi @a2, s_po_fs_amd.SIZE
			movi @a3, s_po_fs_amd.FULLREGS
			movi @a4, s_po_fs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog

			addr.near @a0, g_progs + rt253.Progs253.pick_only_tex_fs
			addr.near @a1, s_pot_fs_amd
			movi @a2, s_pot_fs_amd.SIZE
			movi @a3, s_pot_fs_amd.FULLREGS
			movi @a4, s_pot_fs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog
		else
			addr.near @a0, g_progs + rt253.Progs253.game_tex_vs
			addr.near @a1, s_gt_vs_cpu
			movi @a2, s_gt_vs_cpu.SIZE
			movi @a3, s_gt_vs_cpu.FULLREGS
			movi @a4, s_gt_vs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog

			addr.near @a0, g_progs + rt253.Progs253.game_tex_fs
			addr.near @a1, s_gt_fs_cpu
			movi @a2, s_gt_fs_cpu.SIZE
			movi @a3, s_gt_fs_cpu.FULLREGS
			movi @a4, s_gt_fs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog

			addr.near @a0, g_progs + rt253.Progs253.game_tex_pick_fs
			addr.near @a1, s_gtp_fs_cpu
			movi @a2, s_gtp_fs_cpu.SIZE
			movi @a3, s_gtp_fs_cpu.FULLREGS
			movi @a4, s_gtp_fs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog

			addr.near @a0, g_progs + rt253.Progs253.pick_only_fs
			addr.near @a1, s_po_fs_cpu
			movi @a2, s_po_fs_cpu.SIZE
			movi @a3, s_po_fs_cpu.FULLREGS
			movi @a4, s_po_fs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog

			addr.near @a0, g_progs + rt253.Progs253.pick_only_tex_fs
			addr.near @a1, s_pot_fs_cpu
			movi @a2, s_pot_fs_cpu.SIZE
			movi @a3, s_pot_fs_cpu.FULLREGS
			movi @a4, s_pot_fs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog
		end

		addr.near @a0, g_ops
		if is_amd ~= 0 then
			invoke damd.get_ops
		else
			invoke dcpu.get_ops
		end

		addr.near @a0, g_st
		addr.near @a1, g_ops
		addr.near @a2, g_progs
		a3 := is_amd
		addr.near @a4, g_rep
		invoke rt253.run_253_259
		rc := r0

		addr.near @a0, str_color_hash
		a1 = 13
		addr.near @a2, g_rep
		a2 = mem64[a2 + rt253.Report253.color_hash]
		invoke _print_kv

		addr.near @a0, str_pick_hash
		a1 = 12
		addr.near @a2, g_rep
		a2 = mem64[a2 + rt253.Report253.pick_hash]
		invoke _print_kv

		addr.near @a0, str_front_bgra
		a1 = 13
		addr.near @a2, g_rep
		a2:32 = mem32[a2 + rt253.Report253.front_bgra]
		invoke _print_kv

		addr.near @a0, str_cutout_bgra
		a1 = 14
		addr.near @a2, g_rep
		a2:32 = mem32[a2 + rt253.Report253.cutout_bgra]
		invoke _print_kv

		addr.near @a0, str_front_pick
		a1 = 13
		addr.near @a2, g_rep
		a2:32 = mem32[a2 + rt253.Report253.front_pick]
		invoke _print_kv

		addr.near @a0, str_cutout_pick
		a1 = 14
		addr.near @a2, g_rep
		a2:32 = mem32[a2 + rt253.Report253.cutout_pick]
		invoke _print_kv

		addr.near @a0, str_od_cutout
		a1 = 18
		addr.near @a2, g_rep
		a2:32 = mem32[a2 + rt253.Report253.ondemand_cutout]
		invoke _print_kv

		addr.near @a0, str_max_aniso
		a1 = 12
		addr.near @a2, g_rep
		a2:32 = mem32[a2 + rt253.Report253.max_aniso]
		invoke _print_kv

		addr.near @a0, str_res_alive
		a1 = 12
		addr.near @a2, g_rep
		a2:32 = mem32[a2 + rt253.Report253.res_alive]
		invoke _print_kv

		a0 := rc
		invoke osproc.exit
	end

str_color_hash:  byte "COLOR_HASH=0x"
str_pick_hash:   byte "PICK_HASH=0x"
str_front_bgra:  byte "FRONT_BGRA=0x"
str_cutout_bgra: byte "CUTOUT_BGRA=0x"
str_front_pick:  byte "FRONT_PICK=0x"
str_cutout_pick: byte "CUTOUT_PICK=0x"
str_od_cutout:   byte "ONDEMAND_CUTOUT=0x"
str_max_aniso:   byte "MAX_ANISO=0x"
str_res_alive:   byte "RES_ALIVE=0x"
str_nl:          byte 10

emit smem.text
emit sfmt.text
emit osio.text
emit osproc.text
emit bfa.core
emit bf.swapchain
emit ergo.core
emit ergo.tex
emit rt253.text

align 16
s_gt_vs_amd:  emit sh.game_tex_vs      as amd_rdna2
s_gt_fs_amd:  emit sh.game_tex_fs      as amd_rdna2
s_gtp_fs_amd: emit sh.game_tex_pick_fs as amd_rdna2
s_po_fs_amd:  emit sh.pick_only_fs     as amd_rdna2
s_pot_fs_amd: emit sh.pick_only_tex_fs as amd_rdna2

if_arch x86
	align 16
	s_gt_vs_cpu:  emit sh.game_tex_vs      as cpu_x64_avx2
	s_gt_fs_cpu:  emit sh.game_tex_fs      as cpu_x64_avx2
	s_gtp_fs_cpu: emit sh.game_tex_pick_fs as cpu_x64_avx2
	s_po_fs_cpu:  emit sh.pick_only_fs     as cpu_x64_avx2
	s_pot_fs_cpu: emit sh.pick_only_tex_fs as cpu_x64_avx2
else
	align 16
	s_gt_vs_cpu:  emit sh.game_tex_vs      as cpu_a64_neon
	s_gt_fs_cpu:  emit sh.game_tex_fs      as cpu_a64_neon
	s_gtp_fs_cpu: emit sh.game_tex_pick_fs as cpu_a64_neon
	s_po_fs_cpu:  emit sh.pick_only_fs     as cpu_a64_neon
	s_pot_fs_cpu: emit sh.pick_only_tex_fs as cpu_a64_neon
end

align 4096
text_end:
region bss, address=text_end
	g_st:    reserve u8[rt253.State253.SIZE], align=16
	g_ops:   reserve u8[bt.DriverOps.SIZE], align=16
	g_progs: reserve u8[rt253.Progs253.SIZE], align=16
	g_rep:   reserve u8[rt253.Report253.SIZE], align=16
	align 4096
	bss_end:
end
EOF

"$SAP" build --target sysv_x64 "$TMP/s2_host.asm" -o "$TMP/s2_x64"
"$SAP" build --target aapcs64  "$TMP/s2_host.asm" -o "$TMP/s2_a64"
chmod +x "$TMP/s2_x64" "$TMP/s2_a64"

echo "--- 2a. sysv_x64 CPU (AVX2) ---"
set +e
X64_OUT="$(run_x64 "$TMP/s2_x64")"
X64_RC=$?
set -e
printf '%s\n' "$X64_OUT" | sed 's/^/  /'
if [ "$X64_RC" -ne 0 ]; then
	echo "FAIL: sysv_x64 CPU exited with rc=$X64_RC"
	exit "$X64_RC"
fi

echo "--- 2b. aapcs64 CPU (QEMU NEON) ---"
set +e
A64_OUT="$(run_a64 "$TMP/s2_a64")"
A64_RC=$?
set -e
printf '%s\n' "$A64_OUT" | sed 's/^/  /'
if [ "$A64_RC" -ne 0 ]; then
	echo "FAIL: aapcs64 CPU exited with rc=$A64_RC"
	exit "$A64_RC"
fi

X64_COLOR_HASH="$(printf '%s\n' "$X64_OUT" | grep '^COLOR_HASH=' | cut -d= -f2)"
A64_COLOR_HASH="$(printf '%s\n' "$A64_OUT" | grep '^COLOR_HASH=' | cut -d= -f2)"
X64_PICK_HASH="$(printf '%s\n' "$X64_OUT" | grep '^PICK_HASH=' | cut -d= -f2)"
A64_PICK_HASH="$(printf '%s\n' "$A64_OUT" | grep '^PICK_HASH=' | cut -d= -f2)"

if [ -z "$X64_COLOR_HASH" ] || [ "$X64_COLOR_HASH" != "$A64_COLOR_HASH" ]; then
	echo "FAIL: CPU color hash mismatch: x64=$X64_COLOR_HASH vs a64=$A64_COLOR_HASH"
	exit 1
fi
if [ -z "$X64_PICK_HASH" ] || [ "$X64_PICK_HASH" != "$A64_PICK_HASH" ]; then
	echo "FAIL: CPU pick hash mismatch: x64=$X64_PICK_HASH vs a64=$A64_PICK_HASH"
	exit 1
fi
echo "PASS 2a/2b: sysv_x64 AVX2 == aapcs64 NEON bit-identical COLOR_HASH=$X64_COLOR_HASH PICK_HASH=$X64_PICK_HASH!"

if [ -e /dev/dri/renderD128 ]; then
	echo "--- 2c. Live AMD GPU (driver_amd, POWER_LOW Radeon 610M) ---"
	set +e
	AMD_OUT="$(run_x64 "$TMP/s2_x64" amd)"
	AMD_RC=$?
	set -e
	printf '%s\n' "$AMD_OUT" | sed 's/^/  /'
	if [ "$AMD_RC" -ne 0 ]; then
		echo "FAIL: Live AMD GPU exited with rc=$AMD_RC"
		exit "$AMD_RC"
	fi
	echo "PASS 2c: Live AMD GPU passed #253/#257/#258/#259 with 0 resource leaks!"
else
	echo "SKIP 2c: No /dev/dri/renderD128 present"
fi

echo "ALL ISSUES #253-#259 VERIFICATION CHECKS PASSED!"
