#!/usr/bin/env bash
# tests/defogger/test_contract.sh — Runtime Contract Validation Test Suite (live ptrace + offline KTR)
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/defogger/test_contract_$$"
QEMU_PIDS=()

cleanup() {
    for pid in "${QEMU_PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    done
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

run_expect_a64_rsp() {
    local desc="$1"
    local expect_rc="$2"
    local expect_pat="$3"
    local port="$4"
    local defogger="$5"
    shift 5
    nice -n 10 timeout 20 qemu-aarch64 -g "$port" "$@" </dev/null >/dev/null 2>&1 &
    local qpid=$!
    QEMU_PIDS+=("$qpid")
    kdb_wait_for_listen "$port" "$qpid"
    set +e
    local out
    out="$(nice -n 10 timeout 15 "$SCRATCH/defogger-check" live-rsp "$defogger" "127.0.0.1:$port" 2>&1)"
    local rc=$?
    set -e
    kill "$qpid" 2>/dev/null || true
    wait "$qpid" 2>/dev/null || true
    if [ "$rc" -ne "$expect_rc" ]; then
        echo "FAIL [$desc]: expected rc=$expect_rc, got rc=$rc" >&2
        echo "$out" >&2
        exit 1
    fi
    if ! echo "$out" | tr '\n' ' ' | grep -qE "$expect_pat"; then
        echo "FAIL [$desc]: output missing pattern /$expect_pat/" >&2
        echo "$out" >&2
        exit 1
    fi
    echo "[PASS] $desc (rc=$rc)"
}

run_expect_a64_kdp() {
    local desc="$1"
    local expect_rc="$2"
    local expect_pat="$3"
    local sock="$4"
    local defogger="$5"
    local img="$6"
    shift 6
    rm -f "$sock"
    nice -n 10 timeout 25 qemu-system-aarch64 \
        -M virt -accel tcg -cpu max,sve-max-vq=1 -m 128M -smp 1 \
        -display none -net none -nodefaults \
        -kernel "$img" \
        -chardev "socket,id=ser0,path=$sock,server=on,wait=on" \
        -serial chardev:ser0 \
        </dev/null >/dev/null 2>&1 &
    local qpid=$!
    QEMU_PIDS+=("$qpid")
    for _ in $(seq 1 80); do
        if [ -S "$sock" ]; then break; fi
        sleep 0.05
    done
    set +e
    local out
    out="$(nice -n 10 timeout 20 "$SCRATCH/defogger-check" live-kdp "$@" "$defogger" "$sock" 2>&1)"
    local rc=$?
    set -e
    kill "$qpid" 2>/dev/null || true
    wait "$qpid" 2>/dev/null || true
    if [ "$rc" -ne "$expect_rc" ]; then
        echo "FAIL [$desc]: expected rc=$expect_rc, got rc=$rc" >&2
        echo "$out" >&2
        exit 1
    fi
    if ! echo "$out" | tr '\n' ' ' | grep -qE "$expect_pat"; then
        echo "FAIL [$desc]: output missing pattern /$expect_pat/" >&2
        echo "$out" >&2
        exit 1
    fi
    echo "[PASS] $desc (rc=$rc)"
}

record_a64_ktr() {
    local port="$1"
    local out_ktr="$2"
    shift 2
    nice -n 10 timeout 20 qemu-aarch64 -g "$port" "$@" </dev/null >/dev/null 2>&1 &
    local qpid=$!
    QEMU_PIDS+=("$qpid")
    kdb_wait_for_listen "$port" "$qpid"
    local rec_out
    if ! rec_out="$(nice -n 10 timeout 15 "$SCRATCH/defogger-diff" record-a64 "$port" "$out_ktr" 500 2>&1)"; then
        echo "FAIL: defogger-diff record-a64 on port $port failed: $rec_out" >&2
        exit 1
    fi
    kill "$qpid" 2>/dev/null || true
    wait "$qpid" 2>/dev/null || true
}

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre assembler not found at $KYOGRE" >&2
    exit 1
fi

echo "==> [1/9] Contract verification (kyogre advise --contracts) on defogger-check..."
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --contracts -I "$ROOT" "$ROOT/tools/defogger/contract/check_driver.asm" 2>&1)"
if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]'; then
    echo "$ADV_OUT" | grep -E '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]' >&2
    echo "ERROR: contract violation or UNPROVEN in defogger-check" >&2
    exit 1
fi
echo "[PASS] 0 contract violations, 0 UNPROVEN"

echo "==> [2/9] Assembling defogger-check, defogger-diff, and contract fixtures..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/contract/check_driver.asm" -o "$SCRATCH/defogger-check"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/diff/diff_driver.asm" -o "$SCRATCH/defogger-diff"
chmod +x "$SCRATCH/defogger-check" "$SCRATCH/defogger-diff"

for name in clean violations unwind mt_contracts; do
    nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
        --defogger "$SCRATCH/$name.defogger" \
        "$ROOT/tests/defogger/fixtures/contracts/$name.asm" -o "$SCRATCH/$name"
    chmod +x "$SCRATCH/$name"
done
nice -n 10 "$KYOGRE" as --arch aarch64 --abi aapcs64 -I "$ROOT" \
    --defogger "$SCRATCH/a64_contracts.defogger" \
    "$ROOT/tests/defogger/fixtures/contracts/a64_contracts.asm" -o "$SCRATCH/a64_contracts"
chmod +x "$SCRATCH/a64_contracts"
nice -n 10 "$KYOGRE" as --arch aarch64 --abi aapcs64 -I "$ROOT" \
    --defogger "$SCRATCH/a64_bare_contracts.defogger" \
    "$ROOT/tests/defogger/fixtures/contracts/a64_bare_contracts.asm" -o "$SCRATCH/a64_bare_contracts.bin"
echo "[PASS] assembled drivers and fixtures"

run_expect() {
    local desc="$1"
    local expect_rc="$2"
    local expect_pat="$3"
    shift 3
    set +e
    local out
    out="$(nice -n 10 "$@" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -ne "$expect_rc" ]; then
        echo "FAIL [$desc]: expected rc=$expect_rc, got rc=$rc" >&2
        echo "$out" >&2
        exit 1
    fi
    if ! echo "$out" | tr '\n' ' ' | grep -qE "$expect_pat"; then
        echo "FAIL [$desc]: output missing pattern /$expect_pat/" >&2
        echo "$out" >&2
        exit 1
    fi
    echo "[PASS] $desc (rc=$rc)"
}

echo "==> [3/9] Live ptrace contract checks (clean + recursion + tail call + noreturn)..."
run_expect "live clean" 0 "violations=0 inconclusive=0 tail_calls=1 max_recursion=4" \
    "$SCRATCH/defogger-check" live "$SCRATCH/clean.defogger" "$SCRATCH/clean"

echo "==> [4/9] Live ptrace deliberate violations & longjmp unwind..."
run_expect "live GP clobber" 1 "gp-clobber reg=rbx" \
    "$SCRATCH/defogger-check" live "$SCRATCH/violations.defogger" "$SCRATCH/violations" g
run_expect "live XMM clobber" 1 "vec-clobber reg=xmm6" \
    "$SCRATCH/defogger-check" live "$SCRATCH/violations.defogger" "$SCRATCH/violations" x
run_expect "live flags clobber" 1 "flags-clobber" \
    "$SCRATCH/defogger-check" live "$SCRATCH/violations.defogger" "$SCRATCH/violations" f
run_expect "live stack_net mismatch" 1 "stack_net-mismatch expected=0 actual=8" \
    "$SCRATCH/defogger-check" live "$SCRATCH/violations.defogger" "$SCRATCH/violations" n
run_expect "live stack_max exceeded (poison lower-bound)" 1 "stack_max-exceeded expected=16 actual=96.*poison-lower-bound" \
    "$SCRATCH/defogger-check" live "$SCRATCH/violations.defogger" "$SCRATCH/violations" m
run_expect "live CPU tier violation (AVX2 in sse2 region)" 1 "cpu-tier-violation.*via " \
    "$SCRATCH/defogger-check" live "$SCRATCH/violations.defogger" "$SCRATCH/violations" t
run_expect "live unwind/longjmp inconclusive" 2 "\[INCONCLUSIVE\].*inner_longjmp reason=unwind/longjmp" \
    "$SCRATCH/defogger-check" live "$SCRATCH/unwind.defogger" "$SCRATCH/unwind"

echo "==> [5/9] Offline KTR trace contract checks (exact stack_max + dataflow + tier)..."
nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/clean.ktr" "$SCRATCH/clean" >/dev/null
nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/viol_gp.ktr" "$SCRATCH/violations" g >/dev/null
nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/viol_xmm.ktr" "$SCRATCH/violations" x >/dev/null
nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/viol_smax.ktr" "$SCRATCH/violations" m >/dev/null
nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/viol_tier.ktr" "$SCRATCH/violations" t >/dev/null
nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/unwind.ktr" "$SCRATCH/unwind" >/dev/null

run_expect "offline clean (exact trace)" 0 "stack_peak=8 \[exact-trace\].*violations=0 inconclusive=0 tail_calls=1 max_recursion=4" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/clean.defogger" "$SCRATCH/clean.ktr" "$SCRATCH/clean"
run_expect "offline GP clobber" 1 "gp-clobber reg=rbx.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/violations.defogger" "$SCRATCH/viol_gp.ktr" "$SCRATCH/violations"
run_expect "offline XMM clobber" 1 "vec-clobber reg=xmm6.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/violations.defogger" "$SCRATCH/viol_xmm.ktr" "$SCRATCH/violations"
run_expect "offline stack_max exceeded (exact)" 1 "stack_max-exceeded expected=16 actual=96 \[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/violations.defogger" "$SCRATCH/viol_smax.ktr" "$SCRATCH/violations"
run_expect "offline CPU tier violation (exact)" 1 "cpu-tier-violation.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/violations.defogger" "$SCRATCH/viol_tier.ktr" "$SCRATCH/violations"
run_expect "offline unwind/longjmp inconclusive" 2 "\[INCONCLUSIVE\].*inner_longjmp reason=unwind/longjmp" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/unwind.defogger" "$SCRATCH/unwind.ktr" "$SCRATCH/unwind"

echo "==> [6/9] Live multi-threaded ptrace contract checks (per-thread activation stacks)..."
run_expect "live multithread clean (concurrent shared_add + worker recursion)" 0 "activations=7 ok=7 violations=0 inconclusive=0.*max_recursion=3" \
    "$SCRATCH/defogger-check" live "$SCRATCH/mt_contracts.defogger" "$SCRATCH/mt_contracts"
run_expect "live multithread worker GP clobber (rbx)" 1 "worker_bad gp-clobber reg=rbx" \
    "$SCRATCH/defogger-check" live "$SCRATCH/mt_contracts.defogger" "$SCRATCH/mt_contracts" v

echo "==> [7/9] Live AArch64 contract checks via target/common (RSP / qemu-aarch64)..."
read -r -a PORTS <<< "$(kdb_alloc_ports 27)"
run_expect_a64_rsp "live AArch64 clean (recursion + tail + v20 clobber allowed + d8 low64 + fpcr saved)" 0 \
    "violations=0 inconclusive=0 tail_calls=1 max_recursion=3" \
    "${PORTS[0]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts"
run_expect_a64_rsp "live AArch64 GP clobber (x19)" 1 "a64_viol_gp gp-clobber reg=x19" \
    "${PORTS[1]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" g
run_expect_a64_rsp "live AArch64 NZCV flags clobber" 1 "a64_viol_flags flags-clobber" \
    "${PORTS[2]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" f
run_expect_a64_rsp "live AArch64 stack_net mismatch" 1 "a64_viol_snet stack_net-mismatch" \
    "${PORTS[3]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" n
run_expect_a64_rsp "live AArch64 stack_max exceeded (poison lower-bound)" 1 "a64_viol_smax stack_max-exceeded expected=16 actual=96.*poison-lower-bound" \
    "${PORTS[4]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" m
run_expect_a64_rsp "live AArch64 SIMD/FP v8/d8 clobber" 1 "a64_viol_v8 vec-clobber reg=v8" \
    "${PORTS[5]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" v
run_expect_a64_rsp "live AArch64 undeclared v20 clobber" 1 "a64_viol_v20 vec-clobber reg=v20" \
    "${PORTS[6]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" w
run_expect_a64_rsp "live AArch64 FPCR change" 1 "a64_viol_fpcr fpcr-clobber" \
    "${PORTS[7]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" c
run_expect_a64_rsp "live AArch64 FPSR change" 1 "a64_viol_fpsr fpsr-clobber" \
    "${PORTS[16]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" r
run_expect_a64_rsp "live AArch64 SVE in non-SVE (requires=asimd) tier region" 1 "a64_viol_sve_tier cpu-tier-violation" \
    "${PORTS[8]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" s
run_expect_a64_rsp "live AArch64 SVE predicate p4 clobber" 1 "a64_viol_sve_p4 vec-clobber reg=p4" \
    "${PORTS[9]}" "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_contracts" p
run_expect_a64_rsp "live AArch64 non-SVE CPU (cortex-a53) clean" 0 "violations=0 inconclusive=0" \
    "${PORTS[10]}" "$SCRATCH/a64_contracts.defogger" -cpu cortex-a53 "$SCRATCH/a64_contracts"
run_expect_a64_rsp "live AArch64 non-SVE CPU (cortex-a53) v8 clobber" 1 "a64_viol_v8 vec-clobber reg=v8" \
    "${PORTS[11]}" "$SCRATCH/a64_contracts.defogger" -cpu cortex-a53 "$SCRATCH/a64_contracts" v

echo "==> [8/9] Live AArch64 bare-metal contract checks via target/common (KDP / qemu-system-aarch64)..."
run_expect_a64_kdp "live AArch64 KDP bare-metal clean (v20 clobber allowed)" 0 "violations=0 inconclusive=0" \
    "$SCRATCH/kdp_clean.sock" "$SCRATCH/a64_bare_contracts.defogger" "$SCRATCH/a64_bare_contracts.bin" --sym bare_clean
run_expect_a64_kdp "live AArch64 KDP bare-metal v8 clobber" 1 "bare_viol_v8 vec-clobber reg=v8" \
    "$SCRATCH/kdp_v8.sock" "$SCRATCH/a64_bare_contracts.defogger" "$SCRATCH/a64_bare_contracts.bin" --sym bare_viol_v8
run_expect_a64_kdp "live AArch64 KDP bare-metal FPCR change" 1 "bare_viol_fpcr fpcr-clobber" \
    "$SCRATCH/kdp_fpcr.sock" "$SCRATCH/a64_bare_contracts.defogger" "$SCRATCH/a64_bare_contracts.bin" --sym bare_viol_fpcr

echo "==> [9/9] Offline AArch64 KTR trace contract checks (full parity with live A64: SIMD/FP/SVE/FPCR/FPSR/tier/dataflow)..."
record_a64_ktr "${PORTS[12]}" "$SCRATCH/a64_clean.ktr" -cpu max "$SCRATCH/a64_contracts"
record_a64_ktr "${PORTS[13]}" "$SCRATCH/a64_viol_gp.ktr" "$SCRATCH/a64_contracts" g
record_a64_ktr "${PORTS[14]}" "$SCRATCH/a64_viol_undef.ktr" "$SCRATCH/a64_contracts" u
record_a64_ktr "${PORTS[15]}" "$SCRATCH/a64_viol_tier.ktr" -cpu max "$SCRATCH/a64_contracts" s
record_a64_ktr "${PORTS[17]}" "$SCRATCH/a64_viol_v8.ktr" -cpu max "$SCRATCH/a64_contracts" v
record_a64_ktr "${PORTS[18]}" "$SCRATCH/a64_viol_v20.ktr" -cpu max "$SCRATCH/a64_contracts" w
record_a64_ktr "${PORTS[19]}" "$SCRATCH/a64_viol_fpcr.ktr" -cpu max "$SCRATCH/a64_contracts" c
record_a64_ktr "${PORTS[20]}" "$SCRATCH/a64_viol_fpsr.ktr" -cpu max "$SCRATCH/a64_contracts" r
record_a64_ktr "${PORTS[21]}" "$SCRATCH/a64_viol_sve_p4.ktr" -cpu max "$SCRATCH/a64_contracts" p
record_a64_ktr "${PORTS[22]}" "$SCRATCH/a64_a53_clean.ktr" -cpu cortex-a53 "$SCRATCH/a64_contracts"
record_a64_ktr "${PORTS[23]}" "$SCRATCH/a64_a53_v8.ktr" -cpu cortex-a53 "$SCRATCH/a64_contracts" v
record_a64_ktr "${PORTS[24]}" "$SCRATCH/a64_sve_z20_max.ktr" -cpu max "$SCRATCH/a64_contracts" z
record_a64_ktr "${PORTS[25]}" "$SCRATCH/a64_sve_z20_vl32.ktr" -cpu max,sve-max-vq=2 "$SCRATCH/a64_contracts" z

run_expect "offline AArch64 -cpu max clean (exact trace + d8 low64 + v20 clobber + fpcr saved)" 0 "violations=0 inconclusive=0 tail_calls=1 max_recursion=3" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_clean.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 GP clobber (x19)" 1 "a64_viol_gp gp-clobber reg=x19.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_viol_gp.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 output-undefined dataflow (x1)" 1 "a64_viol_out_undef output-undefined reg=x1.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_viol_undef.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 SVE tier violation (exact)" 1 "a64_viol_sve_tier cpu-tier-violation.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_viol_tier.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 SIMD/FP d8/v8 clobber (-cpu max)" 1 "a64_viol_v8 vec-clobber reg=v8.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_viol_v8.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 undeclared v20 clobber (-cpu max)" 1 "a64_viol_v20 vec-clobber reg=v20.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_viol_v20.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 FPCR change (-cpu max)" 1 "a64_viol_fpcr fpcr-clobber.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_viol_fpcr.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 FPSR change (-cpu max)" 1 "a64_viol_fpsr fpsr-clobber.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_viol_fpsr.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 SVE predicate p4 clobber (-cpu max)" 1 "a64_viol_sve_p4 vec-clobber reg=p4.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_viol_sve_p4.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 SVE upper-lane z20 clobber (-cpu max, default VL)" 1 "a64_viol_sve_z20 vec-clobber reg=z20.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_sve_z20_max.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 SVE upper-lane z20 clobber (-cpu max,sve-max-vq=2, VL=32B)" 1 "a64_viol_sve_z20 vec-clobber reg=z20.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_sve_z20_vl32.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 non-SVE CPU (cortex-a53) clean" 0 "violations=0 inconclusive=0" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_a53_clean.ktr" "$SCRATCH/a64_contracts"
run_expect "offline AArch64 non-SVE CPU (cortex-a53) d8/v8 clobber" 1 "a64_viol_v8 vec-clobber reg=v8.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_contracts.defogger" "$SCRATCH/a64_a53_v8.ktr" "$SCRATCH/a64_contracts"

# Verify v3 KDRD delta kinds (FP_CTRL=6, ZREG=8, PREG=9, FFR=10) & VLs recorded in SVE traces
python3 - "$SCRATCH/a64_sve_z20_max.ktr" "$SCRATCH/a64_sve_z20_vl32.ktr" "$SCRATCH/a64_a53_v8.ktr" <<'PY'
import struct, sys

def scan_kdrd(path):
    data = open(path, "rb").read()
    off = 128
    versions, kinds, vls = set(), set(), set()
    while off + 96 <= len(data):
        magic, hbytes, kind = struct.unpack_from("<IHH", data, off)
        if magic != 0x4352544B: break
        stored = struct.unpack_from("<Q", data, off + 64)[0]
        if kind == 8 and stored >= 32:
            p = off + 96
            dmagic, ver, flags, scnt = struct.unpack_from("<IHHI", data, p)
            if dmagic == 0x4452444B:
                versions.add(ver)
                cur, end = p + 32, p + stored
                for _ in range(scnt):
                    if cur + 16 > end: break
                    pc, sfl, dcnt, sbytes = struct.unpack_from("<QHHI", data, cur)
                    dp = cur + 16
                    for _ in range(dcnt):
                        tag = data[dp]; dp += 1
                        if tag < 27:
                            while data[dp] & 0x80: dp += 1
                            dp += 1
                            kinds.add(1)
                        else:
                            dk = tag & 0x7f
                            plen = struct.unpack_from("<I", data, dp)[0]; dp += 4
                            kinds.add(dk)
                            if dk == 6 and plen >= 16:
                                fpcr, fpsr, vl, ev = struct.unpack_from("<IIII", data, dp)
                                vls.add(vl)
                            dp += plen
                    cur += sbytes
        off += 96 + ((stored + 7) & ~7) + 24
    return versions, kinds, vls

v1, k1, vl1 = scan_kdrd(sys.argv[1])
assert 3 in v1 and {6, 8, 9, 10}.issubset(k1), f"max SVE trace missing v3/SVE/FFR kinds: ver={v1} kinds={k1}"
assert any(vl >= 32 for vl in vl1), f"max SVE trace VL unexpected: {vl1}"

v2, k2, vl2 = scan_kdrd(sys.argv[2])
assert 3 in v2 and {6, 8, 9, 10}.issubset(k2) and 32 in vl2, f"vl32 SVE trace mismatch: ver={v2} kinds={k2} vls={vl2}"

v3, k3, vl3 = scan_kdrd(sys.argv[3])
assert 3 in v3 and {6, 7}.issubset(k3) and 0 in vl3, f"cortex-a53 V-reg trace mismatch: ver={v3} kinds={k3} vls={vl3}"
print(f"[PASS] v3 KDRD deltas verified: -cpu max VL={sorted(vl1)} kinds={sorted(k1)}, vl32 VL={sorted(vl2)}, cortex-a53 kinds={sorted(k3)}")
PY

# Verify streaming/windowed OffA64State past the old 256-chunk (>16,384 steps) & 4 MiB caps
cat > "$SCRATCH/a64_long_loop.asm" <<'ASM'
org 0x400000
import "std/abi/elf64.asm" as elf

contract long_loop_fn
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract post_loop_v8_viol
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)

long_loop_fn:
.lp:
    subs x0, x0, 1
    b.ne .lp
    ret

post_loop_v8_viol:
    fmov d8, x0
    ret

_start:
    movz x0, 9000
    bl long_loop_fn
    movz x0, 0x1234
    bl post_loop_v8_viol
    movz x0, 0
    movz x8, 93
    svc 0

text_end:
    align 4096
rw_start:
ASM
nice -n 10 "$KYOGRE" as --arch aarch64 --abi aapcs64 -I "$ROOT" \
    --defogger "$SCRATCH/a64_long_loop.defogger" \
    "$SCRATCH/a64_long_loop.asm" -o "$SCRATCH/a64_long_loop"
chmod +x "$SCRATCH/a64_long_loop"
nice -n 10 timeout 20 qemu-aarch64 -g "${PORTS[26]}" -cpu max "$SCRATCH/a64_long_loop" </dev/null >/dev/null 2>&1 &
QPID_LONG=$!
QEMU_PIDS+=("$QPID_LONG")
kdb_wait_for_listen "${PORTS[26]}" "$QPID_LONG"
if ! LONG_REC_OUT="$(nice -n 10 timeout 15 "$SCRATCH/defogger-diff" record-a64 "${PORTS[26]}" "$SCRATCH/a64_long_loop.ktr" 25000 2>&1)"; then
    echo "FAIL: defogger-diff record-a64 on a64_long_loop (port ${PORTS[26]}) failed: $LONG_REC_OUT" >&2
    exit 1
fi
kill "$QPID_LONG" 2>/dev/null || true
wait "$QPID_LONG" 2>/dev/null || true
run_expect "offline AArch64 streaming >256 KDRD chunks (~18K steps, >6 MiB) catches late v8 clobber" 1 \
    "post_loop_v8_viol vec-clobber reg=v8.*\[exact-trace\]" \
    "$SCRATCH/defogger-check" offline "$SCRATCH/a64_long_loop.defogger" "$SCRATCH/a64_long_loop.ktr" "$SCRATCH/a64_long_loop"

echo "=== ALL RUNTIME CONTRACT TESTS PASSED ==="
