#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"

SCRATCH="$(mktemp -d "${ROOT}/.defogger-cli-test.XXXXXX")"
cleanup() {
    rm -rf "${SCRATCH}"
}
trap cleanup EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local msg="$3"
    if ! grep -Fq -- "${needle}" <<< "${haystack}"; then
        echo "--- output ---" >&2
        echo "${haystack}" >&2
        echo "--------------" >&2
        fail "${msg} (expected '${needle}')"
    fi
}

assert_not_contains() {
    local haystack="$1"
    local needle="$2"
    local msg="$3"
    if grep -Fq -- "${needle}" <<< "${haystack}"; then
        echo "--- output ---" >&2
        echo "${haystack}" >&2
        echo "--------------" >&2
        fail "${msg} (unexpected '${needle}')"
    fi
}

if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/linux_live.asm" -o "${DEFOGGER}"
    chmod +x "${DEFOGGER}"
fi

echo "== 1. Assemble M1 CLI fixtures with --defogger =="
for f in basic sigtrap contract_demo watch_demo threads_demo exec_demo; do
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 \
        --defogger "${SCRATCH}/${f}.defogger" \
        "${ROOT}/tests/defogger/fixtures/cpu/${f}.asm" -o "${SCRATCH}/${f}"
    chmod +x "${SCRATCH}/${f}"
done
echo "PASS: 6 fixtures assembled with .defogger sidecars"

echo "== 2. Test decoder wiring: disas, branch target, ni, until, finish =="
OUT_DEC="$("${DEFOGGER}" \
    -e "run ${SCRATCH}/basic" \
    -e "disas loop_top 6" \
    -e "break loop_top" \
    -e "c" \
    -e "si" \
    -e "ni" \
    -e "until after_loop" \
    -e "c")"
assert_contains "${OUT_DEC}" "basic.loop_top:" "disas symbol header"
assert_contains "${OUT_DEC}" "call " "disas decoded call instruction"
assert_contains "${OUT_DEC}" "; -> " "disas branch target display"
assert_contains "${OUT_DEC}" "basic.asm:" "disas source annotation from auto-loaded .defogger"
assert_contains "${OUT_DEC}" "=> 0x" "decoded current instruction at stop"
assert_contains "${OUT_DEC}" "basic.after_loop" "until reached after_loop"
assert_contains "${OUT_DEC}" "exited with code 42" "basic exited 42"
echo "PASS: disas + branch targets + ni + until + auto-loaded .defogger"

echo "== 3. Test .defogger provenance: where, list file:line, break file:line, sym, info contract, hash mismatch =="
GOOD_BODY_INSN_LINE="$(grep -n 'lea rax, \[rdi + 100\]' "${ROOT}/tests/defogger/fixtures/cpu/contract_demo.asm" | cut -d: -f1)"
OUT_PROV="$("${DEFOGGER}" -g "${SCRATCH}/contract_demo.defogger" \
    -e "run ${SCRATCH}/contract_demo" \
    -e "sym good_fn" \
    -e "info contract good_fn" \
    -e "list contract_demo.asm:${GOOD_BODY_INSN_LINE}" \
    -e "break contract_demo.asm:${GOOD_BODY_INSN_LINE}" \
    -e "c" \
    -e "where" \
    -e "finish" \
    -e "break frameless_mid" \
    -e "c" \
    -e "si" \
    -e "finish" \
    -e "c")"
assert_contains "${OUT_PROV}" "good_fn" "sym good_fn"
assert_contains "${OUT_PROV}" "inputs:    rdi" "info contract inputs"
assert_contains "${OUT_PROV}" "outputs:   rax" "info contract outputs"
assert_contains "${OUT_PROV}" "stack_max: 16" "info contract stack_max"
assert_contains "${OUT_PROV}" "stack_net: 0" "info contract stack_net"
assert_contains "${OUT_PROV}" "lea rax, [rdi + 100]" "list file:line source text"
assert_contains "${OUT_PROV}" "hit breakpoint 1 at " "break file:line hit"
assert_contains "${OUT_PROV}" "after_good" "finish from frame-pointer function landed at after_good"
assert_contains "${OUT_PROV}" "cannot determine return address" "honest finish refusal in frameless mid-body"
assert_contains "${OUT_PROV}" "exited with code 0" "contract_demo exited 0"

# Negative: image_hash mismatch must be refused!
OUT_MISMATCH="$("${DEFOGGER}" -g "${SCRATCH}/basic.defogger" \
    -e "run ${SCRATCH}/contract_demo" \
    -e "info contract good_fn" \
    -e "kill")"
assert_contains "${OUT_MISMATCH}" "defogger image_hash mismatch" "refuse mismatched .defogger sidecar"
assert_contains "${OUT_MISMATCH}" "no .defogger provenance loaded" "mismatched .defogger not active"
echo "PASS: .defogger provenance, break/list file:line, finish, info contract, hash mismatch refusal"

echo "== 4. Test runtime contract checking v0 (pass + violation) =="
OUT_CT="$("${DEFOGGER}" \
    -e "run ${SCRATCH}/contract_demo" \
    -e "contract check good_fn" \
    -e "contract check bad_clobber" \
    -e "c")"
assert_contains "${OUT_CT}" "CONTRACT PASS: good_fn" "good_fn contract passes"
assert_contains "${OUT_CT}" "VIOLATION: bad_clobber clobbered rbx" "bad_clobber rbx violation detected"
assert_contains "${OUT_CT}" "CONTRACT FAIL: bad_clobber (1 violation(s))" "bad_clobber summary"
assert_contains "${OUT_CT}" "exited with code 0" "contract_demo completed"
echo "PASS: runtime contract check (good_fn PASS, bad_clobber rbx VIOLATION)"

echo "== 5. Test conditional breakpoints (break <sym> if <reg> <op> <imm>) =="
OUT_COND="$("${DEFOGGER}" \
    -e "run ${SCRATCH}/basic" \
    -e "break add_ten if rdi == 10" \
    -e "c" \
    -e "regs" \
    -e "info break" \
    -e "c")"
assert_contains "${OUT_COND}" "hit breakpoint 1 at " "conditional bp hit"
assert_contains "${OUT_COND}" "rdi=0x000000000000000a" "stopped only when rdi == 10"
assert_contains "${OUT_COND}" "hits=1" "skipped first call rdi=0"
assert_contains "${OUT_COND}" "exited with code 42" "basic exited 42"
echo "PASS: conditional breakpoint (if rdi == 10)"

echo "== 6. Test signal pass/nopass (handle SIGTRAP nopass) =="
OUT_SIG="$("${DEFOGGER}" \
    -e "handle SIGTRAP nopass" \
    -e "run ${SCRATCH}/sigtrap" \
    -e "c" \
    -e "c")"
assert_contains "${OUT_SIG}" "signal 5: nopass" "handle SIGTRAP nopass confirmed"
assert_contains "${OUT_SIG}" "stopped by signal 5 (SIGTRAP, application)" "stopped on app SIGTRAP"
assert_contains "${OUT_SIG}" "exited with code 7" "SIGTRAP suppressed -> clean exit 7"
echo "PASS: handle SIGTRAP nopass"

echo "== 7. Test multi-thread support (clone + all-stop + info threads + thread N) =="
OUT_THR="$("${DEFOGGER}" \
    -e "run ${SCRATCH}/threads_demo" \
    -e "break worker_point" \
    -e "c" \
    -e "info threads" \
    -e "thread 1" \
    -e "thread 2" \
    -e "c")"
assert_contains "${OUT_THR}" "hit breakpoint 1 at " "worker thread hit breakpoint"
assert_contains "${OUT_THR}" "* 2 tid=" "worker thread active in info threads"
assert_contains "${OUT_THR}" "  1 tid=" "main thread stopped by all-stop in info threads"
assert_contains "${OUT_THR}" "switched to thread 1" "switched to thread 1"
assert_contains "${OUT_THR}" "switched to thread 2" "switched to thread 2"
assert_contains "${OUT_THR}" "exited with code 0" "multithread target exited cleanly"
echo "PASS: multithread clone + all-stop + info threads + thread switch"

echo "== 8. Test exec handling (breakpoints invalidated + re-resolve) =="
OUT_EXEC="$("${DEFOGGER}" \
    -e "run ${SCRATCH}/exec_demo ${SCRATCH}/basic" \
    -e "break before_exec" \
    -e "c" \
    -e "c" \
    -e "info break" \
    -e "c")"
assert_contains "${OUT_EXEC}" "hit breakpoint 1 at " "hit before_exec"
assert_contains "${OUT_EXEC}" "stopped (exec) at " "exec stop reported"
assert_contains "${OUT_EXEC}" "(all breakpoints invalidated)" "exec invalidated breakpoints notice"
assert_contains "${OUT_EXEC}" "no breakpoints" "breakpoint table cleared after exec"
assert_contains "${OUT_EXEC}" "exited with code 42" "exec'd basic exited 42"
echo "PASS: exec handling (breakpoints invalidated + clean exit 42)"

echo "== 9. Test watchpoints (watch/rwatch/awatch + AMD range + negative cases) =="
OUT_W="$("${DEFOGGER}" \
    -e "run ${SCRATCH}/watch_demo" \
    -e "break before_ops" \
    -e "c" \
    -e "watch g_watch8 8" \
    -e "c" \
    -e "delete 2" \
    -e "rwatch g_watch8 8" \
    -e "c" \
    -e "delete 3" \
    -e "awatch g_watch8 8" \
    -e "c" \
    -e "delete 4" \
    -e "watch g_range64 64" \
    -e "c" \
    -e "c")"
assert_contains "${OUT_W}" "watchpoint 2 at " "write watchpoint set"
assert_contains "${OUT_W}" "hit watchpoint 2 at " "write watchpoint hit"
assert_contains "${OUT_W}" "hit watchpoint 3 at " "rwatch read hit"
assert_contains "${OUT_W}" "hit watchpoint 4 at " "awatch hit"
CAPS_OUT="$("${DEFOGGER}" -e "caps")"
if grep -Fq "amd_range_watch: available" <<< "${CAPS_OUT}"; then
    assert_contains "${OUT_W}" "hit watchpoint 5 at " "AMD bpext 64-byte range watchpoint hit at +32"
else
    assert_contains "${OUT_W}" "require AMD bpext capability" "clean refusal without AMD bpext"
fi
assert_contains "${OUT_W}" "exited with code 0" "watch_demo exited 0"

# Negative watchpoint checks: unaligned, bad length, >4 DR slots
OUT_WNEG="$("${DEFOGGER}" \
    -e "run ${SCRATCH}/watch_demo" \
    -e "watch 0x401001 4" \
    -e "watch 0x401000 3" \
    -e "watch 0x401000 4" \
    -e "watch 0x401004 4" \
    -e "watch 0x401008 4" \
    -e "watch 0x40100c 4" \
    -e "watch 0x401010 4" \
    -e "kill")"
assert_contains "${OUT_WNEG}" "naturally aligned" "reject unaligned watchpoint"
assert_contains "${OUT_WNEG}" "invalid watchpoint length" "reject non-power-of-2 length"
assert_contains "${OUT_WNEG}" "no free hardware debug register slots" "reject 5th DR slot"
echo "PASS: watch/rwatch/awatch + AMD range watchpoint + negative checks"

echo "ALL CLI M1 TESTS PASSED!"
