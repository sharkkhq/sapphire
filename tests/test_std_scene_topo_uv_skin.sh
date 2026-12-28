#!/usr/bin/env bash
# tests/test_std_scene_topo_uv_skin.sh — Dual-Arch (sysv_x64 + aapcs64) verification of
# Wave 4B-1 Layer 1 modules: std/scene/{mesh_topo,uv_mikk,skin_ik}.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_scene_topo_uv_skin.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Checks ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/scene/mesh_topo.hydro" as topo
import "std/scene/uv_mikk.hydro" as uv
import "std/scene/skin_ik.hydro" as skin
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt"
		exit 1
	fi
done
for f in std/scene/mesh_topo.hydro std/scene/uv_mikk.hydro std/scene/skin_ik.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall (must be Layer 1 freestanding)"
		exit 1
	fi
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(vm\.alloc|alloc_rw|std/os)\b'; then
		echo "FAIL: $f references OS/allocation (must be Layer 1 freestanding)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding verified."

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
for f in std/scene/mesh_topo.hydro std/scene/uv_mikk.hydro std/scene/skin_ik.hydro; do
	"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$f"
done

echo "=== 3. Dual-Arch Runtime Tests (Topology/Normals/Weld + Tangents/UV + Skinning/IK) ==="
cat > "$TMP/test_tus.hydro" <<'EOF'
import "std/scene/mesh_topo.hydro" as topo
import "std/scene/uv_mikk.hydro" as uv
import "std/scene/skin_ik.hydro" as skin
import "std/math/f64_bits.hydro" as fb

region text

function _abs(x: f64): f64
	if x < 0.0 then return -x end
	return x
end

function _near(a: f64, b: f64, tol: f64): bool
	return _abs(a - b) <= tol
end

function _f64_bits(x: f64): u64
	local tmp: f64 = x
	local p: *const u64 = (&tmp) as *const u64
	return p[0]
end

function _bits_f64(b: u64): f64
	local tmp: u64 = b
	local p: *const f64 = (&tmp) as *const f64
	return p[0]
end

function _sqrt(x: f64): f64
	if x <= 0.0 then return 0.0 end
	return _bits_f64(fb.sqrt(_f64_bits(x)))
end

function _len3(x: f64, y: f64, z: f64): f64
	return _sqrt(x * x + y * y + z * z)
end

function _set_rotz_mat(m: *skin.Mat4, c: f64, s: f64, tx: f64, ty: f64, tz: f64)
	local cf: f32 = c as f32
	local sf: f32 = s as f32
	m.m[0] = cf;  m.m[1] = sf;  m.m[2] = 0.0; m.m[3] = 0.0
	m.m[4] = -sf; m.m[5] = cf;  m.m[6] = 0.0; m.m[7] = 0.0
	m.m[8] = 0.0; m.m[9] = 0.0; m.m[10] = 1.0; m.m[11] = 0.0
	m.m[12] = tx as f32; m.m[13] = ty as f32; m.m[14] = tz as f32; m.m[15] = 1.0
end

export function run_tests(): i64
	// ================= mesh_topo: closed unit cube =================
	local corners: [24]f32
	// 0..7 corners of [-0.5, 0.5]^3
	corners[0] = -0.5; corners[1] = -0.5; corners[2] = -0.5
	corners[3] =  0.5; corners[4] = -0.5; corners[5] = -0.5
	corners[6] =  0.5; corners[7] =  0.5; corners[8] = -0.5
	corners[9] = -0.5; corners[10] = 0.5; corners[11] = -0.5
	corners[12] = -0.5; corners[13] = -0.5; corners[14] = 0.5
	corners[15] =  0.5; corners[16] = -0.5; corners[17] = 0.5
	corners[18] =  0.5; corners[19] =  0.5; corners[20] = 0.5
	corners[21] = -0.5; corners[22] =  0.5; corners[23] = 0.5

	// 12 outward-CCW triangles over 8 shared verts
	local cidx: [36]u32
	cidx[0] = 4; cidx[1] = 5; cidx[2] = 6; cidx[3] = 4; cidx[4] = 6; cidx[5] = 7
	cidx[6] = 0; cidx[7] = 3; cidx[8] = 2; cidx[9] = 0; cidx[10] = 2; cidx[11] = 1
	cidx[12] = 1; cidx[13] = 2; cidx[14] = 6; cidx[15] = 1; cidx[16] = 6; cidx[17] = 5
	cidx[18] = 0; cidx[19] = 4; cidx[20] = 7; cidx[21] = 0; cidx[22] = 7; cidx[23] = 3
	cidx[24] = 3; cidx[25] = 7; cidx[26] = 6; cidx[27] = 3; cidx[28] = 6; cidx[29] = 2
	cidx[30] = 0; cidx[31] = 1; cidx[32] = 5; cidx[33] = 0; cidx[34] = 5; cidx[35] = 4

	local topo_scr: [256]u64
	local topo_buf: *u8 = (&topo_scr[0]) as *u8
	local need_ts: u64 = topo.topo_scratch_bytes(12)
	if need_ts ~= 1536 then return 1 end

	local td: topo.TopoDesc
	td.pos_xyz = &corners[0]
	td.indices = &cidx[0]
	td.vert_count = 8
	td.tri_count = 12
	td.scratch = topo_buf
	td.scratch_cap = need_ts

	local rep: topo.TopoReport
	if topo.analyze_topology(&td, &rep) ~= topo.OK then return 2 end
	if rep.vert_count ~= 8 or rep.tri_count ~= 12 then return 3 end
	// Triangulated cube: 18 unique edges (12 cube edges + 6 face diagonals), Euler 8 - 18 + 12 = 2.
	if rep.unique_edges ~= 18 then return 4 end
	if rep.boundary_edges ~= 0 or rep.non_manifold_edges ~= 0 then return 5 end
	if rep.degenerate_tris ~= 0 then return 6 end
	if rep.is_watertight ~= 1 or rep.is_manifold ~= 1 then return 7 end
	if rep.euler_chi ~= 2 then return 8 end
	if not _near(rep.signed_volume, 1.0, 1.0e-6) then return 9 end
	if not _near(rep.surface_area, 6.0, 1.0e-6) then return 10 end

	// Buffer cap too small must fail cleanly.
	td.scratch_cap = need_ts - 1
	if topo.analyze_topology(&td, &rep) ~= topo.ERR_BUFFER then return 11 end
	td.scratch_cap = need_ts

	// ================= mesh_topo: open quad =================
	local qpos: [12]f32
	qpos[0] = 0.0; qpos[1] = 0.0; qpos[2] = 0.0
	qpos[3] = 1.0; qpos[4] = 0.0; qpos[5] = 0.0
	qpos[6] = 1.0; qpos[7] = 1.0; qpos[8] = 0.0
	qpos[9] = 0.0; qpos[10] = 1.0; qpos[11] = 0.0
	local qidx: [6]u32
	qidx[0] = 0; qidx[1] = 1; qidx[2] = 2
	qidx[3] = 0; qidx[4] = 2; qidx[5] = 3
	local qd: topo.TopoDesc
	qd.pos_xyz = &qpos[0]
	qd.indices = &qidx[0]
	qd.vert_count = 4
	qd.tri_count = 2
	qd.scratch = topo_buf
	qd.scratch_cap = need_ts
	if topo.analyze_topology(&qd, &rep) ~= topo.OK then return 12 end
	if rep.unique_edges ~= 5 or rep.boundary_edges ~= 4 then return 13 end
	if rep.is_watertight ~= 0 or rep.is_manifold ~= 1 then return 14 end
	if rep.euler_chi ~= 1 then return 15 end
	if not _near(rep.surface_area, 1.0, 1.0e-6) then return 16 end

	// ================= mesh_topo: non-manifold 3-tri shared edge =================
	local npos: [15]f32
	npos[0] = 0.0; npos[1] = 0.0; npos[2] = 0.0
	npos[3] = 0.0; npos[4] = 0.0; npos[5] = 1.0
	npos[6] = 1.0; npos[7] = 0.0; npos[8] = 0.0
	npos[9] = -0.5; npos[10] = 0.8660254; npos[11] = 0.0
	npos[12] = -0.5; npos[13] = -0.8660254; npos[14] = 0.0
	local nidx: [9]u32
	nidx[0] = 0; nidx[1] = 1; nidx[2] = 2
	nidx[3] = 0; nidx[4] = 1; nidx[5] = 3
	nidx[6] = 0; nidx[7] = 1; nidx[8] = 4
	local nd: topo.TopoDesc
	nd.pos_xyz = &npos[0]
	nd.indices = &nidx[0]
	nd.vert_count = 5
	nd.tri_count = 3
	nd.scratch = topo_buf
	nd.scratch_cap = need_ts
	if topo.analyze_topology(&nd, &rep) ~= topo.OK then return 17 end
	if rep.non_manifold_edges ~= 1 or rep.boundary_edges ~= 6 then return 18 end
	if rep.unique_edges ~= 7 or rep.is_manifold ~= 0 then return 19 end

	// ================= mesh_topo: 24-vert cube weld -> 8 verts =================
	local fmap: [24]u32
	fmap[0] = 4; fmap[1] = 5; fmap[2] = 6; fmap[3] = 7
	fmap[4] = 0; fmap[5] = 3; fmap[6] = 2; fmap[7] = 1
	fmap[8] = 1; fmap[9] = 2; fmap[10] = 6; fmap[11] = 5
	fmap[12] = 0; fmap[13] = 4; fmap[14] = 7; fmap[15] = 3
	fmap[16] = 3; fmap[17] = 7; fmap[18] = 6; fmap[19] = 2
	fmap[20] = 0; fmap[21] = 1; fmap[22] = 5; fmap[23] = 4
	local wpos: [72]f32
	local widx: [36]u32
	local f: u32 = 0
	while f < 6 do
		local b: u32 = f * 4
		local j: u32 = 0
		while j < 4 do
			local c: u32 = fmap[b + j]
			wpos[(b + j) * 3] = corners[c * 3]
			wpos[(b + j) * 3 + 1] = corners[c * 3 + 1]
			wpos[(b + j) * 3 + 2] = corners[c * 3 + 2]
			j += 1
		end
		widx[f * 6] = b
		widx[f * 6 + 1] = b + 1
		widx[f * 6 + 2] = b + 2
		widx[f * 6 + 3] = b
		widx[f * 6 + 4] = b + 2
		widx[f * 6 + 5] = b + 3
		f += 1
	end
	local weld_scr: [512]u64
	local weld_buf: *u8 = (&weld_scr[0]) as *u8
	local need_ws: u64 = topo.weld_scratch_bytes(24)
	if need_ws ~= 1984 then return 20 end
	local outw: [72]f32
	local remap: [24]u32
	local wd: topo.WeldDesc
	wd.pos_xyz = &wpos[0]
	wd.vert_count = 24
	wd.tri_count = 12
	wd.eps = 1.0e-5
	wd._pad = 0
	wd.indices = &widx[0]
	wd.remap = &remap[0]
	wd.out_pos_xyz = &outw[0]
	wd.scratch = weld_buf
	wd.scratch_cap = need_ws
	local welded: i64 = topo.weld_vertices(&wd)
	if welded ~= 8 then return 21 end
	// Remapped cube must analyze as watertight with Euler 2.
	local swd: topo.TopoDesc
	swd.pos_xyz = &outw[0]
	swd.indices = &widx[0]
	swd.vert_count = 8
	swd.tri_count = 12
	swd.scratch = topo_buf
	swd.scratch_cap = need_ts
	if topo.analyze_topology(&swd, &rep) ~= topo.OK then return 22 end
	if rep.is_watertight ~= 1 or rep.euler_chi ~= 2 or rep.unique_edges ~= 18 then return 23 end
	// Weld with insufficient scratch -> ERR_BUFFER.
	wd.scratch_cap = need_ws - 1
	if topo.weld_vertices(&wd) ~= topo.ERR_BUFFER then return 24 end

	// ================= mesh_topo: smooth area-weighted vertex normals =================
	local nx: [8]f64
	local ny: [8]f64
	local nz: [8]f64
	local nf32: [24]f32
	local nmd: topo.NormalsDesc
	nmd.pos_xyz = &corners[0]
	nmd.indices = &cidx[0]
	nmd.vert_count = 8
	nmd.tri_count = 12
	nmd.nx = &nx[0]
	nmd.ny = &ny[0]
	nmd.nz = &nz[0]
	nmd.out_f32 = &nf32[0]
	if topo.compute_vertex_normals(&nmd) ~= topo.OK then return 25 end
	local k: u32 = 0
	while k < 8 do
		local ll: f64 = _len3(nx[k], ny[k], nz[k])
		if not _near(ll, 1.0, 1.0e-5) then return 26 end
		local fl: f64 = _len3(nf32[k * 3] as f64, nf32[k * 3 + 1] as f64, nf32[k * 3 + 2] as f64)
		if not _near(fl, 1.0, 1.0e-4) then return 27 end
		k += 1
	end
	// Corner 0 = (-0.5,-0.5,-0.5) smooth normal = (-1,-1,-1)/sqrt(3)
	local inv_s3: f64 = 0.5773502691896258
	if not _near(nx[0], -inv_s3, 1.0e-5) then return 28 end
	if not _near(ny[0], -inv_s3, 1.0e-5) then return 29 end
	if not _near(nz[0], -inv_s3, 1.0e-5) then return 30 end
	// f32-only mode matches planar mode.
	local nf32b: [24]f32
	nmd.nx = 0 as *f64
	nmd.ny = 0 as *f64
	nmd.nz = 0 as *f64
	nmd.out_f32 = &nf32b[0]
	if topo.compute_vertex_normals(&nmd) ~= topo.OK then return 31 end
	k = 0
	while k < 24 do
		if not _near(nf32[k] as f64, nf32b[k] as f64, 1.0e-4) then return 32 end
		k += 1
	end

	// ================= uv_mikk: unit quad tangents =================
	local upos: [12]f32
	upos[0] = 0.0; upos[1] = 0.0; upos[2] = 0.0
	upos[3] = 1.0; upos[4] = 0.0; upos[5] = 0.0
	upos[6] = 1.0; upos[7] = 1.0; upos[8] = 0.0
	upos[9] = 0.0; upos[10] = 1.0; upos[11] = 0.0
	local unrm: [12]f32
	local uv_uv: [8]f32
	local ui: [6]u32
	local vi: u32 = 0
	while vi < 4 do
		unrm[vi * 3] = 0.0
		unrm[vi * 3 + 1] = 0.0
		unrm[vi * 3 + 2] = 1.0
		vi += 1
	end
	uv_uv[0] = 0.0; uv_uv[1] = 0.0
	uv_uv[2] = 1.0; uv_uv[3] = 0.0
	uv_uv[4] = 1.0; uv_uv[5] = 1.0
	uv_uv[6] = 0.0; uv_uv[7] = 1.0
	ui[0] = 0; ui[1] = 1; ui[2] = 2
	ui[3] = 0; ui[4] = 2; ui[5] = 3
	local tann_scr: [16]u64
	local tann_buf: *u8 = (&tann_scr[0]) as *u8
	local tan4: [16]f32
	local tgd: uv.TangentDesc
	tgd.pos_xyz = &upos[0]
	tgd.norm_xyz = &unrm[0]
	tgd.uv = &uv_uv[0]
	tgd.indices = &ui[0]
	tgd.vert_count = 4
	tgd.tri_count = 2
	tgd.out_tan4 = &tan4[0]
	tgd.scratch = tann_buf
	if uv.tangent_scratch_bytes(4) ~= 96 then return 33 end
	if uv.compute_tangents(&tgd) ~= uv.OK then return 34 end
	vi = 0
	while vi < 4 do
		local tx: f64 = tan4[vi * 4] as f64
		local ty: f64 = tan4[vi * 4 + 1] as f64
		local tz: f64 = tan4[vi * 4 + 2] as f64
		local wv: f64 = tan4[vi * 4 + 3] as f64
		if not _near(_len3(tx, ty, tz), 1.0, 1.0e-5) then return 35 end
		if not _near(tx, 1.0, 1.0e-5) or not _near(ty, 0.0, 1.0e-5) or not _near(tz, 0.0, 1.0e-5) then return 36 end
		if not _near(wv, 1.0, 1.0e-6) then return 37 end
		vi += 1
	end

	// ================= uv_mikk: mirrored UV handedness w = -1 =================
	uv_uv[0] = 0.0; uv_uv[1] = 0.0
	uv_uv[2] = -1.0; uv_uv[3] = 0.0
	uv_uv[4] = -1.0; uv_uv[5] = 1.0
	uv_uv[6] = 0.0; uv_uv[7] = 1.0
	if uv.compute_tangents(&tgd) ~= uv.OK then return 38 end
	vi = 0
	while vi < 4 do
		local tx2: f64 = tan4[vi * 4] as f64
		local ty2: f64 = tan4[vi * 4 + 1] as f64
		local tz2: f64 = tan4[vi * 4 + 2] as f64
		local wv2: f64 = tan4[vi * 4 + 3] as f64
		if not _near(_len3(tx2, ty2, tz2), 1.0, 1.0e-5) then return 39 end
		if not _near(wv2, -1.0, 1.0e-6) then return 40 end
		vi += 1
	end

	// ================= uv_mikk: degenerate UV fallback =================
	local duv: [8]f32
	vi = 0
	while vi < 8 do
		duv[vi] = 0.0
		vi += 1
	end
	tgd.uv = &duv[0]
	if uv.compute_tangents(&tgd) ~= uv.OK then return 41 end
	vi = 0
	while vi < 4 do
		local tx3: f64 = tan4[vi * 4] as f64
		local ty3: f64 = tan4[vi * 4 + 1] as f64
		local tz3: f64 = tan4[vi * 4 + 2] as f64
		if not _near(_len3(tx3, ty3, tz3), 1.0, 1.0e-5) then return 42 end
		// orthogonal to +Z normal => tz == 0
		if not _near(tz3, 0.0, 1.0e-6) then return 43 end
		vi += 1
	end

	// ================= uv_mikk: box & spherical projections =================
	local pbox: [12]f32
	pbox[0] = 2.0; pbox[1] = 3.0; pbox[2] = 4.0
	pbox[3] = -2.0; pbox[4] = 3.0; pbox[5] = 4.0
	pbox[6] = 1.0; pbox[7] = 2.0; pbox[8] = 3.0
	pbox[9] = 1.0; pbox[10] = 2.0; pbox[11] = -3.0
	local nbox: [12]f32
	nbox[0] = 1.0; nbox[1] = 0.0; nbox[2] = 0.0
	nbox[3] = -1.0; nbox[4] = 0.0; nbox[5] = 0.0
	nbox[6] = 0.0; nbox[7] = 1.0; nbox[8] = 0.0
	nbox[9] = 0.0; nbox[10] = 0.0; nbox[11] = -1.0
	local boxuv: [8]f32
	if uv.project_uv_box(&pbox[0], &nbox[0], 4, 0.25, &boxuv[0]) ~= uv.OK then return 44 end
	if not _near(boxuv[0] as f64, -1.0, 1.0e-5) or not _near(boxuv[1] as f64, 0.75, 1.0e-5) then return 45 end
	if not _near(boxuv[2] as f64, 1.0, 1.0e-5) or not _near(boxuv[3] as f64, 0.75, 1.0e-5) then return 46 end
	if not _near(boxuv[4] as f64, 0.25, 1.0e-5) or not _near(boxuv[5] as f64, -0.75, 1.0e-5) then return 47 end
	if not _near(boxuv[6] as f64, -0.25, 1.0e-5) or not _near(boxuv[7] as f64, 0.5, 1.0e-5) then return 48 end

	local spos: [15]f32
	spos[0] = 1.0; spos[1] = 0.0; spos[2] = 0.0
	spos[3] = 0.0; spos[4] = 1.0; spos[5] = 0.0
	spos[6] = 0.0; spos[7] = -1.0; spos[8] = 0.0
	spos[9] = 0.0; spos[10] = 0.0; spos[11] = 1.0
	spos[12] = 0.0; spos[13] = 0.0; spos[14] = -1.0
	local suv: [10]f32
	if uv.project_uv_spherical(&spos[0], 5, &suv[0]) ~= uv.OK then return 49 end
	if not _near(suv[0] as f64, 0.5, 1.0e-5) or not _near(suv[1] as f64, 0.5, 1.0e-5) then return 50 end
	if not _near(suv[3] as f64, 0.0, 1.0e-5) then return 51 end
	if not _near(suv[5] as f64, 1.0, 1.0e-5) then return 52 end
	if not _near(suv[6] as f64, 0.75, 1.0e-5) then return 53 end
	if not _near(suv[8] as f64, 0.25, 1.0e-5) or not _near(suv[9] as f64, 0.5, 1.0e-5) then return 54 end

	// ================= skin_ik: LBS + DQS rigid parity =================
	local m90: skin.Mat4
	_set_rotz_mat(&m90, 0.0, 1.0, 10.0, 20.0, 30.0)
	local inpos: [3]f32
	inpos[0] = 1.0; inpos[1] = 2.0; inpos[2] = 3.0
	local innrm: [3]f32
	innrm[0] = 1.0; innrm[1] = 0.0; innrm[2] = 0.0
	local jidx: [4]u16
	jidx[0] = 0; jidx[1] = 0; jidx[2] = 0; jidx[3] = 0
	local jwt: [4]f32
	jwt[0] = 0.25; jwt[1] = 0.25; jwt[2] = 0.25; jwt[3] = 0.25
	local outpos: [3]f32
	local outnrm: [3]f32
	local ld: skin.LbsDesc
	ld.in_pos = &inpos[0]
	ld.in_nrm = &innrm[0]
	ld.out_pos = &outpos[0]
	ld.out_nrm = &outnrm[0]
	ld.joint_idx = &jidx[0]
	ld.joint_wt = &jwt[0]
	ld.bone_mats = &m90
	ld.vert_count = 1
	ld.bone_count = 1
	if skin.skin_lbs(&ld) ~= skin.OK then return 55 end
	if not _near(outpos[0] as f64, 8.0, 1.0e-4) then return 56 end
	if not _near(outpos[1] as f64, 21.0, 1.0e-4) then return 57 end
	if not _near(outpos[2] as f64, 33.0, 1.0e-4) then return 58 end
	if not _near(outnrm[0] as f64, 0.0, 1.0e-4) or not _near(outnrm[1] as f64, 1.0, 1.0e-4) then return 59 end

	local dq: skin.DualQuat
	skin.mat4_to_dual_quat(&m90, &dq)
	// Real part is [0, 0, sin45, cos45].
	if not _near(dq.real[2] as f64, 0.70710678, 1.0e-4) or not _near(dq.real[3] as f64, 0.70710678, 1.0e-4) then return 60 end

	local doutp: [3]f32
	local doutn: [3]f32
	local dd: skin.DqsDesc
	dd.in_pos = &inpos[0]
	dd.in_nrm = &innrm[0]
	dd.out_pos = &doutp[0]
	dd.out_nrm = &doutn[0]
	dd.joint_idx = &jidx[0]
	dd.joint_wt = &jwt[0]
	dd.bone_dqs = 0 as *const skin.DualQuat
	dd.bone_mats = &m90
	dd.vert_count = 1
	dd.bone_count = 1
	if skin.skin_dqs(&dd) ~= skin.OK then return 61 end
	if not _near(doutp[0] as f64, outpos[0] as f64, 1.0e-4) then return 62 end
	if not _near(doutp[1] as f64, outpos[1] as f64, 1.0e-4) then return 63 end
	if not _near(doutp[2] as f64, outpos[2] as f64, 1.0e-4) then return 64 end
	if not _near(doutn[1] as f64, 1.0, 1.0e-4) then return 65 end
	// Precomputed DQ path also matches.
	dd.bone_dqs = &dq
	dd.bone_mats = 0 as *const skin.Mat4
	if skin.skin_dqs(&dd) ~= skin.OK then return 66 end
	if not _near(doutp[0] as f64, 8.0, 1.0e-4) or not _near(doutp[1] as f64, 21.0, 1.0e-4) then return 67 end

	// Strict bone index bounds + zero weight rejection.
	jidx[0] = 1
	if skin.skin_lbs(&ld) ~= skin.ERR_INVALID then return 68 end
	jidx[0] = 0
	local zw: [4]f32
	zw[0] = 0.0; zw[1] = 0.0; zw[2] = 0.0; zw[3] = 0.0
	ld.joint_wt = &zw[0]
	if skin.skin_lbs(&ld) ~= skin.ERR_INVALID then return 69 end

	// ================= skin_ik: DQS hemisphere alignment with negated bone DQ =================
	local dqs2: [2]skin.DualQuat
	dqs2[0] = dq
	// Manually negate all 8 components of the same dual quaternion.
	dqs2[1].real[0] = -dq.real[0]
	dqs2[1].real[1] = -dq.real[1]
	dqs2[1].real[2] = -dq.real[2]
	dqs2[1].real[3] = -dq.real[3]
	dqs2[1].dual[0] = -dq.dual[0]
	dqs2[1].dual[1] = -dq.dual[1]
	dqs2[1].dual[2] = -dq.dual[2]
	dqs2[1].dual[3] = -dq.dual[3]
	local j2i: [4]u16
	j2i[0] = 0; j2i[1] = 1; j2i[2] = 0; j2i[3] = 0
	local j2w: [4]f32
	j2w[0] = 0.3; j2w[1] = 0.3; j2w[2] = 0.0; j2w[3] = 0.0
	dd.joint_idx = &j2i[0]
	dd.joint_wt = &j2w[0]
	dd.bone_dqs = &dqs2[0]
	dd.bone_mats = 0 as *const skin.Mat4
	dd.bone_count = 2
	if skin.skin_dqs(&dd) ~= skin.OK then return 70 end
	if not _near(doutp[0] as f64, 8.0, 1.0e-4) then return 71 end
	if not _near(doutp[1] as f64, 21.0, 1.0e-4) then return 72 end
	if not _near(doutp[2] as f64, 33.0, 1.0e-4) then return 73 end

	// ================= skin_ik: 180-deg twist DQS volume preservation =================
	local m0: skin.Mat4
	_set_rotz_mat(&m0, 1.0, 0.0, 0.0, 0.0, 0.0)
	local m180: skin.Mat4
	_set_rotz_mat(&m180, -1.0, 0.0, 0.0, 0.0, 0.0)
	local twist_mats: [2]skin.Mat4
	twist_mats[0] = m0
	twist_mats[1] = m180
	local tp: [3]f32
	tp[0] = 1.0; tp[1] = 0.0; tp[2] = 0.0
	local tn: [3]f32
	tn[0] = 1.0; tn[1] = 0.0; tn[2] = 0.0
	local to: [3]f32
	local ton: [3]f32
	local tji: [4]u16
	tji[0] = 0; tji[1] = 1; tji[2] = 0; tji[3] = 0
	local tjw: [4]f32
	tjw[0] = 0.5; tjw[1] = 0.5; tjw[2] = 0.0; tjw[3] = 0.0
	local tdd: skin.DqsDesc
	tdd.in_pos = &tp[0]
	tdd.in_nrm = &tn[0]
	tdd.out_pos = &to[0]
	tdd.out_nrm = &ton[0]
	tdd.joint_idx = &tji[0]
	tdd.joint_wt = &tjw[0]
	tdd.bone_dqs = 0 as *const skin.DualQuat
	tdd.bone_mats = &twist_mats[0]
	tdd.vert_count = 1
	tdd.bone_count = 2
	if skin.skin_dqs(&tdd) ~= skin.OK then return 74 end
	// LBS collapses to origin; DQS rotates 90 deg keeping radius 1.
	if not _near(to[0] as f64, 0.0, 1.0e-4) or not _near(to[1] as f64, 1.0, 1.0e-4) or not _near(to[2] as f64, 0.0, 1.0e-4) then return 75 end
	// Corresponding LBS candy-wrapper collapse sanity check.
	local tl: skin.LbsDesc
	tl.in_pos = &tp[0]
	tl.in_nrm = &tn[0]
	tl.out_pos = &to[0]
	tl.out_nrm = &ton[0]
	tl.joint_idx = &tji[0]
	tl.joint_wt = &tjw[0]
	tl.bone_mats = &twist_mats[0]
	tl.vert_count = 1
	tl.bone_count = 2
	if skin.skin_lbs(&tl) ~= skin.OK then return 76 end
	if not _near(to[0] as f64, 0.0, 1.0e-4) then return 77 end

	// ================= skin_ik: 2-bone analytical IK =================
	local ikd: skin.TwoBoneIkDesc
	ikd.root[0] = 0.0; ikd.root[1] = 0.0; ikd.root[2] = 0.0
	ikd.mid[0] = 1.0; ikd.mid[1] = 0.0; ikd.mid[2] = 0.0
	ikd.end_pos[0] = 2.0; ikd.end_pos[1] = 0.0; ikd.end_pos[2] = 0.0
	ikd.target[0] = 1.0; ikd.target[1] = 1.0; ikd.target[2] = 0.0
	ikd.pole_vec[0] = 0.0; ikd.pole_vec[1] = -1.0; ikd.pole_vec[2] = 0.0
	local iko: skin.TwoBoneIkOut
	if skin.solve_ik_two_bone(&ikd, &iko) ~= skin.OK then return 78 end
	if not _near(iko.mid_pos[0], 1.0, 1.0e-9) or not _near(iko.mid_pos[1], 0.0, 1.0e-9) then return 79 end
	if not _near(iko.end_pos[0], 1.0, 1.0e-9) or not _near(iko.end_pos[1], 1.0, 1.0e-9) then return 80 end
	local l1c: f64 = _len3(iko.mid_pos[0], iko.mid_pos[1], iko.mid_pos[2])
	local l2c: f64 = _len3(iko.end_pos[0] - iko.mid_pos[0], iko.end_pos[1] - iko.mid_pos[1], iko.end_pos[2] - iko.mid_pos[2])
	if not _near(l1c, 1.0, 1.0e-9) or not _near(l2c, 1.0, 1.0e-9) then return 81 end
	// Unreachable target clamps to full extension.
	ikd.target[0] = 10.0; ikd.target[1] = 0.0; ikd.target[2] = 0.0
	if skin.solve_ik_two_bone(&ikd, &iko) ~= skin.OK then return 82 end
	if not _near(iko.end_pos[0], 2.0, 1.0e-9) or not _near(iko.end_pos[1], 0.0, 1.0e-9) then return 83 end
	if not _near(iko.mid_pos[0], 1.0, 1.0e-9) then return 84 end
	// Degenerate zero-length bone rejected.
	ikd.mid[0] = 0.0
	if skin.solve_ik_two_bone(&ikd, &iko) ~= skin.ERR_INVALID then return 85 end

	// ================= skin_ik: FABRIK 4-joint chain =================
	local fab: [12]f32
	fab[0] = 0.0; fab[1] = 0.0; fab[2] = 0.0
	fab[3] = 1.0; fab[4] = 0.0; fab[5] = 0.0
	fab[6] = 2.0; fab[7] = 0.0; fab[8] = 0.0
	fab[9] = 3.0; fab[10] = 0.0; fab[11] = 0.0
	local flen: [3]f32
	flen[0] = 1.0; flen[1] = 1.0; flen[2] = 1.0
	local fd: skin.FabrikDesc
	fd.joints_xyz = &fab[0]
	fd.bone_lengths = &flen[0]
	fd.joint_count = 4
	fd.max_iter = 32
	fd.tolerance = 1.0e-4
	fd.target[0] = 1.5; fd.target[1] = 1.5; fd.target[2] = 0.0
	if skin.solve_ik_fabrik(&fd) ~= skin.OK then return 86 end
	if not _near(fab[0] as f64, 0.0, 1.0e-5) or not _near(fab[1] as f64, 0.0, 1.0e-5) then return 87 end
	local tipd: f64 = _len3((fab[9] as f64) - 1.5, (fab[10] as f64) - 1.5, fab[11] as f64)
	if tipd > 2.0e-3 then return 88 end
	local seg: u32 = 0
	while seg < 3 do
		local sx: f64 = (fab[(seg + 1) * 3] as f64) - (fab[seg * 3] as f64)
		local sy: f64 = (fab[(seg + 1) * 3 + 1] as f64) - (fab[seg * 3 + 1] as f64)
		local sz: f64 = (fab[(seg + 1) * 3 + 2] as f64) - (fab[seg * 3 + 2] as f64)
		if not _near(_len3(sx, sy, sz), 1.0, 2.0e-3) then return 89 end
		seg += 1
	end
	// Unreachable chain stretches straight toward target with exact lengths.
	local fab2: [12]f32
	fab2[0] = 0.0; fab2[1] = 0.0; fab2[2] = 0.0
	fab2[3] = 1.0; fab2[4] = 0.0; fab2[5] = 0.0
	fab2[6] = 2.0; fab2[7] = 0.0; fab2[8] = 0.0
	fab2[9] = 3.0; fab2[10] = 0.0; fab2[11] = 0.0
	local fd2: skin.FabrikDesc
	fd2.joints_xyz = &fab2[0]
	fd2.bone_lengths = &flen[0]
	fd2.joint_count = 4
	fd2.max_iter = 16
	fd2.tolerance = 1.0e-4
	fd2.target[0] = 0.0; fd2.target[1] = 10.0; fd2.target[2] = 0.0
	if skin.solve_ik_fabrik(&fd2) ~= skin.OK then return 90 end
	if not _near(fab2[9] as f64, 0.0, 1.0e-4) or not _near(fab2[10] as f64, 3.0, 1.0e-4) then return 91 end
	// n < 2 rejected.
	fd2.joint_count = 1
	if skin.solve_ik_fabrik(&fd2) ~= skin.ERR_INVALID then return 92 end

	return 0
end

end
EOF

"$HYDRO" compile -t portable --reproducible "$TMP/test_tus.hydro" -o "$TMP/test_tus.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/scene/mesh_topo.hydro" as topo
import "std/scene/uv_mikk.hydro" as uv
import "std/scene/skin_ik.hydro" as skin
import "std/math/f64_bits.hydro" as fb
import "$TMP/test_tus.asm" as tv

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

emit topo.text
emit uv.text
emit skin.text
emit fb.text
emit tv.text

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
echo "PASS: test_std_scene_topo_uv_skin (sysv_x64 & aapcs64)"
