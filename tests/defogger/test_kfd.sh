#!/usr/bin/env bash
# tests/defogger/test_kfd.sh — KFD wave-debug offline unit tests + strictly opt-in live tests
#
# SAFETY POLICY (see docs/defogger/gpu-waves.md "Kernel Hazard"):
#   - ALL live /dev/kfd steps are OPT-IN ONLY (DEFOGGER_KFD_LIVE=1 for Step 1 no-queue attach;
#     DEFOGGER_KFD_LIVE_QUEUE=1 for Step 2 compute queue dispatch). Default: SKIP.
#   - NEVER SIGKILL any process that may hold KFD DBG_TRAP_ENABLE. Graceful SIGTERM/SIGINT
#     wait only; if a process still does not exit, report PID + wchan for investigation.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
SCRATCH="$ROOT/build/defogger/test_kfd_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

pass=0
skip=0

echo "=== Defogger KFD Wave-Debug Test Suite ==="

# 1. Offline unit test: KFD 1.23 ABI + GFX10.3 CWSR parser + RDNA2 wave PC disassembly
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/defogger/fixtures/kfd/test_cwsr_driver.asm" -o "$SCRATCH/test_cwsr_driver"
chmod +x "$SCRATCH/test_cwsr_driver"
cwsr_out="$("$SCRATCH/test_cwsr_driver")"
echo "$cwsr_out" | grep -q '^CWSR_OFFLINE_PASS insn0=' || { echo "FAIL: CWSR offline driver: $cwsr_out"; exit 1; }
echo "[PASS] offline KFD ABI + GFX10.3 CWSR + RDNA2 disas ($cwsr_out)"
pass=$((pass + 1))

# 2. Offline unit test: signal-handler cleanup path with mock ioctl/close vtable
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/defogger/fixtures/kfd/test_kfd_sig_driver.asm" -o "$SCRATCH/test_kfd_sig_driver"
chmod +x "$SCRATCH/test_kfd_sig_driver"
sig_out="$("$SCRATCH/test_kfd_sig_driver")"
echo "$sig_out" | grep -q '^KFD_SIG_OFFLINE_PASS calls=6 order=RESUME,MODE_NORMAL,DISABLE,CLOSE_PR,CLOSE_PW,CLOSE_KFD$' || {
    echo "FAIL: signal cleanup offline driver: $sig_out"
    exit 1
}
echo "[PASS] offline KFD signal-handler cleanup path ($sig_out)"
pass=$((pass + 1))

# 2b. Offline unit test: declarative device/kernel hazard guard (mocked uname + device/queue snapshots)
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/defogger/fixtures/kfd/test_kfd_hazard_driver.asm" -o "$SCRATCH/test_kfd_hazard_driver"
chmod +x "$SCRATCH/test_kfd_hazard_driver"
haz_out="$("$SCRATCH/test_kfd_hazard_driver")"
echo "$haz_out" | grep -q 'gpu: HAZARD: NULL dereference in suspend_queues+0x6d8' || {
    echo "FAIL: hazard summary missing: $haz_out"
    exit 1
}
echo "$haz_out" | grep -q 'docs/defogger/gpu-waves.md#kernel-hazard-2-gfx1032-suspend-oops' || {
    echo "FAIL: hazard doc anchor missing: $haz_out"
    exit 1
}
echo "$haz_out" | grep -q -- '--unsafe-known-kernel-bug is refused in batch/script/non-interactive mode' || {
    echo "FAIL: batch override refusal missing: $haz_out"
    exit 1
}
echo "$haz_out" | grep -q 'gpu: evidence required:' || {
    echo "FAIL: hazard evidence-required message missing: $haz_out"
    exit 1
}
echo "$haz_out" | grep -q '^KFD_HAZARD_OFFLINE_PASS checks=13$' || {
    echo "FAIL: hazard offline driver: $haz_out"
    exit 1
}
echo "[PASS] offline KFD declarative device/kernel hazard guard (13 checks, sound ptrace ACQUIRE_VM proof)"
pass=$((pass + 1))

# 3. Offline build verification of KFD inferior fixtures (idle + compute + spin with .defogger)
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/defogger/fixtures/kfd/kfd_idle.asm" -o "$SCRATCH/kfd_idle"
chmod +x "$SCRATCH/kfd_idle"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/defogger/fixtures/kfd/kfd_compute.asm" -o "$SCRATCH/kfd_compute"
chmod +x "$SCRATCH/kfd_compute"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    --defogger "$SCRATCH/kfd_spin.defogger" \
    "$ROOT/tests/defogger/fixtures/kfd/kfd_spin.asm" -o "$SCRATCH/kfd_spin"
chmod +x "$SCRATCH/kfd_spin"
echo "[PASS] offline build of kfd_idle, kfd_compute, and kfd_spin (+ .defogger) pure-Kyogre fixtures"
pass=$((pass + 1))

# 4. Offline Defogger CLI `gpu` command registration, guards, & .defogger shader provenance mapping
if [ -x "$DEFOGGER" ]; then
    gpu_help="$("$DEFOGGER" -ex "gpu attach" -ex "gpu info" -ex "gpu shader foo 0x1000" -ex "quit")"
    echo "$gpu_help" | grep -q 'gpu: no target pid' || { echo "FAIL: gpu attach guard missing: $gpu_help"; exit 1; }
    echo "$gpu_help" | grep -q 'gpu: not attached' || { echo "FAIL: gpu not-attached error missing: $gpu_help"; exit 1; }
    echo "$gpu_help" | grep -q 'gpu: no .defogger loaded' || { echo "FAIL: gpu no-defogger guard missing: $gpu_help"; exit 1; }
    gpu_sh="$("$DEFOGGER" -g "$SCRATCH/kfd_spin.defogger" -ex "gpu shader kfd_spin.kfd_spin 0x700000000000" -ex "gpu shader 0 0x700000001000" -ex "gpu shader nonexistent 0x1000" -ex "quit")"
    echo "$gpu_sh" | grep -q 'gpu: shader id=0 base=0x0000700000000000 size=256' || { echo "FAIL: gpu shader by name: $gpu_sh"; exit 1; }
    echo "$gpu_sh" | grep -q 'gpu: shader id=0 base=0x0000700000001000 size=256' || { echo "FAIL: gpu shader by id: $gpu_sh"; exit 1; }
    echo "$gpu_sh" | grep -q 'gpu: shader not found in .defogger' || { echo "FAIL: gpu shader missing guard: $gpu_sh"; exit 1; }
    echo "[PASS] offline Defogger gpu CLI registration, guards, and .defogger GPU shader provenance mapping"
    pass=$((pass + 1))
else
    echo "[SKIP] defogger binary not present at $DEFOGGER (build with make -f tools/defogger/build.mk defogger)"
    skip=$((skip + 1))
fi

# 5. Live GPU-gated Step 1 test (OPT-IN ONLY: DEFOGGER_KFD_LIVE=1; graceful SIGTERM/SIGINT, NEVER SIGKILL)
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
        if "kfd_process_notifier" in wchan or ("synchronize_srcu" in wchan and comm in ("defogger", "kdb", "kfd_idle", "kfd_compute")):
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

if [ "${DEFOGGER_KFD_LIVE:-0}" != "1" ]; then
    echo "[SKIP] live KFD Step 1 attach (opt-in: set DEFOGGER_KFD_LIVE=1; see docs/defogger/gpu-waves.md for Linux 7.2.15 KFD SIGKILL hazard)"
    skip=$((skip + 1))
elif [ ! -e /dev/kfd ] || [ ! -r /dev/kfd ] || [ ! -w /dev/kfd ]; then
    echo "[SKIP] live KFD Step 1 attach: /dev/kfd absent or inaccessible"
    skip=$((skip + 1))
elif [ ! -x "$DEFOGGER" ]; then
    echo "[SKIP] live KFD Step 1 attach: defogger binary not present"
    skip=$((skip + 1))
elif ! check_competing_gpu; then
    echo "[SKIP] live KFD Step 1 attach: competing GPU workload or wedged KFD kernel state detected"
    skip=$((skip + 1))
else
    # Graceful wait protocol: NEVER send SIGKILL to defogger or a KFD-attached inferior.
    nice -n 10 python3 -u - "$SCRATCH/kfd_idle" "$DEFOGGER" <<'PY'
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
        f"refusing to SIGKILL (see docs/defogger/gpu-waves.md) — investigate process state manually"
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
    assert "WARNING: Do NOT SIGKILL defogger" in out, "missing SIGKILL hazard warning"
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

# 6. Live KFD compute queue dispatch (OPT-IN ONLY: DEFOGGER_KFD_LIVE_QUEUE=1; graceful wait, NEVER SIGKILL)
if [ "${DEFOGGER_KFD_LIVE_QUEUE:-0}" != "1" ]; then
    echo "[SKIP] live KFD compute queue dispatch (opt-in: set DEFOGGER_KFD_LIVE_QUEUE=1; see docs/defogger/gpu-waves.md)"
    skip=$((skip + 1))
elif ! check_competing_gpu; then
    echo "[SKIP] live KFD compute queue dispatch: competing GPU workload or wedged KFD kernel state detected"
    skip=$((skip + 1))
else
    nice -n 10 "$SCRATCH/kfd_compute" 1
    nice -n 10 "$SCRATCH/kfd_compute" 2
    echo "[PASS] live KFD compute dispatch on node 1 and node 2"
    pass=$((pass + 1))
fi

# 7. Live KFD DBG_TRAP wave suspend/CWSR/regs/disas/.defogger/resume (OPT-IN ONLY: DEFOGGER_KFD_LIVE_WAVES=1)
# Late-attach harness defaults to node 2 (gfx1036); on Linux 7.2.x gfx1032 (node 1) requires
# complete ptrace observation of AMDKFD_IOC_ACQUIRE_VM from launch (late attach fails closed).
if [ "${DEFOGGER_KFD_LIVE_WAVES:-0}" != "1" ]; then
    echo "[SKIP] live KFD DBG_TRAP wave control (opt-in: set DEFOGGER_KFD_LIVE_WAVES=1; see docs/defogger/gpu-waves.md)"
    skip=$((skip + 1))
elif [ ! -e /dev/kfd ] || [ ! -r /dev/kfd ] || [ ! -w /dev/kfd ]; then
    echo "[SKIP] live KFD DBG_TRAP wave control: /dev/kfd absent or inaccessible"
    skip=$((skip + 1))
elif [ ! -x "$DEFOGGER" ]; then
    echo "[SKIP] live KFD DBG_TRAP wave control: defogger binary not present"
    skip=$((skip + 1))
elif ! check_competing_gpu; then
    echo "[SKIP] live KFD DBG_TRAP wave control: competing GPU workload or wedged KFD kernel state detected"
    skip=$((skip + 1))
else
    for live_node in ${DEFOGGER_KFD_WAVES_NODES:-${DEFOGGER_KFD_WAVES_NODE:-2}}; do
    flock -w 600 /tmp/kdb-gpu.lock nice -n 10 python3 -u - "$SCRATCH/kfd_spin" "$SCRATCH/kfd_spin.defogger" "$DEFOGGER" "$live_node" <<'PY'
import os, re, signal, subprocess, sys, time
from pathlib import Path

KFD_PAT = re.compile(r"kfd|amdgpu|amdkfd|kfd_process", re.I)

def sample_kfd_dstate():
    rel = set()
    for p in Path("/proc").iterdir():
        if not p.name.isdigit():
            continue
        try:
            tasks = list((p / "task").iterdir())
        except OSError:
            continue
        held_kfd = None
        for t in tasks:
            try:
                st = (t / "stat").read_text()
                fields = st[st.rfind(")") + 2:].split()
                state, flags, start = fields[0], int(fields[6]), fields[19]
                if state != "D":
                    continue
                tcomm = (t / "comm").read_text().strip()
                try:
                    wchan = (t / "wchan").read_text().strip()
                except OSError:
                    wchan = ""
            except OSError:
                continue
            key = (p.name, t.name, start, tcomm, wchan)
            if KFD_PAT.search(tcomm + " " + wchan):
                rel.add(key)
                continue
            if flags & 0x00200000:
                continue
            if held_kfd is None:
                held_kfd = False
                try:
                    for fd in (p / "fd").iterdir():
                        try:
                            if os.readlink(fd) == "/dev/kfd":
                                held_kfd = True
                                break
                        except OSError:
                            pass
                except OSError:
                    pass
            if held_kfd:
                rel.add(key)
    return rel

s1 = sample_kfd_dstate()
time.sleep(1.0)
s2 = sample_kfd_dstate()
if s1 & s2:
    raise RuntimeError(f"Fail-closed KFD D-state guard aborted launch: {sorted(s1 & s2)}")

def read_proc_state(pid):
    try:
        st = Path(f"/proc/{pid}/stat").read_text()
        state = st[st.rfind(")") + 2:].split()[0]
    except OSError:
        state = "<exited>"
    try:
        wchan = Path(f"/proc/{pid}/wchan").read_text().strip()
    except OSError:
        wchan = "<exited>"
    return state, wchan

stop_requested = False
def on_term(signum, _frame):
    global stop_requested
    stop_requested = True
signal.signal(signal.SIGTERM, on_term)
signal.signal(signal.SIGINT, on_term)

def graceful_wait(proc, name, deadline_s=8.0, grace_s=5.0):
    t0 = time.monotonic()
    while time.monotonic() - t0 < deadline_s and not stop_requested:
        rc = proc.poll()
        if rc is not None:
            return rc
        time.sleep(0.05)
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
    st, wchan = read_proc_state(proc.pid)
    raise RuntimeError(
        f"{name} (pid={proc.pid}, state={st}, wchan={wchan}) did not exit after SIGTERM/SIGINT; "
        f"refusing to SIGKILL (see docs/defogger/gpu-waves.md)"
    )

spin_bin, defogger_path, kdb_bin, node = sys.argv[1:5]
inf = subprocess.Popen([spin_bin, node], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
kdb_p = None
kdb_err_msg = None
try:
    line = inf.stdout.readline().strip()
    m = re.match(r"SPIN_READY pid=(\d+) gpu=(\d+) queue=(\d+) shader=(0x[0-9a-fA-F]+) out=(0x[0-9a-fA-F]+)", line)
    assert m, f"unexpected kfd_spin output: {line!r}"
    pid, gpu, qid, shader_va, out_va = m.groups()
    kdb_p = subprocess.Popen(
        [kdb_bin, "-g", defogger_path,
         "-ex", f"attach {pid}",
         "-ex", "gpu attach",
         "-ex", f"gpu shader kfd_spin.kfd_spin {shader_va}",
         "-ex", "gpu events",
         "-ex", "gpu suspend",
         "-ex", "gpu waves",
         "-ex", "gpu wave 0 regs",
         "-ex", "gpu wave 0 disas 6",
         "-ex", "gpu resume",
         "-ex", "gpu detach",
         "-ex", "detach",
         "-ex", "quit"],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True
    )
    rc = graceful_wait(kdb_p, "kdb", deadline_s=8.0, grace_s=5.0)
    out = kdb_p.stdout.read()
    assert rc == 0, f"kdb rc={rc}\n{out}"
    assert "gpu: suspended queues=1" in out, f"missing suspend:\n{out}"
    assert "waves=1" in out, f"missing wave:\n{out}"
    assert "src=tests/defogger/fixtures/kfd/kfd_spin.asm:" in out, f"missing .defogger GPU source provenance:\n{out}"
    assert "PC=0x" in out and "EXEC=0x" in out, f"missing wave regs:\n{out}"
    assert "; tests/defogger/fixtures/kfd/kfd_spin.asm:" in out, f"missing disas provenance:\n{out}"
    assert "gpu: resumed queues=1" in out, f"missing resume:\n{out}"
    assert "gpu: detached" in out, f"missing detach:\n{out}"
except BaseException as exc:
    kdb_err_msg = str(exc)
    raise
finally:
    # Always signal the inferior to exit cleanly and attempt to reap it.
    # If kdb wedged in kernel D-state (e.g. kernel oops), kfd_spin may remain in
    # ptrace_stop ('t') and cannot be woken/reaped from userspace until reboot.
    try:
        if inf.stdin:
            inf.stdin.write("x\n")
            inf.stdin.flush()
    except OSError:
        pass
    if inf.poll() is None:
        st, wchan = read_proc_state(inf.pid)
        if st == "t" and kdb_p is not None and kdb_p.poll() is None:
            kst, kwchan = read_proc_state(kdb_p.pid)
            sys.stderr.write(
                f"WARNING: kdb (pid={kdb_p.pid}, state={kst}, wchan={kwchan}) is wedged in kernel; "
                f"inferior kfd_spin (pid={inf.pid}, state={st}, wchan={wchan}) is stranded in ptrace_stop "
                f"and cannot be woken/reaped by userspace (reboot required; see docs/defogger/gpu-waves.md)\n"
            )
            inf_rc = -1
        else:
            inf_rc = graceful_wait(inf, "kfd_spin", deadline_s=8.0, grace_s=5.0)
    else:
        inf_rc = inf.returncode
    rest = inf.stdout.read() if inf.poll() is not None else ""
assert inf_rc == 0 and "SPIN_DONE" in rest and "done=444f4e45" in rest, f"kfd_spin rc={inf_rc} out={rest!r}"
PY
    echo "[PASS] live KFD DBG_TRAP wave suspend + CWSR + regs + RDNA2 disas + .defogger provenance + resume (node $live_node)"
    pass=$((pass + 1))
    done
fi

echo "=== KFD Test Suite Summary: $pass passed, $skip skipped ==="
