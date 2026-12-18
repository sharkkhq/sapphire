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
TMP="$(mktemp -d "$TMP_BASE/hydro_tier1.XXXXXX")"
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

echo "=== 1. Build hydro_a64 & hydro_x64 and Compile tier1_regalloc.hydro (Byte-Identical Check) ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

run_a64 "$HYDRO_A64" compile "$FIX/tier1_regalloc.hydro" -o "$TMP/tier1_a64.asm"
run_x64 "$HYDRO_X64" compile "$FIX/tier1_regalloc.hydro" -o "$TMP/tier1_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/tier1_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/tier1_x64.asm")
echo "  PASS: hydro_a64 ($A64_MODE) and hydro_x64 ($X64_MODE) emitted byte-identical tier1_regalloc.asm"

echo "=== 2. Verify Tier-1 Register Promotion & Zero Stack-Local Traffic in Hot Loops ==="
# Extract hot_loop_sum body (M3B: 4 local/param slots -> volatile abi.arg0..arg3, 100% frameless!)
awk '/^hot_loop_sum:/,/^    end$/' "$TMP/tier1_a64.asm" > "$TMP/hot_loop_sum.asm"
if grep -q 'frame ' "$TMP/hot_loop_sum.asm"; then
    echo "  FAIL: hot_loop_sum unexpectedly emitted a frame!"
    cat "$TMP/hot_loop_sum.asm"
    exit 1
fi
grep -q 'let r_s5 @ abi\.arg0, r_s6 @ abi\.arg1, r_s7 @ abi\.arg2, r_s8 @ abi\.arg3' "$TMP/hot_loop_sum.asm"
for r in r_s5 r_s6 r_s7 r_s8; do
    grep -q "$r" "$TMP/hot_loop_sum.asm"
done
if grep -q 'mem64\[stack + frame\.l' "$TMP/hot_loop_sum.asm"; then
    echo "  FAIL: hot_loop_sum still contains mem64[stack + frame.l stack traffic!"
    cat "$TMP/hot_loop_sum.asm"
    exit 1
fi
echo "  PASS: hot_loop_sum promoted all 4 locals to volatile abi.arg0..arg3, frameless with 0 frame.l loads/stores"

# Extract nested_loop_sum body (M3B: 5 local/param slots -> volatile abi.arg* + 1 callee-saved abi.s0)
awk '/^nested_loop_sum:/,/^    end$/' "$TMP/tier1_a64.asm" > "$TMP/nested_loop_sum.asm"
grep -q 'frame save abi\.s0, align 16' "$TMP/nested_loop_sum.asm"
if grep -q 'mem64\[stack + frame\.l' "$TMP/nested_loop_sum.asm"; then
    echo "  FAIL: nested_loop_sum still contains mem64[stack + frame.l stack traffic!"
    cat "$TMP/nested_loop_sum.asm"
    exit 1
fi
grep -q 'abi\.arg' "$TMP/nested_loop_sum.asm"
echo "  PASS: nested_loop_sum promoted 5 locals using volatile abi.arg* + only 1 callee-saved abi.s0 with 0 frame.l loads/stores"

# Extract frameless_magic body
awk '/^frameless_magic:/,/^    end$/' "$TMP/tier1_a64.asm" > "$TMP/frameless_magic.asm"
if grep -q 'frame ' "$TMP/frameless_magic.asm"; then
    echo "  FAIL: frameless_magic unexpectedly emitted a frame!"
    cat "$TMP/frameless_magic.asm"
    exit 1
fi
echo "  PASS: frameless_magic stayed frameless (no frame prologue/epilogue)"

# Verify abi.s5 is never used (reserved for pin registers)
if grep -q 'abi\.s5' "$TMP/tier1_a64.asm"; then
    echo "  FAIL: emitted .asm unexpectedly used abi.s5!"
    exit 1
fi
echo "  PASS: abi.s5 never touched (pin-register safe)"

echo "=== 3. Strict Contract Proofs & Dual-Arch W^X ELF64 Execution ==="
cp "$TMP/tier1_a64.asm" "$TMP/prog.asm"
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
    word ehdr_end - ehdr
    word phdr_end - phdr
    word 1
    word 0
    word 0
    word 0
ehdr_end:

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword 0x400000
    qword 0x400000
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
phdr_end:

import "prog.asm" as prog

emit prog.text

align 4
_start:
    do
        let code @ abi.arg0, r0 @ abi.ret0
        invoke prog.tier1_main
        code := r0
        if_arch aarch64
            mov x8, lsys.SYS_EXIT
            svc 0
        elseif_arch x86
            mov eax, lsys.SYS_EXIT
            syscall
        end
    end

align 4
file_end:
EOF

CHECK_OUT="$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm")"
printf '%s\n' "$CHECK_OUT"
# Verify frameless_magic proved stack peak=0, net=0
printf '%s\n' "$CHECK_OUT" | grep -q 'prog\.frameless_magic.*stack peak=0, net=0'
echo "  PASS: tier1_regalloc.asm strict contracts proven on sysv_x64 and aapcs64 (callee-saved abi.s* preservation + frameless stack peak=0)"

BIN_A64="$TMP/tier1_a64"
BIN_X64="$TMP/tier1_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$BIN_A64"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$BIN_X64"
chmod +x "$BIN_A64" "$BIN_X64"

set +e
run_a64 "$BIN_A64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 42 ]; then
    echo "  FAIL: tier1_a64 ($A64_MODE) exited with $rc_a64 (expected 42)"
    exit 1
fi
echo "  PASS: tier1_a64 ($A64_MODE) exited with 42"

set +e
run_x64 "$BIN_X64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 42 ]; then
    echo "  FAIL: tier1_x64 ($X64_MODE) exited with $rc_x64 (expected 42)"
    exit 1
fi
echo "  PASS: tier1_x64 ($X64_MODE) exited with 42"

echo "=== ALL HYDRO TIER-1 REGALLOC TESTS PASSED ==="
