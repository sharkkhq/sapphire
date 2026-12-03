#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/defogger/test_ktr_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre assembler not found at $KYOGRE" >&2
    exit 1
fi

echo "==> Checking Kyogre contracts on KTR/KIDX modules..."
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --gc --contracts -I "$ROOT" "$ROOT/tools/defogger/trace/test_driver.asm" 2>&1)"
if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]'; then
    echo "$ADV_OUT" | grep -E '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]' >&2
    echo "ERROR: contract violation or unproven routine detected" >&2
    exit 1
fi
FINDINGS="$(echo "$ADV_OUT" | grep -v '^# Kyogre' | grep -v '^\[PROVEN' | grep -v '^$' || true)"
if [ -n "$FINDINGS" ]; then
    echo "$FINDINGS" >&2
    echo "ERROR: unexpected advise findings detected" >&2
    exit 1
fi
PROVEN_CNT="$(echo "$ADV_OUT" | grep -c '^\[PROVEN' || true)"
echo "[PASS] ${PROVEN_CNT}/${PROVEN_CNT} contracts PROVEN, 0 advise findings"

echo "==> Verifying advisor callback + advise:contract soundness..."
cat > "$SCRATCH/cb_sound.asm" << 'EOF'
bits 64
contract cb_ok
    callback
    inputs   rdi
    outputs  rax
    clobbers rcx, flags
    stack_max 16
    stack_net 0
end
contract caller_ok
    inputs   rdi, rsi
    outputs  rax
    clobbers rcx, flags
    stack_max 24
    stack_net 0
end
contract caller_viol
    inputs   rdi, rsi
    outputs  rax
    clobbers flags
    stack_max 24
    stack_net 0
end
contract caller_unann
    inputs   rdi, rsi
    outputs  rax
    clobbers rcx, flags
    stack_max 24
    stack_net 0
end
caller_ok:
    call rsi  // advise:contract cb_ok
    ret
caller_viol:
    call rsi  // advise:contract cb_ok
    ret
caller_unann:
    call rsi
    ret
EOF
CB_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --contracts "$SCRATCH/cb_sound.asm" 2>&1 || true)"
echo "$CB_OUT" | grep -q '^\[PROVEN  \] cb_sound\.caller_ok ' || { echo "FAIL: caller_ok not PROVEN"; echo "$CB_OUT"; exit 1; }
echo "$CB_OUT" | grep -q '^\[VIOLATED\] cb_sound\.caller_viol ' || { echo "FAIL: caller_viol not VIOLATED"; echo "$CB_OUT"; exit 1; }
echo "$CB_OUT" | grep -q '^\[UNPROVEN\] cb_sound\.caller_unann ' || { echo "FAIL: caller_unann not UNPROVEN"; echo "$CB_OUT"; exit 1; }
echo "[PASS] advisor callback + advise:contract soundness (PROVEN/VIOLATED/UNPROVEN)"

echo "==> Assembling ktr_test twice to verify deterministic codegen..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/defogger/trace/test_driver.asm" -o "$SCRATCH/ktr_test_1"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/defogger/trace/test_driver.asm" -o "$SCRATCH/ktr_test_2"
cmp -s "$SCRATCH/ktr_test_1" "$SCRATCH/ktr_test_2"
chmod +x "$SCRATCH/ktr_test_1"
echo "[PASS] deterministic assembly (byte-identical ELF64)"

ARGS=(--dir "$SCRATCH")
if [ "${KTR_BENCH:-0}" = "1" ]; then
    if [ -n "${KTR_BENCH_EVENTS:-}" ]; then
        ARGS+=(--events "$KTR_BENCH_EVENTS")
    else
        ARGS+=(--bench)
    fi
fi

echo "==> Running ktr_test ${ARGS[*]}..."
nice -n 10 "$SCRATCH/ktr_test_1" "${ARGS[@]}"
