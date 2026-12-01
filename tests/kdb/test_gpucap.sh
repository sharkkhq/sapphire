#!/usr/bin/env bash
# tests/kdb/test_gpucap.sh — Offline + GPU-gated live amdgpu ptrace capture test suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
KDB="${KDB:-$ROOT/kdb}"
SCRATCH="$ROOT/build/kdb/gpucap_test_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre not found at $KYOGRE" >&2
    exit 1
fi

echo "==> 1. Build AMD KHD table & standalone kdbgpu driver"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    "$ROOT/tools/kdb/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tools/kdb/capture/gpu_driver.asm" -o "$SCRATCH/kdbgpu"
chmod +x "$SCRATCH/kdbgpu"

if [ ! -x "$KDB" ]; then
    nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
        "$ROOT/tools/kdb/main.asm" -o "$SCRATCH/kdb"
    chmod +x "$SCRATCH/kdb"
    KDB="$SCRATCH/kdb"
fi

echo "==> 2. Offline KGPU transcript replay, PM4 decode (symbolic/bitfield/raw + nested IB), BO unavailable, calibration & KTR"
python3 "$ROOT/tests/kdb/fixtures/gpucap/gen_transcript.py" "$SCRATCH/offline.kgpu"

# Run via unified kdb CLI (-ex batch commands)
"$KDB" \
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
"$KDB" \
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
grep -q "submits=2 bos=3 vas=3 ctxs=1" "$SCRATCH/offline1.out"
grep -q "#0 ctx=1 queue=COMPUTE:0 seq=1 ibs=1" "$SCRATCH/offline1.out"
grep -q "fence=signaled" "$SCRATCH/offline1.out"
grep -q "WRITE_DATA" "$SCRATCH/offline1.out"
grep -q "RELEASE_MEM" "$SCRATCH/offline1.out"
grep -q "INDIRECT_BUFFER" "$SCRATCH/offline1.out"
grep -q "ib_followed=1" "$SCRATCH/offline1.out"
grep -q "err=0" "$SCRATCH/offline1.out"
grep -q "c0033702" "$SCRATCH/offline1.out"
grep -q "\[unavailable: BO not CPU-visible or unmapped\]" "$SCRATCH/offline1.out"
grep -q "calibration: samples=4 freq_khz=100000 best_half_err_ns=1500" "$SCRATCH/offline1.out"
grep -q "cal_cpu_ns=" "$SCRATCH/offline1.out"
grep -q "bo: handle=1 size=65536" "$SCRATCH/offline1.out"
grep -q "cpu_va=unavailable" "$SCRATCH/offline1.out"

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

# Verify standalone kdbgpu driver matches
"$SCRATCH/kdbgpu" capture replay "$SCRATCH/offline.kgpu" --khd "$SCRATCH/amd_pm4.khd" ";" submits ";" ib 0 symbolic > "$SCRATCH/drv.out"
grep -q "submits=2 bos=3 vas=3 ctxs=1" "$SCRATCH/drv.out"
grep -q "ib_followed=1" "$SCRATCH/drv.out"
echo "    OK: offline transcript replay, KHD PM4 decode, nested IB, BO unavailable & determinism passed"

echo "==> 3. GPU-gated live amdgpu ptrace capture test"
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

# Run live ptrace capture under kdb with bounded timeout
timeout 15s nice -n 10 "$KDB" \
    -ex "gpu capture run --out $SCRATCH/live.ktr --khd $SCRATCH/amd_pm4.khd -- $SCRATCH/amd_phase1" \
    -ex "gpu submits" \
    -ex "gpu ib 0 all" \
    -ex "gpu timeline" \
    -ex "gpu bo 0x10000000" \
    -ex "quit" > "$SCRATCH/live.out"

# Verify live capture assertions
grep -q "gpu capture: complete" "$SCRATCH/live.out"
grep -q "submits=1 " "$SCRATCH/live.out"
grep -q "#0 ctx=1 queue=COMPUTE:0 seq=1 ibs=1 bytes=128 fence=signaled" "$SCRATCH/live.out"
# Golden PM4 dwords from examples/gpu/amd_phase1.asm (WRITE_DATA x2, RELEASE_MEM x2, NOP)
grep -q "WRITE_DATA" "$SCRATCH/live.out"
grep -q "RELEASE_MEM" "$SCRATCH/live.out"
grep -q "c0033702" "$SCRATCH/live.out"
grep -q "c0043702" "$SCRATCH/live.out"
grep -q "c0064900" "$SCRATCH/live.out"
grep -q "err=0" "$SCRATCH/live.out"
grep -q "calibration: samples=" "$SCRATCH/live.out"
grep -q "freq_khz=100000" "$SCRATCH/live.out"
grep -q "cal_cpu_ns=" "$SCRATCH/live.out"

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
