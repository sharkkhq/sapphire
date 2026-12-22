#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
FIX="${ROOT}/tests/defogger/fixtures"
SCRATCH="$(mktemp -d "${ROOT}/.defogger-memory-test.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

OUT="$("$DEFOGGER" memory diff "${FIX}/memory_before.maps" "${FIX}/memory_after.maps" --address-space 3g)"
kdb_assert_grep "$OUT" '^before .* reserved=4096 free=3221204992 committed=16384 used=20480 largest_free=1862266880 largest_free_below_2g=1862266880 largest_free_above_2g=1073741824$' 'before always summarized'
kdb_assert_grep "$OUT" '^after .* reserved=12288 .* committed=98304 used=110592 .*largest_free_below_2g=1862291456 largest_free_above_2g=1073676288$' 'after always summarized'
kdb_assert_grep "$OUT" '^kind=file regions=1 added=1 removed=0 unchanged=0 bytes=65536 largest=65536$' 'per-kind grouped summary'
kdb_assert_grep "$OUT" '^65536 old=0 new=65536 old_addr=- new_addr=0x80000000 name=/tmp/libsample.so$' 'new mapping address and rank'
kdb_assert_grep "$OUT" '^net=90112$' 'committed and reserved net compatibility'
[[ "$OUT" != *"0 old=4096 new=4096"* ]]

python3 - "$DEFOGGER" "$SCRATCH" <<'PY'
import pathlib, random, subprocess, sys
exe, td = sys.argv[1], pathlib.Path(sys.argv[2])

def write(path, lines):
    path.write_text("\n".join(lines) + "\n")

def run(a, b, *opts):
    return subprocess.run([exe, "memory", "diff", str(a), str(b), *opts], text=True, capture_output=True)

# CRLF, explicit free ranges, full-width inode, overlap, and u64 deltas.
windows = td / "windows.maps"
windows.write_bytes(("\r\n".join([
    "00000000-00001000 ---p 00000000 00:00 0 [free]",
    "00001000-00002000 rw-p 00000000 00:00 0 [private]",
    "00002000-00003000 ---p 00000000 00:00 0 [free]",
    "00005000-00006000 r-xp 00000000 00:00 0 [image]",
    "ffff0000-100000000 ---p 00000000 00:00 0 [reserved]"]) + "\r\n").encode())
r = run(windows, windows, "--address-space", "4g")
assert r.returncode == 0 and "before private=4096 file=4096" in r.stdout, (r.returncode, r.stderr)
assert "reserved=65536 free=4294893568" in r.stdout and "largest_free=4294877184" in r.stdout, r.stdout
inode = "1000-2000 rw-p 00000000 00:00 18446744073709551615 /x"
write(td / "inode-a", [inode]); write(td / "inode-b", [inode])
assert run(td / "inode-a", td / "inode-b").returncode == 0
write(td / "overlap", ["1000-3000 rw-p 0 00:00 0", "2000-4000 rw-p 0 00:00 0"])
assert run(td / "overlap", td / "inode-b").returncode == 1
write(td / "max-a", ["0-1 ---p 0 00:00 0 [reserved]"])
write(td / "max-b", ["0-ffffffffffffffff ---p 0 00:00 0 [reserved]"])
r = run(td / "max-a", td / "max-b"); assert r.returncode == 0, r.stderr
assert "18446744073709551614 old=1 new=18446744073709551615" in r.stdout, r.stdout

# Header policy inference, legacy compatibility, and explicit override.
a = td / "head-a"; b = td / "head-b"
write(a, ["# address-space 4g", "1000-2000 rw-p 0 00:00 0 [private]"])
write(b, ["# address-space 4g", "1000-3000 rw-p 0 00:00 0 [private]"])
r = run(a, b); assert r.returncode == 0, r.stderr
assert "largest_free_above_2g=2147483648" in r.stdout, r.stdout
r = run(a, b, "--address-space", "3g", "--address-space", "4g")
assert r.returncode == 2 and r.stdout == "", (r.returncode, r.stdout)
write(td / "legacy-a", ["1000-2000 rw-p 0 00:00 0 [private]"])
write(td / "legacy-b", ["1000-3000 rw-p 0 00:00 0 [private]"])
r = run(td / "legacy-a", td / "legacy-b"); assert r.returncode == 0, r.stderr
assert r.stdout.startswith("before private=") and "free=unknown" in r.stdout and "largest_free=unknown" in r.stdout, r.stdout

# The smallest fitting 2g/3g/4g policy is named in the diagnostic.
write(td / "too-big", ["0-80000001 rw-p 0 00:00 0 [private]"])
r = run(a, td / "too-big", "--address-space", "2g")
assert r.returncode == 2, (r.returncode, r.stdout, r.stderr)

# --top is deterministic across equal deltas and hides unchanged by default.
write(td / "tie-a", ["1000-2000 rw-p 0 00:00 0 [a]", "3000-4000 rw-p 0 00:00 0 [b]", "5000-6000 rw-p 0 00:00 0 [same]"])
write(td / "tie-b", ["9000-b000 rw-p 0 00:00 0 [a]", "c000-e000 rw-p 0 00:00 0 [b]", "f000-10000 rw-p 0 00:00 0 [same]"])
cmd = [exe, "memory", "diff", str(td / "tie-a"), str(td / "tie-b"), "--top", "1"]
r1 = subprocess.run(cmd, text=True, capture_output=True, check=True).stdout
r2 = subprocess.run(cmd, text=True, capture_output=True, check=True).stdout
assert r1 == r2 and r1.count(" old_addr=") == 1 and "0 old=" not in r1, r1
r = subprocess.run(cmd + ["--show-unchanged"], text=True, capture_output=True, check=True).stdout
assert r.count(" old_addr=") == 1 and "kind=file" in r, r
r = subprocess.run(cmd[:-2] + ["--show-unchanged"], text=True, capture_output=True, check=True).stdout
assert "0 old=" in r, r

# Anonymous rw-p rows are grouped as private, matching category accounting.
write(td / "anon-a", ["1000-2000 rw-p 0 00:00 0"])
write(td / "anon-b", ["1000-3000 rw-p 0 00:00 0"])
r = run(td / "anon-a", td / "anon-b")
assert "kind=private regions=1 added=1 removed=0 unchanged=0 bytes=4096" in r.stdout, r.stdout

# 16k rebased anonymous records exercise O(n log n) matching and uncapped input.
with (td / "perf-a").open("w") as fa, (td / "perf-b").open("w") as fb:
    for i in range(16000):
        x = i * 0x2000
        fa.write(f"{x:x}-{x + 0x1000:x} rw-p 0 00:00 0\n")
        x += 0x100000
        fb.write(f"{x:x}-{x + 0x1000:x} rw-p 0 00:00 0\n")
assert run(td / "perf-a", td / "perf-b").returncode == 0

# Live snapshot is a metadata read and preserves exact procfs bytes.
with subprocess.Popen([sys.executable, '-c', 'print("ready", flush=True); input()'],
                      stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
    assert child.stdout.readline() == b"ready\n"
    try:
        expected = pathlib.Path(f"/proc/{child.pid}/maps").read_bytes()
        subprocess.run([exe, "memory", "snapshot", str(child.pid), str(td / "live")], check=True)
        assert (td / "live").read_bytes() == expected and child.poll() is None
    finally:
        child.stdin.write(b"\n"); child.stdin.flush()

# Explicit free rows, true gaps, and the 2g split conserve bytes without overlap.
rng = random.Random(315)
for trial in range(24):
    rows = []
    cursor = 0
    used = 0
    holes = []
    for _ in range(20):
        gap = rng.randrange(1, 10000)
        rows.append(f"{cursor:x}-{cursor + gap:x} ---p 0 00:00 0 [free]" if trial % 2 else None)
        holes.append(gap); cursor += gap
        size = rng.randrange(1, 10000)
        rows.append(f"{cursor:x}-{cursor + size:x} rw-p 0 00:00 0 [private]")
        used += size; cursor += size
    rows = [x for x in rows if x is not None]
    tail = (2 << 30) - cursor; holes.append(tail)
    path = td / f"random-{trial}"; write(path, rows + ([] if trial % 2 else [f"{cursor:x}-{cursor + tail:x} ---p 0 00:00 0 [free]"]))
    r = run(path, path, "--address-space", "2g"); assert r.returncode == 0, r.stderr
    line = next(x for x in r.stdout.splitlines() if x.startswith("before "))
    vals = {k: int(v) for k, v in (x.split("=", 1) for x in line.split()[1:])}
    assert vals["private"] == used and vals["free"] == sum(holes), (vals, used, holes)
    assert vals["largest_free"] == max(holes), (vals, holes)
PY

set +e
"$DEFOGGER" memory diff "${FIX}/memory_before.maps" "${FIX}/memory_after.maps" --address-space 2g >"$SCRATCH/too-small" 2>&1
TOO_SMALL_RC=$?
set -e
[[ $TOO_SMALL_RC -eq 2 ]]
grep -q 'smallest fitting bound: 3g' "$SCRATCH/too-small"

echo 'PASS: memory summaries, grouping, addresses, filtering, bounds, headers, split holes, and regressions'
