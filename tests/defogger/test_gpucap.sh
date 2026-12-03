#!/usr/bin/env bash
# tests/defogger/test_gpucap.sh — Offline + GPU-gated live amdgpu ptrace capture test suite
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
SCRATCH="$ROOT/build/defogger/gpucap_test_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre not found at $KYOGRE" >&2
    exit 1
fi

echo "==> 1. Build AMD & Adreno KHD tables & standalone defogger-gpu driver"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    "$ROOT/tools/defogger/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    "$ROOT/tools/defogger/descriptions/adreno_a7xx.asm" -o "$SCRATCH/adreno_a7xx.khd"
nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tools/defogger/capture/gpu_driver.asm" -o "$SCRATCH/defogger-gpu"
chmod +x "$SCRATCH/defogger-gpu"

if [ ! -x "$DEFOGGER" ]; then
    nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
        "$ROOT/tools/defogger/main.asm" -o "$SCRATCH/defogger"
    chmod +x "$SCRATCH/defogger"
    DEFOGGER="$SCRATCH/defogger"
fi

echo "==> 2. Offline KGPU transcript replay, PM4 decode (symbolic/bitfield/raw + nested IB), BO unavailable, calibration & KTR"
python3 "$ROOT/tests/defogger/fixtures/gpucap/gen_transcript.py" "$SCRATCH/offline.kgpu"

# Run via unified Defogger CLI (-ex batch commands)
"$DEFOGGER" \
    -ex "gpu capture on --khd $SCRATCH/amd_pm4.khd" \
    -ex "gpu capture replay $SCRATCH/offline.kgpu --out $SCRATCH/offline1.ktr --khd $SCRATCH/amd_pm4.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 symbolic" \
    -ex "gpu ib 0 bitfield" \
    -ex "gpu ib 0 raw" \
    -ex "gpu ib 1 all" \
    -ex "gpu timeline" \
    -ex "gpu bo 0x10000000" \
    -ex "gpu bo 0x10020000" \
    -ex "gpu capture off" \
    -ex "quit" > "$SCRATCH/offline1.out"

# Second run for determinism check
"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/offline.kgpu --out $SCRATCH/offline2.ktr --khd $SCRATCH/amd_pm4.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 symbolic" \
    -ex "gpu ib 0 bitfield" \
    -ex "gpu ib 0 raw" \
    -ex "gpu ib 1 all" \
    -ex "gpu timeline" \
    -ex "gpu bo 0x10000000" \
    -ex "gpu bo 0x10020000" \
    -ex "quit" > "$SCRATCH/offline2.out"

# Determinism: KTR files must be byte-identical
cmp "$SCRATCH/offline1.ktr" "$SCRATCH/offline2.ktr"

# Assert expected outputs
kdb_assert_grep_file "$SCRATCH/offline1.out" "submits=2 bos=3 vas=3 ctxs=1"
kdb_assert_grep_file "$SCRATCH/offline1.out" "#0 ctx=1 queue=COMPUTE:0 seq=1 ibs=1"
kdb_assert_grep_file "$SCRATCH/offline1.out" "fence=signaled"
kdb_assert_grep_file "$SCRATCH/offline1.out" "WRITE_DATA"
kdb_assert_grep_file "$SCRATCH/offline1.out" "RELEASE_MEM"
kdb_assert_grep_file "$SCRATCH/offline1.out" "INDIRECT_BUFFER"
kdb_assert_grep_file "$SCRATCH/offline1.out" "ib_followed=1"
kdb_assert_grep_file "$SCRATCH/offline1.out" "err=0"
kdb_assert_grep_file "$SCRATCH/offline1.out" "c0033702"
kdb_assert_grep_file "$SCRATCH/offline1.out" "\[unavailable: BO not CPU-visible or unmapped\]"
kdb_assert_grep_file "$SCRATCH/offline1.out" "calibration: samples=4 freq_khz=100000 best_half_err_ns=1500"
kdb_assert_grep_file "$SCRATCH/offline1.out" "cal_cpu_ns="
kdb_assert_grep_file "$SCRATCH/offline1.out" "bo: handle=1 size=65536"
kdb_assert_grep_file "$SCRATCH/offline1.out" "cpu_va=unavailable"

# Verify KTR header magic ("KTR1") & non-empty size
python3 - "$SCRATCH/offline1.ktr" << 'PY'
import sys, struct
with open(sys.argv[1], "rb") as f:
    data = f.read()
assert len(data) >= 128, f"KTR too small: {len(data)}"
magic = struct.unpack_from("<I", data, 0)[0]
assert magic == 0x3152544B, f"Bad KTR magic: {magic:#x}"
# Check that KTRC chunks exist (event columns + clock_cal + blob)
chunks = data.count(b"KTRC")
assert chunks >= 3, f"Expected >=3 KTR chunks, got {chunks}"
print(f"    OK: offline KTR verified ({len(data)} bytes, {chunks} chunks, deterministic)")
PY

# Verify standalone defogger-gpu driver matches
"$SCRATCH/defogger-gpu" capture replay "$SCRATCH/offline.kgpu" --khd "$SCRATCH/amd_pm4.khd" ";" submits ";" ib 0 symbolic > "$SCRATCH/drv.out"
kdb_assert_grep_file "$SCRATCH/drv.out" "submits=2 bos=3 vas=3 ctxs=1"
kdb_assert_grep_file "$SCRATCH/drv.out" "ib_followed=1"
echo "    OK: offline amdgpu transcript replay, KHD PM4 decode, nested IB, BO unavailable & determinism passed"

echo "==> 2b. Offline MSM (Adreno) & WSL2 DXG raw-ioctl replay (Kyogre Adreno PM4 emitter + edge cases)"
nice -n 10 "$KYOGRE" as --arch aarch64 -I "$ROOT" \
    "$ROOT/tests/defogger/fixtures/gpucap/emit_adreno_ib.asm" -o "$SCRATCH/emit_adreno_ib"
chmod +x "$SCRATCH/emit_adreno_ib"
timeout 10s qemu-aarch64 "$SCRATCH/emit_adreno_ib" > "$SCRATCH/adreno_ibs.bin"
python3 "$ROOT/tests/defogger/fixtures/gpucap/gen_vendor_transcripts.py" "$SCRATCH/adreno_ibs.bin" "$SCRATCH"

# --- MSM (Adreno freedreno DRM) replay + determinism ---
"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/msm_adreno.kgpu --out $SCRATCH/msm1.ktr --khd $SCRATCH/adreno_a7xx.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 all" \
    -ex "gpu ib 1 symbolic" \
    -ex "gpu timeline" \
    -ex "gpu bo 0x20000000" \
    -ex "gpu bo 0x20020000" \
    -ex "quit" > "$SCRATCH/msm1.out"

"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/msm_adreno.kgpu --out $SCRATCH/msm2.ktr --khd $SCRATCH/adreno_a7xx.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 all" \
    -ex "gpu ib 1 symbolic" \
    -ex "gpu timeline" \
    -ex "gpu bo 0x20000000" \
    -ex "gpu bo 0x20020000" \
    -ex "quit" > "$SCRATCH/msm2.out"

cmp "$SCRATCH/msm1.out" "$SCRATCH/msm2.out"
cmp "$SCRATCH/msm1.ktr" "$SCRATCH/msm2.ktr"
kdb_assert_grep_file "$SCRATCH/msm1.out" "submits=2 bos=3 vas=3 ctxs=1 ioctls=27 cals=4"
kdb_assert_grep_file "$SCRATCH/msm1.out" "#0 ctx=1 queue=GFX:1 seq=1 ibs=1 bytes=112 fence=signaled eop_ts=19203072"
kdb_assert_grep_file "$SCRATCH/msm1.out" "#1 ctx=1 queue=GFX:1 seq=2 ibs=1 bytes=64 fence=pending eop_ts=none"
kdb_assert_grep_file "$SCRATCH/msm1.out" "ADRENO_PM4_TYPE4 REG_WRITE (reg=0xa9c0, count=1 dw)"
kdb_assert_grep_file "$SCRATCH/msm1.out" "ADRENO_PM4_TYPE7 CP_MEM_WRITE"
kdb_assert_grep_file "$SCRATCH/msm1.out" "ADRENO_PM4_TYPE7 CP_EVENT_WRITE7"
kdb_assert_grep_file "$SCRATCH/msm1.out" "ADRENO_PM4_TYPE7 CP_INDIRECT_BUFFER"
kdb_assert_grep_file "$SCRATCH/msm1.out" "IB 0x20040000 {"
kdb_assert_grep_file "$SCRATCH/msm1.out" "ADRENO_PM4_TYPE7 CP_WAIT_FOR_IDLE"
kdb_assert_grep_file "$SCRATCH/msm1.out" "\[decoded: ok=10 err=0 ib_followed=1\]"
kdb_assert_grep_file "$SCRATCH/msm1.out" "\[unavailable: BO not CPU-visible or unmapped\]"
kdb_assert_grep_file "$SCRATCH/msm1.out" "calibration: samples=4 freq_khz=19200 best_half_err_ns=1500 method=tracee"
kdb_assert_grep_file "$SCRATCH/msm1.out" "cal_cpu_ns=2000160041"
kdb_assert_grep_file "$SCRATCH/msm1.out" "bo: handle=1 size=65536 domains=0x0 flags=0x20002 gpu_va=0x20000000 cpu_va=0x7f1000100000"
kdb_assert_grep_file "$SCRATCH/msm1.out" "bo: handle=2 size=4096 domains=0x0 flags=0x20000 gpu_va=0x20020000 cpu_va=unavailable"

# --- DXG (WSL2 /dev/dxg D3DKMT) replay + determinism ---
"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/dxg_adreno.kgpu --out $SCRATCH/dxg1.ktr --khd $SCRATCH/adreno_a7xx.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 all" \
    -ex "gpu ib 1 symbolic" \
    -ex "gpu timeline" \
    -ex "gpu bo 0x20000000" \
    -ex "gpu bo 0x20020000" \
    -ex "quit" > "$SCRATCH/dxg1.out"

"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/dxg_adreno.kgpu --out $SCRATCH/dxg2.ktr --khd $SCRATCH/adreno_a7xx.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 all" \
    -ex "gpu ib 1 symbolic" \
    -ex "gpu timeline" \
    -ex "gpu bo 0x20000000" \
    -ex "gpu bo 0x20020000" \
    -ex "quit" > "$SCRATCH/dxg2.out"

cmp "$SCRATCH/dxg1.out" "$SCRATCH/dxg2.out"
cmp "$SCRATCH/dxg1.ktr" "$SCRATCH/dxg2.ktr"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "submits=2 bos=3 vas=3 ctxs=2 ioctls=31 cals=4"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "#0 ctx=512 queue=COMPUTE:0 seq=1 ibs=1 bytes=112 fence=signaled eop_ts=28803360"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "#1 ctx=768 queue=COMPUTE:0 seq=2 ibs=1 bytes=64 fence=pending eop_ts=none"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "ADRENO_PM4_TYPE4 REG_WRITE (reg=0xa9c0, count=1 dw)"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "ADRENO_PM4_TYPE7 CP_INDIRECT_BUFFER"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "IB 0x20040000 {"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "\[decoded: ok=10 err=0 ib_followed=1\]"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "\[unavailable: BO not CPU-visible or unmapped\]"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "calibration: samples=4 freq_khz=19200 best_half_err_ns=1500 method=tracee"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "cal_cpu_ns=3000175041"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "bo: handle=1 size=65536 domains=0x0 flags=0x0 gpu_va=0x20000000 cpu_va=0x7f2000100000"
kdb_assert_grep_file "$SCRATCH/dxg1.out" "bo: handle=2 size=4096 domains=0x0 flags=0x0 gpu_va=0x20020000 cpu_va=unavailable"

# Verify MSM & DXG KTR headers & chunk counts
python3 - "$SCRATCH/msm1.ktr" "$SCRATCH/dxg1.ktr" << 'PY'
import sys, struct
for p in sys.argv[1:]:
    data = open(p, "rb").read()
    assert len(data) >= 128, f"{p}: KTR too small ({len(data)})"
    magic = struct.unpack_from("<I", data, 0)[0]
    assert magic == 0x3152544B, f"{p}: bad KTR magic {magic:#x}"
    chunks = data.count(b"KTRC")
    assert chunks >= 3, f"{p}: expected >=3 KTR chunks, got {chunks}"
    print(f"    OK: {p.rsplit('/', 1)[-1]} verified ({len(data)} bytes, {chunks} chunks, deterministic)")
PY

# --- Synthetic edge cases (truncated structs/arrays, unknown ioctls, unavailable BOs, errno) ---
"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/msm_edge.kgpu --out $SCRATCH/msme1.ktr --khd $SCRATCH/adreno_a7xx.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 symbolic" \
    -ex "quit" > "$SCRATCH/msme1.out"
"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/msm_edge.kgpu --out $SCRATCH/msme2.ktr --khd $SCRATCH/adreno_a7xx.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 symbolic" \
    -ex "quit" > "$SCRATCH/msme2.out"
cmp "$SCRATCH/msme1.out" "$SCRATCH/msme2.out"
cmp "$SCRATCH/msme1.ktr" "$SCRATCH/msme2.ktr"
kdb_assert_grep_file "$SCRATCH/msme1.out" "submits=2 bos=0 vas=1 ctxs=0 ioctls=5 cals=0"
kdb_assert_grep_file "$SCRATCH/msme1.out" "\[unavailable: BO not CPU-visible or unmapped\]"

"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/dxg_edge.kgpu --out $SCRATCH/dxge1.ktr --khd $SCRATCH/adreno_a7xx.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 symbolic" \
    -ex "quit" > "$SCRATCH/dxge1.out"
"$DEFOGGER" \
    -ex "gpu capture replay $SCRATCH/dxg_edge.kgpu --out $SCRATCH/dxge2.ktr --khd $SCRATCH/adreno_a7xx.khd" \
    -ex "gpu submits" \
    -ex "gpu ib 0 symbolic" \
    -ex "quit" > "$SCRATCH/dxge2.out"
cmp "$SCRATCH/dxge1.out" "$SCRATCH/dxge2.out"
cmp "$SCRATCH/dxge1.ktr" "$SCRATCH/dxge2.ktr"
kdb_assert_grep_file "$SCRATCH/dxge1.out" "submits=2 bos=1 vas=0 ctxs=0 ioctls=6 cals=0"
kdb_assert_grep_file "$SCRATCH/dxge1.out" "va=0xdead0000"
kdb_assert_grep_file "$SCRATCH/dxge1.out" "\[unavailable: BO not CPU-visible or unmapped\]"

# Verify standalone defogger-gpu driver parity on MSM & DXG
"$SCRATCH/defogger-gpu" capture replay "$SCRATCH/msm_adreno.kgpu" --khd "$SCRATCH/adreno_a7xx.khd" ";" submits ";" ib 0 symbolic > "$SCRATCH/msm_drv.out"
kdb_assert_grep_file "$SCRATCH/msm_drv.out" "submits=2 bos=3 vas=3 ctxs=1"
kdb_assert_grep_file "$SCRATCH/msm_drv.out" "ib_followed=1"
"$SCRATCH/defogger-gpu" capture replay "$SCRATCH/dxg_adreno.kgpu" --khd "$SCRATCH/adreno_a7xx.khd" ";" submits ";" ib 0 symbolic > "$SCRATCH/dxg_drv.out"
kdb_assert_grep_file "$SCRATCH/dxg_drv.out" "submits=2 bos=3 vas=3 ctxs=2"
kdb_assert_grep_file "$SCRATCH/dxg_drv.out" "ib_followed=1"
echo "    OK: offline MSM & DXG raw-ioctl replay, Adreno KHD PM4 Type-4/7 + CP_INDIRECT_BUFFER, edge cases & determinism passed"

echo "==> 3. GPU-gated live amdgpu ptrace capture test"
if [ "${GPUCAP_OFFLINE_ONLY:-0}" = "1" ]; then
    echo "SKIP: GPUCAP_OFFLINE_ONLY=1"
    echo "[PASS] test_gpucap.sh passed (offline)"
    exit 0
fi
if [ ! -r /dev/dri/renderD128 ] && [ ! -r /dev/dri/renderD129 ]; then
    echo "SKIP: no accessible /dev/dri/renderD* node"
    exit 0
fi

# Safety gate: check if another GPU-heavy process (non-desktop) holds a /dev/dri/renderD* fd
BUSY_GPU="$(python3 - << 'PY'
import os, glob
desktop = {"Hyprland", "Xwayland", "xdg-desktop-por", "quickshell", "kwin_wayland", "sway", "gnome-shell"}
my_pid = os.getpid()
busy = []
for pid_str in os.listdir("/proc"):
    if not pid_str.isdigit():
        continue
    pid = int(pid_str)
    if pid == my_pid:
        continue
    try:
        comm = open(f"/proc/{pid}/comm").read().strip()
        if comm in desktop:
            continue
        for fd in os.listdir(f"/proc/{pid}/fd"):
            try:
                target = os.readlink(f"/proc/{pid}/fd/{fd}")
                if target.startswith("/dev/dri/renderD"):
                    busy.append(f"{pid}:{comm}:{target}")
            except OSError:
                pass
    except OSError:
        pass
print(" ".join(busy))
PY
)"
if [ -n "$BUSY_GPU" ]; then
    echo "SKIP: another GPU-heavy process is active ($BUSY_GPU)"
    exit 0
fi

# Build smallest suitable Kyogre GPU compute-ring program with branch ./kyogre
nice -n 10 "$KYOGRE" as --arch x86 -I "$ROOT" \
    "$ROOT/examples/gpu/amd_phase1.asm" -o "$SCRATCH/amd_phase1"
chmod +x "$SCRATCH/amd_phase1"

# Run live ptrace capture under defogger with bounded timeout
timeout 15s nice -n 10 "$DEFOGGER" \
    -ex "gpu capture run --out $SCRATCH/live.ktr --khd $SCRATCH/amd_pm4.khd -- $SCRATCH/amd_phase1" \
    -ex "gpu submits" \
    -ex "gpu ib 0 all" \
    -ex "gpu timeline" \
    -ex "gpu bo 0x10000000" \
    -ex "quit" > "$SCRATCH/live.out"

# Verify live capture assertions
kdb_assert_grep_file "$SCRATCH/live.out" "gpu capture: complete"
kdb_assert_grep_file "$SCRATCH/live.out" "submits=1 "
kdb_assert_grep_file "$SCRATCH/live.out" "#0 ctx=1 queue=COMPUTE:0 seq=1 ibs=1 bytes=128 fence=signaled"
# Golden PM4 dwords from examples/gpu/amd_phase1.asm (WRITE_DATA x2, RELEASE_MEM x2, NOP)
kdb_assert_grep_file "$SCRATCH/live.out" "WRITE_DATA"
kdb_assert_grep_file "$SCRATCH/live.out" "RELEASE_MEM"
kdb_assert_grep_file "$SCRATCH/live.out" "c0033702"
kdb_assert_grep_file "$SCRATCH/live.out" "c0043702"
kdb_assert_grep_file "$SCRATCH/live.out" "c0064900"
kdb_assert_grep_file "$SCRATCH/live.out" "err=0"
kdb_assert_grep_file "$SCRATCH/live.out" "calibration: samples="
kdb_assert_grep_file "$SCRATCH/live.out" "freq_khz=100000"
kdb_assert_grep_file "$SCRATCH/live.out" "cal_cpu_ns="

# Check calibration error is bounded (< 500_000 ns = 500 us) & live KTR is valid
python3 - "$SCRATCH/live.out" "$SCRATCH/live.ktr" << 'PY'
import re, sys, struct
out = open(sys.argv[1]).read()
m = re.search(r"best_half_err_ns=(\d+)", out)
assert m, f"Missing best_half_err_ns in live output:\n{out}"
err_ns = int(m.group(1))
assert err_ns < 500_000, f"Calibration error too large: {err_ns} ns"
m_eop = re.search(r"eop_ts=(\d+)", out)
assert m_eop and int(m_eop.group(1)) > 0, f"Missing non-zero EOP GPU timestamp in:\n{out}"
with open(sys.argv[2], "rb") as f:
    ktr = f.read()
assert len(ktr) >= 128 and struct.unpack_from("<I", ktr, 0)[0] == 0x3152544B
chunks = ktr.count(b"KTRC")
assert chunks >= 3, f"Expected >=3 KTR chunks in live trace, got {chunks}"
print(f"    OK: live amdgpu capture passed (submits=1, fence=signaled, eop_ts={m_eop.group(1)}, cal_err=+-{err_ns} ns, ktr={len(ktr)} B/{chunks} chunks)")
PY

echo "[PASS] test_gpucap.sh passed"
