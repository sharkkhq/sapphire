#!/usr/bin/env bash
# tests/kdb/test_kfd.sh — KFD wave-debug offline unit tests + GPU-gated live tests
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
KDB="${KDB:-$ROOT/kdb}"
SCRATCH="$ROOT/build/kdb/test_kfd_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

pass=0
skip=0

echo "=== kdb KFD Wave-Debug Test Suite ==="

# 1. Offline unit test: KFD 1.23 ABI + GFX10.3 CWSR parser + RDNA2 wave PC disassembly
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/kdb/fixtures/kfd/test_cwsr_driver.asm" -o "$SCRATCH/test_cwsr_driver"
chmod +x "$SCRATCH/test_cwsr_driver"
cwsr_out="$("$SCRATCH/test_cwsr_driver")"
echo "$cwsr_out" | grep -q '^CWSR_OFFLINE_PASS insn0=' || { echo "FAIL: CWSR offline driver: $cwsr_out"; exit 1; }
echo "[PASS] offline KFD ABI + GFX10.3 CWSR + RDNA2 disas ($cwsr_out)"
pass=$((pass + 1))

# 2. Offline build verification of KFD inferior fixtures (idle + compute)
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/kdb/fixtures/kfd/kfd_idle.asm" -o "$SCRATCH/kfd_idle"
chmod +x "$SCRATCH/kfd_idle"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/kdb/fixtures/kfd/kfd_compute.asm" -o "$SCRATCH/kfd_compute"
chmod +x "$SCRATCH/kfd_compute"
echo "[PASS] offline build of kfd_idle and kfd_compute pure-Kyogre fixtures"
pass=$((pass + 1))

# 3. Offline kdb CLI `gpu` command registration & error handling
if [ -x "$KDB" ]; then
    gpu_help="$("$KDB" -ex "gpu attach" -ex "gpu info" -ex "quit")"
    echo "$gpu_help" | grep -q 'gpu: no target pid' || { echo "FAIL: gpu attach guard missing: $gpu_help"; exit 1; }
    echo "$gpu_help" | grep -q 'gpu: not attached' || { echo "FAIL: gpu not-attached error missing: $gpu_help"; exit 1; }
    echo "[PASS] offline kdb gpu CLI registration and not-attached guard"
    pass=$((pass + 1))
else
    echo "[SKIP] kdb binary not present at $KDB (build with make -f tools/kdb/build.mk kdb)"
    skip=$((skip + 1))
fi

# 4. Live GPU-gated Step 1 test (no queues: GET_VERSION + DBG_TRAP ENABLE/DISABLE + GET_DEVICE_SNAPSHOT)
check_competing_gpu() {
    # Check if any competing GPU workload is active OR if a prior KFD process is stuck in kernel cleanup
    python3 -c '
import os, sys
for pid in os.listdir("/proc"):
    if not pid.isdigit() or int(pid) == os.getpid():
        continue
    try:
        comm = open(f"/proc/{pid}/comm").read().strip()
        try:
            wchan = open(f"/proc/{pid}/wchan").read().strip()
        except OSError:
            wchan = ""
        if "kfd_process_notifier" in wchan or ("synchronize_srcu" in wchan and comm in ("kdb", "kfd_idle", "kfd_compute")):
            sys.exit(2)
        if comm in ("Hyprland", "Xwayland", "quickshell", "xdg-desktop-portal-hyprland", "kwin_wayland", "sway", "gnome-shell"):
            continue
        fd_dir = f"/proc/{pid}/fd"
        for fd in os.listdir(fd_dir):
            try:
                t = os.readlink(f"{fd_dir}/{fd}")
                if t.startswith("/dev/kfd") or t.startswith("/dev/dri/render"):
                    if "aquarium" in comm:
                        sys.exit(1)
            except OSError:
                pass
    except OSError:
        pass
sys.exit(0)
'
}

if [ ! -e /dev/kfd ] || [ ! -r /dev/kfd ] || [ ! -w /dev/kfd ]; then
    echo "[SKIP] live KFD Step 1 attach: /dev/kfd absent or inaccessible"
    skip=$((skip + 1))
elif [ ! -x "$KDB" ]; then
    echo "[SKIP] live KFD Step 1 attach: kdb binary not present"
    skip=$((skip + 1))
elif ! check_competing_gpu; then
    echo "[SKIP] live KFD Step 1 attach: competing GPU workload detected"
    skip=$((skip + 1))
else
    live_out="$(timeout 10s nice -n 10 python3 -u - "$SCRATCH/kfd_idle" "$KDB" <<'PY'
import subprocess, sys
idle_bin, kdb_bin = sys.argv[1], sys.argv[2]
p = subprocess.Popen([idle_bin], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
try:
    line = p.stdout.readline()
    assert line == b"READY\n", f"unexpected inferior line: {line!r}"
    r = subprocess.run(
        [kdb_bin,
         "-ex", f"attach {p.pid}",
         "-ex", "gpu attach",
         "-ex", "gpu info",
         "-ex", "gpu detach",
         "-ex", "detach",
         "-ex", "quit"],
        capture_output=True, text=True, timeout=6
    )
    print(r.stdout)
    assert r.returncode == 0, f"kdb rc={r.returncode}"
    assert "gpu: attached pid=" in r.stdout, "missing gpu attach confirmation"
    assert "kfd=1." in r.stdout, "missing kfd version"
    assert "dev gpu_id=" in r.stdout, "missing device snapshot entry"
    assert "gpu: detached" in r.stdout, "missing gpu detach confirmation"
finally:
    try:
        p.stdin.write(b"x\n")
        p.stdin.flush()
    except OSError:
        pass
    p.wait(timeout=3)
assert p.returncode == 0, f"inferior rc={p.returncode}"
PY
)"
    echo "[PASS] live KFD Step 1 attach + GET_VERSION + GET_DEVICE_SNAPSHOT + clean detach"
    pass=$((pass + 1))
fi

# 5. Live KFD compute queue dispatch (explicit opt-in; see docs/kdb/gpu-waves.md)
if [ "${KDB_KFD_LIVE_QUEUE:-0}" != "1" ]; then
    echo "[SKIP] live KFD compute queue dispatch (set KDB_KFD_LIVE_QUEUE=1 to run; see docs/kdb/gpu-waves.md)"
    skip=$((skip + 1))
else
    timeout 8s nice -n 10 "$SCRATCH/kfd_compute" 1
    timeout 8s nice -n 10 "$SCRATCH/kfd_compute" 2
    echo "[PASS] live KFD compute dispatch on node 1 and node 2"
    pass=$((pass + 1))
fi

echo "=== KFD Test Suite Summary: $pass passed, $skip skipped ==="
