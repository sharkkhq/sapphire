#!/usr/bin/env bash
# tests/kdb/test_kfd.sh — KFD wave-debug offline unit tests + strictly opt-in live tests
#
# SAFETY POLICY (see docs/kdb/gpu-waves.md "Kernel Hazard"):
#   - ALL live /dev/kfd steps are OPT-IN ONLY (KDB_KFD_LIVE=1 for Step 1 no-queue attach;
#     KDB_KFD_LIVE_QUEUE=1 for Step 2 compute queue dispatch). Default: SKIP.
#   - NEVER SIGKILL any process that may hold KFD DBG_TRAP_ENABLE. Graceful SIGTERM/SIGINT
#     wait only; if a process still does not exit, report PID + wchan for investigation.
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

# 2. Offline unit test: signal-handler cleanup path with mock ioctl/close vtable
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/kdb/fixtures/kfd/test_kfd_sig_driver.asm" -o "$SCRATCH/test_kfd_sig_driver"
chmod +x "$SCRATCH/test_kfd_sig_driver"
sig_out="$("$SCRATCH/test_kfd_sig_driver")"
echo "$sig_out" | grep -q '^KFD_SIG_OFFLINE_PASS calls=6 order=RESUME,MODE_NORMAL,DISABLE,CLOSE_PR,CLOSE_PW,CLOSE_KFD$' || {
    echo "FAIL: signal cleanup offline driver: $sig_out"
    exit 1
}
echo "[PASS] offline KFD signal-handler cleanup path ($sig_out)"
pass=$((pass + 1))

# 3. Offline build verification of KFD inferior fixtures (idle + compute)
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/kdb/fixtures/kfd/kfd_idle.asm" -o "$SCRATCH/kfd_idle"
chmod +x "$SCRATCH/kfd_idle"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/kdb/fixtures/kfd/kfd_compute.asm" -o "$SCRATCH/kfd_compute"
chmod +x "$SCRATCH/kfd_compute"
echo "[PASS] offline build of kfd_idle and kfd_compute pure-Kyogre fixtures"
pass=$((pass + 1))

# 4. Offline kdb CLI `gpu` command registration & error handling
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

# 5. Live GPU-gated Step 1 test (OPT-IN ONLY: KDB_KFD_LIVE=1; graceful SIGTERM/SIGINT, NEVER SIGKILL)
check_competing_gpu() {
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

if [ "${KDB_KFD_LIVE:-0}" != "1" ]; then
    echo "[SKIP] live KFD Step 1 attach (opt-in: set KDB_KFD_LIVE=1; see docs/kdb/gpu-waves.md for Linux 7.2.15 KFD SIGKILL hazard)"
    skip=$((skip + 1))
elif [ ! -e /dev/kfd ] || [ ! -r /dev/kfd ] || [ ! -w /dev/kfd ]; then
    echo "[SKIP] live KFD Step 1 attach: /dev/kfd absent or inaccessible"
    skip=$((skip + 1))
elif [ ! -x "$KDB" ]; then
    echo "[SKIP] live KFD Step 1 attach: kdb binary not present"
    skip=$((skip + 1))
elif ! check_competing_gpu; then
    echo "[SKIP] live KFD Step 1 attach: competing GPU workload or wedged KFD kernel state detected"
    skip=$((skip + 1))
else
    # Graceful wait protocol: NEVER send SIGKILL to kdb or a KFD-attached inferior.
    nice -n 10 python3 -u - "$SCRATCH/kfd_idle" "$KDB" <<'PY'
import os, signal, subprocess, sys, time

def read_wchan(pid):
    try:
        return open(f"/proc/{pid}/wchan").read().strip()
    except OSError:
        return "<exited>"

def graceful_wait(proc, name, deadline_s=8.0, grace_s=5.0):
    t0 = time.monotonic()
    while time.monotonic() - t0 < deadline_s:
        rc = proc.poll()
        if rc is not None:
            return rc
        time.sleep(0.05)
    # Escalate only to catchable SIGTERM, then SIGINT — NEVER SIGKILL.
    for sig in (signal.SIGTERM, signal.SIGINT):
        if proc.poll() is not None:
            return proc.returncode
        try:
            proc.send_signal(sig)
        except OSError:
            pass
        t1 = time.monotonic()
        while time.monotonic() - t1 < grace_s:
            rc = proc.poll()
            if rc is not None:
                return rc
            time.sleep(0.05)
    wchan = read_wchan(proc.pid)
    raise RuntimeError(
        f"{name} (pid={proc.pid}, wchan={wchan}) did not exit after SIGTERM/SIGINT; "
        f"refusing to SIGKILL (see docs/kdb/gpu-waves.md) — investigate process state manually"
    )

idle_bin, kdb_bin = sys.argv[1], sys.argv[2]
inf = subprocess.Popen([idle_bin], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
try:
    line = inf.stdout.readline()
    assert line == b"READY\n", f"unexpected inferior line: {line!r}"
    kdb_p = subprocess.Popen(
        [kdb_bin,
         "-ex", f"attach {inf.pid}",
         "-ex", "gpu attach",
         "-ex", "gpu info",
         "-ex", "gpu detach",
         "-ex", "detach",
         "-ex", "quit"],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True
    )
    rc = graceful_wait(kdb_p, "kdb", deadline_s=8.0, grace_s=5.0)
    out = kdb_p.stdout.read()
    assert rc == 0, f"kdb rc={rc}\n{out}"
    assert "WARNING: Do NOT SIGKILL kdb" in out, "missing SIGKILL hazard warning"
    assert "gpu: attached pid=" in out, "missing gpu attach confirmation"
    assert "kfd=1." in out, "missing kfd version"
    assert "dev gpu_id=" in out, "missing device snapshot entry"
    assert "gpu: detached" in out, "missing gpu detach confirmation"
finally:
    try:
        inf.stdin.write(b"x\n")
        inf.stdin.flush()
    except OSError:
        pass
    inf_rc = graceful_wait(inf, "kfd_idle", deadline_s=5.0, grace_s=3.0)
assert inf_rc == 0, f"inferior rc={inf_rc}"
PY
    echo "[PASS] live KFD Step 1 attach + GET_VERSION + GET_DEVICE_SNAPSHOT + clean detach"
    pass=$((pass + 1))
fi

# 6. Live KFD compute queue dispatch (OPT-IN ONLY: KDB_KFD_LIVE_QUEUE=1; graceful wait, NEVER SIGKILL)
if [ "${KDB_KFD_LIVE_QUEUE:-0}" != "1" ]; then
    echo "[SKIP] live KFD compute queue dispatch (opt-in: set KDB_KFD_LIVE_QUEUE=1; see docs/kdb/gpu-waves.md)"
    skip=$((skip + 1))
else
    nice -n 10 "$SCRATCH/kfd_compute" 1
    nice -n 10 "$SCRATCH/kfd_compute" 2
    echo "[PASS] live KFD compute dispatch on node 1 and node 2"
    pass=$((pass + 1))
fi

echo "=== KFD Test Suite Summary: $pass passed, $skip skipped ==="
