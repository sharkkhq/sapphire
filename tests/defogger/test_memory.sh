#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
FIX="${ROOT}/tests/defogger/fixtures"
SCRATCH="$(mktemp -d "${ROOT}/.defogger-memory-test.XXXXXX")"
cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT

# Windows CRLF, explicit holes and a terminal reservation at the 4 GiB bound.
printf '%s\r\n' '00000000-00001000 ---p 00000000 00:00 0 [free]' \
    '00001000-00002000 rw-p 00000000 00:00 0 [private]' \
    '00002000-00003000 ---p 00000000 00:00 0 [free]' \
    '00005000-00006000 r-xp 00000000 00:00 0 [image]' \
    'ffff0000-100000000 ---p 00000000 00:00 0 [reserved]' > "$SCRATCH/windows.maps"
WIN_OUT="$("$DEFOGGER" memory diff "$SCRATCH/windows.maps" "$SCRATCH/windows.maps" --address-space 4g)"
kdb_assert_grep "$WIN_OUT" '^before private=4096 file=4096 stack=0 heap=0 reserved=65536 free=4294893568 largest_free=4294877184$' 'Windows CRLF totals'
kdb_assert_grep "$WIN_OUT" '^bounded_net=0$' 'Windows self diff'

OUT="$("$DEFOGGER" memory diff "${FIX}/memory_before.maps" "${FIX}/memory_after.maps" --address-space 3g)"
kdb_assert_grep "$OUT" '^before private=4096 file=4096 stack=4096 heap=4096 reserved=4096 free=3221204992 largest_free=1862266880$' 'before totals'
kdb_assert_grep "$OUT" '^after private=4096 file=73728 stack=4096 heap=16384 reserved=12288 free=3221114880 largest_free=1862291456$' 'after totals'
kdb_assert_grep "$OUT" '^65536 old=0 new=65536 name=/tmp/libsample.so$' 'new mapping ranks first'
kdb_assert_grep "$OUT" '^12288 old=4096 new=16384 name=\[heap\]$' 'accurate heap growth'
kdb_assert_grep "$OUT" '^8192 old=4096 new=12288 name=\[reserved\]$' 'reserved growth remains used'
kdb_assert_grep "$OUT" '^0 old=4096 new=4096 name=\[private\]$' 'VA movement ignored'
kdb_assert_grep "$OUT" '^net=90112$' 'signed net delta'
kdb_assert_grep "$OUT" '^bounded_net=90112$' 'free conservation net'

python3 - "${DEFOGGER}" "${SCRATCH}" <<'PY'
import pathlib, subprocess, sys
exe, td = sys.argv[1], pathlib.Path(sys.argv[2])

def write(path, lines, crlf=False):
    text = "\n".join(lines) + "\n"
    if crlf: text = text.replace("\n", "\r\n")
    path.write_bytes(text.encode())

def run(a, b, bound=None):
    args = [exe, "memory", "diff", str(a), str(b)]
    if bound: args += ["--address-space", bound]
    return subprocess.run(args, capture_output=True, text=True)

def totals(text, prefix):
    line = next(x for x in text.splitlines() if x.startswith(prefix + " "))
    return {k: int(v) for k, v in (item.split("=", 1) for item in line.split()[1:])}

# Equal-size anonymous records match by stable identity group, never nearest VA.
a = ["1000-2000 rw-p 00000000 00:00 0", "3000-5000 rw-p 00000000 00:00 0", "6000-7000 rw-p 00000000 00:00 0"]
b = ["a000-b000 rw-p 00000000 00:00 0", "c000-d000 rw-p 00000000 00:00 0"]
write(td / "anon-a", a, True); write(td / "anon-b", b)
r = run(td / "anon-a", td / "anon-b")
assert r.returncode == 0, r.stderr
assert "-8192 old=8192 new=0 name=-" in r.stdout, r.stdout
assert "4096 old=4096 new=0" not in r.stdout, r.stdout

# Explicit free ranges coalesce with gaps, are excluded from used diff, and conserve net.
a = ["0000-1000 rw-p 00000000 00:00 0 [private]", "1000-2000 ---p 00000000 00:00 0 [free]", "3000-4000 rw-p 00000000 00:00 0 [reserved]"]
b = ["0000-2000 rw-p 00000000 00:00 0 [private]", "2000-3000 ---p 00000000 00:00 0 [free]", "3000-4000 rw-p 00000000 00:00 0 [reserved]"]
write(td / "free-a", a); write(td / "free-b", b)
r = run(td / "free-a", td / "free-b", "2g")
assert r.returncode == 0, r.stderr
tb, ta = totals(r.stdout, "before"), totals(r.stdout, "after")
bnet = int(r.stdout.split("bounded_net=")[1].splitlines()[0])
assert bnet == tb["free"] - ta["free"] == 4096, (tb, ta, r.stdout)
assert not any("name=[free]" in line for line in r.stdout.splitlines()), r.stdout
assert ta["largest_free"] == 0x80000000 - 0x4000, r.stdout

# Decimal max inode is accepted.
line = "1000-2000 rw-p 00000000 00:00 18446744073709551615 /x"
write(td / "inode-a", [line]); write(td / "inode-b", [line])
assert run(td / "inode-a", td / "inode-b").returncode == 0

# Overlap is rejected even when no bound is supplied.
write(td / "overlap-a", ["1000-3000 rw-p 00000000 00:00 0", "2000-4000 rw-p 00000000 00:00 0"])
assert run(td / "overlap-a", td / "inode-b").returncode == 1

# Full u64 deltas are sign+magnitude and never wrap through i64.
write(td / "max-a", ["0000000000000000-0000000000000001 ---p 00000000 00:00 0 [reserved]"])
write(td / "max-b", ["0000000000000000-ffffffffffffffff ---p 00000000 00:00 0 [reserved]"])
r = run(td / "max-a", td / "max-b")
assert r.returncode == 0, r.stderr
assert "18446744073709551614 old=1 new=18446744073709551615 name=[reserved]" in r.stdout, r.stdout

# 16K repeated records exercise O(n log n) stable grouping without a fixed cap.
with (td / "perf-a").open("w") as fa, (td / "perf-b").open("w") as fb:
    for i in range(16000):
        x = i * 0x2000
        fa.write(f"{x:x}-{x + 0x1000:x} rw-p 00000000 00:00 0\n")
        x += 0x100000
        fb.write(f"{x:x}-{x + 0x1000:x} rw-p 00000000 00:00 0\n")
assert run(td / "perf-a", td / "perf-b").returncode == 0
PY

set +e
"$DEFOGGER" memory diff "${FIX}/memory_before.maps" "${FIX}/memory_after.maps" --address-space 2g >"${SCRATCH}/too-small.out" 2>&1
TOO_SMALL_RC=$?
"$DEFOGGER" memory sample 1 >"${SCRATCH}/missing-bound.out" 2>&1
MISSING_BOUND_RC=$?
set -e
[[ $TOO_SMALL_RC -eq 2 ]]
[[ $MISSING_BOUND_RC -eq 2 ]]

python3 - "$DEFOGGER" "$SCRATCH" <<'PY'
import pathlib, subprocess, sys, random
exe, td = sys.argv[1], pathlib.Path(sys.argv[2])
# A pipe handshake prevents sampling during exec or initial library loading.
with subprocess.Popen([sys.executable, '-c', 'print("ready", flush=True); input()'],
                      stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
    assert child.stdout.readline() == b'ready\n'
    try:
        expected = pathlib.Path(f'/proc/{child.pid}/maps').read_bytes()
        subprocess.run([exe, 'memory', 'snapshot', str(child.pid), str(td / 'live')], check=True)
        assert (td / 'live').read_bytes() == expected
        assert child.poll() is None
    finally:
        child.stdin.write(b'\n')
        child.stdin.flush()

# Independent interval model, mixing true gaps and explicit [free] rows.
rng = random.Random(298)
for trial in range(32):
    end = 0
    gaps = []
    used = 0
    rows = []
    for _ in range(30):
        start = end + rng.randrange(1, 200000)
        gaps.append(start - end)
        if trial % 2:
            rows.append(f'{end:x}-{start:x} ---p 0 00:00 0 [free]')
        end = start + rng.randrange(1, 100000)
        used += end - start
        rows.append(f'{start:x}-{end:x} rw-p 0 00:00 0 [private]')
    gaps.append((2 << 30) - end)
    rng.shuffle(rows)
    path = td / 'random'
    path.write_text('\n'.join(rows))
    result = subprocess.check_output([exe, 'memory', 'diff', path, path, '--address-space', '2g'], text=True)
    assert f'private={used} ' in result and f'free={sum(gaps)} largest_free={max(gaps)}' in result
    assert result.endswith('net=0\nbounded_net=0\n')
PY

echo 'PASS: memory metadata parser, matching, accounting, bounds, CRLF, readiness, and overflow regressions'
