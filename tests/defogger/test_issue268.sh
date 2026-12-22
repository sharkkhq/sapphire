#!/usr/bin/env bash
# tests/defogger/test_issue268.sh — Regression tests for issue #268:
#   1. -g sidecar loading with --opt max --prune (including >16 MiB sidecars)
#   2. frameless finish unwind via function entry and DFG_TBL_FRAMES metadata
#   3. unified register/expression syntax across x/, b if, and eval
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
FIX="${ROOT}/tests/defogger/fixtures/cpu"
SCRATCH="$(mktemp -d /tmp/opencode/defogger_issue268.XXXXXX)"
trap 'rm -rf "${SCRATCH}"' EXIT

if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/linux_live.asm" -o "${DEFOGGER}"
    chmod +x "${DEFOGGER}"
fi

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

echo "=== 1. --opt max --prune -g sidecar loading (small + >16 MiB) ==="
nice -n 10 "${SAPPHIRE}" build --opt max --prune --target sysv_x64 \
    --defogger "${SCRATCH}/frameless.defogger" "${FIX}/frameless_demo.asm" \
    -o "${SCRATCH}/frameless_demo"
chmod +x "${SCRATCH}/frameless_demo"
OUT_SMALL="$("${DEFOGGER}" -g "${SCRATCH}/frameless.defogger" -e "quit" 2>&1)"
if grep -qF "invalid or malformed" <<< "${OUT_SMALL}"; then
    fail "small --opt max --prune sidecar rejected: ${OUT_SMALL}"
fi

# Real >16 MiB sidecar (previously rejected because the CLI read buffer was fixed at 16 MiB).
{
    echo "bits 64"
    echo "org 0x400000"
    echo "probe:"
    awk 'BEGIN { for (i = 0; i < 400000; i++) print "nop" }'
} > "${SCRATCH}/large.asm"
nice -n 10 "${SAPPHIRE}" build --opt max --prune --target sysv_x64 \
    --defogger "${SCRATCH}/large.defogger" "${SCRATCH}/large.asm" \
    -o "${SCRATCH}/large.bin"
LARGE_SZ="$(stat -c%s "${SCRATCH}/large.defogger")"
[[ "${LARGE_SZ}" -gt 16777216 ]] || fail "large sidecar only ${LARGE_SZ} bytes (expected > 16 MiB)"
OUT_LARGE="$("${DEFOGGER}" -g "${SCRATCH}/large.defogger" -e "quit" 2>&1)"
if grep -qF "invalid or malformed" <<< "${OUT_LARGE}"; then
    fail "large (>16 MiB) sidecar rejected: ${OUT_LARGE}"
fi
echo "PASS: --opt max --prune sidecars parse and load (${LARGE_SZ} byte sidecar)"

echo "=== 2. Frameless finish unwind (entry, mid-body with saved regs, mid-body locals-only) ==="
for spec in \
    "frameless_fn:after_frameless" \
    "frameless_fn + 1:after_frameless" \
    "frameless_fn + 0x19:after_frameless" \
    "frameless_fn + 0x1d:after_frameless" \
    "frameless_fn + 0x1f:after_frameless" \
    "frameless_mid:after_frameless" \
    "locals_only_mid:after_locals_only" \
    "manual_epi_mid:after_manual_epi"; do
    sym="${spec%%:*}"
    ret_label="${spec##*:}"
    OUT_FIN="$("${DEFOGGER}" -g "${SCRATCH}/frameless.defogger" \
        -e "run ${SCRATCH}/frameless_demo" \
        -e "break ${sym}" \
        -e "c" \
        -e "finish" \
        -e "c" 2>&1)"
    kdb_assert_grep "${OUT_FIN}" "hit breakpoint 1 at " "finish breakpoint hit (${sym})"
    kdb_assert_grep "${OUT_FIN}" "stepped to .*${ret_label}" "finish landed at ${ret_label} (${sym})"
    kdb_assert_grep "${OUT_FIN}" "exited with code 0" "finished target exited cleanly (${sym})"
done
echo "PASS: frameless finish unwinds entry, mid-prologue, mid-body, and epilogue tails"

echo "=== 3. Unified register/expression syntax across x/, eval, and b if ==="
nice -n 10 "${SAPPHIRE}" build --opt max --prune --target sysv_x64 \
    --map "${SCRATCH}/expr.map" \
    --defogger "${SCRATCH}/expr.defogger" "${FIX}/expr_demo.asm" \
    -o "${SCRATCH}/expr_demo"
chmod +x "${SCRATCH}/expr_demo"

OUT_X="$("${DEFOGGER}" -g "${SCRATCH}/expr.defogger" \
    -e "run ${SCRATCH}/expr_demo" \
    -e "break probe_here" \
    -e "c" \
    -e "x/4bx r12" \
    -e "x/4bx \$r12" \
    -e "x/4bx reg.r12" \
    -e "x/4bx %r12" \
    -e "x/4bx \$r12+1" \
    -e "x/4bx \$r12 + 1" \
    -e "x/4bx reg.r12+2" \
    -e "x/4bx reg.r12 + 2" \
    -e "x/4bx r12 + 3" \
    -e "x/4bx \$r12 -8+12" \
    -e "x/4bx \$r12 - 8+12" \
    -e "x/4bx \$r12 - 8+16" \
    -e "x/4bx \$r12 + 0x08" \
    -e "x/1gx \$r12+8" \
    -e "x/4bx \$rsp + 0" \
    -e "x/4bx pc" \
    -e "x/4bx r0" \
    -e "kill" 2>&1)"
if grep -qF "unknown address or symbol" <<< "${OUT_X}"; then
    fail "x/ rejected register expression: ${OUT_X}"
fi
kdb_assert_grep "${OUT_X}" ": 11 22 33 44" "x/ r12 spelling"
[[ "$(grep -cF ': 11 22 33 44' <<< "${OUT_X}")" -ge 4 ]] || fail "x/ register aliases did not all decode expr_data"
kdb_assert_grep "${OUT_X}" ": 22 33 44 55" "x/ \$r12+1"
kdb_assert_grep "${OUT_X}" ": 33 44 55 66" "x/ reg.r12 + 2"
kdb_assert_grep "${OUT_X}" ": 44 55 66 77" "x/ r12 + 3"
kdb_assert_grep "${OUT_X}" "0x00ffeeddccbbaa99" "x/ \$r12+8 64-bit word"
kdb_assert_grep "${OUT_X}" "0x[0-9a-f]{16}: [0-9a-f]{2} [0-9a-f]{2}" "x/ \$rsp + 0 expression" -E
[[ "$(grep -cF ': 55 66 77 88' <<< "${OUT_X}")" -ge 2 ]] || fail "x/ left-associative subtraction failed: ${OUT_X}"
[[ "$(grep -cF ': 99 aa bb cc' <<< "${OUT_X}")" -ge 2 ]] || fail "x/ left-associative offset/hex failed: ${OUT_X}"
kdb_assert_grep "${OUT_X}" ": de ad be ef" "bare symbol pc not shadowed"
kdb_assert_grep "${OUT_X}" ": ca fe ba be" "bare symbol r0 not shadowed"

OUT_XJUNK="$("${DEFOGGER}" -g "${SCRATCH}/expr.defogger" \
    -e "run ${SCRATCH}/expr_demo" \
    -e "break probe_here" \
    -e "c" \
    -e "x/4bx \$r12 garbage" \
    -e "kill" 2>&1)"
kdb_assert_grep "${OUT_XJUNK}" "error: invalid arguments" "x/ trailing junk rejected"
if grep -qF ": 11 22 33 44" <<< "${OUT_XJUNK}"; then
    fail "x/ silently evaluated address despite trailing junk: ${OUT_XJUNK}"
fi

# Map symbol named like a register must not be shadowed by bare-register fallback.
EXPR_DATA_ADDR="$(awk '/^## Symbols/{f=1; next} f && /expr_data$/ {print $1; exit}' "${SCRATCH}/expr.map")"
[[ -n "${EXPR_DATA_ADDR}" ]] || fail "could not find expr_data in expr.map"
{
    echo "## Symbols"
    echo "${EXPR_DATA_ADDR}  r15"
} > "${SCRATCH}/shadow.map"
OUT_SHADOW="$("${DEFOGGER}" -m "${SCRATCH}/shadow.map" -g "${SCRATCH}/expr.defogger" \
    -e "run ${SCRATCH}/expr_demo" \
    -e "break probe_here" \
    -e "c" \
    -e "x/4bx r15" \
    -e "x/4bx \$r15" \
    -e "kill" 2>&1)"
[[ "$(grep -cF ': 11 22 33 44' <<< "${OUT_SHADOW}")" -eq 1 ]] || fail "bare symbol r15 not prioritized over register fallback: ${OUT_SHADOW}"
kdb_assert_grep "${OUT_SHADOW}" "memory read failed" "explicit \$r15 still reads register"

OUT_EVAL="$("${DEFOGGER}" -g "${SCRATCH}/expr.defogger" \
    -e "run ${SCRATCH}/expr_demo" \
    -e "break probe_here" \
    -e "c" \
    -e "eval rdx" \
    -e "eval \$rdx" \
    -e "eval reg.rdx" \
    -e "eval %rdx" \
    -e "eval rdx 1 +" \
    -e "eval \$rdx 1 +" \
    -e "eval reg.rdx 1 +" \
    -e "eval reg.rdx 48 +" \
    -e "kill" 2>&1)"
[[ "$(grep -cF '0x0000000000001234' <<< "${OUT_EVAL}")" -ge 4 ]] || fail "eval register aliases failed: ${OUT_EVAL}"
[[ "$(grep -cF '0x0000000000001235' <<< "${OUT_EVAL}")" -ge 3 ]] || fail "eval RPN arithmetic with register aliases failed: ${OUT_EVAL}"
kdb_assert_grep "${OUT_EVAL}" "0x0000000000001264" "eval RPN reg.rdx 48 +"

for cond in 'rdi == 10' '$rdi == 10' 'reg.rdi == 10' '%rdi == 10'; do
    OUT_COND="$("${DEFOGGER}" -g "${SCRATCH}/expr.defogger" \
        -e "run ${SCRATCH}/expr_demo" \
        -e "break cond_fn if ${cond}" \
        -e "c" \
        -e "regs rdi" \
        -e "info break" \
        -e "c" 2>&1)"
    kdb_assert_grep "${OUT_COND}" "hit breakpoint 1 at " "b if hit (${cond})"
    kdb_assert_grep "${OUT_COND}" "rdi=0x000000000000000a" "b if condition matched rdi=10 (${cond})"
    kdb_assert_grep "${OUT_COND}" "hits=1" "b if skipped first call (${cond})"
    kdb_assert_grep "${OUT_COND}" "exited with code 0" "b if target exited 0 (${cond})"
done
OUT_EMPTY_BP="$("${DEFOGGER}" -g "${SCRATCH}/expr.defogger" \
    -e "run ${SCRATCH}/expr_demo" \
    -e "break" \
    -e "kill" 2>&1)"
kdb_assert_grep "${OUT_EMPTY_BP}" "error: invalid arguments" "empty break reports usage"
if grep -qF "unknown address or symbol" <<< "${OUT_EMPTY_BP}"; then
    fail "empty break reported unknown address instead of usage: ${OUT_EMPTY_BP}"
fi

OUT_EMPTY_WP="$("${DEFOGGER}" -g "${SCRATCH}/expr.defogger" \
    -e "run ${SCRATCH}/expr_demo" \
    -e "watch" \
    -e "kill" 2>&1)"
kdb_assert_grep "${OUT_EMPTY_WP}" "error: invalid arguments" "empty watch reports usage"
if grep -qF "unknown address or symbol" <<< "${OUT_EMPTY_WP}"; then
    fail "empty watch reported unknown address instead of usage: ${OUT_EMPTY_WP}"
fi
echo "PASS: unified register/expression syntax across x/, eval, and b if"

echo "=== 4. Sidecar mmap unmap on reload and parse failure ==="
cp "${SCRATCH}/expr_demo" "${SCRATCH}/auto_demo"
cp "${SCRATCH}/expr.defogger" "${SCRATCH}/auto_demo.defogger"
cp "${SCRATCH}/expr_demo" "${SCRATCH}/bad_demo"
head -c 40 "${SCRATCH}/expr.defogger" > "${SCRATCH}/bad_demo.defogger"
python3 - "${DEFOGGER}" "${SCRATCH}/auto_demo" "${SCRATCH}/bad_demo" <<'PYEOF'
import os, subprocess, sys, time
defogger, good_bin, bad_bin = sys.argv[1:4]

def sidecar_maps(bin_path, runs, sidecar_name):
    command = [defogger] if defogger.endswith('linux-live') else [defogger, 'live']
    proc = subprocess.Popen(command, stdin=subprocess.PIPE,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            text=True)
    sidecar = os.path.join(os.path.dirname(bin_path), sidecar_name)
    try:
        for _ in range(runs):
            proc.stdin.write(f"run {bin_path}\n")
            proc.stdin.write("kill\n")
        proc.stdin.flush()
        time.sleep(0.8)
        maps = open(f"/proc/{proc.pid}/maps").read()
        count = sum(1 for line in maps.splitlines() if sidecar in line)
        proc.stdin.write("quit\n")
        proc.stdin.flush()
        proc.wait(timeout=5)
        return count
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()

good_maps = sidecar_maps(good_bin, 4, "auto_demo.defogger")
bad_maps = sidecar_maps(bad_bin, 4, "bad_demo.defogger")
assert good_maps == 1, f"expected 1 live sidecar mapping after reloads, got {good_maps}"
assert bad_maps == 0, f"expected 0 sidecar mappings after parse failures, got {bad_maps}"
print(f"PASS: sidecar mappings stay bounded on reload ({good_maps}) and parse failure ({bad_maps})")
PYEOF

echo "ALL ISSUE #268 TESTS PASSED!"
