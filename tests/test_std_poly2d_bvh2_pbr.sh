#!/usr/bin/env bash
# tests/test_std_poly2d_bvh2_pbr.sh — Dual-Arch (sysv_x64 + aapcs64) verification of
# std/math/poly2d, std/scene/bvh2, and std/scene/pbr_bsdf
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_poly2d_bvh2_pbr.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Checks ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/math/poly2d.hydro" as poly
import "std/scene/bvh2.hydro" as bvh
import "std/scene/pbr_bsdf.hydro" as pbr
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt"
		exit 1
	fi
done
for f in std/math/poly2d.hydro std/scene/bvh2.hydro std/scene/pbr_bsdf.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall (must be Layer 1 freestanding)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding verified."

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
for f in std/math/poly2d.hydro std/scene/bvh2.hydro std/scene/pbr_bsdf.hydro; do
	"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$f"
done

echo "=== 3. Dual-Arch Runtime Verification (poly2d + bvh2 + pbr_bsdf) ==="
cat > "$TMP/test_w4a.hydro" <<'EOF'
import "std/math/poly2d.hydro" as poly
import "std/scene/bvh2.hydro" as bvh
import "std/scene/pbr_bsdf.hydro" as pbr

region text

function _abs(x: f64): f64
	if x < 0.0 then return -x end
	return x
end

export function run_tests(): i64
	// --- 1. poly2d: signed area, centroid, bridge_hole, earclip, halfplane clip, convex hull ---
	// 10x10 outer square (CCW, area=100) minus 4x4 centered square hole (CW, area=-16) => area=84
	local outer: [8]f64
	outer[0] = 0.0; outer[1] = 0.0
	outer[2] = 10.0; outer[3] = 0.0
	outer[4] = 10.0; outer[5] = 10.0
	outer[6] = 0.0; outer[7] = 10.0
	if _abs(poly.signed_area(&outer[0], 4) - 100.0) > 1.0e-9 then return 1 end
	local cx: f64 = 0.0; local cy: f64 = 0.0
	if poly.polygon_centroid(&outer[0], 4, &cx, &cy) ~= poly.OK then return 2 end
	if _abs(cx - 5.0) > 1.0e-9 or _abs(cy - 5.0) > 1.0e-9 then return 3 end
	if not poly.point_in_poly(5.0, 5.0, &outer[0], 4) then return 4 end
	if poly.point_in_poly(15.0, 5.0, &outer[0], 4) then return 5 end

	local hole: [8]f64
	// CW inner square [3,7]x[3,7]
	hole[0] = 3.0; hole[1] = 3.0
	hole[2] = 3.0; hole[3] = 7.0
	hole[4] = 7.0; hole[5] = 7.0
	hole[6] = 7.0; hole[7] = 3.0
	local merged: [32]f64
	local bd: poly.BridgeHoleDesc
	bd.outer_xy = &outer[0]; bd.outer_n = 4
	bd.hole_xy = &hole[0]; bd.hole_n = 4
	bd.out_xy = &merged[0]; bd.out_cap = 16
	local mn: i64 = poly.bridge_hole(&bd)
	if mn ~= 10 then return 6 end
	if _abs(poly.signed_area(&merged[0], mn as u32) - 84.0) > 1.0e-9 then return 7 end

	// Triangulate bridged polygon -> 8 triangles summing to exact area 84.0
	local tris: [36]u32
	local scr: [512]u8
	local ed: poly.EarclipDesc
	ed.pts_xy = &merged[0]; ed.n = mn as u32
	ed.out_tris = &tris[0]; ed.tri_cap = 12
	ed.scratch = &scr[0]; ed.scratch_cap = 512
	local tc: i64 = poly.triangulate_earclip(&ed)
	if tc ~= 8 then return 8 end
	local t_area: f64 = 0.0
	for k in 0 ..< (tc as u64) do
		local a: u64 = tris[k * 3] as u64
		local b: u64 = tris[k * 3 + 1] as u64
		local c: u64 = tris[k * 3 + 2] as u64
		local ax: f64 = merged[a * 2]; local ay: f64 = merged[a * 2 + 1]
		local bx: f64 = merged[b * 2]; local by: f64 = merged[b * 2 + 1]
		local cx2: f64 = merged[c * 2]; local cy2: f64 = merged[c * 2 + 1]
		t_area += 0.5 * ((bx - ax) * (cy2 - ay) - (by - ay) * (cx2 - ax))
	end
	if _abs(t_area - 84.0) > 1.0e-6 then return 9 end

	// Clip outer square with x <= 4.0 -> 4x10 rectangle (area=40)
	local clipped: [16]f64
	local cd: poly.ClipHalfplaneDesc
	cd.in_xy = &outer[0]; cd.in_n = 4
	cd.out_xy = &clipped[0]; cd.out_cap = 8
	cd.nx = 1.0; cd.ny = 0.0; cd.d = 4.0
	local cn: i64 = poly.clip_halfplane(&cd)
	if cn ~= 4 or _abs(poly.signed_area(&clipped[0], 4) - 40.0) > 1.0e-9 then return 10 end

	// Convex hull of 6 points (4 corners + 2 interior) -> 4 hull vertices
	local pts: [12]f64
	pts[0] = 2.0; pts[1] = 2.0   // interior
	pts[2] = 0.0; pts[3] = 0.0
	pts[4] = 5.0; pts[5] = 0.0
	pts[6] = 3.0; pts[7] = 1.0   // interior
	pts[8] = 5.0; pts[9] = 5.0
	pts[10] = 0.0; pts[11] = 5.0
	local hidx: [8]u32
	local hd: poly.ConvexHullDesc
	hd.pts_xy = &pts[0]; hd.n = 6
	hd.out_idx = &hidx[0]; hd.out_cap = 8
	hd.scratch = &scr[0]; hd.scratch_cap = 512
	local hn: i64 = poly.convex_hull(&hd)
	if hn ~= 4 then return 11 end

	// --- 2. bvh2: build SAH BVH2 over 4 staggered quads (8 triangles), trace closest/any/AABB ---
	local vx: [16]f64; local vy: [16]f64; local vz: [16]f64
	local i0: [8]u32; local i1: [8]u32; local i2: [8]u32
	for q in 0 ..< 4 do
		local z: f64 = 2.0 + (q as f64) * 3.0
		local vb: u64 = (q as u64) * 4
		vx[vb]     = -1.0; vy[vb]     = -1.0; vz[vb]     = z
		vx[vb + 1] =  1.0; vy[vb + 1] = -1.0; vz[vb + 1] = z
		vx[vb + 2] =  1.0; vy[vb + 2] =  1.0; vz[vb + 2] = z
		vx[vb + 3] = -1.0; vy[vb + 3] =  1.0; vz[vb + 3] = z
		local tb: u64 = (q as u64) * 2
		i0[tb]     = vb as u32; i1[tb]     = (vb + 1) as u32; i2[tb]     = (vb + 2) as u32
		i0[tb + 1] = vb as u32; i1[tb + 1] = (vb + 2) as u32; i2[tb + 1] = (vb + 3) as u32
	end
	local tacc: [8]bvh.TriAccel
	local btd: bvh.BuildTrisDesc
	btd.vx = &vx[0]; btd.vy = &vy[0]; btd.vz = &vz[0]
	btd.i0 = &i0[0]; btd.i1 = &i1[0]; btd.i2 = &i2[0]
	btd.vert_count = 16; btd.tri_count = 8; btd.out_tris = &tacc[0]
	if bvh.build_tri_accel(&btd) ~= bvh.OK then return 20 end

	local nodes: [16]bvh.Bvh2Node
	local tidx: [8]u32
	local bscr: [2048]u8
	local ncnt: u32 = 0
	local bbd: bvh.Bvh2BuildDesc
	bbd.tris = &tacc[0]; bbd.tri_count = 8
	bbd.nodes_out = &nodes[0]; bbd.node_cap = 16
	bbd.tri_idx_out = &tidx[0]
	bbd.scratch = &bscr[0]; bbd.scratch_cap = 2048
	bbd.out_node_cnt = &ncnt
	if bvh.build_bvh2(&bbd) ~= bvh.OK then return 21 end
	if ncnt < 3 then return 22 end

	// Ray from (0.2, 0.1, 0.0) toward +Z must hit nearest quad at z=2.0 (t=2.0, tri_id=0)
	local rq: bvh.RayQueryDesc
	rq.nodes = &nodes[0]; rq.tris = &tacc[0]; rq.tri_indices = &tidx[0]; rq.node_count = ncnt
	rq.orig[0] = 0.2; rq.orig[1] = 0.1; rq.orig[2] = 0.0; rq.t_min = 0.001
	rq.dir[0] = 0.0; rq.dir[1] = 0.0; rq.dir[2] = 1.0; rq.t_max = 100.0
	local rh: bvh.RayHit
	if not bvh.hit_closest(&rq, &rh) then return 23 end
	if _abs((rh.t as f64) - 2.0) > 1.0e-4 or rh.tri_id ~= 0 then return 24 end
	if not bvh.hit_any(&rq) then return 25 end

	// Miss ray outside quad bounds
	rq.orig[0] = 5.0
	if bvh.hit_any(&rq) then return 26 end

	// AABB query covering only quad 1 (z=5.0) -> exactly 2 triangles
	local oids: [8]u32
	local aq: bvh.AabbQueryDesc
	aq.nodes = &nodes[0]; aq.tris = &tacc[0]; aq.tri_indices = &tidx[0]; aq.node_count = ncnt
	aq.out_ids = &oids[0]; aq.out_cap = 8
	aq.qmin[0] = -0.5; aq.qmin[1] = -0.5; aq.qmin[2] = 4.5
	aq.qmax[0] =  0.5; aq.qmax[1] =  0.5; aq.qmax[2] = 5.5
	local found: i64 = bvh.query_aabb(&aq)
	if found ~= 2 then return 27 end

	// --- 3. pbr_bsdf: ONB, Fresnel, MIS, reciprocity, importance sampling ---
	local n: [3]f64; n[0] = 0.0; n[1] = 0.0; n[2] = 1.0
	local ot: [3]f64; local ob: [3]f64
	pbr.make_onb(&n[0], &ot[0], &ob[0])
	if _abs(ot[0] * ot[0] + ot[1] * ot[1] + ot[2] * ot[2] - 1.0) > 1.0e-9 then return 30 end
	if _abs(ot[0] * ob[0] + ot[1] * ob[1] + ot[2] * ob[2]) > 1.0e-9 then return 31 end

	if _abs(pbr.fresnel_schlick(0.0, 0.04) - 1.0) > 1.0e-9 then return 32 end
	if _abs(pbr.fresnel_schlick(1.0, 0.04) - 0.04) > 1.0e-9 then return 33 end
	if _abs(pbr.power_heuristic(2.0, 3.0) + pbr.power_heuristic(3.0, 2.0) - 1.0) > 1.0e-9 then return 34 end

	local mat: pbr.Material
	mat.base_rgb[0] = 0.7; mat.base_rgb[1] = 0.3; mat.base_rgb[2] = 0.2
	mat.metallic = 0.2; mat.roughness = 0.35; mat.ior = 1.5
	mat.clearcoat = 0.4; mat.clearcoat_rough = 0.1
	mat.sheen_rgb[0] = 0.1; mat.sheen_rgb[1] = 0.1; mat.sheen_rgb[2] = 0.1; mat.sheen_rough = 0.5
	mat.edge_tint[0] = 0.9; mat.edge_tint[1] = 0.8; mat.edge_tint[2] = 0.7

	// Helmholtz reciprocity check: f(wo, wi) == f(wi, wo)
	local e1: pbr.EvalDesc; local o1: pbr.EvalOut
	e1.mat = &mat
	e1.n[0] = 0.0; e1.n[1] = 0.0; e1.n[2] = 1.0
	e1.wo[0] = 0.6; e1.wo[1] = 0.0; e1.wo[2] = 0.8
	e1.wi[0] = -0.36; e1.wi[1] = 0.48; e1.wi[2] = 0.8
	pbr.eval_bsdf(&e1, &o1)
	local e2: pbr.EvalDesc; local o2: pbr.EvalOut
	e2.mat = &mat
	e2.n[0] = 0.0; e2.n[1] = 0.0; e2.n[2] = 1.0
	e2.wo[0] = e1.wi[0]; e2.wo[1] = e1.wi[1]; e2.wo[2] = e1.wi[2]
	e2.wi[0] = e1.wo[0]; e2.wi[1] = e1.wo[1]; e2.wi[2] = e1.wo[2]
	pbr.eval_bsdf(&e2, &o2)
	if o1.pdf <= 0.0 or _abs(o1.f_rgb[0] - o2.f_rgb[0]) > 1.0e-9 or _abs(o1.f_rgb[1] - o2.f_rgb[1]) > 1.0e-9 then return 35 end

	// Importance sampling check (diffuse & specular lobes)
	local sd: pbr.SampleDesc; local so: pbr.SampleOut
	sd.mat = &mat
	sd.n[0] = 0.0; sd.n[1] = 0.0; sd.n[2] = 1.0
	sd.wo[0] = 0.0; sd.wo[1] = 0.0; sd.wo[2] = 1.0
	sd.u0 = 0.1; sd.u1 = 0.4; sd.u2 = 0.3
	pbr.sample_bsdf(&sd, &so)
	if so.valid == 0 or so.pdf <= 0.0 or so.wi[2] <= 0.0 or so.weight[0] <= 0.0 then return 36 end
	sd.u0 = 0.7; sd.u1 = 0.2; sd.u2 = 0.8
	pbr.sample_bsdf(&sd, &so)
	if so.valid == 0 or so.pdf <= 0.0 or so.wi[2] <= 0.0 or so.weight[0] <= 0.0 then return 37 end

	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_w4a.hydro" -o "$TMP/test_w4a.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/math/poly2d.hydro" as poly
import "std/scene/bvh2.hydro" as bvh
import "std/scene/pbr_bsdf.hydro" as pbr
import "$TMP/test_w4a.asm" as tv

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

emit poly.text
emit bvh.text
emit pbr.text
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
echo "PASS: test_std_poly2d_bvh2_pbr (sysv_x64 & aapcs64)"
