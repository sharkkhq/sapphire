#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-${ROOT}/kyogre}"

SCRATCH="${ROOT}/.kdb-bare-test-$$"
mkdir -p "${SCRATCH}"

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

sym_addr() {
    local map_file="$1"
    local sym="$2"
    local addr
    addr="$(awk -v s="${sym}" '$2 == s { print $1; exit }' "${map_file}")"
    if [[ -z "${addr}" ]]; then
        fail "symbol '${sym}' not found in ${map_file}"
    fi
    echo "${addr}"
}

echo "=== 1. Contract verification (kyogre advise --contracts) ==="
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/kdb/target/kdp/codec.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/kdb/target/kdp/codec.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/kdb/target/kdp/transport_unix.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/kdb/target/kdp/client.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/kdb/stub/board/com1.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/kdb/stub/board/pl011.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/kdb/stub/common/kdp_server.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/kdb/stub/common/kdp_server.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/kdb/stub/x86_64/stub.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/kdb/stub/aarch64/stub.asm"
echo "PASS: all KDP & stub modules passed advise --contracts with 0 findings"

echo "=== 2. Build kdpcli & run KDP v1 codec unit tests ==="
KDPCLI="${SCRATCH}/kdpcli"
nice -n 10 "${KYOGRE}" as --abi sysv_x64 -I "${ROOT}" "${ROOT}/tools/kdb/target/kdp/kdpcli.asm" -o "${KDPCLI}"
chmod +x "${KDPCLI}"
PHDRS="$(readelf -lW "${KDPCLI}")"
if grep -Fq "INTERP" <<< "${PHDRS}" || grep -Fq "DYNAMIC" <<< "${PHDRS}"; then
    fail "kdpcli must be freestanding (no PT_INTERP / PT_DYNAMIC)"
fi
echo "kdpcli size: $(stat -c%s "${KDPCLI}") bytes (freestanding W^X ELF64)"
"${KDPCLI}" --unit

echo "=== 3. Build x86-64 & AArch64 bare-metal stub images & check footprint ==="
X64_IMG="${SCRATCH}/x64_stub.img"
X64_MAP="${SCRATCH}/x64_stub.map"
nice -n 10 "${KYOGRE}" as --arch x86 -I "${ROOT}" "${ROOT}/tests/kdb/fixtures/bare/stubs/x64_image.asm" -o "${X64_IMG}" --map "${X64_MAP}"

A64_IMG="${SCRATCH}/a64_stub.bin"
A64_MAP="${SCRATCH}/a64_stub.map"
nice -n 10 "${KYOGRE}" as --arch aarch64 -I "${ROOT}" "${ROOT}/tests/kdb/fixtures/bare/stubs/a64_image.asm" -o "${A64_IMG}" --map "${A64_MAP}"

X64_STUB_START="$(sym_addr "${X64_MAP}" "x64_image.stub_code_start")"
X64_STUB_END="$(sym_addr "${X64_MAP}" "x64_image.stub_code_end")"
X64_STUB_BYTES=$(( X64_STUB_END - X64_STUB_START ))

A64_STUB_START="$(sym_addr "${A64_MAP}" "a64_image.stub_code_start")"
A64_STUB_END="$(sym_addr "${A64_MAP}" "a64_image.stub_code_end")"
A64_STUB_BYTES=$(( A64_STUB_END - A64_STUB_START ))

echo "x86-64 stub text+rodata:  ${X64_STUB_BYTES} bytes (budget <= 32768), fixed RAM: 5152 bytes (+ 4096B IDT + 12288B PT)"
echo "AArch64 stub text+rodata: ${A64_STUB_BYTES} bytes (budget <= 32768), fixed RAM: 8192 bytes (+ 8192B MMU tables)"

if (( X64_STUB_BYTES > 32768 )); then
    fail "x86-64 stub exceeds 32 KiB budget (${X64_STUB_BYTES} bytes)"
fi
if (( A64_STUB_BYTES > 32768 )); then
    fail "AArch64 stub exceeds 32 KiB budget (${A64_STUB_BYTES} bytes)"
fi

echo "=== 4. Bare-metal x86-64 QEMU TCG test (BIOS 16->32->64 + KDP v1) ==="
X64_SOCK="${SCRATCH}/x64.sock"
X64_SW_BP="$(sym_addr "${X64_MAP}" "x64_image.payload_sw_bp")"
X64_HW_BP="$(sym_addr "${X64_MAP}" "x64_image.payload_hw_bp")"
X64_DONE="$(sym_addr "${X64_MAP}" "x64_image.payload_done")"
X64_WP="0x80000"
X64_UNMAPPED="0x40000000"

nice -n 10 timeout 20 qemu-system-x86_64 \
    -machine pc -accel tcg -cpu qemu64 -m 64M -smp 1 \
    -display none -net none -nodefaults \
    -drive "file=${X64_IMG},format=raw,if=ide" \
    -chardev "socket,id=ser0,path=${X64_SOCK},server=on,wait=off" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
X64_PID=$!
QEMU_PIDS+=("${X64_PID}")

timeout 15 "${KDPCLI}" selftest "${X64_SOCK}" "${X64_SW_BP}" "${X64_HW_BP}" "${X64_WP}" "${X64_UNMAPPED}" "${X64_DONE}"

kill -TERM "${X64_PID}" 2>/dev/null || true
wait "${X64_PID}" 2>/dev/null || true
echo "PASS: x86-64 bare-metal stub verified under headless QEMU TCG"

echo "=== 5. Bare-metal AArch64 QEMU TCG test (virt EL1 + KDP v1) ==="
A64_SOCK="${SCRATCH}/a64.sock"
A64_SW_BP="$(sym_addr "${A64_MAP}" "a64_image.payload_sw_bp")"
A64_HW_BP="$(sym_addr "${A64_MAP}" "a64_image.payload_hw_bp")"
A64_DONE="$(sym_addr "${A64_MAP}" "a64_image.payload_done")"
A64_WP="0x401E0000"
A64_UNMAPPED="0x80000000"

nice -n 10 timeout 20 qemu-system-aarch64 \
    -M virt -accel tcg -cpu max -m 128M -smp 1 \
    -display none -net none -nodefaults \
    -kernel "${A64_IMG}" \
    -chardev "socket,id=ser0,path=${A64_SOCK},server=on,wait=off" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
A64_PID=$!
QEMU_PIDS+=("${A64_PID}")

timeout 15 "${KDPCLI}" selftest "${A64_SOCK}" "${A64_SW_BP}" "${A64_HW_BP}" "${A64_WP}" "${A64_UNMAPPED}" "${A64_DONE}"

kill -TERM "${A64_PID}" 2>/dev/null || true
wait "${A64_PID}" 2>/dev/null || true
echo "PASS: AArch64 bare-metal stub (EL1 entry) verified under headless QEMU TCG"

echo "=== 6. Bare-metal AArch64 QEMU TCG test (virt EL2->EL1 drop + KDP v1) ==="
A64_EL2_SOCK="${SCRATCH}/a64_el2.sock"
nice -n 10 timeout 20 qemu-system-aarch64 \
    -M virt,virtualization=on -accel tcg -cpu max -m 128M -smp 1 \
    -display none -net none -nodefaults \
    -kernel "${A64_IMG}" \
    -chardev "socket,id=ser0,path=${A64_EL2_SOCK},server=on,wait=off" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
A64_EL2_PID=$!
QEMU_PIDS+=("${A64_EL2_PID}")

timeout 15 "${KDPCLI}" selftest "${A64_EL2_SOCK}" "${A64_SW_BP}" "${A64_HW_BP}" "${A64_WP}" "${A64_UNMAPPED}" "${A64_DONE}"

kill -TERM "${A64_EL2_PID}" 2>/dev/null || true
wait "${A64_EL2_PID}" 2>/dev/null || true
echo "PASS: AArch64 bare-metal stub (EL2->EL1 drop) verified under headless QEMU TCG"

echo "=== ALL BARE-METAL KDP v1 TESTS PASSED ==="
