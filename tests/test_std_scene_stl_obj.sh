#!/usr/bin/env bash
# tests/test_std_scene_stl_obj.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/scene/{stl,obj}
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_scene_stl_obj.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Checks ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/scene/stl.hydro" as stl
import "std/scene/obj.hydro" as obj
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt"
		exit 1
	fi
done
for f in std/scene/stl.hydro std/scene/obj.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall (must be Layer 1 freestanding)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding verified."

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt std/scene/stl.hydro
"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt std/scene/obj.hydro

echo "=== 3. Dual-Arch Round-Trip & Adversarial Tests (STL Binary+ASCII, OBJ n-gon+neg+v/vt/vn) ==="
cat > "$TMP/test_so.hydro" <<'EOF'
import "std/scene/stl.hydro" as stl
import "std/scene/obj.hydro" as obj

region text

function _abs(x: f64): f64
	if x < 0.0 then return -x end
	return x
end

export function run_tests(): i64
	// Simple 2-triangle quad in XY plane (4 verts, 2 tris)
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

	// 1. STL Binary encode -> probe -> decode_header -> decode round-trip
	local smi: stl.StlMeshIn
	smi.vx = &vx[0]; smi.vy = &vy[0]; smi.vz = &vz[0]
	smi.i0 = &i0[0]; smi.i1 = &i1[0]; smi.i2 = &i2[0]
	smi.vert_count = 4; smi.tri_count = 2

	local bbuf: [512]u8
	local sed: stl.StlEncodeDesc
	sed.mesh = &smi; sed.dst = &bbuf[0]; sed.dst_cap = 512; sed.name_z = "quad"
	local blen: i64 = stl.encode_binary(&sed)
	if blen ~= 184 then return 1 end
	if not stl.probe(&bbuf[0], blen as u64) then return 2 end

	local si: stl.StlInfo
	if stl.decode_header(&bbuf[0], blen as u64, &si) ~= stl.OK then return 3 end
	if si.tri_count ~= 2 or si.vert_count ~= 6 or si.is_ascii ~= stl.BINARY then return 4 end

	local dvx: [8]f64; local dvy: [8]f64; local dvz: [8]f64
	local di0: [4]u32; local di1: [4]u32; local di2: [4]u32
	local smo: stl.StlMeshOut
	smo.vx = &dvx[0]; smo.vy = &dvy[0]; smo.vz = &dvz[0]
	smo.i0 = &di0[0]; smo.i1 = &di1[0]; smo.i2 = &di2[0]
	smo.vert_cap = 8; smo.tri_cap = 4
	local sdd: stl.StlDecodeDesc
	sdd.src = &bbuf[0]; sdd.src_len = blen as u64; sdd.out = &smo
	if stl.decode(&sdd) ~= stl.OK then return 5 end
	if smo.tri_count ~= 2 or smo.vert_count ~= 6 then return 6 end
	if _abs(dvx[1] - 1.5) > 1.0e-5 or _abs(dvy[2] - 2.25) > 1.0e-5 or _abs(dvz[2] - 0.5) > 1.0e-5 then return 7 end

	// 2. STL ASCII encode -> probe -> decode round-trip
	local abuf: [1024]u8
	sed.dst = &abuf[0]; sed.dst_cap = 1024
	local alen: i64 = stl.encode_ascii(&sed)
	if alen <= 60 then return 8 end
	if not stl.probe(&abuf[0], alen as u64) then return 9 end
	if stl.decode_header(&abuf[0], alen as u64, &si) ~= stl.OK then return 10 end
	if si.tri_count ~= 2 or si.is_ascii ~= stl.ASCII then return 11 end
	sdd.src = &abuf[0]; sdd.src_len = alen as u64
	if stl.decode(&sdd) ~= stl.OK then return 12 end
	if _abs(dvx[1] - 1.5) > 1.0e-5 or _abs(dvy[5] - 2.25) > 1.0e-5 then return 13 end

	// 3. Truncated binary STL must fail cleanly
	if stl.decode_header(&bbuf[0], 100, &si) == stl.OK then return 14 end

	// 4. OBJ encode -> probe -> decode_header -> decode round-trip
	local omi: obj.ObjMeshIn
	omi.vx = &vx[0]; omi.vy = &vy[0]; omi.vz = &vz[0]
	omi.i0 = &i0[0]; omi.i1 = &i1[0]; omi.i2 = &i2[0]
	omi.vert_count = 4; omi.tri_count = 2
	local obuf: [512]u8
	local oed: obj.ObjEncodeDesc
	oed.mesh = &omi; oed.dst = &obuf[0]; oed.dst_cap = 512
	local olen: i64 = obj.encode(&oed)
	if olen <= 20 then return 15 end
	if not obj.probe(&obuf[0], olen as u64) then return 16 end

	local oi: obj.ObjInfo
	if obj.decode_header(&obuf[0], olen as u64, &oi) ~= obj.OK then return 17 end
	if oi.vert_count ~= 4 or oi.tri_count ~= 2 then return 18 end

	local omo: obj.ObjMeshOut
	omo.vx = &dvx[0]; omo.vy = &dvy[0]; omo.vz = &dvz[0]
	omo.i0 = &di0[0]; omo.i1 = &di1[0]; omo.i2 = &di2[0]
	omo.vert_cap = 8; omo.tri_cap = 4
	local odd: obj.ObjDecodeDesc
	odd.src = &obuf[0]; odd.src_len = olen as u64; odd.out = &omo
	if obj.decode(&odd) ~= obj.OK then return 19 end
	if omo.vert_count ~= 4 or omo.tri_count ~= 2 then return 20 end
	if _abs(dvx[2] - 1.5) > 1.0e-5 or _abs(dvy[3] - 2.25) > 1.0e-5 then return 21 end
	if di0[1] ~= 0 or di1[1] ~= 2 or di2[1] ~= 3 then return 22 end

	// 5. OBJ quad + v/vt/vn + negative indices + comments
	local qobj: *const u8 = "# quad test\nv 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nf -4/1/1 -3//2 -2/3 -1\n"
	local qlen: u64 = 0
	while qobj[qlen] ~= 0 do qlen += 1 end
	odd.src = qobj; odd.src_len = qlen
	if obj.decode(&odd) ~= obj.OK then return 23 end
	if omo.vert_count ~= 4 or omo.tri_count ~= 2 then return 24 end
	if di0[0] ~= 0 or di1[0] ~= 1 or di2[0] ~= 2 or di0[1] ~= 0 or di1[1] ~= 2 or di2[1] ~= 3 then return 25 end

	// 6. OOB OBJ face index must return ERR_CORRUPT
	local bad: *const u8 = "v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 99\n"
	local badl: u64 = 0
	while bad[badl] ~= 0 do badl += 1 end
	odd.src = bad; odd.src_len = badl
	if obj.decode(&odd) ~= obj.ERR_CORRUPT then return 26 end

	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_so.hydro" -o "$TMP/test_so.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/scene/stl.hydro" as stl
import "std/scene/obj.hydro" as obj
import "$TMP/test_so.asm" as tv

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

emit stl.text
emit obj.text
emit tv.text

emit stl.rodata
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
echo "PASS: test_std_scene_stl_obj (sysv_x64 & aapcs64)"
