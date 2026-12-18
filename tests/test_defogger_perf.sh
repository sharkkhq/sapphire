#!/usr/bin/env bash
# Regression & scaling test for Issue #248: O(N log N) / O(N) -g .defogger emission.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/dfg_perf.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== Issue #248: .defogger (-g) Scaling & Performance Regression ==="

# 1. Multi-file Hydro-annotated .asm: 10,710 @loc, 2,100 @hydro-local, 52,711 insns
python3 - "$TMP" << 'PY'
import sys
base = sys.argv[1]
for part in range(3):
    with open(f"{base}/part_{part}.asm", "w") as f:
        for fn_i in range(part * 70, (part + 1) * 70):
            f.write(f"fn_{fn_i}:\n")
            f.write(f"// @loc src/mod_{fn_i % 25}.hydro:{fn_i * 5 + 1}\n")
            for loc_i in range(10):
                f.write(f"// @hydro-local fn_{fn_i} v_{loc_i} u64 src/mod_{fn_i % 25}.hydro {fn_i * 5 + loc_i + 1} 1 0 {-8*(loc_i+1)} 8 0\n")
            for b_i in range(50):
                f.write(f"// @loc src/mod_{(fn_i + b_i) % 25}.hydro:{fn_i * 50 + b_i + 1}\n")
                f.write("\tnop\n\tnop\n\tnop\n\tnop\n\tnop\n")
            f.write("\tret\n")
with open(f"{base}/synth_hydro.asm", "w") as f:
    f.write("bits 64\nstart:\n\tnop\n")
    for part in range(3):
        f.write(f'include "part_{part}.asm"\n')

with open(f"{base}/big_obj.asm", "w") as f:
    for s in range(200):
        f.write(f"export big_fn_{s}, function\n")
    for s in range(200):
        f.write(f"region sec_{s}, alloc, exec, align=16\n")
        f.write(f"big_fn_{s}:\n")
        for _ in range(100):
            f.write("\tnop\n")
        f.write("\tret\nend\n")
PY

python3 - "$SAPPHIRE" "$TMP" << 'PY'
import os, struct, subprocess, sys, time

sap, tmp = sys.argv[1], sys.argv[2]

def run_timed(label, cmd, dfg_path, max_sec):
    t0 = time.perf_counter()
    r = subprocess.run(cmd, capture_output=True, text=True)
    dt = time.perf_counter() - t0
    if r.returncode != 0:
        print(f"FAIL [{label}]: rc={r.returncode}\n{r.stderr}", file=sys.stderr)
        sys.exit(1)
    with open(dfg_path, "rb") as f:
        hdr = f.read(16)
    magic, ver, hsz = struct.unpack_from("<IHH", hdr, 0)
    if magic != 0x52474644 or ver != 1 or hsz != 80:
        print(f"FAIL [{label}]: bad DFGR header magic={magic:#x} ver={ver} hsz={hsz}", file=sys.stderr)
        sys.exit(1)
    sz = os.path.getsize(dfg_path)
    print(f"PASS [{label}]: {dt:.3f}s (budget {max_sec:.2f}s), sidecar={sz} bytes")
    if dt > max_sec:
        print(f"FAIL [{label}]: {dt:.3f}s exceeded budget {max_sec:.2f}s (quadratic regression?)", file=sys.stderr)
        sys.exit(1)

run_timed(
    "hydro_10k_loc",
    [sap, "build", "--target", "sysv_x64", "-g", f"{tmp}/hydro.defogger", f"{tmp}/synth_hydro.asm", "-o", f"{tmp}/hydro.bin"],
    f"{tmp}/hydro.defogger",
    1.0,
)
run_timed(
    "elf_obj_200sec",
    [sap, "build", "--target", "sysv_x64", "--emit", "obj", "-g", f"{tmp}/obj.defogger", f"{tmp}/big_obj.asm", "-o", f"{tmp}/big_obj.o"],
    f"{tmp}/obj.defogger",
    0.5,
)
PY

echo "=== Issue #248: ALL PASS ==="
