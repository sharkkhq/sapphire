#!/usr/bin/env bash
# tests/test_std_scene_3mf_bvh_usda_blend.sh — Dual-Arch (sysv_x64 + aapcs64) verification of
# std/scene/{threemf,bvh_anim,usda,blend} (Wave 3C Layer 1 codecs).
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_scene_3mf_bvh_usda_blend.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Checks ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/scene/threemf.hydro" as threemf
import "std/scene/bvh_anim.hydro" as bvh
import "std/scene/usda.hydro" as usda
import "std/scene/blend.hydro" as blend
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt"
		exit 1
	fi
done
for f in std/scene/threemf.hydro std/scene/bvh_anim.hydro std/scene/usda.hydro std/scene/blend.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall (must be Layer 1 freestanding)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding verified."

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
for f in std/scene/threemf.hydro std/scene/bvh_anim.hydro std/scene/usda.hydro std/scene/blend.hydro; do
	"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f"
done

echo "=== 3. Dual-Arch Round-Trip & Adversarial Tests (3MF / BVH / USDA / BLEND) ==="
cat > "$TMP/test_w3c.hydro" <<'EOF'
import "std/scene/threemf.hydro" as threemf
import "std/scene/bvh_anim.hydro" as bvh
import "std/scene/usda.hydro" as usda
import "std/scene/blend.hydro" as blend

region text

function _abs(x: f64): f64
	if x < 0.0 then return -x end
	return x
end

function _near(a: f64, b: f64, tol: f64): bool
	return _abs(a - b) <= tol
end

function _strlen(s: *const u8): u64
	local n: u64 = 0
	while s[n] ~= 0 do n += 1 end
	return n
end

function _contains(src: *const u8, len: u64, lit: *const u8): bool
	local llen: u64 = _strlen(lit)
	if len < llen then return false end
	local i: u64 = 0
	while i <= len - llen do
		local ok: bool = true
		local j: u64 = 0
		while j < llen do
			if src[i + j] ~= lit[j] then
				ok = false
				break
			end
			j += 1
		end
		if ok then return true end
		i += 1
	end
	return false
end

function _jname(jp: *bvh.Joint, s: *const u8)
	local n: u64 = _strlen(s)
	if n > 31 then n = 31 end
	local i: u64 = 0
	while i < 32 do
		jp.name[i] = 0
		i += 1
	end
	i = 0
	while i < n do
		jp.name[i] = s[i]
		i += 1
	end
end

function _jclear(jp: *bvh.Joint)
	jp.parent = -1
	jp.offset_x = 0.0
	jp.offset_y = 0.0
	jp.offset_z = 0.0
	jp.channel_offset = 0
	jp.channel_count = 0
	jp.channel_mask = 0
	jp.reserved = 0
	local i: u64 = 0
	while i < 6 do
		jp.channel_order[i] = 0
		i += 1
	end
	while i < 32 do
		jp.name[i] = 0
		i += 1
	end
end

export function run_tests(): i64
	// Shared quad mesh: 4 verts, 2 tris
	local vx: [4]f64
	local vy: [4]f64
	local vz: [4]f64
	vx[0] = 0.0; vy[0] = 0.0; vz[0] = 0.0
	vx[1] = 1.5; vy[1] = 0.0; vz[1] = 0.0
	vx[2] = 1.5; vy[2] = 2.25; vz[2] = 0.5
	vx[3] = 0.0; vy[3] = 2.25; vz[3] = -0.25
	local i0: [2]u32; local i1: [2]u32; local i2: [2]u32
	i0[0] = 0; i1[0] = 1; i2[0] = 2
	i0[1] = 0; i1[1] = 2; i2[1] = 3

	// ================= 3MF =================
	local mi: threemf.MeshIn
	mi.vx = &vx[0]; mi.vy = &vy[0]; mi.vz = &vz[0]
	mi.i0 = &i0[0]; mi.i1 = &i1[0]; mi.i2 = &i2[0]
	mi.vert_count = 4; mi.tri_count = 2
	local t3buf: [4096]u8
	local t3ed: threemf.EncodeDesc
	t3ed.mesh = &mi; t3ed.dst = &t3buf[0]; t3ed.dst_cap = 4096
	local t3bound: u64 = threemf.encode_bound(4, 2)
	if t3bound > 4096 then return 1 end
	local t3len: i64 = threemf.encode(&t3ed)
	if t3len <= 0 or (t3len as u64) > t3bound then return 2 end
	if not threemf.probe(&t3buf[0], t3len as u64) then return 3 end
	local t3info: threemf.ModelInfo
	if threemf.decode_header(&t3buf[0], t3len as u64, &t3info) ~= threemf.OK then return 4 end
	if t3info.vert_count ~= 4 or t3info.tri_count ~= 2 then return 5 end
	local t3vx: [8]f64; local t3vy: [8]f64; local t3vz: [8]f64
	local t3i0: [4]u32; local t3i1: [4]u32; local t3i2: [4]u32
	local t3mo: threemf.MeshOut
	t3mo.vx = &t3vx[0]; t3mo.vy = &t3vy[0]; t3mo.vz = &t3vz[0]
	t3mo.i0 = &t3i0[0]; t3mo.i1 = &t3i1[0]; t3mo.i2 = &t3i2[0]
	t3mo.vert_cap = 8; t3mo.tri_cap = 4; t3mo.vert_count = 0; t3mo.tri_count = 0
	local t3dd: threemf.DecodeDesc
	t3dd.src = &t3buf[0]; t3dd.src_len = t3len as u64; t3dd.out = &t3mo
	if threemf.decode(&t3dd) ~= threemf.OK then return 6 end
	if t3mo.vert_count ~= 4 or t3mo.tri_count ~= 2 then return 7 end
	if not _near(t3vx[1], 1.5, 1.0e-5) or not _near(t3vy[2], 2.25, 1.0e-5) or not _near(t3vz[3], -0.25, 1.0e-5) then return 8 end
	if t3i0[1] ~= 0 or t3i1[1] ~= 2 or t3i2[1] ~= 3 then return 9 end
	// 3MF buffer negative tests
	t3mo.vert_cap = 3
	if threemf.decode(&t3dd) ~= threemf.ERR_BUFFER then return 10 end
	t3mo.vert_cap = 8
	t3ed.dst_cap = t3bound - 1
	if threemf.encode(&t3ed) ~= threemf.ERR_BUFFER then return 11 end
	t3ed.dst_cap = 4096
	i0[0] = 9
	if threemf.encode(&t3ed) ~= threemf.ERR_INVALID then return 12 end
	i0[0] = 0
	// 3MF attribute order, quotes, whitespace, comment skipping
	local t3ext: *const u8 = "<?xml version=\"1.0\"?>\n<!-- <vertex x='9' y='9' z='9'/> -->\n<model unit='millimeter'><resources><object id='1' type='model'><mesh><vertices>\n<vertex z='3.5' y = \"1.25\" x='-2'/>\n<vertex z='0' x='0' y='0'/>\n<vertex y='1' z='1' x='1'/>\n</vertices><triangles>\n<triangle v3='2' v1=\"0\" v2='1'/>\n</triangles></mesh></object></resources></model>"
	local t3extl: u64 = _strlen(t3ext)
	if threemf.decode_header(t3ext, t3extl, &t3info) ~= threemf.OK then return 13 end
	if t3info.vert_count ~= 3 or t3info.tri_count ~= 1 then return 14 end
	t3dd.src = t3ext; t3dd.src_len = t3extl
	if threemf.decode(&t3dd) ~= threemf.OK then return 15 end
	if not _near(t3vx[0], -2.0, 1.0e-5) or not _near(t3vy[0], 1.25, 1.0e-5) or not _near(t3vz[0], 3.5, 1.0e-5) then return 16 end
	if t3i0[0] ~= 0 or t3i1[0] ~= 1 or t3i2[0] ~= 2 then return 17 end
	// 3MF malformed negatives
	local t3bad1: *const u8 = "<model><resources><object id=\"1\"><mesh><vertices><vertex x=\"0\" y=\"0\"/></vertices><triangles></triangles></mesh></object></resources></model>"
	if threemf.decode_header(t3bad1, _strlen(t3bad1), &t3info) ~= threemf.ERR_CORRUPT then return 18 end
	local t3bad2: *const u8 = "<model><resources><object id=\"1\"><mesh><vertices><vertex x=\"0\" y=\"0\" z=\"0\"/></vertices><triangles><triangle v1=\"0\" v2=\"1\" v3=\"2\"/></triangles></mesh></object></resources></model>"
	if threemf.decode_header(t3bad2, _strlen(t3bad2), &t3info) ~= threemf.ERR_CORRUPT then return 19 end
	local t3bad3: *const u8 = "<model><mesh><vertices><vertex x='0' y='0' z='0'/></vertices></mesh><!-- unclosed"
	if threemf.decode_header(t3bad3, _strlen(t3bad3), &t3info) ~= threemf.ERR_CORRUPT then return 20 end
	local t3bad4: *const u8 = "<model><mesh><vertices><vertex x='0' y='0' z='0'/></vertices></mesh>"
	if threemf.decode_header(t3bad4, _strlen(t3bad4), &t3info) ~= threemf.ERR_CORRUPT then return 21 end

	// ================= BVH =================
	local joints: [8]bvh.Joint
	// Root: Hips, 6 channels Xpos Ypos Zpos Zrot Xrot Yrot
	_jclear(&joints[0])
	joints[0].parent = -1
	joints[0].offset_x = 0.0; joints[0].offset_y = 0.0; joints[0].offset_z = 1.0
	joints[0].channel_offset = 0
	joints[0].channel_count = 6
	joints[0].channel_mask = 0x3F
	joints[0].channel_order[0] = 0
	joints[0].channel_order[1] = 1
	joints[0].channel_order[2] = 2
	joints[0].channel_order[3] = 5
	joints[0].channel_order[4] = 3
	joints[0].channel_order[5] = 4
	_jname(&joints[0], "Hips")
	// Child 1: Spine, 3 channels Zrot Xrot Yrot
	_jclear(&joints[1])
	joints[1].parent = 0
	joints[1].offset_x = 0.0; joints[1].offset_y = 2.5; joints[1].offset_z = 0.0
	joints[1].channel_offset = 6
	joints[1].channel_count = 3
	joints[1].channel_mask = 56
	joints[1].channel_order[0] = 5
	joints[1].channel_order[1] = 3
	joints[1].channel_order[2] = 4
	_jname(&joints[1], "Spine")
	// Child 2: Head, 3 channels Xrot Zrot Yrot
	_jclear(&joints[2])
	joints[2].parent = 1
	joints[2].offset_x = 0.5; joints[2].offset_y = 0.0; joints[2].offset_z = 3.0
	joints[2].channel_offset = 9
	joints[2].channel_count = 3
	joints[2].channel_mask = 56
	joints[2].channel_order[0] = 3
	joints[2].channel_order[1] = 5
	joints[2].channel_order[2] = 4
	_jname(&joints[2], "Head")
	local frames: [64]f32
	local fi: u64 = 0
	while fi < 24 do
		frames[fi] = (fi as f32) * 0.5
		fi += 1
	end
	local bvbound: u64 = bvh.encode_bound(3, 12, 2)
	local bvbuf: [8192]u8
	local bved: bvh.BvhEncodeDesc
	bved.joints = &joints[0]; bved.joint_count = 3
	bved.frames = &frames[0]; bved.frame_count = 2
	bved.frame_time = 0.033333
	bved.dst = &bvbuf[0]; bved.dst_cap = 8192
	if bvbound > 8192 then return 22 end
	local bvlen: i64 = bvh.encode(&bved)
	if bvlen <= 0 or (bvlen as u64) > bvbound then return 23 end
	if not bvh.probe(&bvbuf[0], bvlen as u64) then return 24 end
	local bvinfo: bvh.BvhInfo
	if bvh.decode_header(&bvbuf[0], bvlen as u64, &bvinfo) ~= bvh.OK then return 25 end
	if bvinfo.joint_count ~= 3 or bvinfo.total_channels ~= 12 or bvinfo.frame_count ~= 2 then return 26 end
	if not _near(bvinfo.frame_time as f64, 0.033333, 1.0e-5) then return 27 end
	local bvj: [8]bvh.Joint
	local bvf: [64]f32
	local bvdd: bvh.BvhDecodeDesc
	bvdd.src = &bvbuf[0]; bvdd.src_len = bvlen as u64
	bvdd.joints_out = &bvj[0]; bvdd.joints_cap = 8
	bvdd.frames_out = &bvf[0]; bvdd.frames_cap = 64
	bvdd.out_info = &bvinfo
	if bvh.decode(&bvdd) ~= bvh.OK then return 28 end
	if bvinfo.joint_count ~= 3 or bvinfo.total_channels ~= 12 or bvinfo.frame_count ~= 2 then return 29 end
	if bvj[0].parent ~= -1 or bvj[1].parent ~= 0 or bvj[2].parent ~= 1 then return 30 end
	if bvj[0].channel_count ~= 6 or bvj[0].channel_mask ~= 0x3F then return 31 end
	if bvj[1].channel_offset ~= 6 or bvj[2].channel_offset ~= 9 then return 32 end
	if bvj[0].channel_order[3] ~= 5 or bvj[1].channel_order[0] ~= 5 or bvj[2].channel_order[1] ~= 5 then return 33 end
	if bvj[0].name[0] ~= 72 or bvj[1].name[0] ~= 83 or bvj[2].name[0] ~= 72 then return 34 end
	if not _near(bvj[2].offset_z as f64, 3.0, 1.0e-5) then return 35 end
	if not _near(bvf[0] as f64, 0.0, 1.0e-4) or not _near(bvf[12] as f64, 6.0, 1.0e-4) or not _near(bvf[23] as f64, 11.5, 1.0e-4) then return 36 end
	// BVH external deep hierarchy with End Site and scientific notation
	local bvext: *const u8 = "HIERARCHY\nROOT A\n{\nOFFSET 1 2 3\nCHANNELS 6 Xposition Yposition Zposition Zrotation Xrotation Yrotation\nJOINT B\n{\nOFFSET 0 1 0\nCHANNELS 3 Zrotation Xrotation Yrotation\nJOINT C\n{\nOFFSET 0 0 2\nCHANNELS 3 Yrotation Xrotation Zrotation\nEnd Site\n{\nOFFSET 0 0 1\n}\n}\n}\n}\nMOTION\nFrames: 2\nFrame Time: 3.3333e-2\n1 2 3 4 5 6 7 8 9 10 11 12\n-1 -2 -3 -4 -5 -6 -7 -8 -9 -10 -11 -12\n"
	local bvextl: u64 = _strlen(bvext)
	if bvh.decode_header(bvext, bvextl, &bvinfo) ~= bvh.OK then return 37 end
	if bvinfo.joint_count ~= 3 or bvinfo.total_channels ~= 12 or bvinfo.frame_count ~= 2 then return 38 end
	bvdd.src = bvext; bvdd.src_len = bvextl
	bvdd.joints_out = &bvj[0]; bvdd.joints_cap = 8
	bvdd.frames_out = &bvf[0]; bvdd.frames_cap = 64
	if bvh.decode(&bvdd) ~= bvh.OK then return 39 end
	if bvj[0].channel_order[3] ~= 5 or bvj[2].parent ~= 1 then return 40 end
	if not _near(bvf[6] as f64, 7.0, 1.0e-4) or not _near(bvf[23] as f64, -12.0, 1.0e-4) then return 41 end
	// BVH malformed negatives
	local bvbad1: *const u8 = "HIERARCHY\nROOT A\n{\nOFFSET 0 0 0\nCHANNELS 1 Wrotation\n}\nMOTION\nFrames: 0\nFrame Time: 1\n"
	if bvh.decode_header(bvbad1, _strlen(bvbad1), &bvinfo) ~= bvh.ERR_CORRUPT then return 42 end
	local bvbad2: *const u8 = "HIERARCHY\nROOT A\n{\nOFFSET 0 0 0\nCHANNELS 2 Xrotation Xrotation\n}\nMOTION\nFrames: 0\nFrame Time: 1\n"
	if bvh.decode_header(bvbad2, _strlen(bvbad2), &bvinfo) ~= bvh.ERR_CORRUPT then return 43 end
	local bvbad3: *const u8 = "HIERARCHY\nROOT A\n{\nOFFSET 0 0 0\nCHANNELS 3 Xrotation Yrotation Zrotation\n}\nMOTION\nFrames: 2\nFrame Time: 0.033\n1 2 3\n"
	if bvh.decode_header(bvbad3, _strlen(bvbad3), &bvinfo) ~= bvh.ERR_CORRUPT then return 44 end
	local bvbad4: *const u8 = "HIERARCHY\nROOT A\n{\nOFFSET 0 0 0\nCHANNELS 3 Xrotation Yrotation Zrotation\n"
	if bvh.decode_header(bvbad4, _strlen(bvbad4), &bvinfo) ~= bvh.ERR_CORRUPT then return 45 end
	// BVH buffer negatives & invalid encode descriptor
	bvdd.src = &bvbuf[0]; bvdd.src_len = bvlen as u64
	bvdd.joints_out = &bvj[0]; bvdd.joints_cap = 2
	bvdd.frames_out = &bvf[0]; bvdd.frames_cap = 64
	if bvh.decode(&bvdd) ~= bvh.ERR_BUFFER then return 46 end
	bvdd.joints_cap = 8; bvdd.frames_cap = 23
	if bvh.decode(&bvdd) ~= bvh.ERR_BUFFER then return 47 end
	bved.dst_cap = bvbound - 1
	if bvh.encode(&bved) ~= bvh.ERR_BUFFER then return 48 end
	bved.dst_cap = 8192
	joints[2].parent = 3
	if bvh.encode(&bved) ~= bvh.ERR_INVALID then return 49 end
	joints[2].parent = 1

	// ================= USDA =================
	local umi: usda.MeshIn
	umi.vx = &vx[0]; umi.vy = &vy[0]; umi.vz = &vz[0]
	umi.i0 = &i0[0]; umi.i1 = &i1[0]; umi.i2 = &i2[0]
	umi.vert_count = 4; umi.tri_count = 2
	local ubound: u64 = usda.encode_bound(4, 2)
	local ubuf: [4096]u8
	local ued: usda.EncodeDesc
	ued.mesh = &umi; ued.dst = &ubuf[0]; ued.dst_cap = 4096
	if ubound > 4096 then return 50 end
	local ulen: i64 = usda.encode(&ued)
	if ulen <= 0 or (ulen as u64) > ubound then return 51 end
	if not usda.probe(&ubuf[0], ulen as u64) then return 52 end
	if not _contains(&ubuf[0], ulen as u64, "#usda 1.0") then return 53 end
	if not _contains(&ubuf[0], ulen as u64, "upAxis = \"Z\"") then return 54 end
	if not _contains(&ubuf[0], ulen as u64, "def Mesh \"Mesh\"") then return 55 end
	local uinfo: usda.UsdaInfo
	if usda.decode_header(&ubuf[0], ulen as u64, &uinfo) ~= usda.OK then return 56 end
	if uinfo.vert_count ~= 4 or uinfo.tri_count ~= 2 then return 57 end
	local uvx: [8]f64; local uvy: [8]f64; local uvz: [8]f64
	local ui0: [8]u32; local ui1: [8]u32; local ui2: [8]u32
	local umo: usda.MeshOut
	umo.vx = &uvx[0]; umo.vy = &uvy[0]; umo.vz = &uvz[0]
	umo.i0 = &ui0[0]; umo.i1 = &ui1[0]; umo.i2 = &ui2[0]
	umo.vert_cap = 8; umo.tri_cap = 8; umo.vert_count = 0; umo.tri_count = 0
	local udd: usda.DecodeDesc
	udd.src = &ubuf[0]; udd.src_len = ulen as u64; udd.out = &umo
	if usda.decode(&udd) ~= usda.OK then return 58 end
	if umo.vert_count ~= 4 or umo.tri_count ~= 2 then return 59 end
	if not _near(uvx[2], 1.5, 1.0e-5) or not _near(uvy[3], 2.25, 1.0e-5) or not _near(uvz[3], -0.25, 1.0e-5) then return 60 end
	if ui0[1] ~= 0 or ui1[1] ~= 2 or ui2[1] ~= 3 then return 61 end
	// USDA n-gon fan decode (pentagon + triangle => 4 tris)
	local uext: *const u8 = "#usda 1.0\n(\n    upAxis = \"Z\"\n)\ndef Mesh \"Mesh\"\n{\n    int[] faceVertexCounts = [5, 3]\n    int[] faceVertexIndices = [0, 1, 2, 3, 4, 0, 2, 4]\n    point3f[] points = [(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0), (0.5, 0.5, 1)]\n}\n"
	local uextl: u64 = _strlen(uext)
	if usda.decode_header(uext, uextl, &uinfo) ~= usda.OK then return 62 end
	if uinfo.vert_count ~= 5 or uinfo.tri_count ~= 4 then return 63 end
	udd.src = uext; udd.src_len = uextl
	if usda.decode(&udd) ~= usda.OK then return 64 end
	if umo.vert_count ~= 5 or umo.tri_count ~= 4 then return 65 end
	if ui0[0] ~= 0 or ui1[0] ~= 1 or ui2[0] ~= 2 then return 66 end
	if ui0[1] ~= 0 or ui1[1] ~= 2 or ui2[1] ~= 3 then return 67 end
	if ui0[2] ~= 0 or ui1[2] ~= 3 or ui2[2] ~= 4 then return 68 end
	if ui0[3] ~= 0 or ui1[3] ~= 2 or ui2[3] ~= 4 then return 69 end
	if not _near(uvx[4], 0.5, 1.0e-5) or not _near(uvz[4], 1.0, 1.0e-5) then return 70 end
	// USDA malformed negatives
	local ubad1: *const u8 = "not usda\n"
	if usda.probe(ubad1, _strlen(ubad1)) then return 71 end
	if usda.decode_header(ubad1, _strlen(ubad1), &uinfo) ~= usda.ERR_CORRUPT then return 72 end
	local ubad2: *const u8 = "#usda 1.0\nint[] faceVertexCounts = [4]\nint[] faceVertexIndices = [0, 1, 2, 3]\npoint3f[] points = [(0,0,0),(1,0,0),(1,1,0)]\n"
	if usda.decode_header(ubad2, _strlen(ubad2), &uinfo) ~= usda.ERR_CORRUPT then return 73 end
	local ubad3: *const u8 = "#usda 1.0\nint[] faceVertexCounts = [3]\nint[] faceVertexIndices = [0, 1, 9]\npoint3f[] points = [(0,0,0),(1,0,0),(1,1,0)]\n"
	if usda.decode_header(ubad3, _strlen(ubad3), &uinfo) ~= usda.ERR_CORRUPT then return 74 end
	local ubad4: *const u8 = "#usda 1.0\nint[] faceVertexCounts = [3, 3]\nint[] faceVertexIndices = [0, 1, 2]\npoint3f[] points = [(0,0,0),(1,0,0),(1,1,0)]\n"
	if usda.decode_header(ubad4, _strlen(ubad4), &uinfo) ~= usda.ERR_CORRUPT then return 75 end
	// USDA buffer negatives
	umo.vert_cap = 3
	if usda.decode(&udd) ~= usda.ERR_BUFFER then return 76 end
	umo.vert_cap = 8
	udd.src = &ubuf[0]; udd.src_len = ulen as u64
	umo.tri_cap = 1
	if usda.decode(&udd) ~= usda.ERR_BUFFER then return 77 end
	umo.tri_cap = 8
	ued.dst_cap = ubound - 1
	if usda.encode(&ued) ~= usda.ERR_BUFFER then return 78 end
	ued.dst_cap = 4096
	i0[1] = 7
	if usda.encode(&ued) ~= usda.ERR_INVALID then return 79 end
	i0[1] = 0

	// ================= BLEND: generic BHead writer/walker =================
	local gbuf: [512]u8
	local gh: blend.HeaderDesc
	gh.dst = &gbuf[0]; gh.dst_cap = 512; gh.ptr_size = 8; gh.big_endian = 0; gh.version = 306
	if blend.write_header(&gh) ~= 12 then return 80 end
	if not blend.probe(&gbuf[0], 12) then return 81 end
	local gpay: *const u8 = "hello"
	local gw: blend.BlockWriteDesc
	gw.dst = &gbuf[0]; gw.dst_cap = 512; gw.offset = 12
	gw.payload = gpay; gw.payload_len = 5; gw.old_ptr = 0x1122334455667788
	gw.code = 0x54455354; gw.sdna_nr = 7; gw.nr = 3
	local goff: i64 = blend.write_block(&gw)
	if goff ~= 41 then return 82 end
	goff = blend.write_endb(&gbuf[0], 512, goff as u64)
	if goff ~= 65 then return 83 end
	local ghdr: blend.BlendHeader
	if blend.decode_header(&gbuf[0], goff as u64, &ghdr) ~= blend.OK then return 84 end
	if ghdr.ptr_size ~= 8 or ghdr.big_endian ~= 0 or ghdr.version ~= 306 or ghdr.block_count ~= 1 then return 85 end
	if ghdr.dna1_len ~= 0 or ghdr.vert_count ~= 0 or ghdr.tri_count ~= 0 then return 86 end
	local git: blend.BlockIterDesc
	local gbv: blend.BlockView
	git.src = &gbuf[0]; git.src_len = goff as u64; git.offset = 0; git.out = &gbv
	if blend.iter_blocks(&git) ~= blend.OK then return 87 end
	if gbv.code ~= 0x54455354 or gbv.data_off ~= 36 or gbv.data_len ~= 5 or gbv.sdna_nr ~= 7 or gbv.count ~= 3 then return 88 end
	if gbv.old_ptr ~= 0x1122334455667788 then return 89 end
	if gbuf[gbv.data_off] ~= 104 or gbuf[gbv.data_off + 4] ~= 111 then return 90 end
	if blend.iter_blocks(&git) ~= blend.OK then return 91 end
	if gbv.code ~= blend.CODE_ENDB or gbv.data_len ~= 0 then return 92 end
	if blend.iter_blocks(&git) ~= blend.DONE then return 93 end
	// Big-endian ptr4 generic round-trip
	local be_h: blend.HeaderDesc
	be_h.dst = &gbuf[0]; be_h.dst_cap = 512; be_h.ptr_size = 4; be_h.big_endian = 1; be_h.version = 400
	if blend.write_header(&be_h) ~= 12 then return 94 end
	local be_w: blend.BlockWriteDesc
	be_w.dst = &gbuf[0]; be_w.dst_cap = 512; be_w.offset = 12
	be_w.payload = gpay; be_w.payload_len = 5; be_w.old_ptr = 0x1234
	be_w.code = 0x31323334; be_w.sdna_nr = 2; be_w.nr = 1
	goff = blend.write_block(&be_w)
	if goff ~= 37 then return 95 end
	goff = blend.write_endb(&gbuf[0], 512, goff as u64)
	if goff ~= 57 then return 96 end
	if blend.decode_header(&gbuf[0], goff as u64, &ghdr) ~= blend.OK then return 97 end
	if ghdr.ptr_size ~= 4 or ghdr.big_endian ~= 1 or ghdr.version ~= 400 or ghdr.block_count ~= 1 then return 98 end
	git.src = &gbuf[0]; git.src_len = goff as u64; git.offset = 0; git.out = &gbv
	if blend.iter_blocks(&git) ~= blend.OK then return 99 end
	if gbv.code ~= 0x31323334 or gbv.old_ptr ~= 0x1234 or gbv.sdna_nr ~= 2 or gbv.count ~= 1 then return 100 end
	if gbv.data_off ~= 32 or gbv.data_len ~= 5 then return 101 end
	if blend.iter_blocks(&git) ~= blend.OK or gbv.code ~= blend.CODE_ENDB then return 102 end
	// Generic negatives
	be_w.old_ptr = 0x100000000
	be_w.offset = 12
	if blend.write_block(&be_w) ~= blend.ERR_OVERFLOW then return 103 end
	local bad_h: blend.HeaderDesc
	bad_h.dst = &gbuf[0]; bad_h.dst_cap = 512; bad_h.ptr_size = 5; bad_h.big_endian = 0; bad_h.version = 306
	if blend.write_header(&bad_h) ~= blend.ERR_INVALID then return 104 end
	gh.dst_cap = 11
	if blend.write_header(&gh) ~= blend.ERR_BUFFER then return 105 end
	gh.dst_cap = 512
	gw.old_ptr = 0
	gw.offset = 250; gw.payload_len = 300
	if blend.write_block(&gw) ~= blend.ERR_BUFFER then return 106 end

	// ================= BLEND: mesh encode/decode round-trip =================
	local bmi: blend.MeshIn
	bmi.vx = &vx[0]; bmi.vy = &vy[0]; bmi.vz = &vz[0]
	bmi.i0 = &i0[0]; bmi.i1 = &i1[0]; bmi.i2 = &i2[0]
	bmi.vert_count = 4; bmi.tri_count = 2
	local mbound: u64 = blend.encode_bound(4, 2)
	if mbound ~= 612 then return 107 end
	local mbuf: [2048]u8
	local med: blend.MeshEncodeDesc
	med.mesh = &bmi; med.dst = &mbuf[0]; med.dst_cap = 2048
	local mlen: i64 = blend.encode_mesh(&med)
	if mlen ~= 612 then return 108 end
	if not blend.probe(&mbuf[0], mlen as u64) then return 109 end
	local mhdr: blend.BlendHeader
	if blend.decode_header(&mbuf[0], mlen as u64, &mhdr) ~= blend.OK then return 110 end
	if mhdr.ptr_size ~= 8 or mhdr.big_endian ~= 0 or mhdr.version ~= 306 then return 111 end
	if mhdr.block_count ~= 5 or mhdr.dna1_len ~= 288 or mhdr.dna1_off == 0 then return 112 end
	if mhdr.vert_count ~= 4 or mhdr.tri_count ~= 2 then return 113 end
	// Walk all 6 mesh blocks (ME, 3xDATA, DNA1, ENDB)
	local mit: blend.BlockIterDesc
	local mbv: blend.BlockView
	mit.src = &mbuf[0]; mit.src_len = mlen as u64; mit.offset = 0; mit.out = &mbv
	local blk: u32 = 0
	local irc: i64 = blend.OK
	while irc == blend.OK do
		irc = blend.iter_blocks(&mit)
		if irc == blend.OK then
			if blk == 0 then
				if mbv.code ~= blend.CODE_ME or mbv.sdna_nr ~= 0 then return 114 end
			elseif blk == 1 then
				if mbv.code ~= blend.CODE_DATA or mbv.sdna_nr ~= 1 or mbv.data_len ~= 80 then return 115 end
			elseif blk == 2 then
				if mbv.code ~= blend.CODE_DATA or mbv.sdna_nr ~= 2 or mbv.data_len ~= 48 then return 116 end
			elseif blk == 3 then
				if mbv.code ~= blend.CODE_DATA or mbv.sdna_nr ~= 3 or mbv.data_len ~= 24 then return 117 end
			elseif blk == 4 then
				if mbv.code ~= blend.CODE_DNA1 or mbv.data_len ~= 288 then return 118 end
				if mbuf[mbv.data_off] ~= 83 or mbuf[mbv.data_off + 1] ~= 68 or mbuf[mbv.data_off + 2] ~= 78 or mbuf[mbv.data_off + 3] ~= 65 then return 119 end
			elseif blk == 5 then
				if mbv.code ~= blend.CODE_ENDB or mbv.data_len ~= 0 then return 120 end
			else
				return 121
			end
			blk += 1
		end
	end
	if irc ~= blend.DONE or blk ~= 6 then return 122 end
	local mvx: [8]f64; local mvy: [8]f64; local mvz: [8]f64
	local mi0: [4]u32; local mi1: [4]u32; local mi2: [4]u32
	local mmo: blend.MeshOut
	mmo.vx = &mvx[0]; mmo.vy = &mvy[0]; mmo.vz = &mvz[0]
	mmo.i0 = &mi0[0]; mmo.i1 = &mi1[0]; mmo.i2 = &mi2[0]
	mmo.vert_cap = 8; mmo.tri_cap = 4; mmo.vert_count = 0; mmo.tri_count = 0
	local mdd: blend.MeshDecodeDesc
	mdd.src = &mbuf[0]; mdd.src_len = mlen as u64; mdd.out = &mmo
	if blend.decode_mesh(&mdd) ~= blend.OK then return 123 end
	if mmo.vert_count ~= 4 or mmo.tri_count ~= 2 then return 124 end
	if not _near(mvx[1], 1.5, 1.0e-4) or not _near(mvy[2], 2.25, 1.0e-4) or not _near(mvz[3], -0.25, 1.0e-4) then return 125 end
	if mi0[1] ~= 0 or mi1[1] ~= 2 or mi2[1] ~= 3 then return 126 end
	// Mesh malformed/negative tests
	mmo.vert_cap = 3
	if blend.decode_mesh(&mdd) ~= blend.ERR_BUFFER then return 127 end
	mmo.vert_cap = 8; mmo.tri_cap = 1
	if blend.decode_mesh(&mdd) ~= blend.ERR_BUFFER then return 128 end
	mmo.tri_cap = 4
	med.dst_cap = mbound - 1
	if blend.encode_mesh(&med) ~= blend.ERR_BUFFER then return 129 end
	med.dst_cap = 2048
	i0[1] = 7
	if blend.encode_mesh(&med) ~= blend.ERR_INVALID then return 130 end
	i0[1] = 0
	// truncated stream must fail cleanly
	if blend.decode_header(&mbuf[0], (mlen - 1) as u64, &mhdr) ~= blend.ERR_CORRUPT then return 131 end
	if blend.decode_mesh(&mdd) ~= blend.OK then return 132 end
	local save0: u8 = mbuf[0]
	mbuf[0] = 0
	if blend.probe(&mbuf[0], mlen as u64) then return 133 end
	if blend.decode_header(&mbuf[0], mlen as u64, &mhdr) ~= blend.ERR_CORRUPT then return 134 end
	mbuf[0] = save0

	return 0
end

end
EOF

"$HYDRO" compile -t portable --reproducible "$TMP/test_w3c.hydro" -o "$TMP/test_w3c.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/scene/threemf.hydro" as threemf
import "std/scene/bvh_anim.hydro" as bvh
import "std/scene/usda.hydro" as usda
import "std/scene/blend.hydro" as blend
import "$TMP/test_w3c.asm" as tv

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke tv.run_tests
		a0 := r0
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit threemf.text
emit bvh.text
emit usda.text
emit blend.text
emit tv.text

emit threemf.rodata
emit bvh.rodata
emit usda.rodata
emit blend.rodata
emit tv.rodata

align 4096
text_end:
mem_end = text_end + 0x1000
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/harness.asm"
"$KY" build --target sysv_x64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_x64"
"$KY" build --target aapcs64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_a64"
chmod +x "$TMP/t_x64" "$TMP/t_a64"
run_x64 "$TMP/t_x64"
run_a64 "$TMP/t_a64"
echo "PASS: test_std_scene_3mf_bvh_usda_blend (sysv_x64 & aapcs64)"
