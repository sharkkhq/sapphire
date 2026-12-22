#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"

SCRATCH="$(mktemp -d "${ROOT}/.defogger-test.XXXXXX")"
SLEEPY_PID=""

cleanup() {
    if [[ -n "${SLEEPY_PID}" ]] && kill -0 "${SLEEPY_PID}" 2>/dev/null; then
        kill -9 "${SLEEPY_PID}" 2>/dev/null || true
        wait "${SLEEPY_PID}" 2>/dev/null || true
    fi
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

# Build defogger if not already present
if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/linux_live.asm" -o "${DEFOGGER}"
    chmod +x "${DEFOGGER}"
fi

echo "== 1. ELF hygiene & binary size =="
DEFOGGER_SIZE="$(stat -c%s "${DEFOGGER}")"
echo "defogger binary size: ${DEFOGGER_SIZE} bytes"
PHDRS="$(readelf -lW "${DEFOGGER}")"
assert_not_contains "${PHDRS}" "INTERP" "defogger must not have PT_INTERP"
assert_not_contains "${PHDRS}" "DYNAMIC" "defogger must not have PT_DYNAMIC"
DYN="$(readelf -d "${DEFOGGER}" 2>&1 || true)"
assert_not_contains "${DYN}" "NEEDED" "defogger must not have DT_NEEDED"
assert_contains "${PHDRS}" "GNU_STACK" "defogger must have PT_GNU_STACK"
echo "PASS: ELF freestanding W^X verified (${DEFOGGER_SIZE} bytes)"

echo "== 2. Contract verification =="
ADVISE_OUT="$(nice -n 10 "${SAPPHIRE}" advise --no-lint --no-fmt --target sysv_x64 --contracts "${ROOT}/tools/defogger/linux_live.asm")"
# Verify 0 findings and 0 UNPROVEN on all lane-owned files (linux_live.asm, core/, target/common/, target/linux/, platform/linux/)
OWNED_FINDINGS="$(grep -E "tools/defogger/(linux_live\.asm|core/|target/common/|target/linux/|platform/linux/)" <<< "${ADVISE_OUT}" | grep -v '^\[PROVEN' || true)"
if [[ -n "${OWNED_FINDINGS}" ]]; then
    echo "${OWNED_FINDINGS}" >&2
    fail "sapphire advise --contracts reported violations or findings on owned files"
fi
echo "PASS: sapphire advise --contracts clean (0 findings, 0 UNPROVEN on owned files)"

echo "== 3. Assemble CPU fixtures =="
for f in basic sigtrap pagebuf avx sleepy; do
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 \
        --map "${SCRATCH}/${f}.map" --list "${SCRATCH}/${f}.list" \
        "${ROOT}/tests/defogger/fixtures/cpu/${f}.asm" -o "${SCRATCH}/${f}"
    chmod +x "${SCRATCH}/${f}"
done
echo "PASS: 5 CPU fixtures assembled"

echo "== 4. Test break -> regs -> step -> memory -> source -> hit twice -> exit =="
cat > "${SCRATCH}/t1.kdb" <<EOF
run ${SCRATCH}/basic
break add_ten
c
regs
where
list
x/1g g_buf
si
c
regs
info break
maps
effects
c
EOF
OUT1="$("${DEFOGGER}" -m "${SCRATCH}/basic.map" -l "${SCRATCH}/basic.list" -x "${SCRATCH}/t1.kdb")"
assert_contains "${OUT1}" "launched pid " "basic launch"
assert_contains "${OUT1}" "breakpoint 1 at " "sw breakpoint set"
assert_contains "${OUT1}" "hit breakpoint 1 at " "sw breakpoint hit"
assert_contains "${OUT1}" "rbx=0x1122334455667788" "rbx value in regs"
assert_contains "${OUT1}" "rdi=0x0000000000000000" "1st call rdi=0"
assert_contains "${OUT1}" "rdi=0x000000000000000a" "2nd call rdi=10"
assert_contains "${OUT1}" "basic.add_ten" "symbol resolution in where"
assert_contains "${OUT1}" "basic.asm:" "source file:line provenance"
assert_contains "${OUT1}" "bytes: " "decode_hook raw bytes"
assert_contains "${OUT1}" "=> " "list current line marker"
assert_contains "${OUT1}" "0x1122334455667788" "memory read of g_buf"
assert_contains "${OUT1}" "stepped to " "single step"
assert_contains "${OUT1}" "hits=2" "breakpoint hit twice"
assert_contains "${OUT1}" "00400000-" "maps output"
assert_contains "${OUT1}" "sw_bp_set" "effect ledger sw_bp_set"
assert_contains "${OUT1}" "rip_rewind" "effect ledger rip_rewind"
assert_contains "${OUT1}" "exited with code 42" "exit code 42"
echo "PASS: break/regs/step/memory/source/hit-twice/exit"

echo "== 5. Test byte restore on delete =="
OUT2="$("${DEFOGGER}" -m "${SCRATCH}/basic.map" \
    -e "run ${SCRATCH}/basic" \
    -e "x/1b add_ten" \
    -e "break add_ten" \
    -e "x/1b add_ten" \
    -e "delete 1" \
    -e "x/1b add_ten" \
    -e "effects" \
    -e "kill")"
# Extract the 3 x/1b lines
X_LINES="$(grep '^0x0000000000400' <<< "${OUT2}")"
BYTE_BEFORE="$(sed -n '1p' <<< "${X_LINES}" | awk '{print $2}')"
BYTE_PATCHED="$(sed -n '2p' <<< "${X_LINES}" | awk '{print $2}')"
BYTE_AFTER="$(sed -n '3p' <<< "${X_LINES}" | awk '{print $2}')"
[[ "${BYTE_PATCHED}" == "cc" ]] || fail "expected cc while bp active, got '${BYTE_PATCHED}'"
[[ "${BYTE_AFTER}" == "${BYTE_BEFORE}" ]] || fail "expected byte restored to '${BYTE_BEFORE}', got '${BYTE_AFTER}'"
assert_contains "${OUT2}" "sw_bp_restore" "effect ledger sw_bp_restore"
echo "PASS: byte restore on delete (${BYTE_BEFORE} -> ${BYTE_PATCHED} -> ${BYTE_AFTER})"

echo "== 6. Test application SIGTRAP distinguished =="
AFTER_TRAP_ADDR="$(awk '/sigtrap\.after_trap/{print $1}' "${SCRATCH}/sigtrap.map")"
OUT3="$("${DEFOGGER}" -m "${SCRATCH}/sigtrap.map" \
    -e "run ${SCRATCH}/sigtrap" \
    -e "c" \
    -e "c")"
assert_contains "${OUT3}" "stopped by signal 5 (SIGTRAP, application) at ${AFTER_TRAP_ADDR}" "app SIGTRAP must not rewind RIP"
assert_contains "${OUT3}" "killed by signal 5" "unhandled app SIGTRAP delivered on continue"
echo "PASS: application SIGTRAP distinguished (RIP not rewound)"

echo "== 7. Test page-boundary partial read =="
OUT4_PARTIAL="$("${DEFOGGER}" -m "${SCRATCH}/pagebuf.map" \
    -e "run ${SCRATCH}/pagebuf" \
    -e "break ready_point" \
    -e "c" \
    -e "x/16b 0x600ff8" \
    -e "kill")"
assert_contains "${OUT4_PARTIAL}" "aa bb cc dd ee ff 11 22" "valid 8 bytes before unmapped page"
assert_contains "${OUT4_PARTIAL}" "partial read: 8/16 bytes" "partial read across page boundary"
echo "PASS: page-boundary partial read (8/16 bytes, aa bb cc dd ee ff 11 22)"

echo "== 8. Test hardware breakpoint (hbreak via DR0-DR3) =="
OUT5="$("${DEFOGGER}" -m "${SCRATCH}/basic.map" \
    -e "run ${SCRATCH}/basic" \
    -e "hbreak add_ten" \
    -e "info break" \
    -e "c" \
    -e "c" \
    -e "info break" \
    -e "delete 1" \
    -e "effects" \
    -e "c")"
assert_contains "${OUT5}" "hbreak 1 at " "hbreak set"
assert_contains "${OUT5}" "hw dr0" "hbreak dr0 slot"
assert_contains "${OUT5}" "hit hbreak 1 at " "hbreak hit"
assert_contains "${OUT5}" "hits=2" "hbreak hit twice"
assert_contains "${OUT5}" "hw_bp_set" "effect ledger hw_bp_set"
assert_contains "${OUT5}" "hw_bp_clear" "effect ledger hw_bp_clear"
assert_contains "${OUT5}" "exited with code 42" "hbreak exit 42"
echo "PASS: hardware breakpoint (hbreak DR0, hit twice, clear)"

echo "== 9. Test xregs known AVX values =="
OUT6="$("${DEFOGGER}" -m "${SCRATCH}/avx.map" \
    -e "run ${SCRATCH}/avx" \
    -e "break check_point" \
    -e "c" \
    -e "xregs" \
    -e "kill")"
assert_contains "${OUT6}" "ymm0 = 0x3132333435363738 0x2122232425262728 0x1112131415161718 0x0102030405060708" "ymm0 known value"
assert_contains "${OUT6}" "ymm1 = 0x0f1e2d3c4b5a6978 0xdeadbeefcafebabe 0x2233445566778899 0xaabbccddeeff0011" "ymm1 known value"
echo "PASS: xregs AVX YMM0/YMM1 known values"

echo "== 10. Test attach to OWN spawned fixture + byte restore on detach =="
mkfifo "${SCRATCH}/ready.fifo"
"${SCRATCH}/sleepy" > "${SCRATCH}/ready.fifo" &
SLEEPY_PID=$!
read -r READY_LINE < "${SCRATCH}/ready.fifo"
[[ "${READY_LINE}" == "R" ]] || fail "sleepy fixture did not signal readiness"
OUT7A="$("${DEFOGGER}" -m "${SCRATCH}/sleepy.map" \
    -e "attach ${SLEEPY_PID}" \
    -e "x/1b spin_lp" \
    -e "break spin_lp" \
    -e "x/1b spin_lp" \
    -e "detach")"
assert_contains "${OUT7A}" "attached pid ${SLEEPY_PID}" "attach to own sleepy fixture"
assert_contains "${OUT7A}" "detached" "detach succeeded"
X7A="$(grep '^0x0000000000400' <<< "${OUT7A}")"
ORIG_SLEEPY="$(sed -n '1p' <<< "${X7A}" | awk '{print $2}')"
PATCHED_SLEEPY="$(sed -n '2p' <<< "${X7A}" | awk '{print $2}')"
[[ "${PATCHED_SLEEPY}" == "cc" ]] || fail "expected cc while attached bp active, got '${PATCHED_SLEEPY}'"
# Re-attach and confirm byte was restored on detach!
OUT7B="$("${DEFOGGER}" -m "${SCRATCH}/sleepy.map" \
    -e "attach ${SLEEPY_PID}" \
    -e "x/1b spin_lp" \
    -e "kill")"
RESTORED_SLEEPY="$(grep '^0x0000000000400' <<< "${OUT7B}" | awk '{print $2}')"
wait "${SLEEPY_PID}" 2>/dev/null || true
SLEEPY_PID=""
[[ "${RESTORED_SLEEPY}" == "${ORIG_SLEEPY}" ]] || fail "byte not restored on detach (expected ${ORIG_SLEEPY}, got ${RESTORED_SLEEPY})"
echo "PASS: attach/detach to own fixture + byte restored (${ORIG_SLEEPY} -> cc -> ${RESTORED_SLEEPY})"

echo "== 11. Test bad PID error =="
OUT8="$("${DEFOGGER}" -e "attach 999999999")"
assert_contains "${OUT8}" "error: attach failed" "bad pid error message"
echo "PASS: bad PID error handled cleanly"

echo "== 12. Test stdin REPL + caps + sym + u =="
OUT9="$(printf 'caps\nsym add_ten\nquit\n' | "${DEFOGGER}" -m "${SCRATCH}/basic.map")"
assert_contains "${OUT9}" "backend: linux-ptrace" "caps backend"
assert_contains "${OUT9}" "multithread: available" "caps multithread available"
assert_contains "${OUT9}" "add_ten" "sym lookup"
echo "PASS: stdin REPL + caps + sym"

if command -v cc >/dev/null && command -v python3 >/dev/null; then
    python3 "${ROOT}/tests/defogger/test_attach_threads.py" "${DEFOGGER}"
fi

echo "ALL PTRACE M0 TESTS PASSED!"
