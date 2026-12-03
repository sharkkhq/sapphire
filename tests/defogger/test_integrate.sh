#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-${ROOT}/kyogre}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"

SCRATCH="$(mktemp -d "${ROOT}/.defogger-integrate-test.XXXXXX")"
QEMU_PIDS=()

cleanup() {
    for pid in "${QEMU_PIDS[@]:-}"; do
        if [[ -n "${pid}" ]] && kill -0 "${pid}" 2>/dev/null; then
            kill -TERM "${pid}" 2>/dev/null || true
            sleep 0.1
            kill -9 "${pid}" 2>/dev/null || true
            wait "${pid}" 2>/dev/null || true
        fi
    done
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

sym_addr() {
    local map_file="$1"
    local sym="$2"
    local addr
    addr="$(awk -v s="${sym}" '$2 == s { print $1; exit }' "${map_file}")"
    [[ -n "${addr}" ]] || fail "symbol '${sym}' not found in ${map_file}"
    echo "${addr}"
}

wait_for_sock() {
    local sock="$1"
    for _ in $(seq 1 100); do
        [[ -S "${sock}" ]] && return 0
        sleep 0.05
    done
    fail "timed out waiting for socket ${sock}"
}

wait_for_listen() {
    local port_hex
    port_hex="$(printf '%04X' "$1")"
    for _ in $(seq 1 100); do
        if grep -q ":${port_hex} 00000000:0000 0A" /proc/net/tcp 2>/dev/null; then
            return 0
        fi
        sleep 0.05
    done
    fail "timed out waiting for TCP listener on port $1"
}

if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${KYOGRE}" as --abi sysv_x64 -I "${ROOT}" "${ROOT}/tools/defogger/main.asm" -o "${DEFOGGER}"
    chmod +x "${DEFOGGER}"
fi

echo "== 1. Declarative command table & generated help =="
HELP_OUT="$("${DEFOGGER}" -ex "help")"
assert_contains "${HELP_OUT}" "defogger commands:" "help header"
assert_contains "${HELP_OUT}" "target native | remote" "target command in generated help"
assert_contains "${HELP_OUT}" "cond <bp_id> <kscript>" "cond command in generated help"
assert_contains "${HELP_OUT}" "eval <kscript_expr>" "eval command in generated help"
assert_contains "${HELP_OUT}" "assert <kscript_expr>" "assert command in generated help"
assert_contains "${HELP_OUT}" "source <file.ks|file.kdb>" "source command in generated help"
echo "PASS: declarative command table & generated help"

echo "== 2. Exact rwatch: same-value write must NOT be reported as read =="
nice -n 10 "${KYOGRE}" as --abi sysv_x64 -I "${ROOT}" \
    --map "${SCRATCH}/rwatch_sameval.map" \
    "${ROOT}/tests/defogger/fixtures/cpu/rwatch_sameval.asm" -o "${SCRATCH}/rwatch_sameval"
chmod +x "${SCRATCH}/rwatch_sameval"
AFTER_SAME_WR="$(sym_addr "${SCRATCH}/rwatch_sameval.map" "rwatch_sameval.after_same_write")"
AFTER_READ="$(sym_addr "${SCRATCH}/rwatch_sameval.map" "rwatch_sameval.after_read")"

OUT_RW="$("${DEFOGGER}" -m "${SCRATCH}/rwatch_sameval.map" \
    -ex "run ${SCRATCH}/rwatch_sameval" \
    -ex "break before_test" \
    -ex "c" \
    -ex "rwatch g_val 8" \
    -ex "c" \
    -ex "regs rcx" \
    -ex "c")"
assert_not_contains "${OUT_RW}" "hit watchpoint 2 at ${AFTER_SAME_WR}" "same-value write must NOT trigger rwatch"
assert_contains "${OUT_RW}" "hit watchpoint 2 at ${AFTER_READ}" "real read MUST trigger rwatch at after_read"
assert_contains "${OUT_RW}" "rcx=0x1122334455667788" "rcx holds read value"
assert_contains "${OUT_RW}" "exited with code 0" "rwatch_sameval exited 0"
echo "PASS: exact rwatch (same-value write ignored, real read caught)"

echo "== 3. Threaded AMD bpext range watchpoints propagated on clone =="
CAPS_OUT="$("${DEFOGGER}" -ex "caps")"
if grep -Fq "amd_range_watch: available" <<< "${CAPS_OUT}"; then
    nice -n 10 "${KYOGRE}" as --abi sysv_x64 -I "${ROOT}" \
        --map "${SCRATCH}/threads_range.map" \
        "${ROOT}/tests/defogger/fixtures/cpu/threads_range.asm" -o "${SCRATCH}/threads_range"
    chmod +x "${SCRATCH}/threads_range"
    WORKER_AFTER="$(sym_addr "${SCRATCH}/threads_range.map" "threads_range.worker_after_write")"

    OUT_TR="$("${DEFOGGER}" -m "${SCRATCH}/threads_range.map" \
        -ex "run ${SCRATCH}/threads_range" \
        -ex "break before_clone" \
        -ex "c" \
        -ex "watch g_range64 64" \
        -ex "c" \
        -ex "info threads" \
        -ex "c")"
    assert_contains "${OUT_TR}" "watchpoint 2 at " "64B range watchpoint set before clone"
    assert_contains "${OUT_TR}" "hit watchpoint 2 at ${WORKER_AFTER}" "range watchpoint propagated to cloned worker thread"
    assert_contains "${OUT_TR}" "exited with code 0" "threads_range exited 0"
    echo "PASS: threaded range watchpoint propagated on clone"
else
    echo "SKIP: host CPU lacks amd_bpext"
fi

echo "== 4. Kscript: cond (native JIT), eval, assert, source/-x .ks exit status =="
nice -n 10 "${KYOGRE}" as --abi sysv_x64 -I "${ROOT}" \
    --map "${SCRATCH}/basic.map" --defogger "${SCRATCH}/basic.defogger" \
    "${ROOT}/tests/defogger/fixtures/cpu/basic.asm" -o "${SCRATCH}/basic"
chmod +x "${SCRATCH}/basic"

cat > "${SCRATCH}/check_ok.ks" <<'EOF'
# Kscript live target regression check
assert { reg.rdi 10 = } "rdi should be 10"
assert { reg.rbx 0x1122334455667788 = } "rbx magic"
assert { mem64(sym("g_buf")) 0x1122334455667788 = } "g_buf memory"
assert { mem64(0x1000) known? not } "unmapped mem is unknown"
EOF

OUT_KS="$("${DEFOGGER}" -m "${SCRATCH}/basic.map" \
    -ex "run ${SCRATCH}/basic" \
    -ex "break add_ten" \
    -ex "cond 1 reg.rdi 10 =" \
    -ex "c" \
    -ex "regs rdi" \
    -ex "eval reg.rbx" \
    -ex "eval mem64(sym(\"g_buf\"))" \
    -ex "eval mem64(0x1000)" \
    -ex "source ${SCRATCH}/check_ok.ks" \
    -ex "info break" \
    -ex "c")"
assert_contains "${OUT_KS}" "condition set on breakpoint 1 (kscript, native jit)" "native JIT predicate installed"
assert_contains "${OUT_KS}" "rdi=0x000000000000000a" "Kscript cond skipped rdi=0 and stopped at rdi=10"
assert_contains "${OUT_KS}" "0x1122334455667788" "eval reg.rbx and mem64(sym)"
assert_contains "${OUT_KS}" "<unavailable>" "unreadable memory evaluates to unknown"
assert_contains "${OUT_KS}" "kscript ok (assertions passed: 4)" "source .ks passed 4 assertions"
assert_contains "${OUT_KS}" "hits=1" "skipped first iteration"
assert_contains "${OUT_KS}" "exited with code 42" "basic exited 42"

# Failing assert must return exit code 1; unknown assert must return exit code 2 (inconclusive)
set +e
"${DEFOGGER}" -ex "assert 1 2 =" >/dev/null
RC_FAIL=$?
"${DEFOGGER}" -ex "assert unknown" >/dev/null
RC_UNK=$?
cat > "${SCRATCH}/fail.ks" <<'EOF'
assert { 1 2 = } "intentional fail"
EOF
"${DEFOGGER}" -x "${SCRATCH}/fail.ks" >/dev/null
RC_KS_FAIL=$?
set -e
[[ "${RC_FAIL}" -eq 1 ]] || fail "expected exit 1 on assert fail, got ${RC_FAIL}"
[[ "${RC_UNK}" -eq 2 ]] || fail "expected exit 2 on assert unknown (inconclusive), got ${RC_UNK}"
[[ "${RC_KS_FAIL}" -eq 1 ]] || fail "expected exit 1 on -x fail.ks, got ${RC_KS_FAIL}"
echo "PASS: Kscript cond (native JIT), eval, assert, source/-x .ks exit status (fail=1, unknown=2)"

echo "== 5. Headless QEMU target remote (RSP): x86-64 & AArch64 uniform command parity =="
nice -n 10 "${KYOGRE}" as --arch x86 --abi sysv_x64 -I "${ROOT}" --map "${SCRATCH}/user_x64.map" \
    "${ROOT}/tests/defogger/fixtures/bare/user_x64.asm" -o "${SCRATCH}/user_x64"
nice -n 10 "${KYOGRE}" as --arch aarch64 -I "${ROOT}" --map "${SCRATCH}/user_a64.map" \
    "${ROOT}/tests/defogger/fixtures/bare/user_a64.asm" -o "${SCRATCH}/user_a64"
chmod +x "${SCRATCH}/user_x64" "${SCRATCH}/user_a64"

X64_USER_BP="$(sym_addr "${SCRATCH}/user_x64.map" "user_x64.bp_here")"
A64_USER_BP="$(sym_addr "${SCRATCH}/user_a64.map" "user_a64.bp_here")"

# Allocate collision-free loopback ports below Linux ephemeral range
read -r PORT_X64 PORT_A64 <<< "$(kdb_alloc_ports 2)"

nice -n 10 timeout 20 qemu-x86_64 -g "${PORT_X64}" "${SCRATCH}/user_x64" </dev/null >/dev/null 2>&1 &
QPID_RX=$!
QEMU_PIDS+=("${QPID_RX}")
kdb_wait_for_listen "${PORT_X64}" "${QPID_RX}"

cat > "${SCRATCH}/rsp_x64.kdb" <<EOF
target remote 127.0.0.1:${PORT_X64}
caps
regs
where
disas ${X64_USER_BP} 3
break ${X64_USER_BP}
c
si
x/4b ${X64_USER_BP}
maps
delete 1
detach
EOF
OUT_RSP_X64="$(nice -n 10 timeout 15 "${DEFOGGER}" -x "${SCRATCH}/rsp_x64.kdb")"
kill -TERM "${QPID_RX}" 2>/dev/null || true
wait "${QPID_RX}" 2>/dev/null || true

assert_contains "${OUT_RSP_X64}" "target: rsp-remote (arch=x86-64" "RSP x86-64 connected"
assert_contains "${OUT_RSP_X64}" "rip=0x" "RSP x86-64 regs"
assert_contains "${OUT_RSP_X64}" "breakpoint 1 at ${X64_USER_BP}" "RSP x86-64 sw break set"
assert_contains "${OUT_RSP_X64}" "hit breakpoint 1 at ${X64_USER_BP}" "RSP x86-64 sw break hit"
assert_contains "${OUT_RSP_X64}" "stepped to " "RSP x86-64 si"
assert_contains "${OUT_RSP_X64}" "error: target lacks required capability" "maps capability-gated on RSP"
assert_contains "${OUT_RSP_X64}" "deleted breakpoint 1" "RSP x86-64 delete"
assert_contains "${OUT_RSP_X64}" "detached" "RSP x86-64 detach"

nice -n 10 timeout 20 qemu-aarch64 -g "${PORT_A64}" "${SCRATCH}/user_a64" </dev/null >/dev/null 2>&1 &
QPID_RA=$!
QEMU_PIDS+=("${QPID_RA}")
kdb_wait_for_listen "${PORT_A64}" "${QPID_RA}"

cat > "${SCRATCH}/rsp_a64.kdb" <<EOF
target remote 127.0.0.1:${PORT_A64}
caps
regs
where
disas ${A64_USER_BP} 3
break ${A64_USER_BP}
c
si
x/4b ${A64_USER_BP}
maps
delete 1
detach
EOF
OUT_RSP_A64="$(nice -n 10 timeout 15 "${DEFOGGER}" -x "${SCRATCH}/rsp_a64.kdb")"
kill -TERM "${QPID_RA}" 2>/dev/null || true
wait "${QPID_RA}" 2>/dev/null || true

assert_contains "${OUT_RSP_A64}" "target: rsp-remote (arch=aarch64" "RSP AArch64 connected"
assert_contains "${OUT_RSP_A64}" "pc=0x" "RSP AArch64 regs"
assert_contains "${OUT_RSP_A64}" "breakpoint 1 at ${A64_USER_BP}" "RSP AArch64 sw break set"
assert_contains "${OUT_RSP_A64}" "hit breakpoint 1 at ${A64_USER_BP}" "RSP AArch64 sw break hit"
assert_contains "${OUT_RSP_A64}" "stepped to " "RSP AArch64 si"
assert_contains "${OUT_RSP_A64}" "error: target lacks required capability" "maps capability-gated on RSP AArch64"
assert_contains "${OUT_RSP_A64}" "deleted breakpoint 1" "RSP AArch64 delete"
assert_contains "${OUT_RSP_A64}" "detached" "RSP AArch64 detach"
echo "PASS: headless QEMU target remote (RSP) x86-64 & AArch64 uniform parity"

echo "== 6. Headless QEMU target kdp: x86-64 & AArch64 uniform command parity =="
X64_IMG="${SCRATCH}/x64_stub.img"
X64_MAP="${SCRATCH}/x64_stub.map"
nice -n 10 "${KYOGRE}" as --arch x86 -I "${ROOT}" \
    "${ROOT}/tests/defogger/fixtures/bare/stubs/x64_image.asm" -o "${X64_IMG}" --map "${X64_MAP}"

A64_IMG="${SCRATCH}/a64_stub.bin"
A64_MAP="${SCRATCH}/a64_stub.map"
nice -n 10 "${KYOGRE}" as --arch aarch64 -I "${ROOT}" \
    "${ROOT}/tests/defogger/fixtures/bare/stubs/a64_image.asm" -o "${A64_IMG}" --map "${A64_MAP}"

KDP_X64_SW="$(sym_addr "${X64_MAP}" "x64_image.payload_sw_bp")"
KDP_X64_HW="$(sym_addr "${X64_MAP}" "x64_image.payload_hw_bp")"
KDP_A64_SW="$(sym_addr "${A64_MAP}" "a64_image.payload_sw_bp")"
KDP_A64_HW="$(sym_addr "${A64_MAP}" "a64_image.payload_hw_bp")"

KDP_X64_SOCK="${SCRATCH}/kdp_x64.sock"
nice -n 10 timeout 20 qemu-system-x86_64 \
    -machine pc -accel tcg -cpu qemu64 -m 64M -smp 1 \
    -display none -net none -nodefaults \
    -drive "file=${X64_IMG},format=raw,if=ide" \
    -chardev "socket,id=ser0,path=${KDP_X64_SOCK},server=on,wait=on" \
    -serial chardev:ser0 \
    </dev/null >/dev/null 2>&1 &
QPID_KX=$!
QEMU_PIDS+=("${QPID_KX}")
wait_for_sock "${KDP_X64_SOCK}"

cat > "${SCRATCH}/kdp_x64.kdb" <<EOF
target kdp unix:${KDP_X64_SOCK}
caps
regs
where
disas ${KDP_X64_SW} 3
break ${KDP_X64_SW}
c
si
hbreak ${KDP_X64_HW}
c
x/4b ${KDP_X64_SW}
eval pc
delete 1
delete 2
detach
EOF
OUT_KDP_X64="$(nice -n 10 timeout 15 "${DEFOGGER}" -x "${SCRATCH}/kdp_x64.kdb")"
kill -TERM "${QPID_KX}" 2>/dev/null || true
wait "${QPID_KX}" 2>/dev/null || true

assert_contains "${OUT_KDP_X64}" "target: kdp-x86_64 (arch=x86-64" "KDP x86-64 connected"
assert_contains "${OUT_KDP_X64}" "rip=0x" "KDP x86-64 regs"
assert_contains "${OUT_KDP_X64}" "breakpoint 1 at ${KDP_X64_SW}" "KDP x86-64 sw break set"
assert_contains "${OUT_KDP_X64}" "hit breakpoint 1 at ${KDP_X64_SW}" "KDP x86-64 sw break hit"
assert_contains "${OUT_KDP_X64}" "stepped to " "KDP x86-64 si"
assert_contains "${OUT_KDP_X64}" "hbreak 2 at ${KDP_X64_HW}" "KDP x86-64 hw break set"
assert_contains "${OUT_KDP_X64}" "hit hbreak 2 at ${KDP_X64_HW}" "KDP x86-64 hw break hit"
assert_contains "${OUT_KDP_X64}" "detached" "KDP x86-64 detach"

KDP_A64_SOCK="${SCRATCH}/kdp_a64.sock"
nice -n 10 timeout 20 qemu-system-aarch64 \
    -machine virt -accel tcg -cpu cortex-a76 -m 64M -smp 1 \
    -display none -net none -nodefaults \
    -kernel "${A64_IMG}" \
    -chardev "socket,id=ser0,path=${KDP_A64_SOCK},server=on,wait=on" \
    -serial chardev:ser0 \
    </dev/null >/dev/null 2>&1 &
QPID_KA=$!
QEMU_PIDS+=("${QPID_KA}")
wait_for_sock "${KDP_A64_SOCK}"

cat > "${SCRATCH}/kdp_a64.kdb" <<EOF
target kdp unix:${KDP_A64_SOCK}
caps
regs
where
disas ${KDP_A64_SW} 3
break ${KDP_A64_SW}
c
si
hbreak ${KDP_A64_HW}
c
x/4b ${KDP_A64_SW}
eval pc
delete 1
delete 2
detach
EOF
OUT_KDP_A64="$(nice -n 10 timeout 15 "${DEFOGGER}" -x "${SCRATCH}/kdp_a64.kdb")"
kill -TERM "${QPID_KA}" 2>/dev/null || true
wait "${QPID_KA}" 2>/dev/null || true

assert_contains "${OUT_KDP_A64}" "target: kdp-aarch64 (arch=aarch64" "KDP AArch64 connected"
assert_contains "${OUT_KDP_A64}" "pc=0x" "KDP AArch64 regs"
assert_contains "${OUT_KDP_A64}" "breakpoint 1 at ${KDP_A64_SW}" "KDP AArch64 sw break set"
assert_contains "${OUT_KDP_A64}" "hit breakpoint 1 at ${KDP_A64_SW}" "KDP AArch64 sw break hit"
assert_contains "${OUT_KDP_A64}" "stepped to " "KDP AArch64 si"
assert_contains "${OUT_KDP_A64}" "hbreak 2 at ${KDP_A64_HW}" "KDP AArch64 hw break set"
assert_contains "${OUT_KDP_A64}" "hit hbreak 2 at ${KDP_A64_HW}" "KDP AArch64 hw break hit"
assert_contains "${OUT_KDP_A64}" "detached" "KDP AArch64 detach"
echo "PASS: headless QEMU target kdp x86-64 & AArch64 uniform parity"

echo "ALL WAVE 3 INTEGRATE TESTS PASSED!"
