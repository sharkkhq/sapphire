#!/usr/bin/env bash
# tests/test_std_scene_ply_vox_spz.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/scene/{ply,vox,spz}
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_scene_ply_vox_spz.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Checks ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/scene/ply.hydro" as ply
import "std/scene/vox.hydro" as vox
import "std/scene/spz.hydro" as spz
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt"
		exit 1
	fi
done
for f in std/scene/ply.hydro std/scene/vox.hydro std/scene/spz.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall (must be Layer 1 freestanding)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding verified."

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
for f in std/scene/ply.hydro std/scene/vox.hydro std/scene/spz.hydro; do
	"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$f"
done

echo "=== 3. Dual-Arch Round-Trip & Adversarial Tests (PLY/VOX/SPZ) ==="
cat > "$TMP/test_pvs.hydro" <<'EOF'
import "std/scene/ply.hydro" as ply
import "std/scene/vox.hydro" as vox
import "std/scene/spz.hydro" as spz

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

export function run_tests(): i64
	// ---------- PLY test mesh: 4 verts, 2 tris ----------
	local vx: [4]f64
	local vy: [4]f64
	local vz: [4]f64
	vx[0] = 0.0; vy[0] = 0.0; vz[0] = 0.0
	vx[1] = 1.5; vy[1] = 0.0; vz[1] = 0.0
	vx[2] = 1.5; vy[2] = 2.25; vz[2] = 0.5
	vx[3] = 0.0; vy[3] = 2.25; vz[3] = 0.5
	local i0: [2]u32; local i1: [2]u32; local i2: [2]u32
	i0[0] = 0; i1[0] = 1; i2[0] = 2
	i0[1] = 0; i1[1] = 2; i2[1] = 3
	local cols: [4]u32
	cols[0] = 0xFF332211
	cols[1] = 0x80445566
	cols[2] = 0xFF778899
	cols[3] = 0x00AABBCC

	local pmi: ply.PlyMeshIn
	pmi.vx = &vx[0]; pmi.vy = &vy[0]; pmi.vz = &vz[0]
	pmi.rgba = &cols[0]
	pmi.i0 = &i0[0]; pmi.i1 = &i1[0]; pmi.i2 = &i2[0]
	pmi.vert_count = 4; pmi.tri_count = 2

	// 1. PLY binary encode (with RGBA) -> bound exact -> probe -> header -> decode
	local pbuf: [2048]u8
	local ped: ply.PlyEncodeDesc
	ped.mesh = &pmi; ped.dst = &pbuf[0]; ped.dst_cap = 2048
	local pbound: u64 = ply.encode_binary_bound(4, 2, true)
	local pblen: i64 = ply.encode_binary(&ped)
	if pblen <= 0 or (pblen as u64) ~= pbound then return 1 end
	if not ply.probe(&pbuf[0], pblen as u64) then return 2 end
	local pi: ply.PlyInfo
	if ply.decode_header(&pbuf[0], pblen as u64, &pi) ~= ply.OK then return 3 end
	if pi.vert_count ~= 4 or pi.face_count ~= 2 or pi.tri_count ~= 2 then return 4 end
	if pi.format ~= ply.BINARY_LE or pi.has_color ~= 1 then return 5 end
	if pi.header_len == 0 or pi.header_len >= (pblen as u64) then return 6 end

	local dvx: [8]f64; local dvy: [8]f64; local dvz: [8]f64
	local dc: [8]u32
	local di0: [8]u32; local di1: [8]u32; local di2: [8]u32
	local pmo: ply.PlyMeshOut
	pmo.vx = &dvx[0]; pmo.vy = &dvy[0]; pmo.vz = &dvz[0]; pmo.rgba = &dc[0]
	pmo.i0 = &di0[0]; pmo.i1 = &di1[0]; pmo.i2 = &di2[0]
	pmo.vert_cap = 8; pmo.tri_cap = 8
	local pdd: ply.PlyDecodeDesc
	pdd.src = &pbuf[0]; pdd.src_len = pblen as u64; pdd.out = &pmo
	if ply.decode(&pdd) ~= ply.OK then return 7 end
	if pmo.vert_count ~= 4 or pmo.tri_count ~= 2 then return 8 end
	if not _near(dvx[2], 1.5, 1.0e-4) or not _near(dvy[2], 2.25, 1.0e-4) or not _near(dvz[2], 0.5, 1.0e-4) then return 9 end
	if di0[1] ~= 0 or di1[1] ~= 2 or di2[1] ~= 3 then return 10 end
	local ci: u32 = 0
	while ci < 4 do
		if dc[ci] ~= cols[ci] then return 11 end
		ci += 1
	end

	// 1b. PLY binary without color (RGBA nil) & default white fill
	pmi.rgba = nil
	local pbound_nc: u64 = ply.encode_binary_bound(4, 2, false)
	ped.dst = &pbuf[0]; ped.dst_cap = 2048
	local pblen_nc: i64 = ply.encode_binary(&ped)
	if pblen_nc <= 0 or (pblen_nc as u64) ~= pbound_nc then return 12 end
	if ply.decode_header(&pbuf[0], pblen_nc as u64, &pi) ~= ply.OK then return 13 end
	if pi.has_color ~= 0 or pi.tri_count ~= 2 then return 14 end
	pdd.src = &pbuf[0]; pdd.src_len = pblen_nc as u64
	if ply.decode(&pdd) ~= ply.OK then return 15 end
	if dc[0] ~= 0xFFFFFFFF or dc[3] ~= 0xFFFFFFFF then return 16 end

	// 2. PLY ASCII encode+decode (with colors)
	pmi.rgba = &cols[0]
	local pabuf: [2048]u8
	ped.dst = &pabuf[0]; ped.dst_cap = 2048
	local palen: i64 = ply.encode_ascii(&ped)
	if palen <= 0 then return 17 end
	if not ply.probe(&pabuf[0], palen as u64) then return 18 end
	if ply.decode_header(&pabuf[0], palen as u64, &pi) ~= ply.OK then return 19 end
	if pi.format ~= ply.ASCII or pi.tri_count ~= 2 or pi.has_color ~= 1 then return 20 end
	pdd.src = &pabuf[0]; pdd.src_len = palen as u64
	if ply.decode(&pdd) ~= ply.OK then return 21 end
	if pmo.vert_count ~= 4 or pmo.tri_count ~= 2 then return 22 end
	if not _near(dvx[2], 1.5, 1.0e-5) or not _near(dvy[3], 2.25, 1.0e-5) then return 23 end
	if dc[1] ~= cols[1] or dc[3] ~= cols[3] then return 24 end

	// 3. PLY ASCII quad n-gon fan + color + header fields
	local qsrc: *const u8 = "ply\nformat ascii 1.0\nelement vertex 4\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n0 0 0 255 0 0\n1 0 0 0 255 0\n1 1 0 0 0 255\n0 1 0 255 255 0\n4 0 1 2 3\n"
	local qlen: u64 = _strlen(qsrc)
	if ply.decode_header(qsrc, qlen, &pi) ~= ply.OK then return 25 end
	if pi.vert_count ~= 4 or pi.face_count ~= 1 or pi.tri_count ~= 2 then return 26 end
	if pi.format ~= ply.ASCII or pi.has_color ~= 1 then return 27 end
	pdd.src = qsrc; pdd.src_len = qlen
	if ply.decode(&pdd) ~= ply.OK then return 28 end
	if pmo.vert_count ~= 4 or pmo.tri_count ~= 2 then return 29 end
	if di0[0] ~= 0 or di1[0] ~= 1 or di2[0] ~= 2 then return 30 end
	if di0[1] ~= 0 or di1[1] ~= 2 or di2[1] ~= 3 then return 31 end
	if dc[0] ~= 0xFF0000FF or dc[1] ~= 0xFF00FF00 or dc[2] ~= 0xFFFF0000 or dc[3] ~= 0xFF00FFFF then return 32 end

	// 3b. PLY ASCII double-typed vertex properties
	local dsrc: *const u8 = "ply\nformat ascii 1.0\nelement vertex 3\nproperty double x\nproperty double y\nproperty double z\nelement face 1\nproperty list uchar uint vertex_indices\nend_header\n-0.5 1.25 2.0\n3.0 -4.5 5.0\n0.0 0.0 0.0\n3 0 1 2\n"
	local dlen: u64 = _strlen(dsrc)
	pdd.src = dsrc; pdd.src_len = dlen
	if ply.decode(&pdd) ~= ply.OK then return 33 end
	if pmo.vert_count ~= 3 or pmo.tri_count ~= 1 then return 34 end
	if not _near(dvx[0], -0.5, 1.0e-9) or not _near(dvy[1], -4.5, 1.0e-9) then return 35 end

	// 4. PLY negative tests: cap too small, truncated, bad magic, OOB index, bad face count
	ped.dst_cap = pbound - 1
	if ply.encode_binary(&ped) ~= ply.ERR_BUFFER then return 36 end
	ped.dst_cap = 2048
	pmo.vert_cap = 2
	if ply.decode(&pdd) ~= ply.ERR_BUFFER then return 37 end
	pmo.vert_cap = 8
	pdd.src = &pbuf[0]; pdd.src_len = (pblen_nc as u64) - 1
	if ply.decode_header(&pbuf[0], (pblen_nc as u64) - 1, &pi) == ply.OK then return 38 end
	if ply.decode(&pdd) == ply.OK then return 39 end
	if ply.probe("not a ply", 9) then return 40 end
	local bsrc: *const u8 = "ply\nformat ascii 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n0 0 0\n1 0 0\n0 1 0\n3 0 1 9\n"
	local blen: u64 = _strlen(bsrc)
	pdd.src = bsrc; pdd.src_len = blen
	if ply.decode(&pdd) ~= ply.ERR_CORRUPT then return 41 end
	local fsrc: *const u8 = "ply\nformat ascii 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n0 0 0\n1 0 0\n0 1 0\n2 0 1\n"
	pdd.src = fsrc; pdd.src_len = _strlen(fsrc)
	if ply.decode(&pdd) == ply.OK then return 42 end

	// ---------- VOX tests ----------
	local pal_in: [256]u32
	local pi2: u32 = 0
	while pi2 < 256 do
		pal_in[pi2] = 0xFF000000 | (pi2 * 3) | (pi2 << 16)
		pi2 += 1
	end
	pal_in[0] = 0
	pal_in[1] = 0xFF112233
	pal_in[2] = 0xFF445566
	pal_in[255] = 0xFFAABBCC

	local vox_in: [3]vox.Voxel
	vox_in[0].x = 0; vox_in[0].y = 0; vox_in[0].z = 0; vox_in[0].color_idx = 1
	vox_in[1].x = 2; vox_in[1].y = 1; vox_in[1].z = 3; vox_in[1].color_idx = 2
	vox_in[2].x = 4; vox_in[2].y = 4; vox_in[2].z = 4; vox_in[2].color_idx = 255

	local vbuf: [2048]u8
	local ved: vox.VoxEncodeDesc
	ved.size_x = 5; ved.size_y = 5; ved.size_z = 5; ved.voxel_count = 3
	ved.voxels = &vox_in[0]; ved.palette = &pal_in[0]
	ved.dst = &vbuf[0]; ved.dst_cap = 2048
	local vbound: u64 = vox.encode_bound(3, true)
	local vlen: i64 = vox.encode(&ved)
	if vlen <= 0 or (vlen as u64) ~= vbound or vbound ~= 1108 then return 50 end
	if not vox.probe(&vbuf[0], vlen as u64) then return 51 end
	local vi: vox.VoxInfo
	if vox.decode_header(&vbuf[0], vlen as u64, &vi) ~= vox.OK then return 52 end
	if vi.size_x ~= 5 or vi.size_y ~= 5 or vi.size_z ~= 5 or vi.voxel_count ~= 3 then return 53 end
	if vi.has_palette ~= 1 then return 54 end
	local vox_out: [4]vox.Voxel
	local pal_out: [256]u32
	local vdd: vox.VoxDecodeDesc
	vdd.src = &vbuf[0]; vdd.src_len = vlen as u64
	vdd.voxels = &vox_out[0]; vdd.palette = &pal_out[0]; vdd.voxel_cap = 4
	if vox.decode(&vdd) ~= vox.OK then return 55 end
	local vj: u32 = 0
	while vj < 3 do
		if vox_out[vj].x ~= vox_in[vj].x or vox_out[vj].y ~= vox_in[vj].y or vox_out[vj].z ~= vox_in[vj].z or vox_out[vj].color_idx ~= vox_in[vj].color_idx then return 56 end
		vj += 1
	end
	if pal_out[0] ~= 0 or pal_out[1] ~= pal_in[1] or pal_out[2] ~= pal_in[2] or pal_out[255] ~= pal_in[255] then return 57 end

	// 2. VOX without palette -> default palette fill
	ved.palette = nil
	local vbound_np: u64 = vox.encode_bound(3, false)
	vlen = vox.encode(&ved)
	if vlen <= 0 or (vlen as u64) ~= vbound_np or vbound_np ~= 72 then return 58 end
	if vox.decode_header(&vbuf[0], vlen as u64, &vi) ~= vox.OK then return 59 end
	if vi.has_palette ~= 0 or vi.voxel_count ~= 3 then return 60 end
	vdd.src = &vbuf[0]; vdd.src_len = vlen as u64
	pi2 = 0
	while pi2 < 256 do
		pal_out[pi2] = 0x12345678
		pi2 += 1
	end
	if vox.decode(&vdd) ~= vox.OK then return 61 end
	if pal_out[0] ~= 0 or pal_out[1] ~= 0xFFFFFFFF or pal_out[2] ~= 0xFFCCFFFF or pal_out[255] ~= 0xFF111111 then return 62 end

	// 3. VOX negative tests: cap, truncation, magic/version, count overflow, OOB voxel
	ved.palette = &pal_in[0]
	ved.dst_cap = vbound - 1
	if vox.encode(&ved) ~= vox.ERR_BUFFER then return 63 end
	ved.dst_cap = 2048
	vdd.voxel_cap = 2
	if vox.decode(&vdd) ~= vox.ERR_BUFFER then return 64 end
	vdd.voxel_cap = 4
	if vox.decode_header(&vbuf[0], (vlen as u64) - 1, &vi) == vox.OK then return 65 end
	if vox.probe("VOX ", 4) then return 66 end
	local vsave: u8 = vbuf[0]
	vbuf[0] = 0x58
	if vox.probe(&vbuf[0], vlen as u64) then return 67 end
	if vox.decode_header(&vbuf[0], vlen as u64, &vi) == vox.OK then return 68 end
	vbuf[0] = vsave
	vbuf[4] = 149
	if vox.probe(&vbuf[0], vlen as u64) then return 69 end
	if vox.decode_header(&vbuf[0], vlen as u64, &vi) == vox.OK then return 70 end
	vbuf[4] = 150
	vbuf[56] = 0xFF
	vbuf[57] = 0xFF
	vbuf[58] = 0xFF
	vbuf[59] = 0xFF
	if vox.decode_header(&vbuf[0], vlen as u64, &vi) == vox.OK then return 71 end
	// restore count and test OOB voxel encode
	vbuf[56] = 3; vbuf[57] = 0; vbuf[58] = 0; vbuf[59] = 0
	vox_in[0].x = 5
	if vox.encode(&ved) ~= vox.ERR_INVALID then return 72 end
	vox_in[0].x = 0

	// ---------- SPZ tests ----------
	local pts: [3]spz.Gaussian
	pts[0].px = -1.5; pts[0].py = 2.25; pts[0].pz = 0.5
	pts[0].sx = -2.0; pts[0].sy = 0.5; pts[0].sz = 3.0
	pts[0].qx = 0.5; pts[0].qy = -0.5; pts[0].qz = 0.5; pts[0].qw = 0.5
	pts[0].alpha = 0.8; pts[0].r = 1.0; pts[0].g = 0.5; pts[0].b = 0.25

	pts[1].px = 3.0; pts[1].py = -0.75; pts[1].pz = -2.0
	pts[1].sx = 1.5; pts[1].sy = -3.5; pts[1].sz = -0.25
	pts[1].qx = -0.2; pts[1].qy = 0.4; pts[1].qz = -0.6; pts[1].qw = -0.663325
	pts[1].alpha = 1.0; pts[1].r = 0.2; pts[1].g = 0.4; pts[1].b = 0.6

	pts[2].px = 0.0; pts[2].py = 0.0; pts[2].pz = 0.0
	pts[2].sx = 0.0; pts[2].sy = 0.0; pts[2].sz = 0.0
	pts[2].qx = 0.0; pts[2].qy = 0.0; pts[2].qz = 0.0; pts[2].qw = 0.0
	pts[2].alpha = 0.0; pts[2].r = 0.0; pts[2].g = 0.0; pts[2].b = 0.0

	local sbuf: [512]u8
	local sed: spz.SpzEncodeDesc
	sed.points = &pts[0]; sed.num_points = 3; sed.sh_degree = 0; sed.flags = 5
	sed.dst = &sbuf[0]; sed.dst_cap = 512
	local sbound: u64 = spz.encode_bound(3, 0)
	local slen: i64 = spz.encode(&sed)
	if slen <= 0 or (slen as u64) ~= sbound or sbound ~= 73 then return 80 end
	if not spz.probe(&sbuf[0], slen as u64) then return 81 end
	local sh: spz.SpzHeader
	if spz.decode_header(&sbuf[0], slen as u64, &sh) ~= spz.OK then return 82 end
	if sh.num_points ~= 3 or sh.sh_degree ~= 0 or sh.fractional_bits ~= 12 or sh.flags ~= 5 or sh.reserved ~= 0 then return 83 end
	// Exact wire layout checks: positions -> alpha -> rgb -> scale -> rot
	if sbuf[0] ~= 78 or sbuf[1] ~= 71 or sbuf[2] ~= 83 or sbuf[3] ~= 80 then return 84 end
	if sbuf[4] ~= 2 then return 85 end
	if sbuf[16] ~= 0 or sbuf[17] ~= 0xE8 or sbuf[18] ~= 0xFF then return 86 end
	if sbuf[43] ~= 204 then return 87 end
	if sbuf[46] ~= 255 or sbuf[47] ~= 128 or sbuf[48] ~= 64 then return 88 end
	if sbuf[55] ~= 128 then return 89 end
	if sbuf[64] ~= 191 then return 90 end

	local gout: [3]spz.Gaussian
	local sdd: spz.SpzDecodeDesc
	sdd.src = &sbuf[0]; sdd.src_len = slen as u64; sdd.out = &gout[0]; sdd.cap = 3
	if spz.decode(&sdd) ~= spz.OK then return 91 end
	if not _near(gout[0].px as f64, -1.5, 1.0e-3) or not _near(gout[0].py as f64, 2.25, 1.0e-3) or not _near(gout[0].pz as f64, 0.5, 1.0e-3) then return 92 end
	if not _near(gout[0].sx as f64, -2.0, 0.07) or not _near(gout[0].sy as f64, 0.5, 0.07) or not _near(gout[0].sz as f64, 3.0, 0.07) then return 93 end
	if not _near(gout[0].alpha as f64, 0.8, 0.01) or not _near(gout[0].r as f64, 1.0, 0.01) or not _near(gout[0].g as f64, 0.5, 0.01) or not _near(gout[0].b as f64, 0.25, 0.01) then return 94 end
	if not _near(gout[0].qx as f64, 0.5, 0.01) or not _near(gout[0].qy as f64, -0.5, 0.01) or not _near(gout[0].qz as f64, 0.5, 0.01) or not _near(gout[0].qw as f64, 0.5, 0.01) then return 95 end
	if not _near(gout[1].px as f64, 3.0, 1.0e-3) or not _near(gout[1].py as f64, -0.75, 1.0e-3) or not _near(gout[1].pz as f64, -2.0, 1.0e-3) then return 96 end
	if not _near(gout[1].sx as f64, 1.5, 0.07) or not _near(gout[1].sy as f64, -3.5, 0.07) or not _near(gout[1].sz as f64, -0.25, 0.07) then return 97 end
	// Negative qw input must canonicalize to positive hemisphere (+x, -y, +z, +w)
	if not (gout[1].qx > 0.0) or not (gout[1].qy < 0.0) or not (gout[1].qz > 0.0) or not (gout[1].qw > 0.0) then return 98 end
	if not _near(gout[1].qx as f64, 0.2, 0.01) or not _near(gout[1].qy as f64, -0.4, 0.01) or not _near(gout[1].qz as f64, 0.6, 0.01) or not _near(gout[1].qw as f64, 0.663325, 0.01) then return 99 end
	if not _near(gout[2].qw as f64, 1.0, 0.01) or not _near(gout[2].qx as f64, 0.0, 0.01) then return 100 end

	// SPZ negative tests
	sed.dst_cap = sbound - 1
	if spz.encode(&sed) ~= spz.ERR_BUFFER then return 101 end
	sed.dst_cap = 512
	sdd.cap = 2
	if spz.decode(&sdd) ~= spz.ERR_BUFFER then return 102 end
	sdd.cap = 3
	if spz.decode_header(&sbuf[0], (slen as u64) - 1, &sh) == spz.OK then return 103 end
	if spz.decode_header(&sbuf[0], 10, &sh) == spz.OK then return 104 end
	local ssave: u8 = sbuf[0]
	sbuf[0] = 0x58
	if spz.probe(&sbuf[0], slen as u64) then return 105 end
	if spz.decode_header(&sbuf[0], slen as u64, &sh) == spz.OK then return 106 end
	sbuf[0] = ssave
	sbuf[4] = 3
	if spz.decode_header(&sbuf[0], slen as u64, &sh) == spz.OK then return 107 end
	sbuf[4] = 2
	sbuf[12] = 1
	if spz.decode_header(&sbuf[0], slen as u64, &sh) == spz.OK then return 108 end
	sbuf[12] = 0
	sbuf[13] = 11
	if spz.decode_header(&sbuf[0], slen as u64, &sh) == spz.OK then return 109 end
	sbuf[13] = 12
	sed.sh_degree = 1
	if spz.encode(&sed) ~= spz.ERR_INVALID then return 110 end
	sed.sh_degree = 0

	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_pvs.hydro" -o "$TMP/test_pvs.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/scene/ply.hydro" as ply
import "std/scene/vox.hydro" as vox
import "std/scene/spz.hydro" as spz
import "$TMP/test_pvs.asm" as tv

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

emit ply.text
emit vox.text
emit spz.text
emit tv.text

emit ply.rodata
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
echo "PASS: test_std_scene_ply_vox_spz (sysv_x64 & aapcs64)"
