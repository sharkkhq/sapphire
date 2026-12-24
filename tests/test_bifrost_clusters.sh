#!/usr/bin/env bash
# tests/test_bifrost_clusters.sh — Clustered light assignment & Hydro shader consumption
# Proves:
#   1. std/bifrost/clusters.hydro reproduces std/bifrost/clusters.asm byte-for-byte.
#   2. 0-byte import on all ABIs, 6-ABI pin-safe contracts, single-tab formatting.
#   3. clustered_fs lowers cleanly across CPU SIMD, shader_ir and every vendor GPU target.
#   4. CPU assignment/packing/uniform/binding semantics (sphere-versus-cell planes, bounded tables,
#      enabled-light index parity with scene_pack_lights_tex, overflow diagnostics).
#   5. clustered_fs consumes grid + index + light textures and matches standard_multilight_fs
#      bit-for-bit for all lights in one cell, and stock multi-light subsets per cell.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_bifrost_clusters.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

echo "=== 1. Hydro source / generated asm freshness ==="
"$HYDRO" compile --reproducible std/bifrost/clusters.hydro -o "$TMP/clusters.asm"
cmp std/bifrost/clusters.asm "$TMP/clusters.asm"
grep -q '@hydro-input kind=hydro path=std/bifrost/clusters.hydro ' std/bifrost/clusters.asm
echo "  PASS: std/bifrost/clusters.asm matches std/bifrost/clusters.hydro"

echo "=== 2. 0-byte import & 6-ABI pin-safe checks ==="
printf 'import "std/bifrost/clusters.asm" as clusters\n' > "$TMP/import_clusters.asm"
for target in sysv_x64 aapcs64 win64_x64 darwin_a64; do
	"$KY" build --target "$target" "$TMP/import_clusters.asm" -o "$TMP/import_$target.bin"
	if [ "$(wc -c < "$TMP/import_$target.bin")" -ne 0 ]; then
		echo "FAIL: import-only emitted non-zero bytes on $target"
		exit 1
	fi
done
"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/bifrost/clusters.asm >/dev/null
if sed 's|//.*||' std/bifrost/clusters.asm | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/bifrost/clusters.asm must be Layer 1 freestanding (0 syscalls)"
	exit 1
fi
grep -q 'texture indices @ 0' std/bifrost/clusters.asm
grep -q 'texture lights @ 2' std/bifrost/clusters.asm
grep -q 'texture grid @ 3' std/bifrost/clusters.asm
echo "  PASS: clusters.asm imports 0 bytes, proves across 6 ABIs, and binds slots 0/2/3"

echo "=== 3. clustered_fs lowers across CPU SIMD, shader_ir and GPU targets ==="
for target in cpu_x64_sse2 cpu_x64_avx2 cpu_a64_neon cpu shader_ir amd_rdna2 amd_rdna3 adreno_a7xx spirv10 apple_msl dxil intel_gen9 intel_gen12 intel_xe intel_xe2 nvidia_sm80 nvidia_sm50 nvidia_sm35 nvidia_sm30; do
	printf 'import "std/bifrost/clusters.asm" as clusters\nimport "std/bifrost/shaders.asm" as sh\ncluster_start: emit clusters.clustered_fs as %s\nassert $ > cluster_start\nemit sh.physical_fs as %s\nemit sh.temporal_fs as %s\nimport "std/bifrost/environment.asm" as env\nemit env.environment_fs as %s\n' "$target" "$target" "$target" "$target" > "$TMP/emit_cluster.asm"
	"$KY" build --target sysv_x64 "$TMP/emit_cluster.asm" -o "$TMP/cluster_$target.bin" >/dev/null
	sz="$(wc -c < "$TMP/cluster_$target.bin")"
	if [ "$sz" -eq 0 ]; then
		echo "FAIL: clustered_fs lowered to 0 bytes for $target"
		exit 1
	fi
done
echo "  PASS: clustered_fs lowers on all 19 listed CPU/GPU targets"

echo "=== 4. CPU clustered light assignment, packing, uniforms & map binding ==="
cat > "$TMP/cluster_assign.hydro" <<'CLUSTER_ASSIGN_HYDRO_EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/scene.asm" as three
import "std/bifrost/clusters.asm" as clusters
import "std/gpu/cpu/abi.asm" as wave

union F32Bits
	f: f32
	u: u32
end

export "c" function hydro_main(): u64
	if sizeof(clusters.Uniforms) ~= 256 then return 1 end
	if sizeof(clusters.Config) ~= 96 then return 2 end
	if sizeof(clusters.Link) ~= 24 then return 3 end
	if sizeof(clusters.Range) ~= 8 then return 4 end

	local nodes: [4]three.SceneNode
	local lights: [8]three.Light
	local scene: three.Scene
	if scene:init(&nodes[0], 4, &lights[0], 8) ~= bt.OK then return 5 end
	scene.ambient = 0.25
	if scene:add_directional_light(-1.0, -2.0, -1.0, 0xffffff, 2.0) ~= bt.OK then return 6 end
	if scene:add_point_light(0.0, 0.0, 0.0, 0xff8040, 3.0) ~= bt.OK then return 7 end
	if scene:add_point_light(5.0, 5.0, 5.0, 0x00ff00, 2.0) ~= bt.OK then return 8 end
	local d3 = &lights[2]
	d3.enabled = 0
	local spot: three.SpotLightDesc = {
		pos = { x = 2.0, y = 1.0, z = 0.0 },
		intensity = 4.0,
		dir = { x = -1.0, y = 0.0, z = 0.0 },
		range = 10.0,
		color_hex = 0x40ff80,
		inner_cos = 0.9,
		outer_cos = 0.5,
		cast_shadow = 0,
	}
	if scene:add_spot_light(&spot) ~= bt.OK then return 9 end
	if scene:add_ambient_light(0x808080, 0.5) ~= bt.OK then return 10 end
	if scene:add_point_light(0.0, 0.0, -200.0, 0xffffff, 1.0) ~= bt.OK then return 11 end
	// index 5 is far point with range 20 default; reduce range to 1.0
	if scene:set_light_range(5, 1.0) ~= bt.OK then return 12 end
	if lights[2].enabled ~= 0 or scene.light_count ~= 6 then return 13 end

	local cam: three.Camera
	cam:perspective(60.0, 1.5, 0.1, 100.0)
	cam:set_position(0.0, 0.0, 5.0)
	cam:look_at(0.0, 0.0, 0.0)

	// Orthographic rejection
	local ortho: three.Camera
	ortho:orthographic(2.0, 2.0, 0.1, 50.0)
	local bad_cfg: clusters.Config
	if clusters.config_from_camera(&bad_cfg, &ortho, 2, 2, 2, 4) ~= bt.ERR_UNSUPPORTED then return 14 end

	// Config validation
	if clusters.config_init(&bad_cfg, 0, 4, 4, 8) ~= bt.ERR_INVALID then return 15 end
	if clusters.config_from_camera(&bad_cfg, &cam, 4, 4, 8, 0) ~= bt.ERR_INVALID then return 16 end

	local cfg: clusters.Config
	if clusters.config_from_camera(&cfg, &cam, 4, 4, 8, 8) ~= bt.OK then return 17 end
	if cfg.tan_y < 0.577 or cfg.tan_y > 0.578 then return 18 end
	if cfg.tan_x < 0.865 or cfg.tan_x > 0.867 then return 19 end
	if cfg.view[11] < -5.01 or cfg.view[11] > -4.99 then return 20 end
	// Non-rigid view rejected
	local scaled: three.Mat4
	three.mat4_identity(&scaled)
	scaled.m[0] = 2.0
	scaled.m[5] = 2.0
	scaled.m[10] = 2.0
	scaled.m[15] = 1.0
	if clusters.set_view(&cfg, &scaled) ~= bt.ERR_INVALID then return 21 end
	if clusters.config_from_camera(&cfg, &cam, 4, 4, 8, 8) ~= bt.OK then return 22 end

	// index_world: center point maps to cell 10 of 4x4x8
	local cell_center = clusters.index_world(&cfg, 0.0, 0.0, 0.0)
	if cell_center ~= 10 then return 23 end
	// Out-of-frustum far point clamps to last z slice, edge tile
	local cell_far = clusters.index_world(&cfg, 0.0, 0.0, -200.0)
	if cell_far < 96 or cell_far >= 128 then return 24 end

	// Light table packing parity
	local packed: [5 * 4 * three.LIGHT_TEX_ROWS]f32
	local prc, width = three.scene_pack_lights_tex(&scene, &packed[0], 5)
	if prc ~= bt.OK or width ~= 5 then return 25 end
	// enabled order: 0 dir, 1 point, 2 spot, 3 ambient, 4 far point
	local stride: usize = 20
	if packed[3 * stride + 1] ~= 1.0 then return 26 end
	if packed[3 * stride + 5] ~= 2.0 then return 27 end
	if packed[3 * stride + 9] ~= 4.0 then return 28 end
	if packed[3 * stride + 13] ~= 3.0 then return 29 end

	// Build assignment
	local ranges: [128]clusters.Range
	local indices: [512]u32
	local rc, total = clusters.build(&scene, &cfg, &ranges[0], &indices[0], 512)
	if rc ~= bt.OK or total == 0 or total > 512 then return 29 end
	local sum: u32 = 0
	local seen_far: u32 = 0
	local seen_point_center: u32 = 0
	for c in 0 ..< 128 do
		local rg = &ranges[c]
		if rg.offset ~= sum then return 30 end
		if rg.count < 2 or rg.count > 8 then return 31 end
		sum = sum + rg.count
		local prev: u32 = 999
		local has_dir: u32 = 0
		local has_amb: u32 = 0
		for k in 0 ..< rg.count do
			local li = indices[(rg.offset + k) as usize]
			if li >= 5 then return 32 end
			if k > 0 and li <= prev then return 33 end
			prev = li
			if li == 0 then has_dir = 1 end
			if li == 3 then has_amb = 1 end
			if li == 4 then seen_far = seen_far + 1 end
			if c == 10 and li == 1 then seen_point_center = seen_point_center + 1 end
		end
		if has_dir == 0 or has_amb == 0 then return 34 end
	end
	if sum ~= total then return 35 end
	if seen_far ~= 0 then return 36 end
	if seen_point_center ~= 1 then return 37 end

	// Packing grid texture
	local gridtex: [512]f32
	if clusters.pack_grid(&cfg, &ranges[0], &gridtex[0]) ~= bt.OK then return 38 end
	for c in 0 ..< 128 do
		local base = (c as usize) * 4
		if gridtex[base] ~= (ranges[c].offset as f32) then return 39 end
		if gridtex[base + 1] ~= (ranges[c].count as f32) then return 40 end
		if gridtex[base + 2] ~= 0.0 or gridtex[base + 3] ~= 0.0 then return 41 end
	end

	// Packing index texture (width 512)
	local idtex: [2048]f32
	if clusters.pack_indices(&indices[0], total, &idtex[0], 512) ~= bt.OK then return 42 end
	for i in 0 ..< 512 do
		local want: f32 = 0.0
		if (i as u32) < total then want = indices[i as usize] as f32 end
		local base = (i as usize) * 4
		if idtex[base] ~= want then return 43 end
		if idtex[base + 1] ~= 0.0 or idtex[base + 2] ~= 0.0 or idtex[base + 3] ~= 0.0 then return 44 end
	end
	if clusters.pack_indices(&indices[0], total, &idtex[0], total - 1) ~= bt.ERR_INVALID then return 45 end
	if clusters.pack_indices(&indices[0], total, &idtex[0], 0) ~= bt.ERR_INVALID then return 46 end

	// Uniform packing
	local mat: three.Material
	three.material_standard(0x3399ff, 0.35, 0.25, &mat)
	local uni: clusters.Uniforms
	if clusters.fill_uniforms(&uni, &cfg, 512, 0.25, &mat, &cam) ~= bt.OK then return 47 end
	if clusters.set_light_count(&uni, 5) ~= bt.OK then return 48 end
	if uni.grid_x ~= 4 or uni.grid_y ~= 4 or uni.grid_z ~= 8 or uni.light_count ~= 5 then return 49 end
	if uni.index_width ~= 512 then return 50 end
	if uni.inv_grid_x < 0.2499 or uni.inv_grid_x > 0.2501 then return 51 end
	if uni.inv_grid_yz < 0.03124 or uni.inv_grid_yz > 0.03126 then return 52 end
	if uni.inv_light_count < 0.1999 or uni.inv_light_count > 0.2001 then return 53 end
	if uni.inv_index_width < 0.00195 or uni.inv_index_width > 0.00196 then return 54 end
	if uni.base_color.x < 0.199 or uni.base_color.x > 0.201 then return 55 end
	if uni.base_color.z < 0.999 or uni.base_color.z > 1.001 then return 56 end
	if uni.base_color.w ~= 1.0 then return 57 end
	if uni.emissive_rough.x ~= 0.0 or uni.emissive_rough.w ~= 0.35 then return 58 end
	if uni.cam_pos_metal.z ~= 5.0 or uni.cam_pos_metal.w ~= 0.25 then return 59 end
	if uni.ambient ~= 0.25 then return 60 end
	if uni.view_row2.z ~= 1.0 or uni.view_row2.w ~= -5.0 then return 61 end

	// Texture binding on CPU backend
	local table: [4]wave.CpuTexDesc
	local cpu: bt.Device = { kind = bt.BACKEND_CPU, ..0 }
	local tb: bt.Buffer = { cpu_va = (&table[0]) as u64, size = (sizeof(wave.CpuTexDesc) as u64) * 4, ..0 }
	local ti: bt.Texture = { cpu_va = (&idtex[0]) as u64, width = 512, height = 1, pitch = 512 * 16, format = bt.FMT_RGBA32F, ..0 }
	local tg: bt.Texture = { cpu_va = (&gridtex[0]) as u64, width = 4, height = 32, pitch = 4 * 16, format = bt.FMT_RGBA32F, ..0 }
	local tl: bt.Texture = { cpu_va = (&packed[0]) as u64, width = 5, height = 4, pitch = 5 * 16, format = bt.FMT_RGBA32F, ..0 }
	local maps: clusters.Maps = { indices = &ti, grid = &tg, lights = &tl, ..0 }
	if clusters.bind_maps(&cpu, &tb, &maps) ~= bt.OK then return 62 end
	if table[0].data_ptr ~= ((&idtex[0]) as u64) then return 63 end
	if table[0].width ~= 512 or table[0].height ~= 1 then return 64 end
	if table[2].data_ptr ~= ((&packed[0]) as u64) then return 65 end
	if table[2].width ~= 5 or table[2].height ~= 4 then return 66 end
	if table[3].data_ptr ~= ((&gridtex[0]) as u64) then return 67 end
	if table[3].width ~= 4 or table[3].height ~= 32 then return 68 end
	// Invalid grid height rejected
	local badg: bt.Texture = { cpu_va = (&gridtex[0]) as u64, width = 4, height = 0, pitch = 64, format = bt.FMT_RGBA32F, ..0 }
	local badmaps: clusters.Maps = { indices = &ti, grid = &badg, lights = &tl, ..0 }
	if clusters.bind_maps(&cpu, &tb, &badmaps) ~= bt.ERR_INVALID then return 69 end

	// Overflow diagnostics
	local small: clusters.Config
	if clusters.config_from_camera(&small, &cam, 4, 4, 8, 1) ~= bt.OK then return 70 end
	local ov_rc, ov_total = clusters.build(&scene, &small, &ranges[0], &indices[0], 512)
	if ov_rc ~= bt.ERR_OVERFLOW or ov_total <= 128 then return 71 end
	local short_rc, short_total = clusters.build(&scene, &cfg, &ranges[0], &indices[0], total - 1)
	if short_rc ~= bt.ERR_OVERFLOW or short_total ~= total then return 72 end
	// Restore valid build for empty-scene and sanity tests
	local empty_scene: three.Scene
	local empty_nodes: [1]three.SceneNode
	if empty_scene:init(&empty_nodes[0], 1, nil, 0) ~= bt.OK then return 73 end
	local erc, etotal = clusters.build(&empty_scene, &cfg, &ranges[0], &indices[0], 0)
	if erc ~= bt.OK or etotal ~= 0 then return 74 end
	for c in 0 ..< 128 do
		if ranges[c].count ~= 0 or ranges[c].offset ~= 0 then return 75 end
	end
	if clusters.pack_grid(&cfg, &ranges[0], &gridtex[0]) ~= bt.OK then return 76 end
	if clusters.set_light_count(&uni, 0) ~= bt.OK or uni.inv_light_count ~= 0.0 then return 77 end
	// Float texel range, config overflow, and optics validation
	local big: [1]clusters.Range
	big[0].offset = 16777217
	big[0].count = 1
	if clusters.pack_grid(&cfg, &big[0], &gridtex[0]) ~= bt.ERR_OVERFLOW then return 78 end
	local huge_cfg: clusters.Config
	if clusters.config_init(&huge_cfg, 65536, 65536, 1, 1) ~= bt.ERR_OVERFLOW then return 79 end
	local opt_cfg: clusters.Config
	if clusters.config_init(&opt_cfg, 1, 1, 1, 1) ~= bt.OK then return 80 end
	if clusters.config_perspective(&opt_cfg, 60.0, 1.0, 1.0, 1.0) ~= bt.ERR_INVALID then return 81 end
	if clusters.config_perspective(&opt_cfg, 0.0, 1.0, 0.1, 10.0) ~= bt.ERR_INVALID then return 82 end

	// Grid product must be checked before u64 overflow: 0xFFFFFFFF^2 * 2^31 wraps to 2^31.
	if clusters.config_init(&huge_cfg, 0xFFFFFFFF, 0xFFFFFFFF, 0x80000000, 1) ~= bt.ERR_OVERFLOW then return 83 end
	if clusters.config_init(&huge_cfg, 0xFFFFFFFF, 2, 2, 1) ~= bt.ERR_OVERFLOW then return 84 end
	// Directly-crafted config with an overflowed cell product is rejected by config_ok.
	local bad_cells: clusters.Config
	if clusters.config_init(&bad_cells, 1, 1, 1, 1) ~= bt.OK then return 85 end
	bad_cells.grid_x = 0xFFFFFFFF
	bad_cells.grid_y = 0xFFFFFFFF
	bad_cells.grid_z = 0x80000000
	if clusters.fill_uniforms(&uni, &bad_cells, 512, 0.25, &mat, &cam) ~= bt.ERR_INVALID then return 86 end

	// NaN/Inf matrix entries must be rejected (NaN previously slipped past range checks).
	local nan_bits: F32Bits = { u = 0x7FC00000 }
	local inf_bits: F32Bits = { u = 0x7F800000 }
	local nan: f32 = nan_bits.f
	local inf: f32 = inf_bits.f
	local mtest: three.Mat4
	three.mat4_identity(&mtest)
	mtest.m[0] = nan
	if clusters.set_view(&opt_cfg, &mtest) ~= bt.ERR_INVALID then return 87 end
	three.mat4_identity(&mtest)
	mtest.m[3] = inf
	if clusters.set_view(&opt_cfg, &mtest) ~= bt.ERR_INVALID then return 88 end
	three.mat4_identity(&mtest)
	mtest.m[3] = nan
	if clusters.set_view(&opt_cfg, &mtest) ~= bt.ERR_INVALID then return 89 end

	// NaN/Inf optics must be rejected.
	if clusters.config_perspective(&opt_cfg, 60.0, inf, 0.1, 10.0) ~= bt.ERR_INVALID then return 90 end
	if clusters.config_perspective(&opt_cfg, 60.0, 1.0, 0.1, inf) ~= bt.ERR_INVALID then return 91 end
	if clusters.config_perspective(&opt_cfg, 60.0, 1.0, 0.1, nan) ~= bt.ERR_INVALID then return 92 end
	if clusters.config_perspective(&opt_cfg, nan, 1.0, 0.1, 10.0) ~= bt.ERR_INVALID then return 93 end
	// Config fields poisoned after init are rejected by config_ok.
	if clusters.config_perspective(&opt_cfg, 60.0, 1.0, 0.1, 10.0) ~= bt.OK then return 94 end
	opt_cfg.tan_x = inf
	if clusters.fill_uniforms(&uni, &opt_cfg, 512, 0.25, &mat, &cam) ~= bt.ERR_INVALID then return 95 end
	if clusters.config_perspective(&opt_cfg, 60.0, 1.0, 0.1, 10.0) ~= bt.OK then return 96 end
	opt_cfg.far_z = inf
	if clusters.fill_uniforms(&uni, &opt_cfg, 512, 0.25, &mat, &cam) ~= bt.ERR_INVALID then return 97 end
	if clusters.config_perspective(&opt_cfg, 60.0, 1.0, 0.1, 10.0) ~= bt.OK then return 98 end
	opt_cfg.view[5] = nan
	if clusters.fill_uniforms(&uni, &opt_cfg, 512, 0.25, &mat, &cam) ~= bt.ERR_INVALID then return 99 end

	// Index texture packing: width and every index must be f32-exact, with no partial writes.
	if clusters.pack_indices(&indices[0], total, &idtex[0], 16777217) ~= bt.ERR_OVERFLOW then return 100 end
	local bad_idx: [2]u32
	bad_idx[0] = 16777217
	bad_idx[1] = 1
	idtex[0] = 7.0
	if clusters.pack_indices(&bad_idx[0], 2, &idtex[0], 4) ~= bt.ERR_OVERFLOW then return 101 end
	if idtex[0] ~= 7.0 then return 102 end
	local max_idx: [2]u32
	max_idx[0] = 16777216
	max_idx[1] = 0
	if clusters.pack_indices(&max_idx[0], 2, &idtex[0], 2) ~= bt.OK then return 103 end
	if idtex[0] ~= 16777216.0 then return 104 end
	return 0
end
CLUSTER_ASSIGN_HYDRO_EOF
"$HYDRO" compile --reproducible "$TMP/cluster_assign.hydro" -o "$TMP/prog.asm"
cat > "$TMP/cluster_assign_harness.asm" <<'CLUSTER_ASSIGN_HARNESS_EOF'
// tests/hydro/fixtures/harness.asm — Dual-arch Linux ELF64 runner for Hydro-compiled .asm
// Assembled with: ./sapphire build --target aapcs64|sysv_x64 -I <tmp> harness.asm -o <bin>

if_arch aarch64
elseif_arch x86
    bits 64
else
    assert 0
end

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys

import "std/bifrost/types.asm" as bt
import "std/bifrost/scene.asm" as three
import "std/bifrost/clusters.asm" as clusters
import "std/bifrost/bifrost.asm" as bf
import "std/gpu/cpu/abi.asm" as wave

org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
if_arch aarch64
    word elf.EM_AARCH64
elseif_arch x86
    word elf.EM_X86_64
end
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 1
    word 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

align 4
_start:
if_arch aarch64
    bl prog.hydro_main
    mov x8, lsys.SYS_EXIT
    svc 0
elseif_arch x86
    and rsp, -16
    call prog.hydro_main
    mov rdi, rax
    mov eax, lsys.SYS_EXIT
    syscall
end

include once "prog.asm"

emit clusters.text
emit three.text
emit bf.core
emit bf.swapchain
emit bf.gfx
emit wave.helpers

file_end:
CLUSTER_ASSIGN_HARNESS_EOF
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/cluster_assign_harness.asm" -o "$TMP/cluster_assign_x64"
chmod +x "$TMP/cluster_assign_x64"
if "$TMP/cluster_assign_x64"; then :; else
	rc=$?
	echo "FAIL: CPU cluster assignment test failed (exit $rc)"
	exit 1
fi
"$KY" build --target aapcs64 -I "$TMP" "$TMP/cluster_assign_harness.asm" -o "$TMP/cluster_assign_a64"
chmod +x "$TMP/cluster_assign_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$A64_QEMU" ]; then
	if run_a64 "$TMP/cluster_assign_a64"; then :; else
		rc=$?
		echo "FAIL: CPU cluster assignment test failed on aarch64 (exit $rc)"
		exit 1
	fi
fi
echo "  PASS: assignment, grid/index packing, uniform packing, bind_maps, overflow checks"

echo "=== 5. clustered_fs Hydro shader consumption on CPU SIMD ==="
cat > "$TMP/cluster_host.hydro" <<'CLUSTER_HOST_HYDRO_EOF'
module_version 1, 0, 0
import "std/bifrost/environment.asm" as env

import "std/bifrost/types.asm" as bt
import "std/bifrost/scene.asm" as three
import "std/bifrost/clusters.asm" as clusters
import "std/gpu/cpu/abi.asm" as wave

union F32Bits
	f: f32
	u: u32
end

region text

function exec_fs(prog: u64, uniforms: u64, table: u64, vary: *const f32, vregs: *u32)
	local helpers: wave.CpuShaderHelpers
	wave.init_helpers(&helpers)
	local ctx: wave.CpuWaveCtx = {
		vregs = vregs as u64,
		exec_mask = 15,
		alive_mask = 15,
		uniforms = uniforms,
		tex_descs = table,
		bary_vals = vary as u64,
		helpers = (&helpers) as u64,
		stage = 2,
		wave_width = 4,
		..0
	}
	local run = prog as function(*wave.CpuWaveCtx)
	run(&ctx)
end

function check_effects(physical: u64, temporal: u64, environment: u64): i32
	local vary: [24]f32
	local regs: [512]u32
	local rgb = (&regs[0]) as *f32
	local du: three.DrawUniforms = { ..0 }
	du.base_color[0] = 1.0
	du.base_color[3] = 0.75
	du.cam_pos_metal[2] = 1.0
	du.cam_pos_metal[3] = 1.0
	du.emissive_rough[3] = 1.0
	du.light_dir_int[2] = 0.5
	du.light_dir_int[3] = 1.0
	du.light_col_amb[0] = 1.0
	du.light_col_amb[1] = 1.0
	for i in 0 ..< 24 do vary[i] = 0.0 end
	for i in 8 ..< 12 do vary[i] = 1.0 end
	exec_fs(physical, (&du) as u64, 0, &vary[0], &regs[0])
	// Normal incidence, fully rough red metal: 1/(4*pi), no diffuse.
	if not (rgb[0] > 0.079 and rgb[0] < 0.080) or rgb[4] ~= 0.0 or rgb[12] ~= 0.75 then return 100 end
	du.cam_pos_metal[3] = 0.0
	exec_fs(physical, (&du) as u64, 0, &vary[0], &regs[0])
	if not (rgb[0] > 0.308 and rgb[0] < 0.310 and rgb[4] > 0.003 and rgb[4] < 0.0033) then return 101 end

	local direct_r = rgb[0]
	local direct_g = rgb[4]
	du.light_dir_int[3] = 0.0
	du.pt_pos_int[2] = 1.0
	du.pt_pos_int[3] = 1.12
	du.pt_col_pad[0] = 1.0
	exec_fs(physical, (&du) as u64, 0, &vary[0], &regs[0])
	if not (rgb[0] > 0.308 and rgb[0] < 0.310 and rgb[4] == 0.0) then return 122 end
	du.pt_pos_int[3] = 0.0

	local texels: [36]f32
	for i in 0 ..< 36 do texels[i] = 0.0 end
	texels[4] = 0.25
	texels[7] = 0.75
	texels[8] = 0.75
	texels[20] = 2.0
	texels[28] = 0.3333333
	local table: [3]wave.CpuTexDesc
	for i in 0 ..< 3 do
		table[i] = { data_ptr = (&texels[i * 12]) as u64, width = 3, height = 1, stride = 48, fmt = wave.CPU_TEX_FMT_RGBA32F, flags = 3, ..0 }
	end
	local params: [3]f32
	params[0] = 0.3333333
	params[1] = 1.0
	params[2] = 0.5
	for i in 0 ..< 8 do vary[i] = 0.5 end
	exec_fs(temporal, (&params[0]) as u64, (&table[0]) as u64, &vary[0], &regs[0])
	if rgb[0] ~= 0.5 or rgb[12] ~= 0.75 then return 102 end
	texels[28] = 1.0
	exec_fs(temporal, (&params[0]) as u64, (&table[0]) as u64, &vary[0], &regs[0])
	if rgb[0] ~= 0.25 then return 103 end
	params[2] = 0.0
	texels[28] = 0.3333333
	exec_fs(temporal, (&params[0]) as u64, (&table[0]) as u64, &vary[0], &regs[0])
	if rgb[0] ~= 0.25 then return 104 end

	for i in 0 ..< 24 do vary[i] = 0.0 end
	for i in 8 ..< 12 do vary[i] = 1.0 end
	for i in 0 ..< 16 do texels[i] = 0.0 end
	texels[0] = 3.14159265
	texels[4] = texels[0]
	texels[9] = 1.0
	texels[13] = 1.0
	local irr: bt.Texture = { cpu_va = (&texels[0]) as u64, width = 2, height = 1, pitch = 32, format = bt.FMT_RGBA32F, ..0 }
	local spec = irr
	spec.height = 2
	local maps: env.Maps = { irradiance = &irr, specular = &spec }
	local cfg: env.Config
	if env.config_default(&cfg) ~= bt.OK then return 111 end
	local block: env.Uniforms
	cfg.yaw_turns = 1.0e38
	if env.fill_uniforms(&block, &du, &maps, &cfg) ~= bt.OK then return 112 end
	if block.env_yaw_cos ~= 1.0 or block.env_yaw_sin ~= 0.0 then return 121 end
	local cpu: bt.Device = { kind = bt.BACKEND_CPU, ..0 }
	local tb: bt.Buffer = { cpu_va = (&table[0]) as u64, size = (sizeof(wave.CpuTexDesc) as u64) * 2, ..0 }
	if env.bind_maps(&cpu, &tb, &maps) ~= bt.OK then return 113 end
	exec_fs(environment, (&block) as u64, (&table[0]) as u64, &vary[0], &regs[0])
	if not (rgb[0] > 0.95 and rgb[0] < 0.97 and rgb[4] > 0.01 and rgb[12] == 0.75) then return 114 end
	local indirect_r = rgb[0]
	local indirect_g = rgb[4]
	du.light_dir_int[3] = 1.0
	du.emissive_rough[0] = 0.125
	if env.fill_uniforms(&block, &du, &maps, &cfg) ~= bt.OK then return 123 end
	exec_fs(environment, (&block) as u64, (&table[0]) as u64, &vary[0], &regs[0])
	local red_error = rgb[0] - indirect_r - direct_r - 0.125
	local green_error = rgb[4] - indirect_g - direct_g
	if not (red_error > -0.0001 and red_error < 0.0001 and green_error > -0.0001 and green_error < 0.0001 and rgb[12] == 0.75) then return 124 end
	cfg.exposure = 0.0
	local overlay = du
	local inplace = (&overlay) as *env.Uniforms
	if env.fill_uniforms(inplace, &overlay, &maps, &cfg) ~= bt.OK then return 125 end
	exec_fs(environment, (&overlay) as u64, (&table[0]) as u64, &vary[0], &regs[0])
	if not (rgb[0] > 0.433 and rgb[0] < 0.435 and rgb[4] > 0.003 and rgb[4] < 0.0033) then return 126 end
	spec.width = 3
	if env.fill_uniforms(&block, &du, &maps, &cfg) ~= bt.ERR_INVALID then return 115 end
	return 0
end

export function run_tests(cluster_prog: u64, stock_prog: u64, physical: u64, temporal: u64, environment: u64): i32
	local effect_status = check_effects(physical, temporal, environment)
	if effect_status ~= 0 then return effect_status end
	// Scene for single-cluster parity (all lights assigned to the one cell)
	local nodes: [2]three.SceneNode
	local lights: [8]three.Light
	local scene: three.Scene
	if scene:init(&nodes[0], 2, &lights[0], 8) ~= bt.OK then return 1 end
	scene.ambient = 0.2
	if scene:add_directional_light(-1.0, -2.0, -1.0, 0xffffff, 1.5) ~= bt.OK then return 2 end
	if scene:add_point_light(0.0, 0.0, 0.0, 0xff8040, 3.0) ~= bt.OK then return 3 end
	local spot: three.SpotLightDesc = {
		pos = { x = 2.0, y = 1.0, z = 0.0 },
		intensity = 4.0,
		dir = { x = -1.0, y = 0.0, z = 0.0 },
		range = 10.0,
		color_hex = 0x40ff80,
		inner_cos = 0.9,
		outer_cos = 0.5,
		cast_shadow = 1,
	}
	lights[0].cast_shadow = 1
	if scene:add_spot_light(&spot) ~= bt.OK then return 4 end
	if scene:add_ambient_light(0x808080, 0.4) ~= bt.OK then return 5 end
	if scene:add_point_light(-1.5, 0.5, 1.0, 0x4060ff, 2.0) ~= bt.OK then return 6 end

	local cam: three.Camera
	cam:perspective(60.0, 1.5, 0.1, 100.0)
	cam:set_position(0.0, 0.0, 5.0)
	cam:look_at(0.0, 0.0, 0.0)

	local packed: [5 * 4 * three.LIGHT_TEX_ROWS]f32
	local prc, light_w = three.scene_pack_lights_tex(&scene, &packed[0], 5)
	if prc ~= bt.OK or light_w ~= 5 then return 7 end

	local cfg1: clusters.Config
	if clusters.config_from_camera(&cfg1, &cam, 1, 1, 1, 8) ~= bt.OK then return 8 end
	local ranges1: [1]clusters.Range
	local idx1: [16]u32
	local rc1, total1 = clusters.build(&scene, &cfg1, &ranges1[0], &idx1[0], 16)
	if rc1 ~= bt.OK or total1 ~= 5 or ranges1[0].count ~= 5 then return 9 end
	local gridtex1: [4]f32
	if clusters.pack_grid(&cfg1, &ranges1[0], &gridtex1[0]) ~= bt.OK then return 10 end
	local idtex1: [64]f32
	local idw1: u32 = 8
	if clusters.pack_indices(&idx1[0], total1, &idtex1[0], idw1) ~= bt.OK then return 11 end

	local mat: three.Material
	three.material_standard(0x3399ff, 0.35, 0.25, &mat)
	mat.emissive_hex = 0x102030
	mat.opacity = 0.75
	local cu: clusters.Uniforms
	if clusters.fill_uniforms(&cu, &cfg1, idw1, scene.ambient, &mat, &cam) ~= bt.OK then return 12 end
	if clusters.set_light_count(&cu, light_w) ~= bt.OK then return 13 end
	if cu.ambient ~= packed[62] then return 110 end

	local du: three.DrawUniforms = { ..0 }
	local dwords = (&du) as *u32
	dwords[28] = 0 // mat_flags
	dwords[31] = light_w
	du.base_color[0] = cu.base_color.x
	du.base_color[1] = cu.base_color.y
	du.base_color[2] = cu.base_color.z
	du.base_color[3] = cu.base_color.w
	du.emissive_rough[0] = cu.emissive_rough.x
	du.emissive_rough[1] = cu.emissive_rough.y
	du.emissive_rough[2] = cu.emissive_rough.z
	du.emissive_rough[3] = cu.emissive_rough.w
	du.cam_pos_metal[0] = cu.cam_pos_metal.x
	du.cam_pos_metal[1] = cu.cam_pos_metal.y
	du.cam_pos_metal[2] = cu.cam_pos_metal.z
	du.cam_pos_metal[3] = cu.cam_pos_metal.w
	du.light_col_amb[3] = scene.ambient

	// Texture bindings (CPU)
	local table: [7]wave.CpuTexDesc
	local cpu: bt.Device = { kind = bt.BACKEND_CPU, ..0 }
	local tb: bt.Buffer = { cpu_va = (&table[0]) as u64, size = (sizeof(wave.CpuTexDesc) as u64) * 4, ..0 }
	local ti: bt.Texture = { cpu_va = (&idtex1[0]) as u64, width = idw1, height = 1, pitch = idw1 * 16, format = bt.FMT_RGBA32F, ..0 }
	local tg: bt.Texture = { cpu_va = (&gridtex1[0]) as u64, width = 1, height = 1, pitch = 16, format = bt.FMT_RGBA32F, ..0 }
	local tl: bt.Texture = { cpu_va = (&packed[0]) as u64, width = light_w, height = 4, pitch = light_w * 16, format = bt.FMT_RGBA32F, ..0 }
	local maps: clusters.Maps = { indices = &ti, grid = &tg, lights = &tl, ..0 }
	if clusters.bind_maps(&cpu, &tb, &maps) ~= bt.OK then return 14 end

	// Four lanes with distinct normals and world positions
	local vary: [24]f32
	for lane in 0 ..< 4 do
		local l = lane as usize
		local nx: f32 = 0.0
		local ny: f32 = 1.0
		local nz: f32 = 0.0
		local px: f32 = 0.0
		local py: f32 = 0.0
		local pz: f32 = 0.0
		if lane == 1 then
			nx = 0.0
			ny = 0.0
			nz = 1.0
			px = 0.5
			py = 0.2
			pz = -0.3
		elseif lane == 2 then
			nx = 0.6
			ny = 0.8
			nz = 0.0
			px = -1.0
			py = 0.4
			pz = 0.5
		elseif lane == 3 then
			nx = -0.6
			ny = 0.0
			nz = 0.8
			px = 1.5
			py = -0.7
			pz = -1.2
		end
		vary[0 * 4 + l] = nx
		vary[1 * 4 + l] = ny
		vary[2 * 4 + l] = nz
		vary[3 * 4 + l] = px
		vary[4 * 4 + l] = py
		vary[5 * 4 + l] = pz
	end

	local cl_regs: [512]u32
	local st_regs: [512]u32
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	exec_fs(stock_prog, (&du) as u64, (&table[0]) as u64, &vary[0], &st_regs[0])
	// Non-degenerate output check (lit lanes must not all match emission)
	local varied: u32 = 0
	for lane in 0 ..< 4 do
		for c in 0 ..< 4 do
			if cl_regs[(c * 4 + lane) as usize] ~= st_regs[(c * 4 + lane) as usize] then return 20 end
		end
		if lane > 0 then
			if cl_regs[lane as usize] ~= cl_regs[0] then varied = varied + 1 end
		end
	end
	if varied == 0 then return 15 end
	// Alpha = material opacity
	local abits: F32Bits = { u = cl_regs[12] }
	if abits.f ~= 0.75 then return 16 end
	local depth: [4]f32
	for i in 0 ..< 4 do depth[i] = 0.0 end
	local shadow: bt.Texture = { handle = { id = 3, gen = 1 }, cpu_va = (&depth[0]) as u64, width = 2, height = 2, pitch = 8, format = bt.FMT_R32F, mip_levels = 1, ..0 }
	maps.shadow = &shadow
	if clusters.bind_maps(&cpu, &tb, &maps) ~= bt.OK then return 116 end
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.ERR_INVALID then return 117 end
	for i in 0 ..< 16 do scene.spot_vp.m[i] = 0.0 end
	scene.spot_vp.m[11] = 0.5
	scene.spot_vp.m[15] = 1.0
	scene.spot_texel = 0.5
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.ERR_INVALID then return 129 end
	scene.spot_target = (1 << 32) | 3
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.OK then return 118 end
	local lit = cl_regs[4]
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	if cl_regs[4] >= lit then return 119 end
	for i in 0 ..< 4 do depth[i] = 1.0 end
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	if cl_regs[4] ~= lit then return 120 end

	// Mixed depths: lane 0 lies exactly on the first far split; 1 is in the
	// second tile, 2 in the first and 3 beyond the last split. Project to the
	// right edge of each tile to check that no PCF tap crosses its boundary.
	local atlas_pixels: [4]f32
	atlas_pixels[0] = 0.0
	for i in 1 ..< 4 do atlas_pixels[i] = 1.0 end
	local rows: [8]f32x4
	for i in 0 ..< 2 do
		rows[i * 4] = f32x4(0.0, 0.0, 0.0, 1.0)
		rows[i * 4 + 1] = f32x4(0.0, 0.0, 0.0, 0.0)
		rows[i * 4 + 2] = f32x4(0.0, 0.0, 0.0, 0.5)
	end
	rows[3] = f32x4(5.0, 0.0, 0.0, 0.5)
	rows[7] = f32x4(6.0, 0.5, 0.0, 0.5)
	local atlas: bt.Texture = { handle = { id = 1, gen = 1 }, cpu_va = (&atlas_pixels[0]) as u64, width = 2, height = 2, pitch = 8, format = bt.FMT_R32F, mip_levels = 1, ..0 }
	local meta: bt.Texture = { handle = { id = 2, gen = 1 }, cpu_va = (&rows[0]) as u64, width = 4, height = 2, pitch = 64, format = bt.FMT_RGBA32F, mip_levels = 1, ..0 }
	scene.cascade_count = 2
	scene.cascade_near = 0.1
	scene.atlas_size = 2
	scene.cascade_atlas = (1 << 32) | 1
	scene.cascade_rows = (1 << 32) | 2
	maps.atlas = &atlas
	if clusters.bind_maps(&cpu, &tb, &maps) ~= bt.ERR_INVALID then return 121 end
	maps.cascades = &meta
	if clusters.bind_maps(&cpu, &tb, &maps) == bt.OK then return 122 end
	tb.size = (sizeof(wave.CpuTexDesc) as u64) * 6
	if clusters.bind_maps(&cpu, &tb, &maps) ~= bt.OK then return 123 end
	meta.handle.gen = 2
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.ERR_INVALID then return 124 end
	meta.handle.gen = 1
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.OK then return 125 end
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	if cl_regs[4] >= lit or cl_regs[6] >= st_regs[6] or cl_regs[5] ~= st_regs[5] or cl_regs[7] ~= st_regs[7] then return 126 end
	local directional = cl_regs[4]
	// Compare all channels to the stock shader with only the occluded light removed.
	local key_intensity = packed[3]
	packed[3] = 0.0
	local reference: [512]u32
	exec_fs(stock_prog, (&du) as u64, (&table[0]) as u64, &vary[0], &reference[0])
	for c in 0 ..< 4 do
		for lane in 0 ..< 4 do
			local j = (c * 4 + lane) as usize
			local expected = st_regs[j]
			if lane == 0 or lane == 2 then expected = reference[j] end
			if cl_regs[j] ~= expected then return 130 end
		end
	end
	packed[3] = key_intensity
	for i in 0 ..< 4 do depth[i] = 0.0 end
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	if cl_regs[4] >= directional then return 127 end
	// Duplicate the spot in the last column. Only the second tile is lit.
	local projections: [15]f32x4
	for i in 0 ..< 2 do
		projections[i * 5] = rows[0]
		projections[i * 5 + 1] = rows[1]
		projections[i * 5 + 2] = rows[2]
		projections[i * 5 + 3] = f32x4(0.0, 0.0, 0.0, 1.0)
		projections[i * 5 + 4] = f32x4((i as f32) * 0.5, 0.0, 0.5, 0.0)
	end
	local spots: bt.Texture = { handle = { id = 4, gen = 1 }, cpu_va = (&projections[0]) as u64, width = 5, height = 2, pitch = 80, format = bt.FMT_RGBA32F, mip_levels = 1, ..0 }
	scene.spot_count = 2
	scene.spot_rows = (1 << 32) | 4
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.ERR_INVALID then return 133 end
	maps.spots = &spots
	if clusters.bind_maps(&cpu, &tb, &maps) == bt.OK then return 134 end
	spots.handle.gen = 2
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.ERR_INVALID then return 138 end
	spots.handle.gen = 1
	scene.spot_count = 0
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.OK or cu.half_texel ~= 0.0 then return 139 end
	scene.spot_count = 2
	tb.size = (sizeof(wave.CpuTexDesc) as u64) * 7
	if clusters.bind_maps(&cpu, &tb, &maps) ~= bt.OK then return 135 end
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.OK or cu.spot_half ~= 0.25 then return 136 end
	local saved: [16]f32
	for i in 0 ..< 16 do
		local j = (i / 4) * 20 + i % 4
		saved[i] = packed[j + 16]
		packed[j + 16] = packed[j + 8]
	end
	packed[79] = 2.0
	packed[19] = packed[11] * 0.5
	depth[1] = 1.0
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	local second = cl_regs[4]
	local primary = packed[11]
	packed[11] = 0.0
	packed[3] = 0.0
	exec_fs(stock_prog, (&du) as u64, (&table[0]) as u64, &vary[0], &reference[0])
	packed[3] = key_intensity
	exec_fs(stock_prog, (&du) as u64, (&table[0]) as u64, &vary[0], &st_regs[0])
	for j in 0 ..< 16 do
		local expected = st_regs[j]
		if j % 2 == 0 then expected = reference[j] end
		if cl_regs[j] ~= expected then return 140 end
	end
	packed[11] = primary
	depth[0] = 1.0
	depth[1] = 0.0
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	if cl_regs[4] <= second then return 137 end
	// A cell need not contain all owners. Select the lower-left tile, with a dark neighbor.
	depth[0] = 0.0
	depth[2] = 1.0
	for i in 0 ..< 4 do projections[i + 10] = projections[i] end
	projections[14] = f32x4(0.0, 0.5, 0.5, 0.0)
	spots.height = 3
	packed[79] = 3.0
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.ERR_INVALID or cu.spot_count ~= 2 then return 142 end
	scene.spot_count = 3
	if clusters.bind_maps(&cpu, &tb, &maps) ~= bt.OK or clusters.set_shadow(&cu, &scene, &maps) ~= bt.OK then return 143 end
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	if cl_regs[4] ~= second then return 144 end
	for i in 0 ..< 16 do packed[(i / 4) * 20 + i % 4 + 16] = saved[i] end
	exec_fs(cluster_prog, (&cu) as u64, (&table[0]) as u64, &vary[0], &cl_regs[0])
	maps.spots = nil
	// Both occluded owners must match removing just their intensities.
	packed[3] = 0.0
	packed[11] = 0.0
	exec_fs(stock_prog, (&du) as u64, (&table[0]) as u64, &vary[0], &st_regs[0])
	for c in 0 ..< 4 do
		if cl_regs[c * 4] ~= st_regs[c * 4] then return 128 end
	end

	maps.shadow = nil
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.OK or cu.half_texel ~= 0.0 or cu.cascade_count ~= 2 then return 131 end
	scene.cascade_count = 0
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.OK or cu.cascade_count ~= 0 then return 132 end

	maps.atlas = nil
	maps.cascades = nil
	if clusters.set_shadow(&cu, &scene, &maps) ~= bt.OK or cu.spot_half ~= 0.0 or cu.spot_count ~= 0 or cu.cascade_count ~= 0 then return 141 end

	// Multi-cell lookup: one point light, 4x4x8 grid
	local l2: [2]three.Light
	local sc2: three.Scene
	if sc2:init(&nodes[0], 2, &l2[0], 2) ~= bt.OK then return 21 end
	sc2.ambient = 0.0
	if sc2:add_point_light(0.0, 0.0, 0.0, 0xffffff, 3.0) ~= bt.OK then return 22 end
	if sc2:set_light_range(0, 3.0) ~= bt.OK then return 23 end
	local packed2: [16]f32
	local prc2, w2 = three.scene_pack_lights_tex(&sc2, &packed2[0], 1)
	if prc2 ~= bt.OK or w2 ~= 1 then return 24 end
	local cfg2: clusters.Config
	if clusters.config_from_camera(&cfg2, &cam, 4, 4, 8, 4) ~= bt.OK then return 25 end
	local ranges2: [128]clusters.Range
	local idx2: [64]u32
	local rc2, total2 = clusters.build(&sc2, &cfg2, &ranges2[0], &idx2[0], 64)
	if rc2 ~= bt.OK or total2 == 0 then return 26 end
	// Center cell must have the light, far corner cell must be empty.
	local cell_lit: u32 = 10
	local cell_dark: u32 = 127
	if ranges2[cell_lit].count ~= 1 or ranges2[cell_dark].count ~= 0 then return 27 end
	local gridtex2: [512]f32
	if clusters.pack_grid(&cfg2, &ranges2[0], &gridtex2[0]) ~= bt.OK then return 28 end
	local idtex2: [256]f32
	local idw2: u32 = 64
	if clusters.pack_indices(&idx2[0], total2, &idtex2[0], idw2) ~= bt.OK then return 29 end
	local u2: clusters.Uniforms
	if clusters.fill_uniforms(&u2, &cfg2, idw2, sc2.ambient, &mat, &cam) ~= bt.OK then return 30 end
	if clusters.set_light_count(&u2, w2) ~= bt.OK then return 31 end

	local t2: [4]wave.CpuTexDesc
	local tb2: bt.Buffer = { cpu_va = (&t2[0]) as u64, size = (sizeof(wave.CpuTexDesc) as u64) * 4, ..0 }
	local ti2: bt.Texture = { cpu_va = (&idtex2[0]) as u64, width = idw2, height = 1, pitch = idw2 * 16, format = bt.FMT_RGBA32F, ..0 }
	local tg2: bt.Texture = { cpu_va = (&gridtex2[0]) as u64, width = 4, height = 32, pitch = 64, format = bt.FMT_RGBA32F, ..0 }
	local tl2: bt.Texture = { cpu_va = (&packed2[0]) as u64, width = 1, height = 4, pitch = 16, format = bt.FMT_RGBA32F, ..0 }
	local maps2: clusters.Maps = { indices = &ti2, grid = &tg2, lights = &tl2, ..0 }
	if clusters.bind_maps(&cpu, &tb2, &maps2) ~= bt.OK then return 32 end

	// World centers of the lit and dark cells (camera looks along -Z from (0,0,5)).
	local zstep = (cfg2.far_z - cfg2.near_z) / 8.0
	local lit_d = cfg2.near_z + 0.5 * zstep
	local lit_vx = ((2.0 + 0.5) / 4.0 * 2.0 - 1.0) * cfg2.tan_x * lit_d
	local lit_vy = ((2.0 + 0.5) / 4.0 * 2.0 - 1.0) * cfg2.tan_y * lit_d
	local lit_px = lit_vx
	local lit_py = lit_vy
	local lit_pz = 5.0 - lit_d
	local dark_d = cfg2.near_z + 7.5 * zstep
	local dark_vx = ((3.0 + 0.5) / 4.0 * 2.0 - 1.0) * cfg2.tan_x * dark_d
	local dark_vy = ((3.0 + 0.5) / 4.0 * 2.0 - 1.0) * cfg2.tan_y * dark_d
	local dark_px = dark_vx
	local dark_py = dark_vy
	local dark_pz = 5.0 - dark_d
	if clusters.index_world(&cfg2, lit_px, lit_py, lit_pz) ~= cell_lit then return 33 end
	if clusters.index_world(&cfg2, dark_px, dark_py, dark_pz) ~= cell_dark then return 34 end

	local vary2: [24]f32
	for lane in 0 ..< 4 do
		local l = lane as usize
		vary2[0 * 4 + l] = 0.0
		vary2[1 * 4 + l] = -1.0
		vary2[2 * 4 + l] = 0.0
		vary2[3 * 4 + l] = lit_px
		vary2[4 * 4 + l] = lit_py
		vary2[5 * 4 + l] = lit_pz
	end
	local mregs: [512]u32
	exec_fs(cluster_prog, (&u2) as u64, (&t2[0]) as u64, &vary2[0], &mregs[0])
	// Compare against stock multilight with a 1-light subset table.
	local sub: [16]f32
	for row in 0 ..< 4 do
		for c in 0 ..< 4 do
			sub[((row as usize) * 4) + (c as usize)] = packed2[((row as usize) * 4) + (c as usize)]
		end
	end
	local tsub: bt.Texture = { cpu_va = (&sub[0]) as u64, width = 1, height = 4, pitch = 16, format = bt.FMT_RGBA32F, ..0 }
	local t3: [4]wave.CpuTexDesc
	local tb3: bt.Buffer = { cpu_va = (&t3[0]) as u64, size = (sizeof(wave.CpuTexDesc) as u64) * 4, ..0 }
	local maps3: clusters.Maps = { indices = &ti2, grid = &tg2, lights = &tsub, ..0 }
	if clusters.bind_maps(&cpu, &tb3, &maps3) ~= bt.OK then return 35 end
	local du2: three.DrawUniforms = { ..0 }
	local dw2 = (&du2) as *u32
	dw2[28] = 0
	dw2[31] = 1
	du2.base_color[0] = u2.base_color.x
	du2.base_color[1] = u2.base_color.y
	du2.base_color[2] = u2.base_color.z
	du2.base_color[3] = u2.base_color.w
	du2.emissive_rough[0] = u2.emissive_rough.x
	du2.emissive_rough[1] = u2.emissive_rough.y
	du2.emissive_rough[2] = u2.emissive_rough.z
	du2.emissive_rough[3] = u2.emissive_rough.w
	du2.cam_pos_metal[0] = u2.cam_pos_metal.x
	du2.cam_pos_metal[1] = u2.cam_pos_metal.y
	du2.cam_pos_metal[2] = u2.cam_pos_metal.z
	du2.cam_pos_metal[3] = u2.cam_pos_metal.w
	du2.light_col_amb[3] = sc2.ambient
	local sregs: [512]u32
	exec_fs(stock_prog, (&du2) as u64, (&t3[0]) as u64, &vary2[0], &sregs[0])
	for lane in 0 ..< 4 do
		for c in 0 ..< 4 do
			if mregs[(c * 4 + lane) as usize] ~= sregs[(c * 4 + lane) as usize] then return 36 end
		end
	end

	// Dark cell: compare against stock multilight with zero lights.
	for lane in 0 ..< 4 do
		local l = lane as usize
		vary2[3 * 4 + l] = dark_px
		vary2[4 * 4 + l] = dark_py
		vary2[5 * 4 + l] = dark_pz
	end
	local dregs: [512]u32
	exec_fs(cluster_prog, (&u2) as u64, (&t2[0]) as u64, &vary2[0], &dregs[0])
	local du3: three.DrawUniforms = { ..0 }
	local dw3 = (&du3) as *u32
	dw3[28] = 0
	dw3[31] = 0
	du3.base_color[0] = u2.base_color.x
	du3.base_color[1] = u2.base_color.y
	du3.base_color[2] = u2.base_color.z
	du3.base_color[3] = u2.base_color.w
	du3.emissive_rough[0] = u2.emissive_rough.x
	du3.emissive_rough[1] = u2.emissive_rough.y
	du3.emissive_rough[2] = u2.emissive_rough.z
	du3.emissive_rough[3] = u2.emissive_rough.w
	du3.cam_pos_metal[0] = u2.cam_pos_metal.x
	du3.cam_pos_metal[1] = u2.cam_pos_metal.y
	du3.cam_pos_metal[2] = u2.cam_pos_metal.z
	du3.cam_pos_metal[3] = u2.cam_pos_metal.w
	du3.light_col_amb[3] = sc2.ambient
	local eregs: [512]u32
	exec_fs(stock_prog, (&du3) as u64, (&t3[0]) as u64, &vary2[0], &eregs[0])
	for lane in 0 ..< 4 do
		for c in 0 ..< 4 do
			if dregs[(c * 4 + lane) as usize] ~= eregs[(c * 4 + lane) as usize] then return 37 end
		end
	end
	if dregs[0] == mregs[0] and dregs[4] == mregs[4] and dregs[8] == mregs[8] then
		return 38
	end

	// Out-of-range light index in index texture is ignored safely.
	for lane in 0 ..< 4 do
		local l = lane as usize
		vary2[3 * 4 + l] = lit_px
		vary2[4 * 4 + l] = lit_py
		vary2[5 * 4 + l] = lit_pz
	end
	local elregs: [512]u32
	exec_fs(stock_prog, (&du3) as u64, (&t3[0]) as u64, &vary2[0], &elregs[0])
	local lit_off = ranges2[cell_lit].offset
	idtex2[(lit_off as usize) * 4] = 99.0
	local badregs: [512]u32
	exec_fs(cluster_prog, (&u2) as u64, (&t2[0]) as u64, &vary2[0], &badregs[0])
	for lane in 0 ..< 4 do
		for c in 0 ..< 4 do
			if badregs[(c * 4 + lane) as usize] ~= elregs[(c * 4 + lane) as usize] then return 40 end
		end
	end
	return 0
end

end
CLUSTER_HOST_HYDRO_EOF
"$HYDRO" compile --reproducible "$TMP/cluster_host.hydro" -o "$TMP/cluster_host.asm"
cat > "$TMP/cluster_root.asm" <<CLUSTER_ROOT_EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/scene.asm" as three
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/clusters.asm" as clusters
import "std/bifrost/shaders.asm" as sh
import "std/gpu/cpu/abi.asm" as wave
import "$TMP/cluster_host.asm" as host
import "std/bifrost/environment.asm" as env

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, code @ abi.s0
		frame save abi.lr, abi.s0, align 16
			addr.near @a0, s_cluster
			addr.near @a1, s_stock
			addr.near @a2, s_physical
			addr.near @a3, s_temporal
			let a4 @ abi.arg4
			addr.near @a4, s_environment
			invoke host.run_tests
			code := r0
			a0 = code
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit host.text
emit clusters.text
emit three.text
emit bf.core
emit bf.swapchain
emit bf.gfx
emit wave.helpers

align 16
s_environment: emit env.environment_fs as cpu
emit env.text
align 16
s_cluster: emit clusters.clustered_fs as cpu
align 16
s_stock: emit sh.standard_multilight_fs as cpu
align 16
s_physical: emit sh.physical_fs as cpu
align 16
s_temporal: emit sh.temporal_fs as cpu

align 4096
text_end:
bss_end = text_end
CLUSTER_ROOT_EOF
"$KY" build --target sysv_x64 "$TMP/cluster_root.asm" -o "$TMP/cluster_shader_x64"
chmod +x "$TMP/cluster_shader_x64"
if "$TMP/cluster_shader_x64"; then :; else
	rc=$?
	echo "FAIL: clustered_fs shader consumption test failed on x86-64 (exit $rc)"
	exit 1
fi
"$KY" build --target aapcs64 "$TMP/cluster_root.asm" -o "$TMP/cluster_shader_a64"
chmod +x "$TMP/cluster_shader_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$A64_QEMU" ]; then
	if run_a64 "$TMP/cluster_shader_a64"; then :; else
		rc=$?
		echo "FAIL: clustered_fs shader consumption test failed on aarch64 (exit $rc)"
		exit 1
	fi
fi
echo "  PASS: clustered_fs matches standard_multilight_fs on single-cell and per-cell subsets"

echo "ALL CLUSTER TESTS PASSED"
