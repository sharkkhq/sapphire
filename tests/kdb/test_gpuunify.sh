#!/usr/bin/env bash
# tests/kdb/test_gpuunify.sh — Wave 7 Lane A (gpuunify) Unified GPU Debugger Test Suite
# Offline tests (always run):
#   1. Unified GPU entity model + SHA-256 auto shader association (no manual `gpu shader`)
#   2. `info threads`, `thread w0`, `regs` (hex/f32/i32, EXEC filter, all lanes, HW_ID, TTMP, SHADER_REGS aliases)
#   3. `where`, `list`, `disas` with .kdbg SHADER_RANGES provenance, `x` (mapped vs unavailable)
#   4. Unified `gpu` command family (`gpu help`, `gpu complete`, `gpu shaders`, `gpu cwsr`, `gpu image`)
#   5. Unified CPU+GPU timeline in `kdbtui` (headless PTY) and `kdbgui` (`--gpu-shader`)
# Live opt-in test (`KDB_GPU_LIVE=1`):
#   6. Live gfx1036 (node 2, renderD129) under `flock -w 600 /tmp/kdb-gpu.lock` + fail-closed D-state guard
#      with `kfd_spin`: attach, suspend, `info threads`, `thread w0`, `regs`, `where` (auto kfd_spin.asm),
#      `disas`, resume, detach, clean completion (NEVER SIGKILL).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
KDB="${KDB:-$ROOT/kdb}"
SCRATCH="$ROOT/build/kdb/gpuunify_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

pass=0
skip=0

echo "=== Wave 7 Lane A (gpuunify) Test Suite ==="

# Build kdb if not already built
if [ ! -x "$KDB" ]; then
    nice -n 10 make -C "$ROOT" -f tools/kdb/build.mk KYOGRE="$KYOGRE" KDB_BIN="$SCRATCH/kdb" "$SCRATCH/kdb"
    KDB="$SCRATCH/kdb"
fi

# Assemble kfd_spin.asm with --kdbg for real RDNA2 shader + SHADERS/SHADER_RANGES/SHADER_REGS tables
nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
    --kdbg "$SCRATCH/kfd_spin.kdbg" \
    "$ROOT/tests/kdb/fixtures/kfd/kfd_spin.asm" -o "$SCRATCH/kfd_spin"
chmod +x "$SCRATCH/kfd_spin"

# 1-4. Build realistic offline GFX10.3 CWSR fixture embedding exact kfd_spin RDNA2 shader bytes
#      and verify every unified CLI command end-to-end through `kdb`.
nice -n 10 python3 - "$SCRATCH/kfd_spin" "$SCRATCH/kfd_spin.kdbg" "$SCRATCH/cwsr_fixture.bin" "$SCRATCH/kfd_spin_shader.bin" <<'PY'
import struct, sys

bin_path, kdbg_path, cwsr_out, sh_out = sys.argv[1:5]
img = open(bin_path, "rb").read()
kdbg = open(kdbg_path, "rb").read()

# Parse KDBG header + directory to locate RANGES (kind=5) and SHADERS (kind=11)
magic, ver, hsz, flags, tcnt = struct.unpack_from("<4sHHII", kdbg, 0)
assert magic == b"KDBG" and ver == 1
tables = {}
for i in range(tcnt):
    kind, tflags, off, sz, cnt, esz = struct.unpack_from("<IIQQII", kdbg, hsz + i * 32)
    tables[kind] = (off, sz, cnt, esz)

assert 11 in tables and tables[11][2] >= 1, "kfd_spin.kdbg missing SHADERS table"
sh_off = tables[11][0]
host_rng_idx = struct.unpack_from("<I", kdbg, sh_off + 0x18)[0]
code_size = struct.unpack_from("<I", kdbg, sh_off + 0x20)[0]
rng_off = tables[5][0] + host_rng_idx * 56
file_off = struct.unpack_from("<Q", kdbg, rng_off + 0x08)[0]

shader_bytes = img[file_off : file_off + code_size]
assert len(shader_bytes) == code_size and code_size >= 16
open(sh_out, "wb").write(shader_bytes)

# Construct a 64 KiB GFX10.3 CWSR buffer at base_va = 0x10000000:
#   +0x0000..0x0027 : KfdCwsrHeader (40 bytes)
#   +0x0100..0x011F : Control stack (8 dwords = 32 bytes):
#                     2 PM4 header words, 2 state words (w32, vgpr_count=16), 2 wave words (W0, W1)
#   wave_area grows downward from wave_state_offset = 0x8000 down to 0x0120:
#     wave_size per w32 wave with 16 VGPRs = 128 (HWREG) + 512 (SGPR) + 16*128 (VGPR) = 2688 bytes
#     W0: HWREG @ 0x7F80, SGPR @ 0x7D80, VGPR @ 0x7580
#     W1: HWREG @ 0x7500, SGPR @ 0x7300, VGPR @ 0x6B00
#   +0x9000..       : Runtime-loaded shader code object (exact shader_bytes at VA 0x10009000)
BASE_VA = 0x10000000
SHADER_OFF = 0x9000
SHADER_VA = BASE_VA + SHADER_OFF
WAVE0_PC = SHADER_VA + 16  # inside kfd_spin shader body

buf = bytearray(65536)
buf[SHADER_OFF : SHADER_OFF + code_size] = shader_bytes

# Control stack at +0x100, size = 24 bytes (6 dwords: 2 hdr + 2 state + 2 waves)
# Exact GFX10.3 invariant: wave_state_offset - wave_state_size == ctl_off + ctl_sz,
# and wave_state_size == sum of all saved waves (2 * (128 + 512 + 16*128) = 2 * 2688 = 5376)
ctl_off = 0x100
ctl_sz = 24
wave_sz = 128 + 512 + 16 * 128  # 2688 bytes per w32 wave with 16 VGPRs
wave_state_sz = 2 * wave_sz     # 5376 bytes
wave_state_off = ctl_off + ctl_sz + wave_state_sz
struct.pack_into("<IIIIIIQI", buf, 0,
    ctl_off, ctl_sz, wave_state_off, wave_state_sz, 0, 0, 0, 0)

# state0: bit31=1 (state), bit24=1 (w32), bits[5:0]=1 => vgpr_count=(1+1)*8=16, lds=0
state0 = (1 << 31) | (1 << 24) | 1
state1 = 0
# W0: se=1 (bits 25:24), scoreboard=0x12 (simd=1, slot=2), first_wave=bit12
w0_word = (1 << 24) | (1 << 12) | 0x12
# W1: se=0, scoreboard=0x23 (simd=2, slot=3), last_wave=bit29
w1_word = (1 << 29) | 0x23
struct.pack_into("<6I", buf, ctl_off, 0, 0, state0, state1, w0_word, w1_word)

def fill_wave(hw_off, sgpr_off, vgpr_off, pc, exec_mask, vcc, m0, status, trapsts, mode):
    struct.pack_into("<I", buf, hw_off + 0x00, m0)
    struct.pack_into("<I", buf, hw_off + 0x04, pc & 0xFFFFFFFF)
    struct.pack_into("<I", buf, hw_off + 0x08, (pc >> 32) & 0xFFFF)
    struct.pack_into("<I", buf, hw_off + 0x0C, exec_mask & 0xFFFFFFFF)
    struct.pack_into("<I", buf, hw_off + 0x10, (exec_mask >> 32) & 0xFFFFFFFF)
    struct.pack_into("<I", buf, hw_off + 0x14, status)
    struct.pack_into("<I", buf, hw_off + 0x18, trapsts)
    struct.pack_into("<I", buf, hw_off + 0x20, mode)
    struct.pack_into("<I", buf, hw_off + 0x24, 0x00001000)
    struct.pack_into("<I", buf, hw_off + 0x28, 0x00007F00)
    # TTMP0..TTMP3
    struct.pack_into("<4I", buf, hw_off + 0x40, 0x11110000, 0x22220000, 0x33330000, 0x44440000)
    # SGPRs s0..s3 + VCC at s106..s107
    struct.pack_into("<4I", buf, sgpr_off, 0xABCD0000, 0xABCD0001, 0xABCD0002, 0xABCD0003)
    struct.pack_into("<2I", buf, sgpr_off + 106 * 4, vcc & 0xFFFFFFFF, (vcc >> 32) & 0xFFFFFFFF)
    # VGPRs: v0 lane0=1.5f (0x3fc00000), lane1=-99 (inactive in W0), lane2=-2.25f (0xc0100000)
    #        v4 (ir:v0 alias:v_iter in RDNA2 backend) lane0=-42 (0xffffffd6), lane2=7
    struct.pack_into("<I", buf, vgpr_off + 0 * 128 + 0 * 4, 0x3FC00000)
    struct.pack_into("<I", buf, vgpr_off + 0 * 128 + 1 * 4, 0xFFFFFF9D)
    struct.pack_into("<I", buf, vgpr_off + 0 * 128 + 2 * 4, 0xC0100000)
    struct.pack_into("<I", buf, vgpr_off + 4 * 128 + 0 * 4, 0xFFFFFFD6)
    struct.pack_into("<I", buf, vgpr_off + 4 * 128 + 2 * 4, 0x00000007)

w0_hw = wave_state_off - 128
w0_sg = w0_hw - 512
w0_vg = w0_sg - 16 * 128
w1_hw = w0_vg - 128
w1_sg = w1_hw - 512
w1_vg = w1_sg - 16 * 128

fill_wave(w0_hw, w0_sg, w0_vg, WAVE0_PC, 0x0000000000000005, 0x0000000000000001, 0x42, 0x1001, 0x20, 0x03)
fill_wave(w1_hw, w1_sg, w1_vg, SHADER_VA, 0x0000000000000003, 0x0000000000000000, 0x00, 0x1000, 0x00, 0x00)

open(cwsr_out, "wb").write(buf)
PY

OUT="$SCRATCH/offline_cli.out"
nice -n 10 "$KDB" -g "$SCRATCH/kfd_spin.kdbg" \
    -ex "gpu help" \
    -ex "gpu complete s" \
    -ex "gpu image $SCRATCH/kfd_spin" \
    -ex "gpu cwsr $SCRATCH/cwsr_fixture.bin 0x10000000" \
    -ex "gpu shaders" \
    -ex "info threads" \
    -ex "thread w0" \
    -ex "info threads" \
    -ex "regs" \
    -ex "regs f32" \
    -ex "regs i32" \
    -ex "regs all" \
    -ex "where" \
    -ex "list" \
    -ex "disas 6" \
    -ex "x/4wx 0x10000000" \
    -ex "x/4wx 0xdeadbeef0000" \
    -ex "quit" > "$OUT" 2>&1

nice -n 10 python3 - "$OUT" <<'PY'
import sys
txt = open(sys.argv[1]).read()

def must(s, msg=""):
    assert s in txt, f"MISSING {s!r} ({msg})\n--- OUTPUT ---\n{txt[:4000]}"

must("GPU commands:", "gpu help")
must("shaders submits suspend", "gpu complete s")
must("gpu: indexed kdbg shaders=1", "gpu image")
must("gpu: loaded offline CWSR waves=2", "gpu cwsr")
must("gpu shaders: kdbg_indexed=1 mapped=1", "auto shader match via SHA-256")
must("kfd_spin", "shader name in gpu shaders / info threads")
must("W0 gpu=0 q=0 se=1 simd=1 slot=2 w32 exec=0x0000000000000005 pc=0x0000000010009010", "W0 entity row")
must("W1 gpu=0 q=0 se=0 simd=2 slot=3 w32 exec=0x0000000000000003 pc=0x0000000010009000", "W1 entity row")
must("switched to wave W0 at 0x0000000010009010", "thread w0")
must("* W0 gpu=0", "active wave marker in info threads")
must("PC=0x0000000010009010 EXEC=0x0000000000000005 VCC=0x0000000000000001 M0=00000042", "special regs 1")
must("STATUS=00001001 MODE=00000003 TRAPSTS=00000020 HW_ID=", "special regs 2")
must("TTMP0=11110000", "TTMP0")
must("s0=abcd0000", "SGPR s0")
must("VGPRs (lane table, EXEC-filtered, hex):", "EXEC-filtered hex header")
must("L0=3fc00000 L2=c0100000", "v0 EXEC-filtered lanes")
must("[ir:v0 alias:v_iter]", "SHADER_REGS provenance on VGPR")
must("VGPRs (lane table, EXEC-filtered, f32):", "f32 header")
must("L0=1.5 L2=-2.25", "IEEE-754 f32 lane formatting")
must("VGPRs (lane table, EXEC-filtered, i32):", "i32 header")
must("L0=-42 L2=7", "signed i32 lane formatting")
must("L1=ffffff9d(off)", "regs all inactive lane marker")
must("kfd_spin.asm", "where/list/disas kfd_spin.asm provenance")
must("=> 0x0000000010009010:", "disas wave PC cursor")
must("0x0000000010000000: 00000100 00000018 00001618 00001500", "x/4wx mapped GPU memory")
must("gpu memory unavailable at 0x0000deadbeef0000", "x/4wx unmapped GPU memory refused cleanly")
print("ALL_OFFLINE_CLI_CHECKS_PASS")
PY
echo "[PASS] offline unified GPU CLI (entity model, SHA-256 auto shader, regs lane tables + SHADER_REGS, where/list/disas/x, gpu help/complete)"
pass=$((pass + 1))

# 5. Unified CPU+GPU Timeline in TUI (`kdbtui`) and GUI (`kdbgui`) with `--gpu-shader` + `--khd`
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/kdb/ui/kdbtui.asm" -o "$SCRATCH/kdbtui"
chmod +x "$SCRATCH/kdbtui"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/kdb/ui/kdbgui.asm" -o "$SCRATCH/kdbgui"
chmod +x "$SCRATCH/kdbgui"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" "$ROOT/tools/kdb/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"

# Generate synthetic CPU+GPU KTR+KIDX trace using kdbtui --gen-ktr
nice -n 10 "$SCRATCH/kdbtui" --gen-ktr "$SCRATCH/gpu_tl.ktr" "$SCRATCH/gpu_tl.kidx" 128

# Verify kdbtui headless PTY with --gpu-shader + --kdbg + --khd renders RDNA2 shader + KHD packets
nice -n 10 python3 -B - "$ROOT/tests/kdb/fixtures/ui" "$SCRATCH/kdbtui" "$SCRATCH/gpu_tl.ktr" "$SCRATCH/gpu_tl.kidx" \
    "$SCRATCH/kfd_spin.kdbg" "$ROOT/tests/kdb/fixtures/kfd/kfd_spin.asm" \
    "$SCRATCH/amd_pm4.khd" "$SCRATCH/kfd_spin_shader.bin" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from pty_harness import PtySession

kdbtui, ktr, kidx, kdbg, src, khd, gsh = sys.argv[2:9]
sess = PtySession(
    [kdbtui, "--ktr", ktr, "--kidx", kidx, "--kdbg", kdbg, "--src", src, "--khd", khd, "--gpu-shader", gsh],
    cols=120, rows=36
)
try:
    # Switch Source+Disasm pane to GPU RDNA2 shader view (:isa rdna2) -> shows RDNA2 disasm + kfd_spin.asm provenance!
    sess.send(b":isa rdna2\r", 0.15)
    snap_src = sess.screen.text()
    assert "0010000000" in snap_src, f"Expected GPU shader VA 0010000000 in TUI Source pane:\n{snap_src}"
    assert "kfd_spin.asm" in snap_src, f"Expected kfd_spin.asm shader provenance in TUI Source pane:\n{snap_src}"
    # Switch to Layout 3 (Memory & Packets) -> Packet Inspector shows KHD decoded PM4 packets!
    sess.send(b"3", 0.15)
    snap_pkt = sess.screen.text()
    assert "Packets (KHD/PM4)" in snap_pkt and "PKT3_DISPATCH_DIRECT" in snap_pkt, \
        f"Expected KHD-decoded PM4 packets in TUI Layout 3:\n{snap_pkt}"
    sess.send(b"q", 0.1)
finally:
    sess.close()
print("TUI_GPU_SHADER_AND_PACKETS_PASS")
PY

# Verify kdbgui --bench runs cleanly with --gpu-shader + --khd + --kdbg
nice -n 10 "$SCRATCH/kdbgui" --bench --no-ttf \
    --ktr "$SCRATCH/gpu_tl.ktr" --kidx "$SCRATCH/gpu_tl.kidx" \
    --kdbg "$SCRATCH/kfd_spin.kdbg" --src "$ROOT/tests/kdb/fixtures/kfd/kfd_spin.asm" \
    --khd "$SCRATCH/amd_pm4.khd" --gpu-shader "$SCRATCH/kfd_spin_shader.bin" > "$SCRATCH/gui_gpu_bench.txt"
grep -q "view=timeline" "$SCRATCH/gui_gpu_bench.txt"
grep -q "view=packets" "$SCRATCH/gui_gpu_bench.txt"
echo "[PASS] offline unified CPU+GPU timeline + shader source + KHD packets in kdbtui and kdbgui"
pass=$((pass + 1))

# 6. Live Opt-In GPU Test (KDB_GPU_LIVE=1, under flock /tmp/kdb-gpu.lock + fail-closed D-state guard)
#    Strictly targets gfx1036 (KFD node 2, renderD129) — NEVER gfx1032 (hazard table).
if [ "${KDB_GPU_LIVE:-0}" != "1" ]; then
    echo "[SKIP] live gfx1036 unified wave test (opt-in: set KDB_GPU_LIVE=1)"
    skip=$((skip + 1))
elif [ ! -e /dev/kfd ] || [ ! -r /dev/kfd ] || [ ! -w /dev/kfd ]; then
    echo "[SKIP] live gfx1036 unified wave test: /dev/kfd absent or inaccessible"
    skip=$((skip + 1))
else
    # Read live KFD topology gpu_id values (kernel assigns per-boot gpu_id) while preserving exact line numbers
    LIVE_SPIN_ASM="$SCRATCH/kfd_spin.asm"
    LIVE_N1="$(cat /sys/class/kfd/kfd/topology/nodes/1/gpu_id 2>/dev/null || echo 57311)"
    LIVE_N2="$(cat /sys/class/kfd/kfd/topology/nodes/2/gpu_id 2>/dev/null || echo 6471)"
    sed -e "s/^NODE1_GPU_ID     = .*/NODE1_GPU_ID     = ${LIVE_N1}/" \
        -e "s/^NODE2_GPU_ID     = .*/NODE2_GPU_ID     = ${LIVE_N2}/" \
        "$ROOT/tests/kdb/fixtures/kfd/kfd_spin.asm" > "$LIVE_SPIN_ASM"
    nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
        --kdbg "$SCRATCH/kfd_spin_live.kdbg" \
        "$LIVE_SPIN_ASM" -o "$SCRATCH/kfd_spin_live"
    chmod +x "$SCRATCH/kfd_spin_live"

    flock -w 600 /tmp/kdb-gpu.lock nice -n 10 python3 -u - "$SCRATCH/kfd_spin_live" "$SCRATCH/kfd_spin_live.kdbg" "$KDB" <<'PY'
import os, re, signal, subprocess, sys, time
from pathlib import Path

KFD_PAT = re.compile(r"kfd|amdgpu|amdkfd|kfd_process", re.I)

def sample_dstate_kfd():
    hits = set()
    for p in Path("/proc").iterdir():
        if not p.name.isdigit():
            continue
        try:
            st = (p / "status").read_text()
            if "\nState:\tD " not in st:
                continue
            comm = (p / "comm").read_text().strip()
            wchan = (p / "wchan").read_text().strip()
            if KFD_PAT.search(comm) or KFD_PAT.search(wchan):
                hits.add((p.name, comm, wchan))
                continue
            fd_dir = p / "fd"
            for fd in fd_dir.iterdir():
                try:
                    tgt = os.readlink(fd)
                    if tgt == "/dev/kfd" or tgt.startswith("/dev/dri/renderD"):
                        hits.add((p.name, comm, tgt))
                        break
                except OSError:
                    pass
        except OSError:
            pass
    return hits

# Fail-closed guard: abort if KFD/renderD D-state persists across 2 samples 1s apart
s1 = sample_dstate_kfd()
if s1:
    time.sleep(1.0)
    s2 = sample_dstate_kfd()
    if s1 & s2:
        raise RuntimeError(f"Fail-closed guard: persistent KFD/GPU D-state tasks: {s1 & s2}")

def graceful_wait(proc, name, deadline_s=12.0, grace_s=5.0):
    t0 = time.monotonic()
    while time.monotonic() - t0 < deadline_s:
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
    raise RuntimeError(f"{name} (pid={proc.pid}) did not exit after SIGTERM/SIGINT; refusing to SIGKILL")

spin_bin, kdbg_path, kdb_bin = sys.argv[1:4]
# Strictly node 2 (gfx1036, renderD129) — NEVER gfx1032!
inf = subprocess.Popen([spin_bin, "2"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
try:
    ready = inf.stdout.readline().decode("utf-8", errors="replace").strip()
    if not ready.startswith("SPIN_READY "):
        err = inf.stderr.read().decode("utf-8", errors="replace")
        rc_inf = inf.poll()
        raise AssertionError(f"unexpected kfd_spin output: {ready!r} rc={rc_inf} stderr={err!r}")
    kdb_p = subprocess.Popen(
        [kdb_bin,
         "-g", kdbg_path,
         "-ex", f"attach {inf.pid}",
         "-ex", f"gpu image {spin_bin}",
         "-ex", "gpu attach",
         "-ex", "gpu events",
         "-ex", "gpu suspend",
         "-ex", "gpu waves",
         "-ex", "info threads",
         "-ex", "thread w0",
         "-ex", "regs",
         "-ex", "where",
         "-ex", "disas 6",
         "-ex", "gpu resume",
         "-ex", "gpu detach",
         "-ex", "detach",
         "-ex", "quit"],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True
    )
    rc = graceful_wait(kdb_p, "kdb", deadline_s=15.0, grace_s=5.0)
    out = kdb_p.stdout.read()
    assert rc == 0, f"kdb rc={rc}\n{out}"
    assert "gpu: attached pid=" in out, f"attach failed:\n{out}"
    assert "W0 " in out, f"info threads missing wave W0:\n{out}"
    assert "switched to wave W0" in out, f"thread w0 failed:\n{out}"
    assert "PC=0x" in out and "EXEC=0x" in out and "HW_ID=" in out, f"regs failed:\n{out}"
    assert "kfd_spin.asm" in out, f"auto shader provenance missing kfd_spin.asm in where:\n{out}"
    assert "=> 0x" in out, f"disas failed:\n{out}"
    assert "gpu: detached" in out, f"detach failed:\n{out}"
finally:
    try:
        inf.stdin.write(b"x\n")
        inf.stdin.flush()
    except OSError:
        pass
    inf_rc = graceful_wait(inf, "kfd_spin", deadline_s=12.0, grace_s=5.0)
    done_line = inf.stdout.read().decode("utf-8", errors="replace")
assert inf_rc == 0, f"kfd_spin rc={inf_rc}\n{done_line}"
assert "SPIN_DONE" in done_line, f"kfd_spin missing SPIN_DONE: {done_line!r}"
print("LIVE_GFX1036_GPUUNIFY_PASS")
PY
    echo "[PASS] live gfx1036 unified wave debug (info threads, thread w0, regs, auto where kfd_spin.asm, disas, resume, complete)"
    pass=$((pass + 1))
fi

echo "=== gpuunify summary: $pass passed, $skip skipped ==="
