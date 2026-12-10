#!/usr/bin/env bash
# tests/defogger/test_perf.sh — End-to-end tests for defogger-perf (stat, record, report, export, attribution, overhead)
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
OUT_DIR="build/defogger/test_perf_$$"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"
trap 'rm -rf "$OUT_DIR"' EXIT

DEFOGGER_PERF="$OUT_DIR/defogger-perf"

echo "=== [1/7] Build defogger-perf & verify contracts (0 findings, 0 UNPROVEN) ==="
nice -n 10 "$SAPPHIRE" build --target sysv_x64 tools/defogger/capture/perf_driver.asm -o "$DEFOGGER_PERF"
chmod +x "$DEFOGGER_PERF"

ADVISE_OUT=$(nice -n 10 "$SAPPHIRE" advise --no-lint --no-fmt --target sysv_x64 --contracts tools/defogger/capture/perf_driver.asm 2>&1)
NON_PROVEN=$(printf '%s\n' "$ADVISE_OUT" | grep -v '^\[PROVEN' | grep -v '^# Sapphire Contract Verification$' || true)
if [ -n "$NON_PROVEN" ]; then
    echo "[FAIL] sapphire advise reported non-PROVEN or findings:"
    printf '%s\n' "$NON_PROVEN"
    exit 1
fi
echo "[PASS] defogger-perf built and all contracts PROVEN (0 findings, 0 UNPROVEN)"

echo "=== [2/10] Assemble perf fixtures with --defogger ==="
for f in ptr_chase branch_misp compute_ipc tiny_exact mt_compute pie_compute; do
    nice -n 10 "$SAPPHIRE" build --target sysv_x64 --defogger "$OUT_DIR/$f.defogger" \
        "tests/defogger/fixtures/perf/$f.asm" -o "$OUT_DIR/$f"
    chmod +x "$OUT_DIR/$f"
done
echo "[PASS] All 6 fixtures assembled with .defogger sidecars"

echo "=== [3/7] Counting mode (stat) characteristics & multiplexing ==="
STAT_CI=$("$DEFOGGER_PERF" stat -- "$OUT_DIR/compute_ipc")
STAT_BM=$("$DEFOGGER_PERF" stat -- "$OUT_DIR/branch_misp")
STAT_PC=$("$DEFOGGER_PERF" stat -- "$OUT_DIR/ptr_chase")

python3 - "$STAT_CI" "$STAT_BM" "$STAT_PC" <<'PY'
import re, sys

stat_ci, stat_bm, stat_pc = sys.argv[1:4]

def get_ipc(txt):
    m = re.search(r"IPC estimate:\s*([0-9]+\.[0-9]+)", txt)
    assert m, f"missing IPC in:\n{txt}"
    return float(m.group(1))

def get_bmr(txt):
    m = re.search(r"Branch mispredict rate:\s*([0-9]+\.[0-9]+)%", txt)
    assert m, f"missing BMR in:\n{txt}"
    return float(m.group(1))

def get_cnt(txt, name):
    m = re.search(rf"{re.escape(name)}.*?(?:scaled=|raw=)(\d+)", txt)
    assert m, f"missing {name} in:\n{txt}"
    # Prefer scaled if multiplexed, else raw
    ms = re.search(rf"{re.escape(name)}.*?scaled=(\d+)", txt)
    return int(ms.group(1)) if ms else int(m.group(1))

ipc_ci = get_ipc(stat_ci)
bmr_ci = get_bmr(stat_ci)
ipc_bm = get_ipc(stat_bm)
bmr_bm = get_bmr(stat_bm)
ipc_pc = get_ipc(stat_pc)
l2_pc  = get_cnt(stat_pc, "l2-miss (0x0964)")
l3_pc  = get_cnt(stat_pc, "l3-dram (0x0844)")

print(f"  compute_ipc: IPC={ipc_ci:.2f} bmr={bmr_ci:.2f}%")
print(f"  branch_misp: IPC={ipc_bm:.2f} bmr={bmr_bm:.2f}%")
print(f"  ptr_chase  : IPC={ipc_pc:.2f} l2_miss={l2_pc} l3_dram={l3_pc}")

assert ipc_ci >= 1.50, f"expected high IPC on compute_ipc, got {ipc_ci}"
assert bmr_ci < 1.0, f"expected <1% branch mispredict on compute_ipc, got {bmr_ci}"
assert bmr_bm >= 15.0, f"expected >=15% branch mispredict on branch_misp, got {bmr_bm}"
assert ipc_pc < 0.50, f"expected low IPC on ptr_chase, got {ipc_pc}"
assert l2_pc > 1000000, f"expected >1M L2 misses on ptr_chase, got {l2_pc}"
assert l3_pc > 500000, f"expected >500k L3/DRAM misses on ptr_chase, got {l3_pc}"
assert "enabled_ns=" in stat_pc and "running_ns=" in stat_pc
assert "[MULTIPLEXED/SCALED]" in stat_pc
PY
echo "[PASS] stat characteristics & multiplexing reporting verified"

echo "=== [4/7] Exactness check: perf instructions vs ptrace single-step on tiny_exact ==="
STAT_TE=$("$DEFOGGER_PERF" stat --core-only -- "$OUT_DIR/tiny_exact")
python3 - "$OUT_DIR/tiny_exact" "$STAT_TE" <<'PY'
import ctypes, os, re, sys

prog, stat_te = sys.argv[1], sys.argv[2]
assert "[EXACT: 100% running]" in stat_te, f"expected 100% running on tiny_exact:\n{stat_te}"
m = re.search(r"instructions\s+raw=(\d+)", stat_te)
assert m, f"missing instructions in:\n{stat_te}"
perf_insns = int(m.group(1))

# Count exact user instructions executed by tiny_exact via ptrace PTRACE_SINGLESTEP
libc = ctypes.CDLL(None, use_errno=True)
PTRACE_TRACEME = 0
PTRACE_SINGLESTEP = 9

pid = os.fork()
if pid == 0:
    libc.ptrace(PTRACE_TRACEME, 0, 0, 0)
    os.execv(prog, [prog])
    os._exit(127)

_, status = os.waitpid(pid, 0)
assert os.WIFSTOPPED(status)
steps = 0
while True:
    rc = libc.ptrace(PTRACE_SINGLESTEP, pid, 0, 0)
    assert rc == 0
    _, status = os.waitpid(pid, 0)
    steps += 1
    if os.WIFEXITED(status):
        break
    assert os.WIFSTOPPED(status)

delta = abs(perf_insns - steps)
print(f"  tiny_exact: ptrace_singlestep={steps} perf_instructions={perf_insns} delta={delta}")
assert delta <= 2, f"instruction count mismatch: ptrace={steps}, perf={perf_insns}, delta={delta}"
PY
echo "[PASS] perf instructions matches ptrace single-step within tolerance (<=2 insns)"

echo "=== [5/7] Sampling (record + report): IBS cache-miss & LBR mispredict attribution ==="
LOAD_LINE=$(grep -n "PTR_CHASE_LOAD_LINE" tests/defogger/fixtures/perf/ptr_chase.asm | cut -d: -f1)
BR_LINE=$(grep -n "UNPREDICTABLE_BRANCH_LINE" tests/defogger/fixtures/perf/branch_misp.asm | cut -d: -f1)

"$DEFOGGER_PERF" record -o "$OUT_DIR/ptr_chase.ktr" --period 200000 -- "$OUT_DIR/ptr_chase"
REP_PC=$("$DEFOGGER_PERF" report -i "$OUT_DIR/ptr_chase.ktr" --defogger "$OUT_DIR/ptr_chase.defogger" --bin "$OUT_DIR/ptr_chase")

"$DEFOGGER_PERF" record -o "$OUT_DIR/branch_misp.ktr" --period 100000 -- "$OUT_DIR/branch_misp"
REP_BM=$("$DEFOGGER_PERF" report -i "$OUT_DIR/branch_misp.ktr" --defogger "$OUT_DIR/branch_misp.defogger" --bin "$OUT_DIR/branch_misp")

python3 - "$REP_PC" "$LOAD_LINE" "$REP_BM" "$BR_LINE" <<'PY'
import re, sys

rep_pc, load_line, rep_bm, br_line = sys.argv[1], int(sys.argv[2]), sys.argv[3], int(sys.argv[4])

# Parse Per-Source-Line table: source:line  pmc  ibs_op  dc_miss  l3_dram  avg_lat  lbr_br  lbr_misp  misp%
def parse_lines(rep):
    rows = []
    in_tbl = False
    for ln in rep.splitlines():
        if ln.startswith("source:line"):
            in_tbl = True
            continue
        if in_tbl:
            if not ln.strip() or ln.startswith("--"):
                break
            parts = ln.split()
            src_line = parts[0]
            lno = int(src_line.split(":")[-1])
            rows.append({
                "src": src_line,
                "line": lno,
                "pmc": int(parts[1]),
                "ibs_op": int(parts[2]),
                "dc_miss": int(parts[3]),
                "l3_dram": int(parts[4]),
                "avg_lat": int(parts[5]),
                "lbr_br": int(parts[6]),
                "lbr_misp": int(parts[7]),
                "misp_pct": int(parts[8].rstrip("%")),
            })
    return rows

pc_rows = parse_lines(rep_pc)
assert pc_rows, f"no source lines in ptr_chase report:\n{rep_pc}"
top_dc = max(pc_rows, key=lambda r: r["dc_miss"])
top_l3 = max(pc_rows, key=lambda r: r["l3_dram"])
print(f"  ptr_chase top DC/L3 miss line: {top_dc['src']} dc_miss={top_dc['dc_miss']} l3_dram={top_dc['l3_dram']} avg_lat={top_dc['avg_lat']} cyc (expected line {load_line})")
assert top_dc["line"] == load_line, f"expected line {load_line} top for DC miss, got {top_dc}"
assert top_l3["line"] == load_line, f"expected line {load_line} top for L3/DRAM miss, got {top_l3}"
assert top_dc["dc_miss"] > 100 and top_dc["avg_lat"] >= 50
assert "mov rax, qword [rbx + rax]" in rep_pc
assert "Hottest Basic Blocks" in rep_pc

bm_rows = parse_lines(rep_bm)
assert bm_rows, f"no source lines in branch_misp report:\n{rep_bm}"
top_misp = max(bm_rows, key=lambda r: r["lbr_misp"])
print(f"  branch_misp top LBR mispred line: {top_misp['src']} lbr_misp={top_misp['lbr_misp']}/{top_misp['lbr_br']} ({top_misp['misp_pct']}%) (expected line {br_line})")
assert top_misp["line"] == br_line, f"expected line {br_line} top for LBR mispredict, got {top_misp}"
assert top_misp["lbr_misp"] > 100 and top_misp["misp_pct"] >= 30
assert "je " in rep_bm
assert "Hottest Basic Blocks" in rep_bm
PY
echo "[PASS] Qualitative IBS & LBR attribution, annotated disasm, and LBR basic blocks verified"

echo "=== [6/7] Deterministic Perfetto protobuf & Chrome JSON export on fixed synthetic KTR ==="
python3 - "$OUT_DIR/synth.ktr" <<'PY'
import struct, sys

# Pure-Python Castagnoli CRC32C
def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0x82F63B78
            else:
                crc >>= 1
    return crc ^ 0xFFFFFFFF

# Build 6 synthetic canonical KtrEvent records (64 bytes each):
#   0: EVT_CLOCK_CAL (15)
#   1: EVT_PERF_COUNTER (20) cycles
#   2: EVT_PERF_SAMPLE (13)
#   3: EVT_PERF_IBS_OP (21) with DC miss + 250 cyc latency
#   4: EVT_PERF_LBR (23) with mispred
#   5: EVT_LOSS (16)
events = [
    (15, 0x01, 104, 0, 1000000, 0,    0, 999999999, 1000000, 1000050, 1),
    (20, 0x01, 104, 1, 2000000, 1234, 0, 0,         500000,  1000000, 1000000),
    (13, 0x04, 100, 2, 3000000, 1234, 1, 0x400149,  0,       0x76,    0),
    (21, 0x04, 102, 3, 4000000, 1234, 1, 0x400145,  0x70000000, (250 << 32) | 0x81, 0),
    (23, 0x04, 100, 4, 5000000, 1234, 1, 0x400120,  0x400128, 1, (2 << 32) | 1),
    (16, 0x01, 100, 5, 6000000, 0,    0, 0,         0,       3,       1),
]
payload = b"".join(struct.pack("<HHIQQIIQQQQ", *e) for e in events)
assert len(payload) == 6 * 64

# 128-byte KtrFileHeader
fhdr = bytearray(128)
struct.pack_into("<IHHIIIIQQQI", fhdr, 0,
    0x3152544B, 1, 1, 128, 0, 1, 0, 0x1122334455667788, 1, 0, 1024)
struct.pack_into("<I", fhdr, 52, crc32c(bytes(fhdr)))

# 96-byte KtrChunkHeader (RAW codec=0, EVENT_COLUMNS=7, HAS_TRAILER=1)
pcrc = crc32c(payload)
chdr = bytearray(96)
struct.pack_into("<IHHHHIIIIIQQQQQQIIQ", chdr, 0,
    0x4352544B, 96, 7, 0, 1, 1, 100, 1, 0, len(events),
    0, 5, 1000000, 6000000, len(payload), len(payload), pcrc, 0, 0)
struct.pack_into("<I", chdr, 84, crc32c(bytes(chdr)))

total_chunk = 96 + len(payload) + 24
trailer = struct.pack("<IIQQ", 0x4552544B, pcrc, 0, total_chunk)

with open(sys.argv[1], "wb") as f:
    f.write(fhdr + chdr + payload + trailer)
PY

"$DEFOGGER_PERF" export -i "$OUT_DIR/synth.ktr" -o "$OUT_DIR/synth1.pftrace" --format perfetto
"$DEFOGGER_PERF" export -i "$OUT_DIR/synth.ktr" -o "$OUT_DIR/synth2.pftrace" --format perfetto
cmp "$OUT_DIR/synth1.pftrace" "$OUT_DIR/synth2.pftrace"

"$DEFOGGER_PERF" export -i "$OUT_DIR/synth.ktr" -o "$OUT_DIR/synth1.json" --format json
"$DEFOGGER_PERF" export -i "$OUT_DIR/synth.ktr" -o "$OUT_DIR/synth2.json" --format json
cmp "$OUT_DIR/synth1.json" "$OUT_DIR/synth2.json"

python3 - "$OUT_DIR/synth1.pftrace" "$OUT_DIR/synth1.json" <<'PY'
import json, sys

pf_path, js_path = sys.argv[1], sys.argv[2]

def read_varint(buf, i):
    val = 0; shift = 0
    while True:
        b = buf[i]; i += 1
        val |= (b & 0x7f) << shift
        if not (b & 0x80): return val, i
        shift += 7

def decode_msg(buf):
    i = 0; fields = []
    while i < len(buf):
        tag, i = read_varint(buf, i)
        fn, wt = tag >> 3, tag & 7
        if wt == 0:
            v, i = read_varint(buf, i)
            fields.append((fn, wt, v))
        elif wt == 2:
            ln, i = read_varint(buf, i)
            fields.append((fn, wt, buf[i:i+ln]))
            i += ln
        else:
            raise ValueError(f"bad wire type {wt}")
    assert i == len(buf)
    return fields

raw = open(pf_path, "rb").read()
pkts = decode_msg(raw)
n_td = n_cs = n_te_inst = n_te_cnt = 0
lat_seen = False
for fn, wt, payload in pkts:
    assert fn == 1 and wt == 2
    pf = dict((f, v) for f, w, v in decode_msg(payload))
    if 60 in pf:
        n_td += 1
        td = dict((f, v) for f, w, v in decode_msg(pf[60]))
        assert 1 in td and 2 in td
        td[2].decode("utf-8")
    elif 6 in pf:
        n_cs += 1
        cs = decode_msg(pf[6])
        assert len(cs) == 2
    elif 11 in pf:
        assert 8 in pf and pf.get(58) == 6 and pf.get(10) == 1
        te = dict((f, v) for f, w, v in decode_msg(pf[11]))
        if te[9] == 3:
            n_te_inst += 1
        elif te[9] == 4:
            n_te_cnt += 1
            if te[11] == 2100 and te.get(30) == 250:
                lat_seen = True
        else:
            raise AssertionError(f"unexpected TrackEvent.type {te[9]}")

print(f"  synthetic Perfetto: bytes={len(raw)} track_desc={n_td} clock_snap={n_cs} instant={n_te_inst} counter={n_te_cnt}")
assert n_td == 14 and n_cs == 1 and n_te_inst == 4 and n_te_cnt == 2 and lat_seen

jd = json.load(open(js_path))
assert len(jd["traceEvents"]) == 6
print(f"  synthetic Chrome JSON: events={len(jd['traceEvents'])}")
PY
echo "[PASS] Deterministic Perfetto protobuf & Chrome JSON export verified on fixed synthetic KTR"

echo "=== [7/10] Measure sampling overhead on compute_ipc ==="
python3 - "$DEFOGGER_PERF" "$OUT_DIR/compute_ipc" "$OUT_DIR/ovh.ktr" <<'PY'
import statistics, subprocess, sys, time

perf_bin, prog, ktr = sys.argv[1:4]

def bench(cmd, n=5):
    times = []
    for _ in range(n):
        t0 = time.monotonic()
        subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        times.append((time.monotonic() - t0) * 1000.0)
    return statistics.median(times)

base_ms = bench([prog])
rec_ms  = bench([perf_bin, "record", "-o", ktr, "--period", "500000", "--", prog])
ovh_pct = ((rec_ms - base_ms) / base_ms) * 100.0
print(f"  [OVERHEAD] compute_ipc baseline={base_ms:.2f}ms record(PMC+LBR+IBS@500k)={rec_ms:.2f}ms overhead={ovh_pct:+.1f}%")
PY

echo "=== [8/10] Multi-thread capture (inherit counting + per-thread ring fan-out) ==="
MT_MAIN_LINE=$(grep -n "MT_MAIN_HOT_LINE" tests/defogger/fixtures/perf/mt_compute.asm | cut -d: -f1)
MT_WORK_LINE=$(grep -n "MT_WORKER_HOT_LINE" tests/defogger/fixtures/perf/mt_compute.asm | cut -d: -f1)
STAT_MT=$("$DEFOGGER_PERF" stat --core-only -- "$OUT_DIR/mt_compute")
REC_MT=$("$DEFOGGER_PERF" record -o "$OUT_DIR/mt_compute.ktr" --period 100000 -- "$OUT_DIR/mt_compute")
REP_MT=$("$DEFOGGER_PERF" report -i "$OUT_DIR/mt_compute.ktr" --defogger "$OUT_DIR/mt_compute.defogger" --bin "$OUT_DIR/mt_compute")

python3 - "$STAT_MT" "$REC_MT" "$REP_MT" "$MT_MAIN_LINE" "$MT_WORK_LINE" <<'PY'
import re, sys

stat_mt, rec_mt, rep_mt, main_ln, work_ln = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
m_ins = re.search(r"instructions\s+raw=(\d+)", stat_mt)
assert m_ins, f"missing instructions in:\n{stat_mt}"
insns = int(m_ins.group(1))
# 2 threads x 20M iters x 5 insns/iter = ~200M instructions (single thread would be ~100M)
assert insns >= 180_000_000, f"expected >=180M inherited instructions across 2 threads, got {insns}"

m_thr = re.search(r"threads=(\d+)", rec_mt)
assert m_thr and int(m_thr.group(1)) == 2, f"expected threads=2 in record output:\n{rec_mt}"

m_rthr = re.search(r"threads=(\d+)", rep_mt)
assert m_rthr and int(m_rthr.group(1)) == 2, f"expected threads=2 in report output:\n{rep_mt}"

assert f":{main_ln}" in rep_mt or f":{main_ln + 1}" in rep_mt or f":{main_ln + 2}" in rep_mt, \
    f"main thread hot loop (line ~{main_ln}) not attributed in:\n{rep_mt}"
assert f":{work_ln}" in rep_mt or f":{work_ln + 1}" in rep_mt or f":{work_ln + 2}" in rep_mt, \
    f"worker thread hot loop (line ~{work_ln}) not attributed in:\n{rep_mt}"
print(f"  mt_compute: inherited_insns={insns} record_threads=2 report_threads=2 (both main & worker lines attributed)")
PY
echo "[PASS] Multi-thread perf stat (inherit) and record/report (per-thread ring fan-out) verified"

echo "=== [9/10] PIE/ASLR load bias recorded in KTR and used in attribution ==="
PIE_LINE=$(grep -n "PIE_HOT_LINE" tests/defogger/fixtures/perf/pie_compute.asm | cut -d: -f1)
"$DEFOGGER_PERF" record -o "$OUT_DIR/pie_compute.ktr" --period 100000 -- "$OUT_DIR/pie_compute"
REP_PIE=$("$DEFOGGER_PERF" report -i "$OUT_DIR/pie_compute.ktr" --defogger "$OUT_DIR/pie_compute.defogger" --bin "$OUT_DIR/pie_compute")

python3 - "$REP_PIE" "$PIE_LINE" <<'PY'
import re, sys

rep_pie, pie_ln = sys.argv[1], int(sys.argv[2])
m_bias = re.search(r"Load bias:\s*(0x[0-9a-fA-F]+)\s*\(base=(0x[0-9a-fA-F]+)\)", rep_pie)
assert m_bias, f"missing Load bias in PIE report:\n{rep_pie}"
bias = int(m_bias.group(1), 16)
base = int(m_bias.group(2), 16)
assert bias > 0 and bias == base, f"expected non-zero ASLR load bias == base for org-0 PIE, got bias={hex(bias)} base={hex(base)}"
assert f"pie_compute.asm:{pie_ln}" in rep_pie or f"pie_compute.asm:{pie_ln + 1}" in rep_pie, \
    f"PIE hot line (~{pie_ln}) not attributed:\n{rep_pie}"
disas_sec = rep_pie.split("Annotated Disassembly")[1].split("Hottest Basic Blocks")[0]
assert "add r8, 0x7" in disas_sec and "xor r8, r9" in disas_sec, \
    f"PIE disassembly failed to decode user loop instructions via load bias:\n{disas_sec}"
print(f"  pie_compute: ASLR load_bias={hex(bias)} attributed to pie_compute.asm:{pie_ln} with decoded disassembly")
PY
echo "[PASS] PIE/ASLR load bias recorded in KTR and used in .defogger + disassembly attribution"

echo "=== [10/10] Uncore PMU detection (amd_l3/amd_df/amd_uncore; never fail if absent) ==="
python3 - "$STAT_MT" <<'PY'
import re, sys
txt = sys.argv[1]
m = re.search(r"Uncore PMUs: amd_l3=(\S+) amd_df=(\S+) amd_uncore=(\S+)", txt)
assert m, f"missing Uncore PMUs line in stat output:\n{txt}"
print(f"  uncore detection: amd_l3={m.group(1)} amd_df={m.group(2)} amd_uncore={m.group(3)}")
PY
echo "[PASS] Uncore PMU detection verified (graceful when absent)"
echo "[ALL PERF TESTS PASSED]"
