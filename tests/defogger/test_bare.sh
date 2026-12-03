#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-${ROOT}/kyogre}"

SCRATCH="${ROOT}/.defogger-bare-test-$$"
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
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/defogger/target/kdp/codec.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/defogger/target/kdp/codec.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/defogger/target/kdp/transport_unix.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/defogger/target/kdp/client.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/board/com1.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/board/pl011.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/common/kdp_server.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/common/kdp_server.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/common/ksp1.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/common/ksp1.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/x86_64/stub.asm"
nice -n 10 "${KYOGRE}" advise --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/x86_64/stub16.asm"
nice -n 10 "${KYOGRE}" advise --abi aapcs64  --contracts -I "${ROOT}" "${ROOT}/tools/defogger/stub/aarch64/stub.asm"
nice -n 10 "${KYOGRE}" advise --strict --arch aarch64 --abi aapcs64 --contracts -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/a64_w4_sve_image.asm" >/dev/null
nice -n 10 "${KYOGRE}" advise --strict --arch x86 --contracts -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/x16_w4_hw_image.asm" >/dev/null
nice -n 10 "${KYOGRE}" advise --strict --abi sysv_x64 --contracts -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/x64_avx512_layout_test.asm" >/dev/null
echo "PASS: all KDP & stub modules passed advise --contracts with 0 findings"

echo "=== 2. Build kdpcli & run KDP v1 codec unit tests ==="
KDPCLI="${SCRATCH}/kdpcli"
nice -n 10 "${KYOGRE}" as --abi sysv_x64 -I "${ROOT}" "${ROOT}/tools/defogger/target/kdp/kdpcli.asm" -o "${KDPCLI}"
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
nice -n 10 "${KYOGRE}" as --arch x86 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/x64_image.asm" -o "${X64_IMG}" --map "${X64_MAP}"

A64_IMG="${SCRATCH}/a64_stub.bin"
A64_MAP="${SCRATCH}/a64_stub.map"
nice -n 10 "${KYOGRE}" as --arch aarch64 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/a64_image.asm" -o "${A64_IMG}" --map "${A64_MAP}"

X64_STUB_START="$(sym_addr "${X64_MAP}" "x64_image.stub_code_start")"
X64_STUB_END="$(sym_addr "${X64_MAP}" "x64_image.stub_code_end")"
X64_STUB_BYTES=$(( X64_STUB_END - X64_STUB_START ))

A64_STUB_START="$(sym_addr "${A64_MAP}" "a64_image.stub_code_start")"
A64_STUB_END="$(sym_addr "${A64_MAP}" "a64_image.stub_code_end")"
A64_STUB_BYTES=$(( A64_STUB_END - A64_STUB_START ))

echo "x86-64 stub text+rodata:  ${X64_STUB_BYTES} bytes (budget <= 32768), fixed RAM: 24576B + 4*4096B per-core (+ 4096B IDT + 16384B PT)"
echo "AArch64 stub text+rodata: ${A64_STUB_BYTES} bytes (budget <= 32768), fixed RAM: 24576B + 4*4096B per-core (+ 8192B MMU tables)"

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
    -chardev "socket,id=ser0,path=${X64_SOCK},server=on,wait=on" \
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
    -chardev "socket,id=ser0,path=${A64_SOCK},server=on,wait=on" \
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
    -chardev "socket,id=ser0,path=${A64_EL2_SOCK},server=on,wait=on" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
A64_EL2_PID=$!
QEMU_PIDS+=("${A64_EL2_PID}")

timeout 15 "${KDPCLI}" selftest "${A64_EL2_SOCK}" "${A64_SW_BP}" "${A64_HW_BP}" "${A64_WP}" "${A64_UNMAPPED}" "${A64_DONE}"

kill -TERM "${A64_EL2_PID}" 2>/dev/null || true
wait "${A64_EL2_PID}" 2>/dev/null || true
echo "PASS: AArch64 bare-metal stub (EL2->EL1 drop) verified under headless QEMU TCG"

echo "=== 7. Wave 3 x86-64 QEMU TCG test (-cpu max -smp 2: SMP + AVX-512 + KSP1 + IRQ4 HALT) ==="
X64_W3_IMG="${SCRATCH}/x64_w3.img"
X64_W3_MAP="${SCRATCH}/x64_w3.map"
X64_W3_SOCK="${SCRATCH}/x64_w3.sock"
nice -n 10 "${KYOGRE}" as --arch x86 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/x64_w3_image.asm" -o "${X64_W3_IMG}" --map "${X64_W3_MAP}"
X64_AVX_BP="$(sym_addr "${X64_W3_MAP}" "x64_w3_image.bsp_avx_bp")"
X64_AVX_DONE="$(sym_addr "${X64_W3_MAP}" "x64_w3_image.bsp_avx_done")"
X64_COND_BP="$(sym_addr "${X64_W3_MAP}" "x64_w3_image.bsp_cond_bp")"
X64_AP_ENTRY="$(sym_addr "${X64_W3_MAP}" "x64_w3_image.ap_payload")"

nice -n 10 timeout 25 qemu-system-x86_64 \
    -machine pc -accel tcg -cpu max -m 64M -smp 2 \
    -display none -net none -nodefaults \
    -drive "file=${X64_W3_IMG},format=raw,if=ide" \
    -chardev "socket,id=ser0,path=${X64_W3_SOCK},server=on,wait=on" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
X64_W3_PID=$!
QEMU_PIDS+=("${X64_W3_PID}")

timeout 20 "${KDPCLI}" w3-x64 "${X64_W3_SOCK}" "${X64_AVX_BP}" "${X64_AVX_DONE}" "${X64_COND_BP}" "${X64_AP_ENTRY}"

kill -TERM "${X64_W3_PID}" 2>/dev/null || true
wait "${X64_W3_PID}" 2>/dev/null || true
echo "PASS: x86-64 Wave 3 (SMP + AVX-512 + KSP1 + IRQ4 HALT) verified under headless QEMU TCG"

echo "=== 8. Wave 3 AArch64 QEMU TCG test (virt GICv3 -cpu max -smp 2: SMP + Q15/SVE + 6 HW BPs + KSP1 + SPI33 HALT) ==="
A64_W3_IMG="${SCRATCH}/a64_w3.bin"
A64_W3_MAP="${SCRATCH}/a64_w3.map"
A64_W3_SOCK="${SCRATCH}/a64_w3.sock"
nice -n 10 "${KYOGRE}" as --arch aarch64 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/a64_w3_image.asm" -o "${A64_W3_IMG}" --map "${A64_W3_MAP}"
A64_FP_BP="$(sym_addr "${A64_W3_MAP}" "a64_w3_image.bsp_fp_bp")"
A64_FP_DONE="$(sym_addr "${A64_W3_MAP}" "a64_w3_image.bsp_fp_done")"
A64_HWBP6="$(sym_addr "${A64_W3_MAP}" "a64_w3_image.bsp_hwbp6_target")"
A64_COND_BP="$(sym_addr "${A64_W3_MAP}" "a64_w3_image.bsp_cond_bp")"
A64_AP_ENTRY="$(sym_addr "${A64_W3_MAP}" "a64_w3_image.ap_payload")"

nice -n 10 timeout 25 qemu-system-aarch64 \
    -M virt,gic-version=3 -accel tcg -cpu max,sve-max-vq=1 -m 128M -smp 2 \
    -display none -net none -nodefaults \
    -kernel "${A64_W3_IMG}" \
    -chardev "socket,id=ser0,path=${A64_W3_SOCK},server=on,wait=on" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
A64_W3_PID=$!
QEMU_PIDS+=("${A64_W3_PID}")

timeout 20 "${KDPCLI}" w3-a64 "${A64_W3_SOCK}" "${A64_FP_BP}" "${A64_FP_DONE}" "${A64_HWBP6}" "${A64_COND_BP}" "${A64_AP_ENTRY}"

kill -TERM "${A64_W3_PID}" 2>/dev/null || true
wait "${A64_W3_PID}" 2>/dev/null || true
echo "PASS: AArch64 Wave 3 (SMP + Q15/SVE + 6 HW BPs + KSP1 + SPI33 HALT) verified under headless QEMU TCG"

echo "=== 9. Wave 3 x86 16-bit Real Mode QEMU TCG test (IVT + seg:off CS=0x1000) ==="
X16_IMG="${SCRATCH}/x16.img"
X16_MAP="${SCRATCH}/x16.map"
X16_SOCK="${SCRATCH}/x16.sock"
nice -n 10 "${KYOGRE}" as --arch x86 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/x16_image.asm" -o "${X16_IMG}" --map "${X16_MAP}"
X16_STUB_START="$(sym_addr "${X16_MAP}" "x16_image.stub_code_start")"
X16_STUB_END="$(sym_addr "${X16_MAP}" "x16_image.stub_code_end")"
echo "x86-16 stub text+rodata:  $(( X16_STUB_END - X16_STUB_START )) bytes (budget <= 32768)"

nice -n 10 timeout 20 qemu-system-x86_64 \
    -machine pc -accel tcg -cpu qemu64 -m 64M -smp 1 \
    -display none -net none -nodefaults \
    -drive "file=${X16_IMG},format=raw,if=ide" \
    -chardev "socket,id=ser0,path=${X16_SOCK},server=on,wait=on" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
X16_PID=$!
QEMU_PIDS+=("${X16_PID}")

timeout 15 "${KDPCLI}" w3-x16 "${X16_SOCK}" 0x10006 0x1000B

kill -TERM "${X16_PID}" 2>/dev/null || true
wait "${X16_PID}" 2>/dev/null || true
echo "PASS: x86 16-bit real mode stub verified under headless QEMU TCG"

echo "=== 10. Wave 3 x86 32-bit Protected Mode QEMU TCG test (CS=0x08, ptr_bytes=4) ==="
X32_IMG="${SCRATCH}/x32.img"
X32_MAP="${SCRATCH}/x32.map"
X32_SOCK="${SCRATCH}/x32.sock"
nice -n 10 "${KYOGRE}" as --arch x86 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/x32_image.asm" -o "${X32_IMG}" --map "${X32_MAP}"
X32_BP="$(sym_addr "${X32_MAP}" "x32_image.pm32_bp")"
X32_DONE="$(sym_addr "${X32_MAP}" "x32_image.pm32_done")"

nice -n 10 timeout 20 qemu-system-x86_64 \
    -machine pc -accel tcg -cpu qemu64 -m 64M -smp 1 \
    -display none -net none -nodefaults \
    -drive "file=${X32_IMG},format=raw,if=ide" \
    -chardev "socket,id=ser0,path=${X32_SOCK},server=on,wait=on" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
X32_PID=$!
QEMU_PIDS+=("${X32_PID}")

timeout 15 "${KDPCLI}" w3-x32 "${X32_SOCK}" "${X32_BP}" "${X32_DONE}"

kill -TERM "${X32_PID}" 2>/dev/null || true
wait "${X32_PID}" 2>/dev/null || true
echo "PASS: x86 32-bit protected mode stub verified under headless QEMU TCG"

echo "=== 11. Wave 4 AArch64 full SVE + SME + SME2 + KDP chunked bulk transfer (VL = 128, 256, 512, 2048 bits) ==="
A64_W4_IMG="${SCRATCH}/a64_w4_sve.bin"
A64_W4_MAP="${SCRATCH}/a64_w4_sve.map"
nice -n 10 "${KYOGRE}" as --arch aarch64 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/a64_w4_sve_image.asm" -o "${A64_W4_IMG}" --map "${A64_W4_MAP}"

for VL_CFG in "128:1:1" "256:2:1" "512:4:1" "2048:16:1"; do
    IFS=':' read -r VL_BITS VQ EXPECT_SME <<< "${VL_CFG}"
    A64_W4_SOCK="${SCRATCH}/a64_w4_${VL_BITS}.sock"
    nice -n 10 timeout 40 qemu-system-aarch64 \
        -M virt -accel tcg -cpu "max,sve-max-vq=${VQ},sme=on" -m 128M -smp 1 \
        -display none -net none -nodefaults \
        -kernel "${A64_W4_IMG}" \
        -chardev "socket,id=ser0,path=${A64_W4_SOCK},server=on,wait=on" \
        -serial chardev:ser0 \
        >/dev/null 2>&1 &
    A64_W4_PID=$!
    QEMU_PIDS+=("${A64_W4_PID}")

    timeout 35 python3 "${ROOT}/tests/defogger/fixtures/bare/stubs/w4_verify.py" sve-sme "${A64_W4_SOCK}" "${VL_BITS}" "${EXPECT_SME}"

    kill -TERM "${A64_W4_PID}" 2>/dev/null || true
    wait "${A64_W4_PID}" 2>/dev/null || true
done
echo "PASS: AArch64 full SVE/SME/SME2 & KDP chunked bulk transfer verified at 128, 256, 512, and 2048 bits"

echo "=== 12. Wave 4 x86-16 Real Mode Hardware DR0-DR7 Breakpoints & Watchpoints ==="
X16_HW_IMG="${SCRATCH}/x16_w4_hw.img"
X16_HW_MAP="${SCRATCH}/x16_w4_hw.map"
X16_HW_SOCK="${SCRATCH}/x16_w4_hw.sock"
nice -n 10 "${KYOGRE}" as --arch x86 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/x16_w4_hw_image.asm" -o "${X16_HW_IMG}" --map "${X16_HW_MAP}"

nice -n 10 timeout 20 qemu-system-x86_64 \
    -machine pc -accel tcg -cpu qemu64 -m 64M -smp 1 \
    -display none -net none -nodefaults \
    -drive "file=${X16_HW_IMG},format=raw,if=ide" \
    -chardev "socket,id=ser0,path=${X16_HW_SOCK},server=on,wait=on" \
    -serial chardev:ser0 \
    >/dev/null 2>&1 &
X16_HW_PID=$!
QEMU_PIDS+=("${X16_HW_PID}")

timeout 15 python3 "${ROOT}/tests/defogger/fixtures/bare/stubs/w4_verify.py" x16-hw "${X16_HW_SOCK}"

kill -TERM "${X16_HW_PID}" 2>/dev/null || true
wait "${X16_HW_PID}" 2>/dev/null || true
echo "PASS: x86-16 real-mode DR0-DR7 HW breakpoints & watchpoints verified under headless QEMU TCG"

echo "=== 13. Wave 4 x86-64 AVX-512 Offline XSAVE Layout Verification (native Zen 4 CPUID 0xD, no KVM) ==="
AVX512_BIN="${SCRATCH}/x64_avx512_layout_test"
nice -n 10 "${KYOGRE}" as --abi sysv_x64 -I "${ROOT}" "${ROOT}/tests/defogger/fixtures/bare/stubs/x64_avx512_layout_test.asm" -o "${AVX512_BIN}"
chmod +x "${AVX512_BIN}"
"${AVX512_BIN}"

echo "=== ALL BARE-METAL KDP v1 TESTS PASSED ==="
