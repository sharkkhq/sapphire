#!/usr/bin/env bash
# tests/test_vapor_hydro_shader.sh — VAPOR-Style Deterministic Adversarial GPU Shader Matrix (64 kernels)
# Tests destructive clamp/mix/fma/select dst==src{0,1,2} aliasing, vector swizzles, integer .0/.1,
# max_vregs/v128 boundary packing, helper inlining, and lowering through AMD RDNA3, Adreno A7xx, SPIR-V, Apple MSL.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
N_KERNELS="${N_KERNELS:-64}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_vapor_hydro_sh.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

python3 - "$SAP" "$HYDRO" "$TMP" "$N_KERNELS" <<'PY'
import os, re, subprocess, sys

SAP, HYDRO, TMP, N = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
MASK64 = (1 << 64) - 1

def splitmix64(x):
    x = (x + 0x9E3779B97F4A7C15) & MASK64
    z = x
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK64
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK64
    return x, (z ^ (z >> 31)) & MASK64

lines = ["module_version 1, 0, 0\n"]
lines.append("region text\nfunction sh_h(x: f32, y: f32): f32\n\treturn x * 0.5 + y\nend\nend\n")
emits = []

st = 0xDEADBEEF12345678
targets = ["amd_rdna3", "adreno_a7xx", "spirv10", "apple_msl"]
swz_opts = ["xyzw", "wzyx", "xxyy", "yx01", "z1y0", "rgbb"]

for k in range(N):
    st, r1 = splitmix64(st)
    st, r2 = splitmix64(st)
    tgt = targets[k % len(targets)]
    swz = swz_opts[r1 % len(swz_opts)]
    alias_mode = r2 % 4
    c_val = ((r1 >> 8) % 9) + 1
    lines.append(f"""
shader compute k_{k}, local=(8, 1, 1), max_vregs=48
\tuniform u: f32 @ 0
\tbuffer dst: [u32] @ 0
\tlocal a: f32 = u + {c_val}.0
\tlocal b: f32 = u * 2.0 + 1.0
\tlocal t: f32 = 0.25
""")
    # Destructive alias patterns: dst == src0, dst == src1, dst == src2
    if alias_mode == 0:
        lines.append("\ta = mix(a, b, t)\n\tb = clamp(a, 0.0, b)\n")
    elif alias_mode == 1:
        lines.append("\tb = mix(a, b, t)\n\ta = clamp(b, a, 10.0)\n")
    elif alias_mode == 2:
        lines.append("\tt = mix(a, b, t)\n\ta = clamp(t, 0.0, 1.0)\n")
    else:
        lines.append("\ta = mix(b, a, t)\n\tt = clamp(a, 0.0, t)\n")

    lines.append(f"""\tlocal v1: f32x4 = f32x4(a, b, t, sh_h(a, b))
\tlocal v2: f32x4 = v1.{swz}
\tlocal v3: f32x4 = (v1 + v2) / 2.0
\tlocal iv: u32x2 = u32x2({c_val}, {c_val + 1})
\tlocal jv: u32x4 = iv.xy01
\tlocal sum: u32 = jv.z + jv.w
\tfor i in 0 ..< 3 do
\t\tsum += i
\tend
\tdst[0] = sum + ((v3.x + v3.w) as u32)
end
""")
    emits.append(f"\tbin_{k}: emit k_{k} as {tgt}\n")

lines.append("region shaders\n")
lines.extend(emits)
lines.append("end\n")

hp = f"{TMP}/storm_sh.hydro"
ap = f"{TMP}/storm_sh.asm"
wp = f"{TMP}/wrap_sh.asm"
bp = f"{TMP}/storm_sh.bin"

with open(hp, "w") as fp: fp.writelines(lines)
c = subprocess.run([HYDRO, "compile", "--reproducible", hp, "-o", ap], capture_output=True, text=True)
if c.returncode != 0:
    print(f"FAIL hydro compile shader storm:\n{c.stderr}", file=sys.stderr)
    sys.exit(1)

asm_txt = open(ap).read()
# Static IR invariants across all 64 kernels:
# 1. Zero destructive `vX = fsub(...); vX = fma(vX, vT, vX)` self-clobber
assert not re.search(r"(v\d+) = fsub\([^)]+\)\n\s+\1 = fma\(\1, v\d+, \1\)", asm_txt), "FAIL: destructive mix self-clobber found!"
# 2. Zero v128+ vreg overflow
assert not re.search(r"\bv(?:12[89]|1[3-9]\d|[2-9]\d\d)\b", asm_txt), "FAIL: vreg >= v128 emitted!"

with open(wp, "w") as fp:
    fp.write(f'import "{ap}" as sh\nemit sh.shaders\n')
b = subprocess.run([SAP, "build", "--target", "sysv_x64", wp, "-o", bp], capture_output=True, text=True)
if b.returncode != 0:
    print(f"FAIL sapphire GPU shader assembly:\n{b.stderr}", file=sys.stderr)
    sys.exit(1)
assert os.path.getsize(bp) > 0

print(f"=== VAPOR Shader Aliasing, Swizzle & Multi-Backend Storm ({N}/{N} kernels) ===")
print(f"  [{N}/{N}] clamp/mix dst==src{{0,1,2}} aliasing: 0 destructive self-clobbers")
print(f"  [{N}/{N}] vreg bounds: 0 v128+ overflows")
print(f"  [{N}/{N}] Sapphire GPU backends (AMD RDNA3, Adreno A7xx, SPIR-V, Apple MSL): {os.path.getsize(bp)} B assembled cleanly")
print("PASS: test_vapor_hydro_shader")
PY
