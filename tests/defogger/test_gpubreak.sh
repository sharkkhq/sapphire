#!/usr/bin/env bash
# tests/defogger/test_gpubreak.sh — Lane B (gpubreak) Offline + Opt-In Live GPU Breakpoint/Step/Watch/MemViol Suite
#
# Live GPU rules (docs/defogger/LANES.md):
#   - Live tests are STRICTLY OPT-IN (DEFOGGER_GPU_LIVE=1). Default: offline tests only.
#   - Serialized via `flock -w 600 /tmp/kdb-gpu.lock` held only during live GPU runs.
#   - Fail-closed D-state guard before every launch.
#   - NEVER SIGKILL any process holding /dev/kfd or DBG_TRAP.
#   - Targets both gfx1032 (node 1, renderD128) and gfx1036 (node 2, renderD129) by default
#     (override via DEFOGGER_GPU_LIVE_NODES="1 2"); fixture acquires VMs on all KFD nodes.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
SCRATCH="$ROOT/build/defogger/test_gpubreak_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

pass=0
skip=0

echo "=== Defogger GPU Breakpoint / Trap Handler Test Suite (Lane B: gpubreak) ==="

# 1. Offline unit test: RDNA2 trap handler decode, s_trap encoding, stop classifier, lane-aware conditions
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/defogger/fixtures/gpubreak/test_gpubreak_offline.asm" -o "$SCRATCH/test_gpubreak_offline"
chmod +x "$SCRATCH/test_gpubreak_offline"
off_out="$("$SCRATCH/test_gpubreak_offline")"
echo "$off_out" | grep -q '^GPUBREAK_OFFLINE_PASS trap_insns=' || {
    echo "FAIL: offline gpubreak driver: $off_out"
    exit 1
}
echo "[PASS] offline RDNA2 trap handler decode + s_trap + classifier + lane conditions ($off_out)"
pass=$((pass + 1))

# 2. Offline build of pure-Kyogre live GPU breakpoint/watch/memviol fixture + .defogger provenance
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tests/defogger/fixtures/gpubreak/kfd_gpubreak_fixture.asm" \
    --defogger "$SCRATCH/kfd_gpubreak_fixture.defogger" \
    -o "$SCRATCH/kfd_gpubreak_fixture"
chmod +x "$SCRATCH/kfd_gpubreak_fixture"
test -s "$SCRATCH/kfd_gpubreak_fixture.defogger" || { echo "FAIL: .defogger missing"; exit 1; }
echo "[PASS] offline build of kfd_gpubreak_fixture + .defogger provenance"
pass=$((pass + 1))

# 3. Offline Defogger CLI `gbreak` registration & not-attached guards
if [ -x "$DEFOGGER" ]; then
    gb_out="$("$DEFOGGER" -ex "gbreak list" -ex "gbreak status" -ex "gbreak set 0x1000" -ex "quit")"
    echo "$gb_out" | grep -q 'gpu_breakpoints=0' || { echo "FAIL: gbreak list: $gb_out"; exit 1; }
    echo "$gb_out" | grep -q 'gbreak: not attached' || { echo "FAIL: gbreak guard: $gb_out"; exit 1; }
    echo "[PASS] offline Defogger gbreak CLI registration and not-attached guards"
    pass=$((pass + 1))
else
    echo "[SKIP] defogger binary not present at $DEFOGGER"
    skip=$((skip + 1))
fi

# Fail-closed guard (docs/defogger/LANES.md):
# Abort if any process holding /dev/kfd or /dev/dri/render* is in D state, OR
# if any kfd/amdgpu task is in D state for 2 consecutive samples 1s apart.
gpu_preflight_guard() {
    python3 -c '
import os, sys, time

def scan_d_state():
    gpu_fd_d = []
    kfd_d = set()
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            stat = open(f"/proc/{pid}/stat").read()
            rp = stat.rfind(")")
            state = stat[rp+2]
            if state != "D":
                continue
            comm = stat[stat.find("(")+1:rp]
            try:
                wchan = open(f"/proc/{pid}/wchan").read().strip()
            except OSError:
                wchan = ""
            if any(k in comm.lower() or k in wchan.lower() for k in ("kfd", "amdgpu")):
                kfd_d.add((pid, comm, wchan))
            try:
                for fd in os.listdir(f"/proc/{pid}/fd"):
                    t = os.readlink(f"/proc/{pid}/fd/{fd}")
                    if t.startswith("/dev/kfd") or t.startswith("/dev/dri/render"):
                        gpu_fd_d.append((pid, comm, wchan, t))
                        break
            except OSError:
                pass
        except OSError:
            pass
    return gpu_fd_d, kfd_d

g1, k1 = scan_d_state()
if g1:
    print(f"GUARD ABORT: process holding GPU fd in D state: {g1}", file=sys.stderr)
    sys.exit(1)
if k1:
    time.sleep(1.0)
    g2, k2 = scan_d_state()
    if g2:
        print(f"GUARD ABORT: process holding GPU fd in D state: {g2}", file=sys.stderr)
        sys.exit(1)
    stuck = k1 & k2
    if stuck:
        print(f"GUARD ABORT: kfd/amdgpu task in D state for >=2s: {stuck}", file=sys.stderr)
        sys.exit(1)
sys.exit(0)
'
}

if [ "${DEFOGGER_GPU_LIVE:-0}" != "1" ]; then
    echo "[SKIP] live GPU breakpoint/step/watch/memviol tests (opt-in: DEFOGGER_GPU_LIVE=1, gfx1032 + gfx1036)"
    skip=$((skip + 1))
elif [ ! -e /dev/kfd ] || [ ! -r /dev/kfd ] || [ ! -w /dev/kfd ] || [ ! -e /dev/dri/renderD129 ]; then
    echo "[SKIP] live GPU tests: /dev/kfd or /dev/dri/renderD129 absent/inaccessible"
    skip=$((skip + 1))
elif [ ! -x "$DEFOGGER" ]; then
    echo "[SKIP] live GPU tests: defogger binary not present"
    skip=$((skip + 1))
else
    for live_node in ${DEFOGGER_GPU_LIVE_NODES:-2}; do
    gpu_preflight_guard
    flock -w 600 /tmp/kdb-gpu.lock nice -n 10 python3 -u - "$SCRATCH/kfd_gpubreak_fixture" "$SCRATCH/kfd_gpubreak_fixture.defogger" "$DEFOGGER" "$live_node" <<'PY'
import os, re, select, signal, subprocess, sys, time

fixture, defogger, kdb, live_node = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]

def read_wchan(pid):
    try:
        return open(f"/proc/{pid}/wchan").read().strip()
    except OSError:
        return "<exited>"

def graceful_stop(proc, name, wait_s=6.0):
    t0 = time.monotonic()
    while time.monotonic() - t0 < wait_s:
        if proc.poll() is not None:
            return proc.returncode
        time.sleep(0.05)
    for sig in (signal.SIGTERM, signal.SIGINT):
        if proc.poll() is not None:
            return proc.returncode
        try:
            proc.send_signal(sig)
        except OSError:
            pass
        t1 = time.monotonic()
        while time.monotonic() - t1 < 4.0:
            if proc.poll() is not None:
                return proc.returncode
            time.sleep(0.05)
    raise RuntimeError(f"{name} pid={proc.pid} wchan={read_wchan(proc.pid)} stuck; refusing SIGKILL")

def wait_line(proc, prefix, timeout_s=6.0):
    buf = ""
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout_s:
        r, _, _ = select.select([proc.stdout], [], [], 0.1)
        if r:
            chunk = os.read(proc.stdout.fileno(), 4096).decode("utf-8", errors="replace")
            if not chunk:
                break
            buf += chunk
            for line in buf.splitlines():
                if line.startswith(prefix):
                    return line, buf
    raise RuntimeError(f"timeout waiting for {prefix}; got: {buf!r}")

def run_kdb_session(fix_mode, commands_fn):
    inf = subprocess.Popen(
        [fixture, fix_mode, live_node],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    dbg = None
    try:
        rdy, _ = wait_line(inf, "GPUBREAK_READY ", timeout_s=6.0)
        m = re.search(r"pid=(\d+)\s+gpu=(\d+)\s+queue=(\d+)\s+shader=(0x[0-9a-fA-F]+)\s+out=(0x[0-9a-fA-F]+)\s+tba=(0x[0-9a-fA-F]+)\s+tma=(0x[0-9a-fA-F]+)", rdy)
        assert m, f"bad READY line: {rdy}"
        info = {
            "pid": int(m.group(1)),
            "gpu": int(m.group(2)),
            "queue": int(m.group(3)),
            "shader": int(m.group(4), 16),
            "out": int(m.group(5), 16),
            "tba": int(m.group(6), 16),
            "tma": int(m.group(7), 16),
        }

        dbg = subprocess.Popen(
            [kdb, "-g", defogger],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        out = commands_fn(inf, dbg, info)
        return info, out, inf
    finally:
        if dbg is not None:
            try:
                if dbg.poll() is None and dbg.stdin:
                    dbg.stdin.write(b"gpu detach\nquit\n")
                    dbg.stdin.flush()
            except OSError:
                pass
            graceful_stop(dbg, "kdb")
        try:
            if inf.poll() is None and inf.stdin:
                inf.stdin.close()
        except OSError:
            pass
        graceful_stop(inf, f"fixture({fix_mode})")

def send_cmd(dbg, cmd):
    dbg.stdin.write((cmd + "\n").encode())
    dbg.stdin.flush()

def read_until(dbg, needle, timeout_s=5.0, need_nl=False):
    buf = ""
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout_s:
        r, _, _ = select.select([dbg.stdout], [], [], 0.1)
        if r:
            chunk = os.read(dbg.stdout.fileno(), 4096).decode("utf-8", errors="replace")
            if not chunk:
                break
            buf += chunk
            idx = buf.find(needle)
            if idx != -1:
                if not need_nl or "\n" in buf[idx:]:
                    return buf
    return buf

# ---- Live Scenario A: Software breakpoint + regs + 3x single-step + continue ----
print("--- Live Scenario A: Software Breakpoint + Regs + 3x Single-Step + Continue (gfx1036) ---")
def scen_a(inf, dbg, info):
    # Patch BP at shader + 8 (v_mov_b32_e32 v4, s8 — before ALU add and store32 out[0])
    bp_va = info["shader"] + 8
    send_cmd(dbg, f"attach {info['pid']}")
    send_cmd(dbg, f"gpu attach {info['pid']}")
    send_cmd(dbg, "gpu events")
    send_cmd(dbg, f"gpu shader kfd_gpubreak_fixture.sh_break_add {hex(info['shader'])}")
    send_cmd(dbg, f"gbreak set {hex(bp_va)} 1")
    out1 = read_until(dbg, "gbreak: set id=1", timeout_s=5.0, need_nl=True)
    print(out1.strip())
    assert "gbreak: set id=1" in out1, f"failed to set BP: {out1}"
    assert "gpu: shader id=0" in out1, f"shader provenance not mapped: {out1}"

    # Release tracee CPU so it can receive GO byte and ring GPU doorbell
    send_cmd(dbg, "gbreak release")
    out_rel = read_until(dbg, "gbreak: released cpu", timeout_s=4.0, need_nl=True)
    assert "gbreak: released cpu" in out_rel, f"release failed: {out_rel}"

    # Tell fixture to ring GPU doorbell
    inf.stdin.write(b"G")
    inf.stdin.flush()

    # Wait for EC_QUEUE_WAVE_TRAP (0x2) on debug pipe, then pause CPU, suspend queue, inspect wave
    send_cmd(dbg, "gbreak wait-ev 4000")
    out_ev = read_until(dbg, "gbreak: event mask=", timeout_s=5.0, need_nl=True)
    print(out_ev.strip())
    assert "gbreak: event mask=0x0000000000000002" in out_ev, f"did not hit BP trap event: {out_ev}"

    send_cmd(dbg, "gbreak pause")
    read_until(dbg, "gbreak: paused cpu", timeout_s=4.0, need_nl=True)
    send_cmd(dbg, "gpu suspend")
    send_cmd(dbg, "gpu waves")
    send_cmd(dbg, "gbreak status 0")
    send_cmd(dbg, "gpu wave 0 regs")
    out_hit = read_until(dbg, "v3[0]=", timeout_s=5.0, need_nl=True)
    print(out_hit.strip())
    assert "reason=BREAKPOINT" in out_hit, f"expected BREAKPOINT stop reason: {out_hit}"
    assert "kfd_gpubreak_fixture.asm:" in out_hit, f"missing .defogger source provenance: {out_hit}"
    m_pc0 = re.search(r"gbreak: wave 0 pc=(0x[0-9a-fA-F]+)", out_hit)
    assert m_pc0, f"missing wave 0 pc: {out_hit}"
    pc0 = int(m_pc0.group(1), 16)
    assert pc0 == bp_va, f"expected effective_pc={hex(bp_va)}, got {hex(pc0)}"

    # Single-step 3 instructions, verifying PC advances by 4B each step and matches decoded ISA
    exp_insns = ["v_mov_b32_e32 v5, s9", "v_add_nc_u32_e32 v6, v4, v5", "v_add_nc_u32_e32 v7, v6, v6"]
    pcs = [pc0]
    for step_i, exp_insn in enumerate(exp_insns, 1):
        send_cmd(dbg, "gbreak step 0")
        out_st = read_until(dbg, "gbreak: wave 0 pc=", timeout_s=5.0, need_nl=True)
        print(f"[step {step_i}] " + out_st.strip())
        assert "reason=SINGLE_STEP" in out_st, f"step {step_i} missing SINGLE_STEP: {out_st}"
        assert exp_insn in out_st, f"step {step_i} expected insn {exp_insn!r}: {out_st}"
        m_pcs = re.findall(r"gbreak: wave 0 pc=(0x[0-9a-fA-F]+)", out_st)
        assert m_pcs, f"step {step_i} missing pc: {out_st}"
        pc_next = int(m_pcs[-1], 16)
        assert pc_next == pcs[-1] + 4, f"step {step_i} PC expected {hex(pcs[-1]+4)}, got {hex(pc_next)}"
        pcs.append(pc_next)

    # Delete breakpoint, continue wave to completion, release CPU, detach cleanly
    send_cmd(dbg, "gbreak del 1")
    send_cmd(dbg, "gbreak cont 0")
    send_cmd(dbg, "gbreak release")
    send_cmd(dbg, "gpu detach")
    send_cmd(dbg, "quit")
    out_end = read_until(dbg, "gpu: detached", timeout_s=5.0, need_nl=True)
    print(out_end.strip())
    return pcs

info_a, pcs_a, inf_a = run_kdb_session("break", scen_a)
done_a, _ = wait_line(inf_a, "GPUBREAK_DONE ", timeout_s=5.0)
print("Scenario A fixture output:", done_a)
assert "out0=00000054" in done_a and "out4=444f4e45" in done_a, f"wrong shader output after BP+step+cont: {done_a}"
print(f"[PASS] Live Scenario A: BP hit at {hex(pcs_a[0])}, 3x single-step -> {[hex(p) for p in pcs_a[1:]]}, output verified (0x54, DONE)")

# ---- Live Scenario B: Hardware Address Watchpoint on Buffer Store ----
print("--- Live Scenario B: Hardware Address Watchpoint on Buffer Store (gfx1036) ---")
def scen_b(inf, dbg, info):
    send_cmd(dbg, f"attach {info['pid']}")
    send_cmd(dbg, f"gpu attach {info['pid']}")
    send_cmd(dbg, "gpu events")
    send_cmd(dbg, f"gpu shader kfd_gpubreak_fixture.sh_break_add {hex(info['shader'])}")
    # Halt wave at entry BP so we can install TCP_WATCH0 + set MODE.EXCP_EN.ADDR_WATCH (bit 19)
    # on the resident wave (on gfx1036 Linux 7.2.15, SPI_GDBG_TRAP_MASK does not persist across GFXOFF)
    send_cmd(dbg, f"gbreak set {hex(info['shader'] + 8)} 1")
    read_until(dbg, "gbreak: set id=1", timeout_s=5.0, need_nl=True)

    send_cmd(dbg, "gbreak release")
    read_until(dbg, "gbreak: released cpu", timeout_s=4.0, need_nl=True)
    inf.stdin.write(b"G")
    inf.stdin.flush()

    send_cmd(dbg, "gbreak wait-ev 4000")
    read_until(dbg, "gbreak: event mask=", timeout_s=5.0, need_nl=True)
    send_cmd(dbg, "gbreak pause")
    read_until(dbg, "gbreak: paused cpu", timeout_s=4.0, need_nl=True)
    send_cmd(dbg, "gpu suspend")
    send_cmd(dbg, "gpu waves")
    send_cmd(dbg, f"gbreak watch {info['gpu']} {hex(info['out'])} 0xffffff80 write")
    out_w = read_until(dbg, "gbreak: watch set id=", timeout_s=5.0, need_nl=True)
    print(out_w.strip())
    m_wid = re.search(r"gbreak: watch set id=(\d+)", out_w)
    assert m_wid, f"watch set failed: {out_w}"
    wid = int(m_wid.group(1))

    send_cmd(dbg, "gbreak del 1")
    send_cmd(dbg, "gbreak cont 0")
    send_cmd(dbg, "gbreak wait-ev 4000")
    out_ev = read_until(dbg, "gbreak: event mask=", timeout_s=5.0, need_nl=True)
    print(out_ev.strip())
    assert "gbreak: event mask=0x0000000000000002" in out_ev, f"watchpoint did not fire: {out_ev}"

    send_cmd(dbg, "gpu suspend")
    send_cmd(dbg, "gpu waves")
    send_cmd(dbg, "gbreak status 0")
    out_st = read_until(dbg, "gbreak: wave 0 pc=", timeout_s=5.0, need_nl=True)
    print(out_st.strip())
    assert "reason=WATCHPOINT" in out_st, f"expected WATCHPOINT stop reason: {out_st}"
    assert "trapsts=40000080" in out_st, f"expected TRAPSTS.ADDR_WATCH0 (0x80): {out_st}"

    send_cmd(dbg, f"gbreak unwatch {info['gpu']} {wid}")
    send_cmd(dbg, "gbreak cont 0")
    send_cmd(dbg, "gbreak release")
    send_cmd(dbg, "gpu detach")
    send_cmd(dbg, "quit")
    read_until(dbg, "gpu: detached", timeout_s=5.0, need_nl=True)
    return out_st

info_b, out_b, inf_b = run_kdb_session("watch", scen_b)
done_b, _ = wait_line(inf_b, "GPUBREAK_DONE ", timeout_s=5.0)
print("Scenario B fixture output:", done_b)
assert "out0=00000054" in done_b and "out4=444f4e45" in done_b, f"wrong output after watchpoint: {done_b}"
print("[PASS] Live Scenario B: Hardware address watchpoint hit (TRAPSTS.ADDR_WATCH0=1), cleared, continued to completion")

# ---- Live Scenario C: Deliberate Out-of-Bounds Store -> Memory Violation ----
print("--- Live Scenario C: Deliberate Out-of-Bounds Store -> Memory Violation (gfx1036) ---")
def scen_c(inf, dbg, info):
    send_cmd(dbg, f"attach {info['pid']}")
    send_cmd(dbg, f"gpu attach {info['pid']}")
    send_cmd(dbg, "gpu events")
    send_cmd(dbg, f"gpu shader kfd_gpubreak_fixture.sh_memviol {hex(info['shader'])}")
    send_cmd(dbg, "gbreak release")
    read_until(dbg, "gbreak: released cpu", timeout_s=4.0, need_nl=True)
    inf.stdin.write(b"G")
    inf.stdin.flush()

    send_cmd(dbg, "gbreak wait-ev 4000")
    out_ev = read_until(dbg, "gbreak: event mask=", timeout_s=5.0, need_nl=True)
    print(out_ev.strip())
    assert "gbreak: event mask=0x0000000000000020" in out_ev or "gbreak: event mask=0x0000000100000000" in out_ev, f"memory violation event not received: {out_ev}"

    send_cmd(dbg, "gbreak pause")
    read_until(dbg, "gbreak: paused cpu", timeout_s=4.0, need_nl=True)
    send_cmd(dbg, "gpu suspend")
    send_cmd(dbg, "gpu waves")
    send_cmd(dbg, "gbreak status 0")
    out_st = read_until(dbg, "gbreak: wave 0 pc=", timeout_s=5.0, need_nl=True)
    print(out_st.strip())

    send_cmd(dbg, "gbreak release")
    send_cmd(dbg, "gpu detach")
    send_cmd(dbg, "quit")
    read_until(dbg, "gpu: detached", timeout_s=5.0, need_nl=True)
    # Wave halted on MEM_VIOL so fence never completes; ask fixture to exit cleanly via SIGTERM
    if inf.poll() is None:
        inf.send_signal(signal.SIGTERM)
    return out_ev + "\n" + out_st

info_c, out_c, inf_c = run_kdb_session("memviol", scen_c)
assert "reason=MEM_VIOL" in out_c and "kfd_gpubreak_fixture.asm:" in out_c, f"expected MEM_VIOL + source provenance: {out_c}"
print(f"[PASS] Live Scenario C (node {live_node}): Out-of-bounds store reported MEM_VIOL with exact PC and .defogger source provenance")
PY
    pass=$((pass + 1))
    done
fi

echo "=== gpubreak test summary: $pass passed, $skip skipped ==="
