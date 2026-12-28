#!/usr/bin/env bash
# tests/test_std_scene_gltf_rt.sh — Dual-Arch (sysv_x64 + aapcs64) round-trip verification of
# std/scene/gltf_export.hydro -> std/scene/gltf.hydro (full bidirectional GLB 2.0 flow!)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_scene_gltf_rt.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Checks ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/scene/gltf_export.hydro" as glx
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt"
		exit 1
	fi
done
if sed 's|//.*||' "$ROOT/std/scene/gltf_export.hydro" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/scene/gltf_export.hydro contains syscall (must be Layer 1 freestanding)"
	exit 1
fi
echo "PASS: 0-byte import & Layer 1 freestanding verified."

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt std/scene/gltf_export.hydro

echo "=== 3. Dual-Arch GLB Export -> Parse Round-Trip Test ==="
cat > "$TMP/test_glx.hydro" <<'EOF'
import "std/scene/gltf_export.hydro" as glx

region text

function _rd_u32(p: *const u8, off: u64): u32
	return (p[off] as u32) | ((p[off + 1] as u32) << 8) | ((p[off + 2] as u32) << 16) | ((p[off + 3] as u32) << 24)
end

export function make_test_glb(out_buf: *u8, out_cap: u64): i64
	local pos0: [12]f32
	pos0[0] = 0.0; pos0[1] = 0.0; pos0[2] = 0.0
	pos0[3] = 1.0; pos0[4] = 0.0; pos0[5] = 0.0
	pos0[6] = 1.0; pos0[7] = 1.0; pos0[8] = 0.0
	pos0[9] = 0.0; pos0[10] = 1.0; pos0[11] = 0.0
	local nrm0: [12]f32
	for i in 0 ..< 4 do nrm0[i * 3] = 0.0; nrm0[i * 3 + 1] = 0.0; nrm0[i * 3 + 2] = 1.0 end
	local uv0: [8]f32
	uv0[0] = 0.0; uv0[1] = 0.0; uv0[2] = 1.0; uv0[3] = 0.0
	uv0[4] = 1.0; uv0[5] = 1.0; uv0[6] = 0.0; uv0[7] = 1.0
	local idx0: [6]u32
	idx0[0] = 0; idx0[1] = 1; idx0[2] = 2
	idx0[3] = 0; idx0[4] = 2; idx0[5] = 3

	local meshes: [2]glx.MeshDesc
	// Mesh 0: explicit normals + UV + clearcoat/sheen
	meshes[0].pos_xyz = &pos0[0]; meshes[0].norm_xyz = &nrm0[0]; meshes[0].uv = &uv0[0]
	meshes[0].indices = &idx0[0]; meshes[0].vert_count = 4; meshes[0].tri_count = 2
	meshes[0].base_rgba[0] = 0.8; meshes[0].base_rgba[1] = 0.2; meshes[0].base_rgba[2] = 0.1; meshes[0].base_rgba[3] = 1.0
	meshes[0].metallic = 0.1; meshes[0].roughness = 0.4
	meshes[0].emissive_rgb[0] = 0.0; meshes[0].emissive_rgb[1] = 0.0; meshes[0].emissive_rgb[2] = 0.0
	meshes[0].emissive_strength = 1.0; meshes[0].transmission = 0.0; meshes[0].ior = 1.5
	meshes[0].clearcoat = 0.5; meshes[0].clearcoat_rough = 0.1
	meshes[0].sheen_rgb[0] = 0.2; meshes[0].sheen_rgb[1] = 0.2; meshes[0].sheen_rgb[2] = 0.3; meshes[0].sheen_rough = 0.5
	meshes[0].name_z = "quad_mat"

	// Mesh 1: auto-computed normals + glass transmission/ior
	meshes[1].pos_xyz = &pos0[0]; meshes[1].norm_xyz = 0 as *const f32; meshes[1].uv = 0 as *const f32
	meshes[1].indices = &idx0[0]; meshes[1].vert_count = 4; meshes[1].tri_count = 2
	meshes[1].base_rgba[0] = 0.9; meshes[1].base_rgba[1] = 0.95; meshes[1].base_rgba[2] = 1.0; meshes[1].base_rgba[3] = 0.8
	meshes[1].metallic = 0.0; meshes[1].roughness = 0.05
	meshes[1].emissive_rgb[0] = 0.0; meshes[1].emissive_rgb[1] = 0.0; meshes[1].emissive_rgb[2] = 0.0
	meshes[1].emissive_strength = 1.0; meshes[1].transmission = 0.9; meshes[1].ior = 1.45
	meshes[1].clearcoat = 0.0; meshes[1].clearcoat_rough = 0.0
	meshes[1].sheen_rgb[0] = 0.0; meshes[1].sheen_rgb[1] = 0.0; meshes[1].sheen_rgb[2] = 0.0; meshes[1].sheen_rough = 0.0
	meshes[1].name_z = "glass_quad"

	local lights: [2]glx.LightDesc
	lights[0].kind = glx.LIGHT_DIRECTIONAL
	lights[0].pos[0] = 0.0; lights[0].pos[1] = 5.0; lights[0].pos[2] = 0.0
	lights[0].dir[0] = -0.3; lights[0].dir[1] = -1.0; lights[0].dir[2] = -0.2
	lights[0].color[0] = 1.0; lights[0].color[1] = 0.98; lights[0].color[2] = 0.95
	lights[0].intensity = 3.0; lights[0].inner_cone_rad = 0.0; lights[0].outer_cone_rad = 0.0

	lights[1].kind = glx.LIGHT_SPOT
	lights[1].pos[0] = 2.0; lights[1].pos[1] = 3.0; lights[1].pos[2] = 4.0
	lights[1].dir[0] = -0.5; lights[1].dir[1] = -0.6; lights[1].dir[2] = -0.6
	lights[1].color[0] = 1.0; lights[1].color[1] = 1.0; lights[1].color[2] = 1.0
	lights[1].intensity = 100.0; lights[1].inner_cone_rad = 0.2; lights[1].outer_cone_rad = 0.6

	local cam: glx.CameraDesc
	cam.enabled = 1
	cam.pos[0] = 0.5; cam.pos[1] = 0.5; cam.pos[2] = 3.0
	cam.target[0] = 0.5; cam.target[1] = 0.5; cam.target[2] = 0.0
	cam.yfov_rad = 0.785398; cam.aspect = 1.5; cam.znear = 0.05

	local scr: [128]u8
	local sd: glx.SceneDesc
	sd.meshes = &meshes[0]; sd.mesh_count = 2
	sd.lights = &lights[0]; sd.light_count = 2
	sd.camera = &cam
	sd.dst = out_buf; sd.dst_cap = out_cap
	sd.scratch = &scr[0]; sd.scratch_cap = 128

	local bnd: u64 = glx.encode_bound(&sd)
	if bnd == 0 or bnd > out_cap then return -10 end
	local n: i64 = glx.encode(&sd)
	if n <= 28 then return -11 end
	// Verify GLB header magic, version, exact total length, JSON & BIN chunk alignment
	if _rd_u32(out_buf, 0) ~= 0x46546C67 then return -12 end
	if _rd_u32(out_buf, 4) ~= 2 then return -13 end
	if _rd_u32(out_buf, 8) ~= (n as u32) then return -14 end
	local jlen: u64 = _rd_u32(out_buf, 12) as u64
	if (jlen & 3) ~= 0 or _rd_u32(out_buf, 16) ~= 0x4E4F534A then return -15 end
	if _rd_u32(out_buf, 20 + jlen + 4) ~= 0x004E4942 then return -16 end

	// Undersized dst_cap must return ERR_BUFFER
	sd.dst_cap = 100
	if glx.encode(&sd) ~= glx.ERR_BUFFER then return -17 end
	return n
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_glx.hydro" -o "$TMP/test_glx.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as mem
import "std/parse.hydro" as prs
import "std/json.hydro" as js
import "std/math/math3d.hydro" as m3d
import "std/scene/material.hydro" as mat
import "std/scene/gltf.hydro" as gltf
import "std/scene/gltf_export.hydro" as glx
import "$TMP/test_glx.asm" as tv

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		addr @a0, g_glb
		movi @a1, 16384
		invoke tv.make_test_glb
		if r0 <=s 0 then
			a0 = 1
		else
			// Parse our exported GLB right back via std/scene/gltf.hydro!
			a1 := r0
			addr @a0, g_glb
			addr @a2, g_asset
			invoke gltf.parse_glb
			if r0 == 0 then
				a0 = 2
			else
				// Verify 2 meshes parsed cleanly
				addr @t0, g_asset
				t0 = mem32[t0 + gltf.GltfAsset.num_meshes]
				if t0 ~= 2 then
					a0 = 3
				else
					a0 = 0
				end
			end
		end
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit mem.text
emit prs.text
emit prs.text_fp
emit js.text
emit js.text_fp
emit m3d.text
emit mat.text
emit gltf.text
emit glx.text
emit tv.text

emit glx.rodata
emit tv.rodata

align 4096
text_end:
region bss, address=text_end
g_glb:   reserve u8[16384], align=16
g_asset: reserve gltf.GltfAsset, align=16
mem_end:
end
EOF

"$KY" build --target sysv_x64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_x64"
"$KY" build --target aapcs64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_a64"
chmod +x "$TMP/t_x64" "$TMP/t_a64"
run_x64 "$TMP/t_x64"
run_a64 "$TMP/t_a64"
echo "PASS: test_std_scene_gltf_rt (gltf_export -> std/scene/gltf round-trip on sysv_x64 & aapcs64)"
