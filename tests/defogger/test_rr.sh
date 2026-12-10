#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
SCRATCH="$ROOT/build/defogger/test_rr_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$SAPPHIRE" ]; then
    echo "ERROR: sapphire assembler not found at $SAPPHIRE" >&2
    exit 1
fi

echo "==> Checking Sapphire contracts on native rr modules..."
ADV_OUT="$(nice -n 10 "$SAPPHIRE" advise --no-lint --no-fmt --target sysv_x64 --prune --contracts "$ROOT/tools/defogger/replay/native.asm" 2>&1)"
if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]'; then
    echo "$ADV_OUT" | grep -E '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]' >&2
    echo "ERROR: contract violation or unproven routine detected" >&2
    exit 1
fi
FINDINGS="$(echo "$ADV_OUT" | grep -v '^# Sapphire' | grep -v '^\[PROVEN' | grep -v '^$' || true)"
if [ -n "$FINDINGS" ]; then
    echo "$FINDINGS" >&2
    echo "ERROR: unexpected advise findings detected" >&2
    exit 1
fi
PROVEN_CNT="$(echo "$ADV_OUT" | grep -c '^\[PROVEN' || true)"
echo "[PASS] ${PROVEN_CNT}/${PROVEN_CNT} contracts PROVEN, 0 advise findings"

echo "==> Assembling defogger-rr and 24 rr fixtures..."
DEFOGGER_RR="$SCRATCH/defogger-rr"
nice -n 10 "$SAPPHIRE" build --target sysv_x64 --prune "$ROOT/tools/defogger/replay/native.asm" -o "$DEFOGGER_RR"
chmod +x "$DEFOGGER_RR"

for f in compute fileio pipeio rdtsc getrandom sigalrm unsupported mt_rr vdso_clock xstate_vec big_read map_shared_excl map_shared_refuse more_syscalls rseq_refuse fork_pipe exec_helper vfork_exec clone3_sockpair sigchld_wait map_shared_proc rseq_det iouring_ops iouring_sqpoll_refuse; do
    nice -n 10 "$SAPPHIRE" build --target sysv_x64 "$ROOT/tests/defogger/fixtures/rr/$f.asm" -o "$SCRATCH/$f"
    chmod +x "$SCRATCH/$f"
done

echo "==> Test 1: Record once, check, replay 3x (identical state) across 6 fixtures..."
# Create an ephemeral input file for fileio, then DELETE it before replay!
printf "sapphire-fileio-deterministic-input-1234567890\n" > "$SCRATCH/input.txt"

for f in compute fileio pipeio rdtsc getrandom sigalrm; do
    TR="$SCRATCH/tr_$f"
    if [ "$f" = "fileio" ]; then
        REC_OUT="$(nice -n 10 "$DEFOGGER_RR" record "$TR" "$SCRATCH/$f" "$SCRATCH/input.txt")"
        rm -f "$SCRATCH/input.txt"
    else
        REC_OUT="$(nice -n 10 "$DEFOGGER_RR" record "$TR" "$SCRATCH/$f")"
    fi
    echo "  [$f] $(echo "$REC_OUT" | grep '^\[RR_RECORD\]')"

    CHK_OUT="$(nice -n 10 "$DEFOGGER_RR" check "$TR")"
    echo "$CHK_OUT" | grep -q '^\[RR_CHECK\] ok ' || { echo "FAIL check $f: $CHK_OUT" >&2; exit 1; }

    BASE_SIG=""
    for run in 1 2 3; do
        REP_OUT="$(nice -n 10 "$DEFOGGER_RR" replay "$TR")"
        echo "$REP_OUT" | grep -q '^\[RR_REPLAY\] ok ' || { echo "FAIL replay $f #$run: $REP_OUT" >&2; exit 1; }
        # Strip time_ns=... and skid_* to verify deterministic state tuple (events, rcb, rip, rax)
        SIG="$(echo "$REP_OUT" | sed -E 's/ skid_samples=.*//')"
        if [ -z "$BASE_SIG" ]; then
            BASE_SIG="$SIG"
        elif [ "$SIG" != "$BASE_SIG" ]; then
            echo "FAIL determinism $f run #$run: '$SIG' != '$BASE_SIG'" >&2
            exit 1
        fi
    done
    echo "  [PASS] $f: 3x replay identical ($BASE_SIG)"
done

echo "==> Test 2: Forward & backward seek via --to N..."
S8="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_fileio" --to 8 | sed -E 's/ skid_samples=.*//')"
S3="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_fileio" --to 3 | sed -E 's/ skid_samples=.*//')"
S6="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_fileio" --to 6 | sed -E 's/ skid_samples=.*//')"
S3B="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_fileio" --to 3 | sed -E 's/ skid_samples=.*//')"
[ "$S3" = "$S3B" ] || { echo "FAIL seek repeat mismatch: '$S3' != '$S3B'" >&2; exit 1; }
echo "$S8" | grep -q 'events=9 ' || { echo "FAIL --to 8: $S8" >&2; exit 1; }
echo "$S3" | grep -q 'events=4 ' || { echo "FAIL --to 3: $S3" >&2; exit 1; }
echo "$S6" | grep -q 'events=7 ' || { echo "FAIL --to 6: $S6" >&2; exit 1; }
echo "[PASS] --to seek (8 -> 3 -> 6 -> 3) exact and deterministic"

echo "==> Test 3: Deliberately corrupted recording => divergence detected at exact event..."
# 3a. Raw byte corruption caught by KTR CRC32C check
cp -r "$SCRATCH/tr_pipeio" "$SCRATCH/tr_corrupt_crc"
python3 -c '
p = "'"$SCRATCH/tr_corrupt_crc/events.ktr"'"
b = bytearray(open(p, "rb").read())
b[200] ^= 0x55
open(p, "wb").write(b)
'
if nice -n 10 "$DEFOGGER_RR" check "$SCRATCH/tr_corrupt_crc" >/dev/null 2>&1; then
    echo "FAIL: corrupted KTR CRC was not rejected by check" >&2
    exit 1
fi
echo "[PASS] raw KTR bit-flip caught by defogger-rr check (CRC32C)"

# 3b. Valid KTR framing with tampered expected rcb_count at event 6 => exact runtime divergence!
cp -r "$SCRATCH/tr_pipeio" "$SCRATCH/tr_corrupt_ev6"
python3 -c '
import struct

def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0x82F63B78
            else:
                crc >>= 1
    return crc ^ 0xFFFFFFFF

p = "'"$SCRATCH/tr_corrupt_ev6/events.ktr"'"
b = bytearray(open(p, "rb").read())
off = 128
found = False
while off < len(b):
    magic, hbytes, kind, codec, flags = struct.unpack_from("<IHHHH", b, off)
    assert magic == 0x4352544B
    stored_bytes = struct.unpack_from("<Q", b, off + 0x40)[0]
    aligned = (stored_bytes + 7) & ~7
    total = 96 + aligned + 24
    if kind == 11:  # KTR_CHUNK_NONDET_INPUT
        ev_idx = struct.unpack_from("<Q", b, off + 96 + 0)[0]
        if ev_idx == 6:
            # Tamper rcb_count (+16 in RrRecordHdr) by +7
            old_rcb = struct.unpack_from("<Q", b, off + 96 + 16)[0]
            struct.pack_into("<Q", b, off + 96 + 16, old_rcb + 7)
            # Recompute valid payload CRC, header CRC, trailer CRC
            pcrc = crc32c(bytes(b[off + 96 : off + 96 + stored_bytes]))
            struct.pack_into("<I", b, off + 0x50, pcrc)
            struct.pack_into("<I", b, off + 0x54, 0)
            hcrc = crc32c(bytes(b[off : off + 96]))
            struct.pack_into("<I", b, off + 0x54, hcrc)
            struct.pack_into("<I", b, off + 96 + aligned + 4, pcrc)
            found = True
            break
    off += total
assert found, "event 6 not found"
open(p, "wb").write(b)
'
nice -n 10 "$DEFOGGER_RR" check "$SCRATCH/tr_corrupt_ev6" >/dev/null
set +e
DIV_OUT="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_corrupt_ev6" 2>&1)"
DIV_RC=$?
set -e
[ "$DIV_RC" -ne 0 ] || { echo "FAIL: tampered event 6 did not fail replay" >&2; exit 1; }
echo "$DIV_OUT" | grep -q '^\[RR_DIVERGENCE\] event=6 field=rcb ' || { echo "FAIL: wrong divergence report: $DIV_OUT" >&2; exit 1; }
echo "[PASS] tampered event 6 divergence detected: $DIV_OUT"

# 3c. Tampered expected register rbx at event 6 => exact field=rbx divergence!
cp -r "$SCRATCH/tr_pipeio" "$SCRATCH/tr_corrupt_reg"
python3 -c '
import struct

def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0x82F63B78
            else:
                crc >>= 1
    return crc ^ 0xFFFFFFFF

p = "'"$SCRATCH/tr_corrupt_reg/events.ktr"'"
b = bytearray(open(p, "rb").read())
off = 128
while off < len(b):
    magic, hbytes, kind = struct.unpack_from("<IHH", b, off)
    stored_bytes = struct.unpack_from("<Q", b, off + 0x40)[0]
    aligned = (stored_bytes + 7) & ~7
    total = 96 + aligned + 24
    if kind == 11:
        ev_idx = struct.unpack_from("<Q", b, off + 96 + 0)[0]
        if ev_idx == 6:
            # Tamper regs.rbx (RrRecordHdr.regs=56, UserRegsX64.rbx=40 -> offset 96)
            old_rbx = struct.unpack_from("<Q", b, off + 96 + 56 + 40)[0]
            struct.pack_into("<Q", b, off + 96 + 56 + 40, old_rbx ^ 0xdead)
            pcrc = crc32c(bytes(b[off + 96 : off + 96 + stored_bytes]))
            struct.pack_into("<I", b, off + 0x50, pcrc)
            struct.pack_into("<I", b, off + 0x54, 0)
            hcrc = crc32c(bytes(b[off : off + 96]))
            struct.pack_into("<I", b, off + 0x54, hcrc)
            struct.pack_into("<I", b, off + 96 + aligned + 4, pcrc)
            break
    off += total
open(p, "wb").write(b)
'
set +e
DIV_REG="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_corrupt_reg" 2>&1)"
DIV_REG_RC=$?
set -e
[ "$DIV_REG_RC" -ne 0 ] || { echo "FAIL: tampered rbx did not fail replay" >&2; exit 1; }
echo "$DIV_REG" | grep -q '^\[RR_DIVERGENCE\] event=6 field=rbx ' || { echo "FAIL: wrong reg divergence: $DIV_REG" >&2; exit 1; }
echo "[PASS] tampered rbx divergence detected: $DIV_REG"

echo "==> Test 4: Unsupported syscall (shmget) => clean refusal..."
set +e
REF_OUT="$(nice -n 10 "$DEFOGGER_RR" record "$SCRATCH/tr_unsup" "$SCRATCH/unsupported" 2>&1)"
REF_RC=$?
set -e
[ "$REF_RC" -eq 2 ] || { echo "FAIL: unsupported syscall returned $REF_RC (expected 2): $REF_OUT" >&2; exit 1; }
echo "$REF_OUT" | grep -q '^\[RR_REFUSE\] syscall=29 ' || { echo "FAIL: wrong refusal message: $REF_OUT" >&2; exit 1; }
echo "[PASS] unsupported syscall refused cleanly (rc=2): $REF_OUT"

echo "==> Test 5: Overhead & Zen 4 PMU counter-skid benchmark..."
NAT_NS="$(python3 -c '
import subprocess, time
t0 = time.perf_counter_ns()
subprocess.run(["'"$SCRATCH/compute"'"], check=False)
print(time.perf_counter_ns() - t0)
')"
REC_BENCH="$(nice -n 10 "$DEFOGGER_RR" record "$SCRATCH/tr_bench" "$SCRATCH/compute")"
REP_BENCH="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_bench")"
REC_NS="$(echo "$REC_BENCH" | sed -E 's/.*time_ns=([0-9]+).*/\1/')"
REP_NS="$(echo "$REP_BENCH" | sed -E 's/.*time_ns=([0-9]+).*/\1/')"
python3 -c '
nat, rec, rep = int("'"$NAT_NS"'"), int("'"$REC_NS"'"), int("'"$REP_NS"'")
print(f"[BENCH] compute (4M RCB): native={nat/1e6:.2f}ms record={rec/1e6:.2f}ms ({rec/nat:.2f}x) replay={rep/1e6:.2f}ms ({rep/nat:.2f}x)")
'

SKID_LIST=""
for i in 1 2 3 4 5; do
    nice -n 10 "$DEFOGGER_RR" record "$SCRATCH/tr_skid_$i" "$SCRATCH/sigalrm" >/dev/null
    ROUT="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_skid_$i")"
    SM="$(echo "$ROUT" | sed -E 's/.*skid_max=(-?[0-9]+).*/\1/')"
    SKID_LIST="$SKID_LIST $SM"
done
echo "[SKID] 5x sigalrm Zen 4 PMU overflow skid (branches):$SKID_LIST"

echo "==> Test 6: Post-execve CPUID faulting re-arm verified (cpuid=1 in rdtsc)..."
CHK_RDTSC="$(nice -n 10 "$DEFOGGER_RR" check "$SCRATCH/tr_rdtsc")"
echo "$CHK_RDTSC" | grep -q 'cpuid=1 ' || { echo "FAIL: expected cpuid=1 after post-execve ARCH_SET_CPUID injection: $CHK_RDTSC" >&2; exit 1; }
echo "[PASS] post-execve CPUID faulting trapped and replayed ($CHK_RDTSC)"

echo "==> Test 7: Wave 4 envelope fixtures (mt_rr, vdso_clock, xstate_vec, big_read, map_shared_excl, more_syscalls)..."
for f in mt_rr vdso_clock xstate_vec big_read map_shared_excl more_syscalls; do
    TR="$SCRATCH/tr_$f"
    REC_OUT="$(nice -n 10 "$DEFOGGER_RR" record "$TR" "$SCRATCH/$f")"
    REC_LN="$(echo "$REC_OUT" | grep '^\[RR_RECORD\]')"
    echo "  [$f] $REC_LN"
    CHK_OUT="$(nice -n 10 "$DEFOGGER_RR" check "$TR")"
    echo "$CHK_OUT" | grep -q '^\[RR_CHECK\] ok ' || { echo "FAIL check $f: $CHK_OUT" >&2; exit 1; }

    R1="$(nice -n 10 "$DEFOGGER_RR" replay "$TR" | sed -E 's/ time_ns=[0-9]+//; s/ skid_samples=[0-9]+ skid_min=-?[0-9]+ skid_max=-?[0-9]+//')"
    R2="$(nice -n 10 "$DEFOGGER_RR" replay "$TR" | sed -E 's/ time_ns=[0-9]+//; s/ skid_samples=[0-9]+ skid_min=-?[0-9]+ skid_max=-?[0-9]+//')"
    R3="$(nice -n 10 "$DEFOGGER_RR" replay "$TR" | sed -E 's/ time_ns=[0-9]+//; s/ skid_samples=[0-9]+ skid_min=-?[0-9]+ skid_max=-?[0-9]+//')"
    echo "$R1" | grep -q '^\[RR_REPLAY\] ok ' || { echo "FAIL replay $f: $R1" >&2; exit 1; }
    [ "$R1" = "$R2" ] && [ "$R2" = "$R3" ] || { echo "FAIL non-deterministic replay $f: $R1 | $R2 | $R3" >&2; exit 1; }
    echo "  [PASS] $f: 3x replay identical ($R1)"
done

echo "==> Test 8: XSTATE (XMM/YMM/ZMM + MXCSR) divergence detection..."
cp -r "$SCRATCH/tr_xstate_vec" "$SCRATCH/tr_corrupt_xs"
python3 -c '
import struct

def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0x82F63B78
            else:
                crc >>= 1
    return crc ^ 0xFFFFFFFF

p = "'"$SCRATCH/tr_corrupt_xs/events.ktr"'"
b = bytearray(open(p, "rb").read())
off = 128
while off < len(b):
    magic, hbytes, kind = struct.unpack_from("<IHH", b, off)
    stored_bytes = struct.unpack_from("<Q", b, off + 0x40)[0]
    aligned = (stored_bytes + 7) & ~7
    total = 96 + aligned + 24
    if kind == 11:
        ev_idx = struct.unpack_from("<Q", b, off + 96 + 0)[0]
        if ev_idx == 2:
            # Tamper RrRecordHdr.xstate_crc32c at offset 272
            old_xs = struct.unpack_from("<I", b, off + 96 + 272)[0]
            struct.pack_into("<I", b, off + 96 + 272, old_xs ^ 0x55aa55aa)
            pcrc = crc32c(bytes(b[off + 96 : off + 96 + stored_bytes]))
            struct.pack_into("<I", b, off + 0x50, pcrc)
            struct.pack_into("<I", b, off + 0x54, 0)
            hcrc = crc32c(bytes(b[off : off + 96]))
            struct.pack_into("<I", b, off + 0x54, hcrc)
            struct.pack_into("<I", b, off + 96 + aligned + 4, pcrc)
            break
    off += total
open(p, "wb").write(b)
'
set +e
DIV_XS="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_corrupt_xs" 2>&1)"
DIV_XS_RC=$?
set -e
[ "$DIV_XS_RC" -ne 0 ] || { echo "FAIL: tampered xstate did not fail replay" >&2; exit 1; }
echo "$DIV_XS" | grep -q '^\[RR_DIVERGENCE\] event=2 field=xstate ' || { echo "FAIL: wrong xstate divergence: $DIV_XS" >&2; exit 1; }
echo "[PASS] tampered xstate divergence detected: $DIV_XS"

echo "==> Test 9: Non-exclusive MAP_SHARED & rseq explicit refusals (rc=2)..."
set +e
REF_SHM="$(nice -n 10 "$DEFOGGER_RR" record "$SCRATCH/tr_ref_shm" "$SCRATCH/map_shared_refuse" 2>&1)"
REF_SHM_RC=$?
set -e
[ "$REF_SHM_RC" -eq 2 ] || { echo "FAIL: non-exclusive MAP_SHARED returned $REF_SHM_RC (expected 2): $REF_SHM" >&2; exit 1; }
echo "$REF_SHM" | grep -q '^\[RR_REFUSE\] syscall=9 ' || { echo "FAIL: wrong MAP_SHARED refusal: $REF_SHM" >&2; exit 1; }
echo "[PASS] non-exclusive MAP_SHARED refused cleanly (rc=2): $REF_SHM"

set +e
REF_RSEQ="$(nice -n 10 "$DEFOGGER_RR" record "$SCRATCH/tr_ref_rseq" "$SCRATCH/rseq_refuse" 2>&1)"
REF_RSEQ_RC=$?
set -e
[ "$REF_RSEQ_RC" -eq 2 ] || { echo "FAIL: rseq returned $REF_RSEQ_RC (expected 2): $REF_RSEQ" >&2; exit 1; }
echo "$REF_RSEQ" | grep -q '^\[RR_REFUSE\] syscall=334 ' || { echo "FAIL: wrong rseq refusal: $REF_RSEQ" >&2; exit 1; }
echo "[PASS] rseq refused cleanly (rc=2): $REF_RSEQ"

echo "==> Test 10: Wave 5 envelope fixtures (fork_pipe, vfork_exec, clone3_sockpair, sigchld_wait, map_shared_proc, rseq_det, iouring_ops)..."
for f in fork_pipe vfork_exec clone3_sockpair sigchld_wait map_shared_proc rseq_det iouring_ops; do
    TR="$SCRATCH/tr_$f"
    if [ "$f" = "vfork_exec" ]; then
        REC_OUT="$(nice -n 10 "$DEFOGGER_RR" record "$TR" "$SCRATCH/$f" "$SCRATCH/exec_helper")"
    elif [ "$f" = "iouring_ops" ]; then
        REC_OUT="$(nice -n 10 "$DEFOGGER_RR" record "$TR" "$SCRATCH/$f" "$SCRATCH/iour_test.dat")"
        # Delete the file before replay to prove io_uring_enter completions are 100% emulated!
        rm -f "$SCRATCH/iour_test.dat"
    else
        REC_OUT="$(nice -n 10 "$DEFOGGER_RR" record "$TR" "$SCRATCH/$f")"
    fi
    REC_LN="$(echo "$REC_OUT" | grep '^\[RR_RECORD\]')"
    echo "  [$f] $REC_LN"
    # Verify expected non-failure exit status (fixture failure codes are >= 90)
    EX_CODE="$(echo "$REC_LN" | sed -E 's/.*exit=(-?[0-9]+).*/\1/')"
    [ "$EX_CODE" -lt 90 ] && [ "$EX_CODE" -ge 0 ] || { echo "FAIL fixture $f exited with error code $EX_CODE" >&2; exit 1; }

    CHK_OUT="$(nice -n 10 "$DEFOGGER_RR" check "$TR")"
    echo "$CHK_OUT" | grep -q '^\[RR_CHECK\] ok ' || { echo "FAIL check $f: $CHK_OUT" >&2; exit 1; }

    R1="$(nice -n 10 "$DEFOGGER_RR" replay "$TR" | sed -E 's/ time_ns=[0-9]+//; s/ skid_samples=[0-9]+ skid_min=-?[0-9]+ skid_max=-?[0-9]+//')"
    R2="$(nice -n 10 "$DEFOGGER_RR" replay "$TR" | sed -E 's/ time_ns=[0-9]+//; s/ skid_samples=[0-9]+ skid_min=-?[0-9]+ skid_max=-?[0-9]+//')"
    R3="$(nice -n 10 "$DEFOGGER_RR" replay "$TR" | sed -E 's/ time_ns=[0-9]+//; s/ skid_samples=[0-9]+ skid_min=-?[0-9]+ skid_max=-?[0-9]+//')"
    echo "$R1" | grep -q '^\[RR_REPLAY\] ok ' || { echo "FAIL replay $f: $R1" >&2; exit 1; }
    [ "$R1" = "$R2" ] && [ "$R2" = "$R3" ] || { echo "FAIL non-deterministic replay $f: $R1 | $R2 | $R3" >&2; exit 1; }
    echo "  [PASS] $f: 3x replay identical ($R1)"
done

echo "==> Test 11: Wave 5 tampering detection (process tree + io_uring)..."
cp -r "$SCRATCH/tr_fork_pipe" "$SCRATCH/tr_corrupt_fp"
python3 -c '
import struct

def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0x82F63B78
            else:
                crc >>= 1
    return crc ^ 0xFFFFFFFF

p = "'"$SCRATCH/tr_corrupt_fp/events.ktr"'"
b = bytearray(open(p, "rb").read())
off = 128
found = False
while off < len(b):
    magic, hbytes, kind = struct.unpack_from("<IHH", b, off)
    stored_bytes = struct.unpack_from("<Q", b, off + 0x40)[0]
    aligned = (stored_bytes + 7) & ~7
    total = 96 + aligned + 24
    if kind == 11:
        ev_idx = struct.unpack_from("<Q", b, off + 96 + 0)[0]
        if ev_idx == 4:
            old_rax = struct.unpack_from("<Q", b, off + 96 + 32)[0]
            struct.pack_into("<Q", b, off + 96 + 32, old_rax ^ 0x1)
            pcrc = crc32c(bytes(b[off + 96 : off + 96 + stored_bytes]))
            struct.pack_into("<I", b, off + 0x50, pcrc)
            struct.pack_into("<I", b, off + 0x54, 0)
            hcrc = crc32c(bytes(b[off : off + 96]))
            struct.pack_into("<I", b, off + 0x54, hcrc)
            struct.pack_into("<I", b, off + 96 + aligned + 4, pcrc)
            found = True
            break
    off += total
assert found
open(p, "wb").write(b)
'
set +e
DIV_FP="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_corrupt_fp" 2>&1)"
DIV_FP_RC=$?
set -e
[ "$DIV_FP_RC" -ne 0 ] || { echo "FAIL: tampered fork_pipe did not fail replay" >&2; exit 1; }
echo "$DIV_FP" | grep -q '^\[RR_DIVERGENCE\] ' || { echo "FAIL: wrong fork_pipe divergence: $DIV_FP" >&2; exit 1; }
echo "[PASS] tampered fork_pipe divergence detected: $DIV_FP"

# Also tamper io_uring_enter return value in iouring_ops
cp -r "$SCRATCH/tr_iouring_ops" "$SCRATCH/tr_corrupt_iour"
python3 -c '
import struct

def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0x82F63B78
            else:
                crc >>= 1
    return crc ^ 0xFFFFFFFF

p = "'"$SCRATCH/tr_corrupt_iour/events.ktr"'"
b = bytearray(open(p, "rb").read())
off = 128
found = False
while off < len(b):
    magic, hbytes, kind = struct.unpack_from("<IHH", b, off)
    stored_bytes = struct.unpack_from("<Q", b, off + 0x40)[0]
    aligned = (stored_bytes + 7) & ~7
    total = 96 + aligned + 24
    if kind == 11:
        ev_idx = struct.unpack_from("<Q", b, off + 96 + 0)[0]
        if ev_idx == 7:
            old_rcb = struct.unpack_from("<Q", b, off + 96 + 16)[0]
            struct.pack_into("<Q", b, off + 96 + 16, old_rcb + 3)
            pcrc = crc32c(bytes(b[off + 96 : off + 96 + stored_bytes]))
            struct.pack_into("<I", b, off + 0x50, pcrc)
            struct.pack_into("<I", b, off + 0x54, 0)
            hcrc = crc32c(bytes(b[off : off + 96]))
            struct.pack_into("<I", b, off + 0x54, hcrc)
            struct.pack_into("<I", b, off + 96 + aligned + 4, pcrc)
            found = True
            break
    off += total
assert found
open(p, "wb").write(b)
'
set +e
DIV_IOUR="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_corrupt_iour" 2>&1)"
DIV_IOUR_RC=$?
set -e
[ "$DIV_IOUR_RC" -ne 0 ] || { echo "FAIL: tampered iouring_ops did not fail replay" >&2; exit 1; }
echo "$DIV_IOUR" | grep -q '^\[RR_DIVERGENCE\] event=7 field=rcb ' || { echo "FAIL: wrong iouring divergence: $DIV_IOUR" >&2; exit 1; }
echo "[PASS] tampered iouring_ops divergence detected: $DIV_IOUR"

echo "==> Test 12: io_uring IORING_SETUP_SQPOLL explicit refusal (rc=2)..."
set +e
REF_SQP="$(nice -n 10 "$DEFOGGER_RR" record "$SCRATCH/tr_ref_sqp" "$SCRATCH/iouring_sqpoll_refuse" 2>&1)"
REF_SQP_RC=$?
set -e
[ "$REF_SQP_RC" -eq 2 ] || { echo "FAIL: io_uring SQPOLL returned $REF_SQP_RC (expected 2): $REF_SQP" >&2; exit 1; }
echo "$REF_SQP" | grep -q '^\[RR_REFUSE\] syscall=425 ' || { echo "FAIL: wrong SQPOLL refusal: $REF_SQP" >&2; exit 1; }
echo "[PASS] io_uring SQPOLL refused cleanly (rc=2): $REF_SQP"

echo "==> Test 13: Wave 5 overhead benchmark (fork_pipe, map_shared_proc, iouring_ops)..."
for f in fork_pipe map_shared_proc iouring_ops; do
    if [ "$f" = "iouring_ops" ]; then
        NAT_NS="$(python3 -c 'import subprocess, time; t0=time.perf_counter_ns(); subprocess.run(["'"$SCRATCH/$f"'", "'"$SCRATCH/nat_iour.dat"'"], check=False); print(time.perf_counter_ns()-t0)')"
        rm -f "$SCRATCH/nat_iour.dat"
        REC_B="$(nice -n 10 "$DEFOGGER_RR" record "$SCRATCH/tr_b_$f" "$SCRATCH/$f" "$SCRATCH/rec_iour.dat")"
        rm -f "$SCRATCH/rec_iour.dat"
    else
        NAT_NS="$(python3 -c 'import subprocess, time; t0=time.perf_counter_ns(); subprocess.run(["'"$SCRATCH/$f"'"], check=False); print(time.perf_counter_ns()-t0)')"
        REC_B="$(nice -n 10 "$DEFOGGER_RR" record "$SCRATCH/tr_b_$f" "$SCRATCH/$f")"
    fi
    REP_B="$(nice -n 10 "$DEFOGGER_RR" replay "$SCRATCH/tr_b_$f")"
    REC_NS="$(echo "$REC_B" | sed -E 's/.*time_ns=([0-9]+).*/\1/')"
    REP_NS="$(echo "$REP_B" | sed -E 's/.*time_ns=([0-9]+).*/\1/')"
    python3 -c '
nat, rec, rep = int("'"$NAT_NS"'"), int("'"$REC_NS"'"), int("'"$REP_NS"'")
print(f"[BENCH] '"$f"': native={nat/1e6:.2f}ms record={rec/1e6:.2f}ms ({rec/nat:.2f}x) replay={rep/1e6:.2f}ms ({rep/nat:.2f}x)")
'
done

echo "[ALL RR TESTS PASSED]"
