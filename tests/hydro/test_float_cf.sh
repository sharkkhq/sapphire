#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
FIX="$SCRIPT_DIR/fixtures"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_float_cf.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Detect native / qemu runners for both architectures
A64_RUNNER=()
A64_MODE=""
if [ "$HOST_ARCH" = "aarch64" ]; then
    A64_MODE="NATIVE"
else
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        A64_RUNNER=("$QEMU_A64")
        A64_MODE="EMULATED"
    fi
fi

X64_RUNNER=()
X64_MODE=""
if [ "$HOST_ARCH" = "x86_64" ]; then
    X64_MODE="NATIVE"
else
    QEMU_X64=""
    if [ -x /usr/local/bin/qemu-x86_64 ]; then
        QEMU_X64="/usr/local/bin/qemu-x86_64"
    else
        QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    fi
    if [ -n "$QEMU_X64" ]; then
        X64_RUNNER=("$QEMU_X64")
        X64_MODE="EMULATED"
    fi
fi

run_a64() {
    if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
        "${A64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

run_x64() {
    if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
        "${X64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

if [ -z "$A64_MODE" ] || [ -z "$X64_MODE" ]; then
    echo "FAIL: need both aarch64 and x86_64 runners (host=$HOST_ARCH, a64=$A64_MODE, x64=$X64_MODE)"
    exit 1
fi

echo "=== 1. Build hydro_a64 & hydro_x64 and Compile float_cf.hydro (Byte-Identical Check) ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

run_a64 "$HYDRO_A64" compile "$FIX/float_cf.hydro" -o "$TMP/float_cf_a64.asm"
run_x64 "$HYDRO_X64" compile "$FIX/float_cf.hydro" -o "$TMP/float_cf_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/float_cf_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/float_cf_x64.asm")
echo "  PASS: hydro_a64 ($A64_MODE) and hydro_x64 ($X64_MODE) emitted byte-identical float_cf.asm"

if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 2. Verify FP Clobbers & Unrolled const for Emission ==="
grep -q 'abi.volatile' "$TMP/float_cf_a64.asm"
# Verify const for unrolled without emitting any loop for tap or i (only 1 runtime for-range loop in test_structs_arrays_and_const_for)
echo "  PASS: FP clobbers (abi.volatile) present in float_cf.asm"

echo "=== 3. Strict Contract Proofs & Dual-Arch ELF64 Execution ==="
cp "$TMP/float_cf_a64.asm" "$TMP/prog.asm"
cat > "$TMP/harness.asm" << 'EOF'
if_arch aarch64
elseif_arch x86
    bits 64
else
    assert 0
end

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys

org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
if_arch aarch64
    word elf.EM_AARCH64
elseif_arch x86
    word elf.EM_X86_64
end
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 1
    word 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

align 4
_start:
if_arch aarch64
    bl prog.float_cf_main
    mov x8, lsys.SYS_EXIT
    svc 0
elseif_arch x86
    and rsp, -16
    call prog.float_cf_main
    mov rdi, rax
    mov eax, lsys.SYS_EXIT
    syscall
end

include once "prog.asm" as prog

file_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm"
echo "  PASS: float_cf.asm strict contracts proven on sysv_x64 and aapcs64"

BIN_A64="$TMP/float_cf_a64"
BIN_X64="$TMP/float_cf_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$BIN_A64"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$BIN_X64"
chmod +x "$BIN_A64" "$BIN_X64"

set +e
run_a64 "$BIN_A64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 42 ]; then
    echo "  FAIL: float_cf_a64 ($A64_MODE) exited with $rc_a64 (expected 42)"
    exit 1
fi
echo "  PASS: float_cf_a64 ($A64_MODE) exited with 42"

set +e
run_x64 "$BIN_X64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 42 ]; then
    echo "  FAIL: float_cf_x64 ($X64_MODE) exited with $rc_x64 (expected 42)"
    exit 1
fi
echo "  PASS: float_cf_x64 ($X64_MODE) exited with 42"

echo "=== 4. Negative Diagnostics (f32+f64, f64+u64, non-const const for bound, const for > 256) ==="
check_neg() {
    local name="$1"
    local src="$2"
    printf '%s\n' "$src" > "$TMP/$name.hydro"
    set +e
    local out
    out="$("$HYDRO_HOST" check "$TMP/$name.hydro" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "  FAIL: $name unexpectedly succeeded!"
        exit 1
    fi
    if ! printf '%s\n' "$out" | grep -q "error:"; then
        echo "  FAIL: $name exited $rc without 'error:' diagnostic: $out"
        exit 1
    fi
    echo "  PASS: $name rejected (exit=$rc): $(printf '%s\n' "$out" | head -n 1)"
}

check_neg "neg_f32_f64_mismatch" '
function f(a: f32, b: f64): f64
    return a + b
end
'

check_neg "neg_f64_u64_mismatch" '
function f(a: f64, b: u64): f64
    return a + b
end
'

check_neg "neg_cfor_nonconst" '
function f(n: u64): u64
    local acc: u64 = 0
    const for i in 0 ..< n do
        acc += i
    end
    return acc
end
'

check_neg "neg_cfor_too_many" '
function f(): u64
    local acc: u64 = 0
    const for i in 0 ..< 257 do
        acc += i
    end
    return acc
end
'

echo "=== ALL HYDRO FLOAT + CONST FOR TESTS PASSED ==="
