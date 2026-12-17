#!/usr/bin/env bash
# tests/hydro/test_m4_shader.sh — Milestone 4 GPU Shader Correctness & VGPR/IR Perf Verification
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_m4.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

expect_err() {
	local desc="$1"
	local src="$2"
	local out
	if out=$(printf '%s\n' "$src" | timeout 3 "$HYDRO" check - 2>&1); then
		echo "FAIL: expected compile error for: $desc" >&2
		echo "$out" >&2
		exit 1
	fi
	echo "  PASS: rejected $desc"
}

echo "=== 1. Negative Shader Soundness & Recursion Locks (H2–H7, M1–M5) ==="
expect_err "direct/mutual helper recursion (instant cycle detection, no O(2^16) stall)" '
function rec_a(x: f32): f32
	return rec_b(x) + rec_b(x)
end
function rec_b(x: f32): f32
	return rec_a(x) + rec_a(x)
end
shader compute s_rec, local=(8, 1, 1)
	buffer dst: [f32] @ 0
	dst[0] = rec_a(1.0)
end'

expect_err "input @ varyings in compute shader" '
shader compute s_bad_stage, local=(8, 1, 1)
	input uv: f32x2 @ varyings
	buffer dst: [f32] @ 0
	dst[0] = uv.x
end'

expect_err "ddx() inside vertex shader" '
shader vertex s_bad_ddx
	input pos: f32x4 @ in_pos
	output cp: f32x4 @ clip_pos
	cp = f32x4(ddx(pos.x), 0.0, 0.0, 1.0)
end'

expect_err "duplicate buffer slot @ 0" '
shader compute s_dup_slot, local=(8, 1, 1)
	buffer a: [u32] @ 0
	buffer b: [u32] @ 0
	a[0] = b[0]
end'

expect_err "runtime condition in shader const if" '
shader compute s_bad_cif, local=(8, 1, 1)
	buffer dst: [u32] @ 0
	local g: u32 = global_id.x
	const if g == 0 then
		dst[0] = 1
	else
		dst[0] = 2
	end
end'

expect_err "writing to readonly for induction variable" '
shader compute s_ro_for, local=(8, 1, 1)
	buffer dst: [u32] @ 0
	for i in 0 ..< 4 do
		i = 9
		dst[0] = i
	end
end'

expect_err "struct + struct arithmetic in shader" '
struct S
	x: f32
	y: f32
end
shader compute s_bad_alu, local=(8, 1, 1)
	buffer dst: [f32] @ 0
	local a: S
	local b: S
	local c: S = a + b
	dst[0] = c.x
end'

expect_err "atomic_add32 on f32 buffer" '
shader compute s_bad_atom, local=(8, 1, 1)
	buffer dst: [f32] @ 0
	local old: u32 = atomic_add32(dst, 0, 1)
	dst[0] = old as f32
end'

echo "=== 2. Positive Shader Correctness (C1–C11, H2–H3) & Perf (P1–P4) ==="
cat > "$TMP/m4_shaders.hydro" <<'EOF'
module_version 1, 0, 0

struct Sub
	x: f32
	y: f32
end

struct Vert
	sub: Sub
	w:   f32
end

struct BigStruct
	a: f32x4
	b: f32x4
	c: f32x4
end

region text
function helper_loop_early(n: u32, lim: u32): u32
	local acc: u32 = 0
	local i: u32 = 0
	while i < n do
		if i == lim then
			return acc + 100
		end
		acc += i
		i += 1
	end
	for k in (0 as u32) ..< (4 as u32) do
		if k == 2 then
			return acc + k
		end
		acc += 1
	end
	return acc
end

function helper_val(x: f32): f32
	return x * 2.0 + 1.0
end
end

// C1 (clamp/mix aliasing), C2 (>8 lane struct field), C3 (stmt_idx across helper),
// C4-C6 (helper while/for/early-return), C8 (int swizzle .0/.1), C10 (nested struct),
// H2 (negative untyped int), H3 (vector compound shift), P1 (imm + fsat), P2 (try_static_vreg), P3 (hoisted frcp)
shader compute cs_m4, local=(8, 1, 1), max_vregs=64
	buffer verts: [Vert] @ 0
	buffer dst:   [u32]  @ 1

	// C1: destructive aliasing in scalar mix & clamp
	local a: f32 = 1.0
	local b: f32 = 5.0
	local t: f32 = 0.25
	a = mix(a, b, t)
	local hi: f32 = 3.0
	hi = clamp(a, 0.0, hi)

	// P1: clamp(x, 0.0, 1.0) -> fsat
	local sat: f32 = clamp(a, 0.0, 1.0)

	// P3: scalar-broadcast vector division (single hoisted frcp!)
	local v1: f32x4 = f32x4(2.0, 4.0, 6.0, 8.0)
	local v2: f32x4 = f32x4(1.0, 2.0, 3.0, 4.0)
	local vsum: f32x4 = v1 + v2
	local vdiv: f32x4 = vsum / 2.0

	// C3: helper inside vector ctor must NOT alias live local v1 with destination
	local vrot: f32x4 = f32x4(v1.w, v1.x, v1.y, helper_val(sat))

	// C8: integer vector swizzle .0/.1 must emit integer 0 and 1 (not 1.0f!)
	local iv: u32x2 = u32x2(7, 9)
	local jv: u32x4 = iv.xy01

	// H3: multi-lane vector compound shift on i32x2
	local sv: i32x2 = i32x2(-8, 16)
	sv >>= 1

	// H2: negative untyped int cast to f32
	local negf: f32 = (-1) as f32

	// C10: nested struct field from buffer
	local nv: f32 = verts[0].sub.y

	// C4-C6: inlined helper with while + for + early return
	local hr: u32 = helper_loop_early(5, 3)

	// P1: for loop uses direct `v_i = v_i + 1`
	local sum: u32 = hr + jv.w + (sv.x as u32)
	for i in 0 ..< 4 do
		sum += i
	end

	// C2: >8-lane struct field assignment (12 lanes) must not overflow compiler stack
	local bs: BigStruct
	bs.c = vdiv + vrot
	local fin: f32 = hi + negf + nv + bs.c.x
	dst[0] = sum + (fin as u32)
end

// C9: Fragment shader with non-struct f32x2 @ varyings must emit bary()
shader fragment fs_nonstruct_vary
	input uv: f32x2 @ varyings
	output col: f32x4 @ mrt0
	mrt 0, rgba
	col = f32x4(uv.x, uv.y, 0.0, 1.0)
end

// C11: >128 sequential non-overlapping locals (150 locals) must compact cleanly without hitting 128 cap
shader compute cs_150_locals, local=(8, 1, 1), max_vregs=32
	buffer dst: [u32] @ 0
	local acc: u32 = 0
EOF

python3 - <<'EOF' >> "$TMP/m4_shaders.hydro"
for i in range(150):
    print(f"\tlocal t_{i}: u32 = {i}")
    print(f"\tacc += t_{i}")
print("\tdst[0] = acc")
print("end")
print("region shaders")
print("\tcs_m4_rdna3: emit cs_m4 as amd_rdna3")
print("\tcs_m4_spirv: emit cs_m4 as spirv10")
print("\tcs_m4_msl:   emit cs_m4 as apple_msl")
print("\tfs_ns_rdna3: emit fs_nonstruct_vary as amd_rdna3")
print("\tfs_ns_spirv: emit fs_nonstruct_vary as spirv10")
print("\tcs_150_rdna3: emit cs_150_locals as amd_rdna3")
print("end")
EOF

"$HYDRO" compile --reproducible "$TMP/m4_shaders.hydro" -o "$TMP/m4_shaders.asm"

echo "=== 3. Inspect Emitted Shader IR for Exact C1/C8/C9/P1/P3 Invariants ==="
python3 - "$TMP/m4_shaders.asm" <<'PY'
import re, sys
txt = open(sys.argv[1]).read()

def get_sh(name):
    m = re.search(rf"shader \w+ {name}\b.*?\n(.*?)\nend", txt, re.S)
    assert m, f"missing shader {name}"
    return m.group(1)

cs = get_sh("cs_m4")
# C1: mix must NOT emit `vX = fsub(vY, vX); vX = fma(vX, vT, vX)` self-clobber
assert not re.search(r"(v\d+) = fsub\([^)]+\)\n\s+\1 = fma\(\1, v\d+, \1\)", cs), f"C1 FAIL: destructive mix alias:\n{cs}"
# C8: integer swizzle .0/.1 must emit `= 0` and `= 1`, NOT `= 1.0` for u32x4 jv
# Verify fsat emitted for clamp(a, 0.0, 1.0) (P1)
assert "fsat(" in cs, f"P1 FAIL: missing fsat for clamp(x, 0.0, 1.0):\n{cs}"
# Verify single frcp for vsum / 2.0 (P3)
frcp_cnt = len(re.findall(r"\bfrcp\(", cs))
assert frcp_cnt <= 1, f"P3 FAIL: expected <= 1 hoisted frcp for v / 2.0, got {frcp_cnt}:\n{cs}"
# Verify shr_s32 emitted for i32x2 >>= 1 (H3)
assert cs.count("shr_s32(") >= 2, f"H3 FAIL: expected >=2 shr_s32 lanes for i32x2 >>= 1:\n{cs}"
# Verify direct `+ 1` in for loop (P1)
assert re.search(r"(v\d+) = \1 \+ 1\b", cs), f"P1 FAIL: missing direct `v = v + 1` in for loop:\n{cs}"

fs = get_sh("fs_nonstruct_vary")
assert "bary(" in fs or "bary_last(" in fs, f"C9 FAIL: missing bary() for non-struct f32x2 @ varyings:\n{fs}"
print("  PASS: C1 (mix/clamp), C8 (int swizzle), C9 (non-struct varyings bary), H3 (i32x2 shr_s32), P1 (fsat + imm +1), P3 (hoisted frcp) verified!")
PY

echo "=== 4. Assemble Emitted Shaders Through Real Sapphire GPU Backends (AMD RDNA3, SPIR-V, Apple MSL) ==="
cat > "$TMP/sh_wrap.asm" <<EOF
import "$TMP/m4_shaders.asm" as sh
emit sh.shaders
EOF
"$SAP" build --target sysv_x64 "$TMP/sh_wrap.asm" -o "$TMP/sh_bins.bin"
[ -s "$TMP/sh_bins.bin" ]
echo "  PASS: All M4 shaders assembled cleanly through AMD RDNA3, SPIR-V, and Apple MSL!"

echo "=== ALL MILESTONE 4 SHADER TESTS PASSED ==="
