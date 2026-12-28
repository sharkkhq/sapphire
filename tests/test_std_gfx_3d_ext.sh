#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_gfx_3d_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== std/math/math3d & std/scene/gltf 3D Math Extensions & Skins/Animations/Textures (#145) ==="

# 1. Zero-byte-on-import check (sysv_x64 + aapcs64)
echo "[1/5] Zero bytes on import..."
cat > "$TMP/zero_import.asm" << 'EOF'
import "std/math/math3d.hydro" as m3d
import "std/scene/gltf.hydro" as gltf
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_import.asm" -o "$TMP/zero_${tgt}.bin"
	sz="$(wc -c < "$TMP/zero_${tgt}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import emitted $sz bytes on $tgt"
		exit 1
	fi
done
echo "    OK: 0 bytes on import (sysv_x64, aapcs64)"

# 2. Contract & pin-safety verification across all 6 ABI targets
echo "[2/5] Contract & pin-safety verification (6 ABIs)..."
cat > "$TMP/check_ext.asm" << 'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "std/math/math3d.hydro" as m3d
import "std/scene/gltf.hydro" as gltf
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit m3d.text_ext
emit gltf.text_ext
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --pin-safe "$TMP/check_ext.asm" > "$TMP/contracts.txt"
PROVEN_TARGETS="$(grep -cE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$' "$TMP/contracts.txt")"
if [ "$PROVEN_TARGETS" -ne 6 ]; then
	cat "$TMP/contracts.txt"
	echo "FAIL: expected 6/6 ABI targets proven with 0 findings, got $PROVEN_TARGETS"
	exit 1
fi
echo "    OK: 6/6 ABI targets (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64) 0 violated, 0 unproven, 0 findings"

# 3. Hydro FFI check
echo "[3/5] Hydro check (math3d.asm + gltf.asm)..."
cat > "$TMP/check_hydro.hydro" << 'EOF'
import "std/math/math3d.hydro" as m3d
import "std/scene/gltf.hydro" as gltf

function main(): i64
	return 0
end
EOF
h_out="$("$HYDRO" check "$TMP/check_hydro.hydro")"
if [ "$h_out" != "ok" ]; then
	echo "FAIL: hydro check returned: $h_out"
	exit 1
fi
echo "    OK: ./hydro check -> ok"

# 4. Generate rigged glTF 2.0 fixture (40 nodes > 32, TANGENT/JOINTS_0/WEIGHTS_0, skins, animations, textures/images/samplers)
echo "[4/5] Generating dual-arch runtime test (math3d text_ext + rigged 40-node glTF)..."
python3 - "$TMP" << 'PY'
import json, struct, math, os, sys

tmp = sys.argv[1]

# Build binary buffer for animation keyframes:
# View 0 (offset 0, len 8):    times [0.0, 1.0] (2 floats)
# View 1 (offset 8, len 24):   LINEAR translation [[1,2,3], [5,6,7]] (2 vec3)
# View 2 (offset 32, len 32):  LINEAR rotation [[0,0,0,1], [0,0,-sin45,-cos45]] (negated hemisphere! -> shortest path!)
# View 3 (offset 64, len 24):  STEP scale [[2,3,4], [9,9,9]] (2 vec3)
# View 4 (offset 88, len 72):  CUBICSPLINE translation (2 keyframes * 3 vec3 = 6 vec3 = 18 floats):
#   k0: in=[0,0,0], v=[0,0,0], out=[0,4,0]
#   k1: in=[0,4,0], v=[2,0,0], out=[0,0,0]
# At t=0.5, s=0.5, dt=1.0:
#   h00 = 0.5, h10 = 0.125, h01 = 0.5, h11 = -0.125
#   x = 0.5*0 + 0.125*0 + 0.5*2 + (-0.125)*0 = 1.0
#   y = 0.5*0 + 0.125*4 + 0.5*0 + (-0.125)*4 = 0.0
# Let's make out_k0=[0,4,0], in_k1=[0,-4,0] so y = 0.125*4 + (-0.125)*(-4) = 1.0!
s45 = math.sin(math.pi / 4.0)
c45 = math.cos(math.pi / 4.0)

bin_data = bytearray()
bin_data += struct.pack("<2f", 0.0, 1.0)                                    # 0..8
bin_data += struct.pack("<6f", 1.0, 2.0, 3.0, 5.0, 6.0, 7.0)               # 8..32
bin_data += struct.pack("<8f", 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, -s45, -c45)   # 32..64
bin_data += struct.pack("<6f", 2.0, 3.0, 4.0, 9.0, 9.0, 9.0)               # 64..88
bin_data += struct.pack(
    "<18f",
    0.0, 0.0, 0.0,  0.0, 0.0, 0.0,  0.0, 4.0, 0.0,
    0.0, -4.0, 0.0, 2.0, 0.0, 0.0,  0.0, 0.0, 0.0,
)  # 88..160
assert len(bin_data) == 160

# Build 40 nodes: chain 0 -> 1 -> ... -> 39
nodes = []
for i in range(40):
    n = {}
    if i == 0:
        n["mesh"] = 0
        n["skin"] = 0
    if i < 39:
        n["children"] = [i + 1]
    if i == 39:
        n["translation"] = [10.0, 20.0, 30.0]
    nodes.append(n)

doc = {
    "asset": {"version": "2.0"},
    "bufferViews": [
        {"buffer": 0, "byteOffset": 0,  "byteLength": 8},
        {"buffer": 0, "byteOffset": 8,  "byteLength": 24},
        {"buffer": 0, "byteOffset": 32, "byteLength": 32},
        {"buffer": 0, "byteOffset": 64, "byteLength": 24},
        {"buffer": 0, "byteOffset": 88, "byteLength": 72},
    ],
    "accessors": [
        {"bufferView": 0, "componentType": 5126, "count": 2, "type": "SCALAR"},
        {"bufferView": 1, "componentType": 5126, "count": 2, "type": "VEC3"},
        {"bufferView": 2, "componentType": 5126, "count": 2, "type": "VEC4"},
        {"bufferView": 3, "componentType": 5126, "count": 2, "type": "VEC3"},
        {"bufferView": 4, "componentType": 5126, "count": 6, "type": "VEC3"},
    ],
    "meshes": [
        {
            "primitives": [
                {
                    "attributes": {
                        "POSITION": 1,
                        "TANGENT": 2,
                        "JOINTS_0": 2,
                        "WEIGHTS_0": 2,
                    },
                    "mode": 4,
                }
            ]
        }
    ],
    "nodes": nodes,
    "skins": [
        {
            "inverseBindMatrices": 4,
            "skeleton": 0,
            "joints": [0, 1, 2, 39],
        }
    ],
    "animations": [
        {
            "samplers": [
                {"input": 0, "output": 1, "interpolation": "LINEAR"},
                {"input": 0, "output": 2, "interpolation": "LINEAR"},
                {"input": 0, "output": 3, "interpolation": "STEP"},
                {"input": 0, "output": 4, "interpolation": "CUBICSPLINE"},
            ],
            "channels": [
                {"sampler": 0, "target": {"node": 1, "path": "translation"}},
                {"sampler": 1, "target": {"node": 2, "path": "rotation"}},
                {"sampler": 2, "target": {"node": 3, "path": "scale"}},
                {"sampler": 3, "target": {"node": 39, "path": "translation"}},
            ],
        }
    ],
    "samplers": [
        {"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 10497}
    ],
    "images": [
        {"uri": "albedo.png", "mimeType": "image/png"}
    ],
    "textures": [
        {"sampler": 0, "source": 0}
    ],
}

json_bytes = json.dumps(doc, separators=(",", ":")).encode("utf-8")

def emit_bytes(name, data):
    lines = [f"{name}:"]
    for off in range(0, len(data), 16):
        chunk = ", ".join(str(b) for b in data[off:off+16])
        lines.append(f"\tbyte {chunk}")
    return "\n".join(lines)

with open(os.path.join(tmp, "json_len.txt"), "w") as f:
    f.write(str(len(json_bytes)))
with open(os.path.join(tmp, "bin_len.txt"), "w") as f:
    f.write(str(len(bin_data)))

with open(os.path.join(tmp, "fixture_data.inc"), "w") as f:
    f.write(emit_bytes("gltf_json", json_bytes) + "\n\n")
    f.write(emit_bytes("gltf_bin", bytes(bin_data)) + "\n")
PY

JSON_LEN="$(cat "$TMP/json_len.txt")"
BIN_LEN="$(cat "$TMP/bin_len.txt")"

cat > "$TMP/test_3d_ext.asm" << EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "std/math/math3d.hydro" as m3d
import "std/scene/gltf.hydro" as gltf

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)
GLTF_JSON_LEN = $JSON_LEN
GLTF_BIN_LEN = $BIN_LEN

// Output struct written to stdout (all u32 / f32 fields, total 256 bytes = 64 u32s)
// [0..15]  ortho Mat4 (16 f32)
// [16..31] inv_ortho * ortho Mat4 (16 f32)
// [32]     frustum_test_aabb inside (1)
// [33]     frustum_test_aabb outside X (0)
// [34]     frustum_test_aabb outside near (0)
// [35]     frustum_test_sphere inside (1)
// [36]     frustum_test_sphere outside (0)
// [37..39] ray.origin (3 f32)
// [40..42] ray.dir (3 f32)
// [43]     ray_hit_aabb hit (1), [44] hit_t (f32), [45] ray_hit_aabb miss (0)
// [46]     ray_hit_triangle hit (1), [47] hit_t (f32), [48] ray_hit_triangle miss (0)
// [49..52] quat_normalize(0,0,3,4) (4 f32)
// [53..55] quat_rotate_vec3 (3 f32)
// [56..63] dual_quat_blend result (8 f32)
// [64]     parse_ext ok (1)
// [65]     num_nodes (40)
// [66]     nodes[39].parent (38)
// [67]     prim0.attr_tangent (2)
// [68]     prim0.attr_joints0 (2)
// [69]     prim0.attr_weights0 (2)
// [70]     num_skins (1), [71] skin0.joint_count (4), [72] skin_joints[3] (39)
// [73]     num_animations (1), [74] anim0.channel_count (4), [75] anim0.sampler_count (4)
// [76]     num_textures (1), [77] num_images (1), [78] num_samplers (1)
// [79]     img0.uri_len (10), [80] sampler0.mag_filter (9729), [81] sampler0.wrap_s (33071)
// [82]     sample_animation ok (1)
// [83..85] node[1].tx..tz (LINEAR trans: 3,4,5)
// [86..89] node[2].rx..rw (LINEAR rot: 0,0,sin22.5,cos22.5)
// [90..92] node[3].sx..sz (STEP scale: 2,3,4)
// [93..95] node[39].tx..tz (CUBICSPLINE trans: 1,1,0)
// [96..99] quat_slerp (4 f32)
// [100..115] degenerate mat4_ortho (left==right) -> identity (16 f32)
// [116..119] quat_normalize(0,0,0,0) -> (0,0,0,1) (4 f32)
// [120..127] dual_quat_blend(count=0) -> (0,0,0,1),(0,0,0,0) (8 f32)
// [128]     parse_ext(nodes_cap=4 on 40-node JSON) -> 0
// [129]     canary past slot 4 -> 0xdeadbeef (untouched)
// [130]     sample_animation(bin_len=4 truncated) -> 0
// [131]     sample_animation(t=-1.0) -> 1, [132..134] node[1].tx..tz (1,2,3)
// [135]     sample_animation(t=99.0) -> 1, [136..138] node[1].tx..tz (5,6,7)
OUT_BYTES = 560
NODE39_OFF = 39 * gltf.GltfNode.SIZE

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let pout @ abi.s0, tmp @ abi.s1

		addr.near @pout, out_buf

		// 1. mat4_ortho
		addr.near @a0, mat_ortho
		addr.near @a1, ortho_params
		invoke m3d.mat4_ortho

		// Copy ortho to out[0..15]
		tmp = 0
		addr.near @a1, mat_ortho
		while tmp <u 64 do
			a0 = mem32[a1 + tmp]
			mem32[pout + tmp] = a0
			tmp += 4
		end

		// 2. mat4_inverse(inv_ortho, mat_ortho) + mat4_mul(mat_prod, inv_ortho, mat_ortho)
		addr.near @a0, mat_inv
		addr.near @a1, mat_ortho
		invoke m3d.mat4_inverse

		addr.near @a0, mat_prod
		addr.near @a1, mat_inv
		addr.near @a2, mat_ortho
		invoke m3d.mat4_mul

		tmp = 0
		addr.near @a1, mat_prod
		while tmp <u 64 do
			a0 = mem32[a1 + tmp]
			a2 := tmp
			a2 += 64
			mem32[pout + a2] = a0
			tmp += 4
		end

		// 3. Frustum from ortho + AABB & Sphere tests
		addr.near @a0, frustum_buf
		addr.near @a1, mat_ortho
		invoke m3d.frustum_from_mat4

		addr.near @a0, frustum_buf
		addr.near @a1, aabb_in_min
		addr.near @a2, aabb_in_max
		invoke m3d.frustum_test_aabb
		mem32[pout + 128] = r0

		addr.near @a0, frustum_buf
		addr.near @a1, aabb_outx_min
		addr.near @a2, aabb_outx_max
		invoke m3d.frustum_test_aabb
		mem32[pout + 132] = r0

		addr.near @a0, frustum_buf
		addr.near @a1, aabb_outn_min
		addr.near @a2, aabb_outn_max
		invoke m3d.frustum_test_aabb
		mem32[pout + 136] = r0

		addr.near @a0, frustum_buf
		addr.near @a1, sph_in_c
		a2 = 0x3f00
		a2 <<= 16 // 0.5f
		invoke m3d.frustum_test_sphere
		mem32[pout + 140] = r0

		addr.near @a0, frustum_buf
		addr.near @a1, sph_out_c
		a2 = 0x3f80
		a2 <<= 16 // 1.0f
		invoke m3d.frustum_test_sphere
		mem32[pout + 144] = r0

		// 4. ray_from_ndc(ray, inv_ortho, 0.0, 0.0)
		addr.near @a0, ray_buf
		addr.near @a1, mat_inv
		a2 = 0
		a3 = 0
		invoke m3d.ray_from_ndc

		addr.near @a1, ray_buf
		a0 = mem32[a1 + 0]
		mem32[pout + 148] = a0
		a0 = mem32[a1 + 4]
		mem32[pout + 152] = a0
		a0 = mem32[a1 + 8]
		mem32[pout + 156] = a0
		a0 = mem32[a1 + 16]
		mem32[pout + 160] = a0
		a0 = mem32[a1 + 20]
		mem32[pout + 164] = a0
		a0 = mem32[a1 + 24]
		mem32[pout + 168] = a0

		// 5. ray_hit_aabb (hit & miss)
		addr.near @a0, ray_buf
		addr.near @a1, aabb_in_min
		addr.near @a2, aabb_in_max
		a3 := pout
		a3 += 176
		invoke m3d.ray_hit_aabb
		mem32[pout + 172] = r0

		addr.near @a0, ray_buf
		addr.near @a1, aabb_outx_min
		addr.near @a2, aabb_outx_max
		a3 = 0
		invoke m3d.ray_hit_aabb
		mem32[pout + 180] = r0

		// 6. ray_hit_triangle (hit & miss)
		addr.near @a0, ray_buf
		addr.near @a1, tri_hit
		a2 := pout
		a2 += 188
		invoke m3d.ray_hit_triangle
		mem32[pout + 184] = r0

		addr.near @a0, ray_buf
		addr.near @a1, tri_miss
		a2 = 0
		invoke m3d.ray_hit_triangle
		mem32[pout + 192] = r0

		// 7. quat_normalize & quat_rotate_vec3
		a0 := pout
		a0 += 196
		addr.near @a1, q_unnorm
		invoke m3d.quat_normalize

		a0 := pout
		a0 += 212
		addr.near @a1, q_rot90z
		addr.near @a2, vec_x
		invoke m3d.quat_rotate_vec3

		// 8. dual_quat_from_rt + dual_quat_blend (with negated hemisphere on dq[1])
		addr.near @a0, dqs_buf
		addr.near @a1, q_ident
		addr.near @a2, t_zero
		invoke m3d.dual_quat_from_rt

		addr.near @a0, dqs_buf
		a0 += 32
		addr.near @a1, q_rot90z_neg
		addr.near @a2, t_two_x
		invoke m3d.dual_quat_from_rt

		a0 := pout
		a0 += 224
		addr.near @a1, dqs_buf
		addr.near @a2, dq_weights
		a3 = 2
		invoke m3d.dual_quat_blend

		// 9. quat_slerp(out[96..99], q_ident, q_rot90z, 0.5)
		a0 := pout
		a0 += 384
		addr.near @a1, q_ident
		addr.near @a2, q_rot90z
		if_arch x86_64
			mov eax, 0x3f000000
			movd xmm0, eax
		elseif_arch aarch64
			movz w3, 0x3f00, lsl 16
			fmov s0, w3
		end
		invoke m3d.quat_slerp

		// 10. glTF parse_ext (40 nodes > 32, TANGENT/JOINTS_0/WEIGHTS_0, skins, anims, textures/images/samplers)
		addr.near @a3, parse_bufs
		addr.near @a0, buf_views
		mem64[a3 + gltf.GltfParseBuffers.views_ptr] = a0
		a0 = 16
		mem32[a3 + gltf.GltfParseBuffers.views_cap] = a0
		a0 = 16
		mem32[a3 + gltf.GltfParseBuffers.accessors_cap] = a0
		addr.near @a0, buf_accessors
		mem64[a3 + gltf.GltfParseBuffers.accessors_ptr] = a0
		addr.near @a0, buf_meshes
		mem64[a3 + gltf.GltfParseBuffers.meshes_ptr] = a0
		a0 = 8
		mem32[a3 + gltf.GltfParseBuffers.meshes_cap] = a0
		a0 = 8
		mem32[a3 + gltf.GltfParseBuffers.prims_cap] = a0
		addr.near @a0, buf_prims
		mem64[a3 + gltf.GltfParseBuffers.prims_ptr] = a0
		addr.near @a0, buf_nodes
		mem64[a3 + gltf.GltfParseBuffers.nodes_ptr] = a0
		a0 = 64
		mem32[a3 + gltf.GltfParseBuffers.nodes_cap] = a0
		a0 = 4
		mem32[a3 + gltf.GltfParseBuffers.skins_cap] = a0
		addr.near @a0, buf_skins
		mem64[a3 + gltf.GltfParseBuffers.skins_ptr] = a0
		addr.near @a0, buf_skin_joints
		mem64[a3 + gltf.GltfParseBuffers.skin_joints_ptr] = a0
		a0 = 16
		mem32[a3 + gltf.GltfParseBuffers.skin_joints_cap] = a0
		a0 = 4
		mem32[a3 + gltf.GltfParseBuffers.anims_cap] = a0
		addr.near @a0, buf_anims
		mem64[a3 + gltf.GltfParseBuffers.anims_ptr] = a0
		addr.near @a0, buf_anim_channels
		mem64[a3 + gltf.GltfParseBuffers.anim_channels_ptr] = a0
		a0 = 16
		mem32[a3 + gltf.GltfParseBuffers.anim_channels_cap] = a0
		a0 = 16
		mem32[a3 + gltf.GltfParseBuffers.anim_samplers_cap] = a0
		addr.near @a0, buf_anim_samplers
		mem64[a3 + gltf.GltfParseBuffers.anim_samplers_ptr] = a0
		addr.near @a0, buf_textures
		mem64[a3 + gltf.GltfParseBuffers.textures_ptr] = a0
		a0 = 8
		mem32[a3 + gltf.GltfParseBuffers.textures_cap] = a0
		a0 = 8
		mem32[a3 + gltf.GltfParseBuffers.images_cap] = a0
		addr.near @a0, buf_images
		mem64[a3 + gltf.GltfParseBuffers.images_ptr] = a0
		addr.near @a0, buf_samplers
		mem64[a3 + gltf.GltfParseBuffers.samplers_ptr] = a0
		a0 = 8
		mem32[a3 + gltf.GltfParseBuffers.samplers_cap] = a0

		addr.near @a0, gltf_json
		a1 = GLTF_JSON_LEN
		addr.near @a2, ext_asset
		addr.near @a3, parse_bufs
		invoke gltf.parse_ext
		mem32[pout + 256] = r0

		addr.near @a1, ext_asset
		a0 = mem32[a1 + gltf.GltfExtAsset.num_nodes]
		mem32[pout + 260] = a0
		addr.near @a2, buf_nodes
		a0 = NODE39_OFF
		a2 += a0
		a0 = mem32[a2 + gltf.GltfNode.parent]
		mem32[pout + 264] = a0

		addr.near @a2, buf_prims
		a0 = mem32[a2 + gltf.GltfExtPrim.attr_tangent]
		mem32[pout + 268] = a0
		a0 = mem32[a2 + gltf.GltfExtPrim.attr_joints0]
		mem32[pout + 272] = a0
		a0 = mem32[a2 + gltf.GltfExtPrim.attr_weights0]
		mem32[pout + 276] = a0

		a0 = mem32[a1 + gltf.GltfExtAsset.num_skins]
		mem32[pout + 280] = a0
		addr.near @a2, buf_skins
		a0 = mem32[a2 + gltf.GltfSkin.joint_count]
		mem32[pout + 284] = a0
		addr.near @a2, buf_skin_joints
		a0 = mem32[a2 + 12]
		mem32[pout + 288] = a0

		a0 = mem32[a1 + gltf.GltfExtAsset.num_animations]
		mem32[pout + 292] = a0
		addr.near @a2, buf_anims
		a0 = mem32[a2 + gltf.GltfAnimation.channel_count]
		mem32[pout + 296] = a0
		a0 = mem32[a2 + gltf.GltfAnimation.sampler_count]
		mem32[pout + 300] = a0

		a0 = mem32[a1 + gltf.GltfExtAsset.num_textures]
		mem32[pout + 304] = a0
		a0 = mem32[a1 + gltf.GltfExtAsset.num_images]
		mem32[pout + 308] = a0
		a0 = mem32[a1 + gltf.GltfExtAsset.num_samplers]
		mem32[pout + 312] = a0

		addr.near @a2, buf_images
		a0 = mem32[a2 + gltf.GltfImage.uri_len]
		mem32[pout + 316] = a0
		addr.near @a2, buf_samplers
		a0 = mem32[a2 + gltf.GltfSampler.mag_filter]
		mem32[pout + 320] = a0
		a0 = mem32[a2 + gltf.GltfSampler.wrap_s]
		mem32[pout + 324] = a0

		// 11. glTF sample_animation at t = 0.5
		addr.near @a3, anim_eval
		addr.near @a0, ext_asset
		mem64[a3 + gltf.GltfAnimEval.asset] = a0
		addr.near @a0, buf_nodes
		mem64[a3 + gltf.GltfAnimEval.out_trs] = a0
		a0 = 40
		mem32[a3 + gltf.GltfAnimEval.node_count] = a0
		a0 = 0x3f00
		a0 <<= 16 // 0.5f
		mem32[a3 + gltf.GltfAnimEval.time_bits] = a0

		addr.near @a0, buf_anims
		addr.near @a1, gltf_bin
		a2 = GLTF_BIN_LEN
		addr.near @a3, anim_eval
		invoke gltf.sample_animation
		mem32[pout + 328] = r0

		// Node 1 translation (LINEAR)
		addr.near @a2, buf_nodes
		a2 += gltf.GltfNode.SIZE
		a0 = mem32[a2 + gltf.GltfNode.tx]
		mem32[pout + 332] = a0
		a0 = mem32[a2 + gltf.GltfNode.ty]
		mem32[pout + 336] = a0
		a0 = mem32[a2 + gltf.GltfNode.tz]
		mem32[pout + 340] = a0

		// Node 2 rotation (LINEAR shortest-path)
		addr.near @a2, buf_nodes
		a2 += 256
		a0 = mem32[a2 + gltf.GltfNode.rx]
		mem32[pout + 344] = a0
		a0 = mem32[a2 + gltf.GltfNode.ry]
		mem32[pout + 348] = a0
		a0 = mem32[a2 + gltf.GltfNode.rz]
		mem32[pout + 352] = a0
		a0 = mem32[a2 + gltf.GltfNode.rw]
		mem32[pout + 356] = a0

		// Node 3 scale (STEP)
		addr.near @a2, buf_nodes
		a2 += 384
		a0 = mem32[a2 + gltf.GltfNode.sx]
		mem32[pout + 360] = a0
		a0 = mem32[a2 + gltf.GltfNode.sy]
		mem32[pout + 364] = a0
		a0 = mem32[a2 + gltf.GltfNode.sz]
		mem32[pout + 368] = a0

		// Node 39 translation (CUBICSPLINE)
		addr.near @a2, buf_nodes
		a0 = NODE39_OFF
		a2 += a0
		a0 = mem32[a2 + gltf.GltfNode.tx]
		mem32[pout + 372] = a0
		a0 = mem32[a2 + gltf.GltfNode.ty]
		mem32[pout + 376] = a0
		a0 = mem32[a2 + gltf.GltfNode.tz]
		mem32[pout + 380] = a0

		// 12. Negative & degenerate regression tests
		// 12a. mat4_ortho with left == right -> clean identity
		a0 := pout
		a0 += 400
		addr.near @a1, ortho_degen
		invoke m3d.mat4_ortho

		// 12b. quat_normalize(0, 0, 0, 0) -> (0, 0, 0, 1)
		a0 := pout
		a0 += 464
		addr.near @a1, q_zero
		invoke m3d.quat_normalize

		// 12c. dual_quat_blend(count == 0) -> identity DualQuat
		a0 := pout
		a0 += 480
		addr.near @a1, dqs_buf
		addr.near @a2, dq_weights
		a3 = 0
		invoke m3d.dual_quat_blend

		// 12d. gltf.sample_animation with truncated bin_len = 4 -> 0
		addr.near @a0, buf_anims
		addr.near @a1, gltf_bin
		a2 = 4
		addr.near @a3, anim_eval
		invoke gltf.sample_animation
		mem32[pout + 520] = r0

		// 12e. gltf.sample_animation clamping at t = -1.0 -> start keyframe (1,2,3)
		addr.near @a3, anim_eval
		a0 = 0xbf80
		a0 <<= 16 // -1.0f
		mem32[a3 + gltf.GltfAnimEval.time_bits] = a0
		addr.near @a0, buf_anims
		addr.near @a1, gltf_bin
		a2 = GLTF_BIN_LEN
		invoke gltf.sample_animation
		mem32[pout + 524] = r0
		addr.near @a2, buf_nodes
		a2 += gltf.GltfNode.SIZE
		a0 = mem32[a2 + gltf.GltfNode.tx]
		mem32[pout + 528] = a0
		a0 = mem32[a2 + gltf.GltfNode.ty]
		mem32[pout + 532] = a0
		a0 = mem32[a2 + gltf.GltfNode.tz]
		mem32[pout + 536] = a0

		// 12f. gltf.sample_animation clamping at t = 99.0 -> end keyframe (5,6,7)
		addr.near @a3, anim_eval
		a0 = 0x42c6
		a0 <<= 16 // 99.0f
		mem32[a3 + gltf.GltfAnimEval.time_bits] = a0
		addr.near @a0, buf_anims
		addr.near @a1, gltf_bin
		a2 = GLTF_BIN_LEN
		invoke gltf.sample_animation
		mem32[pout + 540] = r0
		addr.near @a2, buf_nodes
		a2 += gltf.GltfNode.SIZE
		a0 = mem32[a2 + gltf.GltfNode.tx]
		mem32[pout + 544] = a0
		a0 = mem32[a2 + gltf.GltfNode.ty]
		mem32[pout + 548] = a0
		a0 = mem32[a2 + gltf.GltfNode.tz]
		mem32[pout + 552] = a0

		// 12g. gltf.parse_ext with nodes_cap = 4 on 40-node JSON -> fails cleanly without overwriting canary at slot 4
		addr.near @a3, parse_bufs
		addr.near @a0, small_nodes
		mem64[a3 + gltf.GltfParseBuffers.nodes_ptr] = a0
		a0 = 4
		mem32[a3 + gltf.GltfParseBuffers.nodes_cap] = a0
		// Write canary 0xdeadbeef at small_nodes + 4 * 128 (= 512)
		addr.near @a2, small_nodes
		a0 = 0xdead
		a0 <<= 16
		a1 = 0xbeef
		a0 |= a1
		mem32[a2 + 512] = a0

		addr.near @a0, gltf_json
		a1 = GLTF_JSON_LEN
		addr.near @a2, ext_asset
		addr.near @a3, parse_bufs
		invoke gltf.parse_ext
		mem32[pout + 512] = r0
		addr.near @a2, small_nodes
		a0 = mem32[a2 + 512]
		mem32[pout + 516] = a0

		// Write OUT_BYTES to stdout & exit(0)
		a0 = 1
		a1 := pout
		a2 = OUT_BYTES
		sys_trap sys.SYS_WRITE

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit m3d.text
emit m3d.text_ext
emit gltf.text_ext

align 16
ortho_params:
	f32 -2.0, 4.0, -3.0, 5.0, 1.0, 11.0
ortho_degen:
	f32 2.0, 2.0, -3.0, 5.0, 1.0, 11.0
q_zero:
	f32 0.0, 0.0, 0.0, 0.0
aabb_in_min:
	f32 -1.0, -1.0, -6.0
aabb_in_max:
	f32 2.0, 2.0, -4.0
aabb_outx_min:
	f32 5.0, 0.0, -6.0
aabb_outx_max:
	f32 6.0, 1.0, -4.0
aabb_outn_min:
	f32 0.0, 0.0, 1.0
aabb_outn_max:
	f32 1.0, 1.0, 2.0
sph_in_c:
	f32 0.0, 0.0, -5.0
sph_out_c:
	f32 0.0, 0.0, -15.0
tri_hit:
	f32 0.0, 0.0, -5.0
	f32 3.0, 0.0, -5.0
	f32 0.0, 3.0, -5.0
tri_miss:
	f32 5.0, 5.0, -5.0
	f32 6.0, 5.0, -5.0
	f32 5.0, 6.0, -5.0
q_unnorm:
	f32 0.0, 0.0, 3.0, 4.0
q_ident:
	f32 0.0, 0.0, 0.0, 1.0
q_rot90z:
	f32 0.0, 0.0, 0.70710678, 0.70710678
q_rot90z_neg:
	f32 0.0, 0.0, -0.70710678, -0.70710678
vec_x:
	f32 1.0, 0.0, 0.0
t_zero:
	f32 0.0, 0.0, 0.0
t_two_x:
	f32 2.0, 0.0, 0.0
dq_weights:
	f32 0.5, 0.5

$(cat "$TMP/fixture_data.inc")

align 4096
_text_end:

region bss, nobits, align=16
out_buf:           reserve u8[560]
small_nodes:       reserve u8[640]
mat_ortho:         reserve u8[64]
mat_inv:           reserve u8[64]
mat_prod:          reserve u8[64]
frustum_buf:       reserve u8[96]
ray_buf:           reserve u8[32]
dqs_buf:           reserve u8[64]
parse_bufs:        reserve u8[160]
ext_asset:         reserve u8[160]
anim_eval:         reserve u8[24]
buf_views:         reserve u8[256]
buf_accessors:     reserve u8[384]
buf_meshes:        reserve u8[64]
buf_prims:         reserve u8[384]
buf_nodes:         reserve u8[8192]
buf_skins:         reserve u8[64]
buf_skin_joints:   reserve u8[64]
buf_anims:         reserve u8[64]
buf_anim_channels: reserve u8[256]
buf_anim_samplers: reserve u8[256]
buf_textures:      reserve u8[64]
buf_images:        reserve u8[192]
buf_samplers:      reserve u8[128]
end
emit bss
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_3d_ext.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$TMP/test_x64" > "$TMP/out_x64.bin"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_3d_ext.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	if [ -n "$A64_QEMU" ]; then
		"$A64_QEMU" "$TMP/test_a64" > "$TMP/out_a64.bin"
	else
		"$TMP/test_a64" > "$TMP/out_a64.bin"
	fi
fi

# 5. Validate numerical precision & dual-arch parity
echo "[5/5] Verifying precision & dual-arch parity..."
python3 - "$TMP/out_x64.bin" "$TMP/out_a64.bin" "$A64_CAN_RUN" << 'PY'
import struct, math, sys

def verify(path, label):
    data = open(path, "rb").read()
    assert len(data) == 560, f"{label}: expected 560 bytes, got {len(data)}"
    u = struct.unpack("<140I", data)
    f = struct.unpack("<140f", data)

    def near(a, b, tol=1e-5, msg=""):
        assert abs(a - b) <= tol, f"{label} {msg}: got {a}, expected {b} (diff={abs(a-b):.2e})"

    # 1. mat4_ortho(-2, 4, -3, 5, 1, 11)
    # col0=[2/6,0,0,0], col1=[0,2/8,0,0], col2=[0,0,-1/10,0], col3=[-2/6,-2/8,-1/10,1]
    near(f[0],  2.0/6.0, msg="ortho[0]")
    near(f[5],  2.0/8.0, msg="ortho[5]")
    near(f[10], -0.1,    msg="ortho[10]")
    near(f[12], -2.0/6.0, msg="ortho[12]")
    near(f[13], -2.0/8.0, msg="ortho[13]")
    near(f[14], -0.1,    msg="ortho[14]")
    near(f[15], 1.0,     msg="ortho[15]")

    # 2. inv_ortho * ortho == I
    for c in range(4):
        for r in range(4):
            near(f[16 + c*4 + r], 1.0 if c == r else 0.0, tol=1e-5, msg=f"inv*ortho[{c},{r}]")

    # 3. Frustum culling
    assert u[32] == 1, f"{label}: frustum_test_aabb inside failed"
    assert u[33] == 0, f"{label}: frustum_test_aabb outside X failed"
    assert u[34] == 0, f"{label}: frustum_test_aabb outside near failed"
    assert u[35] == 1, f"{label}: frustum_test_sphere inside failed"
    assert u[36] == 0, f"{label}: frustum_test_sphere outside failed"

    # 4. ray_from_ndc(0, 0) on ortho(-2..4, -3..5, 1..11): origin=(1,1,-1), dir=(0,0,-1)
    near(f[37], 1.0, msg="ray.ox")
    near(f[38], 1.0, msg="ray.oy")
    near(f[39], -1.0, msg="ray.oz")
    near(f[40], 0.0, msg="ray.dx")
    near(f[41], 0.0, msg="ray.dy")
    near(f[42], -1.0, msg="ray.dz")

    # 5. ray_hit_aabb: from (1,1,-1) along (0,0,-1) hits [-1,-1,-6]..[2,2,-4] at z=-4 -> t=3.0
    assert u[43] == 1, f"{label}: ray_hit_aabb hit failed"
    near(f[44], 3.0, msg="ray_hit_aabb t")
    assert u[45] == 0, f"{label}: ray_hit_aabb miss failed"

    # 6. ray_hit_triangle: hits z=-5 triangle -> t=4.0
    assert u[46] == 1, f"{label}: ray_hit_triangle hit failed"
    near(f[47], 4.0, msg="ray_hit_triangle t")
    assert u[48] == 0, f"{label}: ray_hit_triangle miss failed"

    # 7. quat_normalize(0,0,3,4) -> (0,0,0.6,0.8), quat_rotate_vec3((1,0,0), 90deg Z) -> (0,1,0)
    near(f[49], 0.0, msg="qn.x")
    near(f[50], 0.0, msg="qn.y")
    near(f[51], 0.6, msg="qn.z")
    near(f[52], 0.8, msg="qn.w")
    near(f[53], 0.0, msg="qrot.x")
    near(f[54], 1.0, msg="qrot.y")
    near(f[55], 0.0, msg="qrot.z")

    # 8. dual_quat_blend(identity, 90degZ+tx=2 [negated], 0.5/0.5):
    # real = (0, 0, sin22.5, cos22.5), |real| = 1, dot(real, dual) = 0
    s22 = math.sin(math.pi / 8.0)
    c22 = math.cos(math.pi / 8.0)
    near(f[56], 0.0, msg="dq.rx")
    near(f[57], 0.0, msg="dq.ry")
    near(f[58], s22, msg="dq.rz")
    near(f[59], c22, msg="dq.rw")
    dot_rd = f[56]*f[60] + f[57]*f[61] + f[58]*f[62] + f[59]*f[63]
    near(dot_rd, 0.0, tol=1e-5, msg="dot(dq.real, dq.dual)")

    # 9. quat_slerp(ident, 90degZ, 0.5) -> (0, 0, sin22.5, cos22.5)
    near(f[96], 0.0, msg="slerp.x")
    near(f[97], 0.0, msg="slerp.y")
    near(f[98], s22, tol=1e-4, msg="slerp.z")
    near(f[99], c22, tol=1e-4, msg="slerp.w")

    # 10. glTF parse_ext (40 nodes > 32, TANGENT/JOINTS_0/WEIGHTS_0, skins, anims, textures/images/samplers)
    assert u[64] == 1,  f"{label}: parse_ext failed"
    assert u[65] == 40, f"{label}: num_nodes={u[65]} != 40"
    assert u[66] == 38, f"{label}: nodes[39].parent={u[66]} != 38"
    assert u[67] == 2,  f"{label}: attr_tangent={u[67]} != 2"
    assert u[68] == 2,  f"{label}: attr_joints0={u[68]} != 2"
    assert u[69] == 2,  f"{label}: attr_weights0={u[69]} != 2"
    assert u[70] == 1,  f"{label}: num_skins={u[70]} != 1"
    assert u[71] == 4,  f"{label}: skin0.joint_count={u[71]} != 4"
    assert u[72] == 39, f"{label}: skin_joints[3]={u[72]} != 39"
    assert u[73] == 1,  f"{label}: num_animations={u[73]} != 1"
    assert u[74] == 4,  f"{label}: anim0.channel_count={u[74]} != 4"
    assert u[75] == 4,  f"{label}: anim0.sampler_count={u[75]} != 4"
    assert u[76] == 1,  f"{label}: num_textures={u[76]} != 1"
    assert u[77] == 1,  f"{label}: num_images={u[77]} != 1"
    assert u[78] == 1,  f"{label}: num_samplers={u[78]} != 1"
    assert u[79] == 10, f"{label}: img0.uri_len={u[79]} != 10"
    assert u[80] == 9729,  f"{label}: sampler0.mag_filter={u[80]} != 9729"
    assert u[81] == 33071, f"{label}: sampler0.wrap_s={u[81]} != 33071"

    # 11. glTF sample_animation at t=0.5
    assert u[82] == 1, f"{label}: sample_animation failed"
    near(f[83], 3.0, msg="anim LINEAR tx")
    near(f[84], 4.0, msg="anim LINEAR ty")
    near(f[85], 5.0, msg="anim LINEAR tz")
    near(f[86], 0.0, msg="anim LINEAR rx")
    near(f[87], 0.0, msg="anim LINEAR ry")
    near(f[88], s22, msg="anim LINEAR rz")
    near(f[89], c22, msg="anim LINEAR rw")
    near(f[90], 2.0, msg="anim STEP sx")
    near(f[91], 3.0, msg="anim STEP sy")
    near(f[92], 4.0, msg="anim STEP sz")
    near(f[93], 1.0, msg="anim CUBICSPLINE tx")
    near(f[94], 1.0, msg="anim CUBICSPLINE ty")
    near(f[95], 0.0, msg="anim CUBICSPLINE tz")

    # 12. Negative & degenerate regression checks
    # 12a. mat4_ortho(left==right) -> clean identity (zero Inf/NaN)
    for c in range(4):
        for r in range(4):
            val = f[100 + c*4 + r]
            assert math.isfinite(val), f"{label} degen ortho[{c},{r}] not finite: {val}"
            near(val, 1.0 if c == r else 0.0, msg=f"degen ortho[{c},{r}]")
    # 12b. quat_normalize(0,0,0,0) -> (0,0,0,1)
    near(f[116], 0.0, msg="qn_zero.x")
    near(f[117], 0.0, msg="qn_zero.y")
    near(f[118], 0.0, msg="qn_zero.z")
    near(f[119], 1.0, msg="qn_zero.w")
    # 12c. dual_quat_blend(count=0) -> identity DualQuat
    near(f[120], 0.0, msg="dq0.rx")
    near(f[121], 0.0, msg="dq0.ry")
    near(f[122], 0.0, msg="dq0.rz")
    near(f[123], 1.0, msg="dq0.rw")
    for k in range(124, 128):
        near(f[k], 0.0, msg=f"dq0.dual[{k-124}]")
    # 12d-g. glTF bounds & clamping
    assert u[128] == 0, f"{label}: parse_ext(nodes_cap=4) expected 0, got {u[128]}"
    assert u[129] == 0xdeadbeef, f"{label}: canary overwritten: 0x{u[129]:x}"
    assert u[130] == 0, f"{label}: sample_animation(bin_len=4) expected 0, got {u[130]}"
    assert u[131] == 1, f"{label}: sample_animation(t=-1.0) failed"
    near(f[132], 1.0, msg="clamp t=-1 tx")
    near(f[133], 2.0, msg="clamp t=-1 ty")
    near(f[134], 3.0, msg="clamp t=-1 tz")
    assert u[135] == 1, f"{label}: sample_animation(t=99.0) failed"
    near(f[136], 5.0, msg="clamp t=99 tx")
    near(f[137], 6.0, msg="clamp t=99 ty")
    near(f[138], 7.0, msg="clamp t=99 tz")
    return data

d_x64 = verify(sys.argv[1], "sysv_x64")
if int(sys.argv[3]) == 1:
    d_a64 = verify(sys.argv[2], "aapcs64")
    # Verify tight dual-arch parity (every u32/f32 field matches within 1e-5)
    fx = struct.unpack("<140f", d_x64)
    fa = struct.unpack("<140f", d_a64)
    ux = struct.unpack("<140I", d_x64)
    ua = struct.unpack("<140I", d_a64)
    int_indices = set(range(32, 37)) | {43, 45, 46, 48} | set(range(64, 83)) | {128, 129, 130, 131, 135, 139}
    for i in range(140):
        if i in int_indices:
            assert ux[i] == ua[i], f"parity int mismatch at [{i}]: x64={ux[i]} a64={ua[i]}"
        else:
            assert abs(fx[i] - fa[i]) <= 1e-5, f"parity float mismatch at [{i}]: x64={fx[i]} a64={fa[i]}"
    print("    OK: sysv_x64 + aapcs64 precision, negative/degenerate & dual-arch parity passed (140/140 fields verified)")
else:
    print("    OK: sysv_x64 precision & negative/degenerate checks passed (aapcs64 runner unavailable)")
PY

echo "=== PASS: test_std_gfx_3d_ext.sh ==="
