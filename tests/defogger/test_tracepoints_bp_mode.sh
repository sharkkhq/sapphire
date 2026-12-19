#!/usr/bin/env bash
# tests/defogger/test_tracepoints_bp_mode.sh — Issue #224/#225 tests:
#   bp mode/preset policy, Wine/compat32 auto HW-BP routing, DR0-DR3 slot tracking,
#   enable/disable, tbreak/thbreak one-shot, multi-thread clone HW-BP,
#   actionable non-stopping tracepoints (text/tsv/json/out file/stop-after),
#   expression logging (regs/args/str/bytes/mem/ret) and watchpoint actions.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d /tmp/opencode/defogger_tp.XXXXXX)"
BG_PIDS=()

cleanup() {
    for p in "${BG_PIDS[@]:-}"; do
        if [[ -n "${p}" ]] && kill -0 "${p}" 2>/dev/null; then
            kill -9 "${p}" 2>/dev/null || true
            wait "${p}" 2>/dev/null || true
        fi
    done
    rm -rf "${TMP}"
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

assert_contains() {
    local haystack="$1" needle="$2" msg="$3"
    if ! grep -Fq -- "${needle}" <<< "${haystack}"; then
        echo "--- output ---" >&2
        echo "${haystack}" >&2
        echo "--------------" >&2
        fail "${msg} (expected '${needle}')"
    fi
}

assert_not_contains() {
    local haystack="$1" needle="$2" msg="$3"
    if grep -Fq -- "${needle}" <<< "${haystack}"; then
        echo "--- output ---" >&2
        echo "${haystack}" >&2
        echo "--------------" >&2
        fail "${msg} (unexpected '${needle}')"
    fi
}

[[ -x "${SAPPHIRE}" ]] || fail "sapphire not found at ${SAPPHIRE}"
if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/linux_live.asm" -o "${TMP}/defogger"
    chmod +x "${TMP}/defogger"
    DEFOGGER="${TMP}/defogger"
fi

build_fixture() {
    local name="$1"
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 \
        --map "${TMP}/${name}.map" \
        "${ROOT}/tests/defogger/fixtures/cpu/${name}.asm" -o "${TMP}/${name}"
    chmod +x "${TMP}/${name}"
}

build_fixture basic
build_fixture trace_demo
build_fixture watch_demo
build_fixture threads_demo

echo "== 1. bp mode / preset policy + Wine/compat32 auto HW breakpoint routing =="
OUT_POL="$("${DEFOGGER}" \
    -e "bp mode" \
    -e "bp mode hw" \
    -e "bp mode sw" \
    -e "bp mode auto" \
    -e "preset" \
    -e "preset wine" \
    -e "bp mode" \
    -e "preset linux" \
    -e "bp mode")"
assert_contains "${OUT_POL}" "bp mode: auto" "default bp mode auto"
assert_contains "${OUT_POL}" "bp mode: hw" "bp mode hw"
assert_contains "${OUT_POL}" "bp mode: sw" "bp mode sw"
assert_contains "${OUT_POL}" "preset: linux" "default preset linux"
assert_contains "${OUT_POL}" "preset: wine" "preset wine"
# preset wine sets hw mode (observed in repeated bp mode / preset lines)
grep -A1 -F "preset: wine" <<< "${OUT_POL}" | grep -Fq "bp mode: hw" || fail "preset wine must set bp mode hw"
echo "PASS: bp mode auto/hw/sw + preset linux/wine"

# Auto detection: cmdline containing 'wine' routes `break` to HW execute BP
cp "${TMP}/basic" "${TMP}/wine-target"
chmod +x "${TMP}/wine-target"
OUT_AUTO="$("${DEFOGGER}" -m "${TMP}/basic.map" \
    -e "run ${TMP}/wine-target" \
    -e "break add_ten" \
    -e "info break" \
    -e "c" \
    -e "kill")"
assert_contains "${OUT_AUTO}" "[auto] Wine/compat32 target detected: using hardware breakpoint" "auto wine notice"
assert_contains "${OUT_AUTO}" "hw slots: 1/4 used" "auto routed break uses hw slot"
assert_contains "${OUT_AUTO}" "hw dr0" "auto routed break is DR0"
assert_contains "${OUT_AUTO}" "hit breakpoint 1 at " "auto routed break keeps breakpoint stop message"
echo "PASS: Wine/cmdline auto HW breakpoint routing"

# Explicit bp mode hw forces HW; bp mode sw forces SW
OUT_MODE_HW="$("${DEFOGGER}" -m "${TMP}/basic.map" \
    -e "bp mode hw" \
    -e "run ${TMP}/basic" \
    -e "break add_ten" \
    -e "info break" \
    -e "kill")"
assert_contains "${OUT_MODE_HW}" "hw slots: 1/4 used" "bp mode hw uses DR slot"
OUT_MODE_SW="$("${DEFOGGER}" -m "${TMP}/basic.map" \
    -e "bp mode sw" \
    -e "run ${TMP}/basic" \
    -e "break add_ten" \
    -e "info break" \
    -e "kill")"
assert_contains "${OUT_MODE_SW}" "hw slots: 0/4 used" "bp mode sw avoids DR slot"
assert_contains "${OUT_MODE_SW}" "#1 sw " "bp mode sw uses int3 breakpoint"
echo "PASS: explicit bp mode hw/sw routing"

HAVE_M32=0
if command -v gcc >/dev/null 2>&1 && echo 'int main(void){return 0;}' | gcc -m32 -x c - -o "${TMP}/probe32" >/dev/null 2>&1; then
    HAVE_M32=1
    cat > "${TMP}/t32b.c" <<'EOF'
__attribute__((noinline)) int calc(int a, int b) { return a + b; }
int main(void) { return calc(3, 4) == 7 ? 0 : 1; }
EOF
    gcc -m32 -O0 -no-pie -g "${TMP}/t32b.c" -o "${TMP}/t32b" || fail "32-bit compile failed"
    B_ADDR="$(nm "${TMP}/t32b" | awk '$3=="calc"{print $1}')"
    [[ -n "${B_ADDR}" ]] || fail "calc symbol not found"
    OUT_C32="$("${DEFOGGER}" \
        -e "run ${TMP}/t32b" \
        -e "break 0x${B_ADDR}" \
        -e "info break" \
        -e "c" \
        -e "c")"
    assert_contains "${OUT_C32}" "[auto] Wine/compat32 target detected: using hardware breakpoint" "compat32 auto notice"
    assert_contains "${OUT_C32}" "hw slots: 1/4 used" "compat32 auto hw slot"
    assert_contains "${OUT_C32}" "hw dr0" "compat32 break uses DR0"
    assert_contains "${OUT_C32}" "hit breakpoint 1 at " "compat32 auto-routed break stop message"
    assert_contains "${OUT_C32}" "exited with code 0" "compat32 target exited cleanly"
    echo "PASS: compat32 auto HW breakpoint routing"
else
    echo "PASS: compat32 auto routing SKIPPED (gcc -m32 unavailable; Wine cmdline path covered)"
fi

if command -v gcc >/dev/null 2>&1; then
    cat > "${TMP}/sigusr.c" <<'EOF'
#include <signal.h>
volatile int got = 0;
void h(int s) { (void)s; got = 1; }
int main(void) { signal(SIGUSR1, h); raise(SIGUSR1); return got ? 0 : 1; }
EOF
    gcc -O0 "${TMP}/sigusr.c" -o "${TMP}/sigusr" || fail "signal fixture compile failed"
    OUT_WINE_SIG="$("${DEFOGGER}" -e "preset wine" -e "run ${TMP}/sigusr" -e "c")"
    assert_contains "${OUT_WINE_SIG}" "exited with code 0" "preset wine silently passes SIGUSR1 to guest"
    assert_not_contains "${OUT_WINE_SIG}" "stopped by signal 10" "preset wine does not stop on SIGUSR1"
    OUT_LINUX_SIG="$("${DEFOGGER}" -e "preset linux" -e "run ${TMP}/sigusr" -e "c" -e "c")"
    assert_contains "${OUT_LINUX_SIG}" "stopped by signal 10" "preset linux stops on SIGUSR1"
    assert_contains "${OUT_LINUX_SIG}" "exited with code 0" "preset linux signal delivered on continue"
    OUT_OVERRIDE="$("${DEFOGGER}" -e "preset wine" -e "handle SIGUSR1 nopass" -e "run ${TMP}/sigusr" -e "c" -e "c")"
    assert_contains "${OUT_OVERRIDE}" "stopped by signal 10" "explicit handle overrides preset wine pass-through"
    assert_contains "${OUT_OVERRIDE}" "exited with code 1" "explicit nopass suppresses signal delivery"
    echo "PASS: preset wine/linux SIGUSR1 pass-through & explicit override"
else
    echo "PASS: preset wine signal pass-through SKIPPED (gcc unavailable)"
fi

echo "== 2. DR0-DR3 slot tracking, enable/disable, one-shot, overflow, multi-thread clone =="
OUT_SLOTS="$("${DEFOGGER}" -m "${TMP}/basic.map" \
    -e "run ${TMP}/basic" \
    -e "hbreak 0x400200" \
    -e "hbreak 0x400204" \
    -e "hbreak 0x400208" \
    -e "hbreak 0x40020c" \
    -e "info break" \
    -e "disable 2" \
    -e "info break" \
    -e "enable 2" \
    -e "info break" \
    -e "bp mode hw" \
    -e "break 0x400300" \
    -e "delete 4" \
    -e "break 0x400300" \
    -e "hbreak 0x400404" \
    -e "kill")"
assert_contains "${OUT_SLOTS}" "hw slots: 4/4 used" "4 DR slots tracked"
assert_contains "${OUT_SLOTS}" "#1 hw dr0 " "slot DR0"
assert_contains "${OUT_SLOTS}" "#2 hw dr1 " "slot DR1"
assert_contains "${OUT_SLOTS}" "#3 hw dr2 " "slot DR2"
assert_contains "${OUT_SLOTS}" "#4 hw dr3 " "slot DR3"
assert_contains "${OUT_SLOTS}" "disabled 2" "disable command"
assert_contains "${OUT_SLOTS}" "hw slots: 3/4 used" "disable frees DR slot"
assert_contains "${OUT_SLOTS}" "enabled 2" "enable command"
assert_contains "${OUT_SLOTS}" "error: all 4 hardware breakpoint/watchpoint slots (DR0..DR3) are in use — delete or disable one first" "5th slot clean overflow refusal"
assert_contains "${OUT_SLOTS}" "no free hardware debug register slots" "legacy overflow error text retained"
echo "PASS: DR0-DR3 slot tracking, disable/enable, overflow refusal"

# SW breakpoint disable restores byte, enable re-arms; disabled BP never fires.
OUT_SW_TOGGLE="$("${DEFOGGER}" -m "${TMP}/basic.map" \
    -e "run ${TMP}/basic" \
    -e "break add_ten" \
    -e "disable 1" \
    -e "x/1b add_ten" \
    -e "enable 1" \
    -e "x/1b add_ten" \
    -e "c" \
    -e "disable 1" \
    -e "info break" \
    -e "c")"
assert_contains "${OUT_SW_TOGGLE}" "0x0000000000400123: 48" "disabled SW BP restored byte"
assert_contains "${OUT_SW_TOGGLE}" "0x0000000000400123: cc" "enabled SW BP patched int3"
assert_contains "${OUT_SW_TOGGLE}" "hit breakpoint 1 at " "re-enabled SW BP hits"
assert_contains "${OUT_SW_TOGGLE}" "exited with code 42" "disabled SW BP does not fire again"
echo "PASS: SW breakpoint disable/enable"

OUT_TB="$("${DEFOGGER}" -m "${TMP}/basic.map" \
    -e "run ${TMP}/basic" \
    -e "tbreak add_ten" \
    -e "c" \
    -e "info break" \
    -e "c")"
assert_contains "${OUT_TB}" "tbreak 1 at " "tbreak setup"
assert_contains "${OUT_TB}" "hit breakpoint 1 at " "tbreak hit"
assert_contains "${OUT_TB}" "no breakpoints" "tbreak auto-deleted"
assert_contains "${OUT_TB}" "exited with code 42" "tbreak fires once then exits"
OUT_THB="$("${DEFOGGER}" -m "${TMP}/basic.map" \
    -e "run ${TMP}/basic" \
    -e "thbreak add_ten" \
    -e "c" \
    -e "info break" \
    -e "c")"
assert_contains "${OUT_THB}" "thbreak 1 at " "thbreak setup"
assert_contains "${OUT_THB}" "hit hbreak 1 at " "thbreak hit"
assert_contains "${OUT_THB}" "no breakpoints" "thbreak auto-deleted"
assert_contains "${OUT_THB}" "exited with code 42" "thbreak fires once then exits"
echo "PASS: tbreak/thbreak one-shot auto-delete"

OUT_THR="$("${DEFOGGER}" -m "${TMP}/threads_demo.map" \
    -e "run ${TMP}/threads_demo" \
    -e "hbreak worker_point" \
    -e "info break" \
    -e "c" \
    -e "info threads" \
    -e "info break" \
    -e "c")"
assert_contains "${OUT_THR}" "hw slots: 1/4 used" "multithread hw slot"
assert_contains "${OUT_THR}" "hit hbreak 1 at " "hw breakpoint fired on cloned worker thread"
assert_contains "${OUT_THR}" "* 2 tid=" "worker thread is active"
assert_contains "${OUT_THR}" "hits=1" "hw breakpoint hit count on worker"
assert_contains "${OUT_THR}" "exited with code 0" "multithread target exited cleanly"
echo "PASS: multi-thread clone DR0-DR3 arming fires on new worker thread"

echo "== 3. Non-stopping tracepoints: text/tsv/json/out file/stop-after + actions =="
TP_ACTIONS='log regs rdi,rsi; log args 1; log str [rsp+24] 32; log bytes [rsp+16] 4; log mem [rsp+8] u32; log ret; continue'

OUT_TXT="$("${DEFOGGER}" -m "${TMP}/trace_demo.map" \
    -e "run ${TMP}/trace_demo" \
    -e "tracepoint hot_point do \"${TP_ACTIONS}\"" \
    -e "c")"
assert_contains "${OUT_TXT}" "tracepoint 1 at " "tracepoint setup"
assert_contains "${OUT_TXT}" "exited with code 0" "tracepoint target exited cleanly"
assert_not_contains "${OUT_TXT}" "hit breakpoint" "non-stopping tracepoint must not stop"
assert_contains "${OUT_TXT}" "tp_id=1 hit=1 " "text hit 1"
assert_contains "${OUT_TXT}" "tp_id=1 hit=10 " "text hit 10"
assert_contains "${OUT_TXT}" "rdi=0x000000000000000a" "text exact rdi arg"
assert_contains "${OUT_TXT}" "str=\"hello-0\"" "text exact string 0"
assert_contains "${OUT_TXT}" "str=\"hello-9\"" "text exact string 9"
assert_contains "${OUT_TXT}" "bytes=de ad be ef" "text exact bytes dump"
assert_contains "${OUT_TXT}" "mem=0x0000000a" "text exact u32 mem read"
[[ "$(grep -c '^tp_id=1 hit=' <<< "${OUT_TXT}")" == "10" ]] || fail "text tracepoint expected 10 hits"
for n in 0 1 2 3 4 5 6 7 8 9; do
    assert_contains "${OUT_TXT}" "str=\"hello-${n}\"" "text string hello-${n}"
done
echo "PASS: non-stopping tracepoint text format (10/10 hits, args/string/bytes/mem/ret)"

OUT_TSV="$("${DEFOGGER}" -m "${TMP}/trace_demo.map" \
    -e "run ${TMP}/trace_demo" \
    -e "tracepoint hot_point fmt tsv do \"${TP_ACTIONS}\"" \
    -e "c")"
assert_contains "${OUT_TSV}" "exited with code 0" "tsv target exited cleanly"
assert_not_contains "${OUT_TSV}" "hit breakpoint" "tsv non-stopping"
[[ "$(grep -c $'^tp_id=1\thit=' <<< "${OUT_TSV}")" == "10" ]] || fail "tsv tracepoint expected 10 tab-separated hits"
assert_contains "${OUT_TSV}" $'hit=10\ttid=' "tsv hit 10 tab structure"
assert_contains "${OUT_TSV}" $'str="hello-9"' "tsv exact string"
assert_contains "${OUT_TSV}" $'bytes=de ad be ef' "tsv bytes"
assert_contains "${OUT_TSV}" $'mem=0x0000000a' "tsv mem"
echo "PASS: non-stopping tracepoint tsv format (10/10 hits)"

JSON_FILE="${TMP}/tracepoints.json"
OUT_JSON="$("${DEFOGGER}" -m "${TMP}/trace_demo.map" \
    -e "run ${TMP}/trace_demo" \
    -e "tracepoint hot_point fmt json out ${JSON_FILE} do \"${TP_ACTIONS}\"" \
    -e "c")"
assert_contains "${OUT_JSON}" "exited with code 0" "json tracepoint target exited cleanly"
assert_not_contains "${OUT_JSON}" "hit breakpoint" "json non-stopping"
[[ -s "${JSON_FILE}" ]] || fail "json out file was not written"
python3 - "${JSON_FILE}" <<'PY' || fail "json tracepoint log validation failed"
import json, sys
lines = [l for l in open(sys.argv[1]).read().splitlines() if l.strip()]
assert len(lines) == 10, f"expected 10 NDJSON lines, got {len(lines)}"
objs = [json.loads(l) for l in lines]
for i, o in enumerate(objs, 1):
    assert o["tp_id"] == 1, o
    assert o["hit"] == i, o
    assert isinstance(o["tid"], int) and o["tid"] > 0, o
    assert o["pc"].startswith("0x000000000040"), o
    assert o["rdi"] == f"0x{i:016x}", o
    assert o["args"] == [f"0x{i:016x}"], o
    assert o["str"] == f"hello-{i-1}", o
    assert o["bytes"] == "de ad be ef", o
    assert o["mem"] == f"0x{i:08x}", o
    assert "ret" in o and o["ret"].startswith("0x"), o
print("json NDJSON 10/10 hits & all fields exact")
PY
echo "PASS: non-stopping tracepoint json NDJSON out file (10/10 hits)"

# Global trace log via `bp log <file> json`
GLOBAL_LOG="${TMP}/trace_global.json"
OUT_GLOG="$("${DEFOGGER}" -m "${TMP}/trace_demo.map" \
    -e "run ${TMP}/trace_demo" \
    -e "bp log ${GLOBAL_LOG} json" \
    -e "tracepoint hot_point do \"log str [rsp+24] 32; continue\"" \
    -e "c")"
assert_contains "${OUT_GLOG}" "trace log: ${GLOBAL_LOG} fmt=json" "bp log configuration"
assert_contains "${OUT_GLOG}" "exited with code 0" "bp log target exit"
python3 - "${GLOBAL_LOG}" <<'PY' || fail "bp log global json validation failed"
import json, sys
objs = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
assert len(objs) == 10, len(objs)
assert objs[9]["str"] == "hello-9"
PY
echo "PASS: bp log <file> json global trace log"

# stop-after 5 stops after the 5th hit, logs 1..5, disables, then clean exit.
STOP_LOG="${TMP}/stop5.json"
OUT_STOP="$("${DEFOGGER}" -m "${TMP}/trace_demo.map" \
    -e "run ${TMP}/trace_demo" \
    -e "tracepoint hot_point stop-after 5 fmt json out ${STOP_LOG} do \"log str [rsp+24] 32; continue\"" \
    -e "c" \
    -e "info break" \
    -e "c")"
assert_contains "${OUT_STOP}" "hit breakpoint 1 at " "stop-after 5 stops target"
assert_contains "${OUT_STOP}" "hits=5 disabled tracepoint" "stop-after 5 disables tracepoint at hit 5"
assert_contains "${OUT_STOP}" "exited with code 0" "continue after stop-after 5 exits cleanly"
[[ "$(wc -l < "${STOP_LOG}")" == "5" ]] || fail "stop-after 5 expected 5 JSON lines"
python3 - "${STOP_LOG}" <<'PY' || fail "stop-after log validation failed"
import json, sys
objs = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
assert len(objs) == 5, len(objs)
assert [o["hit"] for o in objs] == [1,2,3,4,5], objs
assert objs[4]["str"] == "hello-4"
PY
echo "PASS: tracepoint stop-after 5 (logs 1..5, disables, clean exit)"

# Hardware execute tracepoint (hbreak ... do ... continue) non-stopping repeated hits
OUT_HWTP="$("${DEFOGGER}" -m "${TMP}/trace_demo.map" \
    -e "run ${TMP}/trace_demo" \
    -e 'hbreak hot_point do "log regs rdi; log str [rsp+24] 32; continue"' \
    -e "c")"
assert_contains "${OUT_HWTP}" "hbreak 1 at " "hw tracepoint setup"
assert_contains "${OUT_HWTP}" "exited with code 0" "hw tracepoint target exit"
assert_not_contains "${OUT_HWTP}" "hit hbreak" "hw tracepoint non-stopping"
[[ "$(grep -c '^tp_id=1 hit=' <<< "${OUT_HWTP}")" == "10" ]] || fail "hw tracepoint expected 10 hits"
assert_contains "${OUT_HWTP}" "str=\"hello-9\"" "hw tracepoint string 9"
echo "PASS: hardware exec non-stopping tracepoint repeated hits (10/10)"

# Post-setup action edit via bp actions
OUT_BPACT="$("${DEFOGGER}" -m "${TMP}/trace_demo.map" \
    -e "run ${TMP}/trace_demo" \
    -e 'tracepoint hot_point do "log regs rdi; continue"' \
    -e 'bp actions 1 "log args 1; log str [rsp+24] 32; continue"' \
    -e "c")"
assert_contains "${OUT_BPACT}" "actions set on breakpoint 1" "bp actions command"
assert_contains "${OUT_BPACT}" "arg0=0x000000000000000a" "bp actions replaced action args"
assert_contains "${OUT_BPACT}" "str=\"hello-9\"" "bp actions replaced action str"
assert_contains "${OUT_BPACT}" "exited with code 0" "bp actions target exit"
echo "PASS: bp actions <id> replacement"

echo "== 4. Watchpoint actions with old/new, PC, hit counts, auto-continue =="
OUT_WATCH="$("${DEFOGGER}" -m "${TMP}/watch_demo.map" \
    -e "run ${TMP}/watch_demo" \
    -e "break before_ops" \
    -e "c" \
    -e 'watch g_watch8 8 do "log regs rax; continue"' \
    -e "c" \
    -e "info break")"
assert_contains "${OUT_WATCH}" "watchpoint 2 at " "watchpoint with actions setup"
assert_contains "${OUT_WATCH}" "tp_id=2 hit=1 " "watchpoint hit 1"
assert_contains "${OUT_WATCH}" "old=0x0000000000000000 new=0x1111222233334444" "watchpoint old/new 1"
assert_contains "${OUT_WATCH}" "rax=0x1111222233334444" "watchpoint log regs rax 1"
assert_contains "${OUT_WATCH}" "tp_id=2 hit=2 " "watchpoint hit 2"
assert_contains "${OUT_WATCH}" "old=0x1111222233334444 new=0x5555666677778888" "watchpoint old/new 2"
assert_contains "${OUT_WATCH}" "rax=0x5555666677778888" "watchpoint log regs rax 2"
assert_contains "${OUT_WATCH}" "pc=0x00000000004000fe" "watchpoint PC hit 1"
assert_contains "${OUT_WATCH}" "exited with code 0" "watchpoint auto-continued to clean exit"
assert_not_contains "${OUT_WATCH}" "hit watchpoint 2 at " "watchpoint with continue action must not stop"
echo "PASS: watchpoint actions old/new/PC/hit-count auto-continue"

echo "ALL TRACEPOINT / BREAKPOINT-MODE TESTS PASSED!"
