#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_shifts_clobbers.XXXXXX")"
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

echo "=== 1. Build hydro_a64 & hydro_x64 ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 2. Issue #56: Variable Shifts (8/16/32/64-bit, signed/unsigned, compound, mem lvalue, complex RHS) ==="
cat > "$TMP/shifts.hydro" << 'EOF'
const C_ZERO: u64 = 0
const C_FOUR: u64 = 4

region text
function calc_shift(a: u64, b: u64): u64
    return a + b
end

function extract_byte(pat: u64, sh: u64): u8
    return ((pat >> sh) & 255) as u8
end

function test_u64_shifts(): u64
    local pat: u64 = 0x1122334455667788
    local sh0: u64 = 0
    local sh1: u64 = 1
    local sh7: u64 = 7
    local sh8: u64 = 8
    local sh31: u64 = 31
    local sh32: u64 = 32
    local sh63: u64 = 63
    local sh64: u64 = 64

    // Issue #56 reproducer: ((pat >> sh) & 255) as u8
    if extract_byte(pat, sh0) ~= 0x88 then return 1 end
    if extract_byte(pat, sh8) ~= 0x77 then return 2 end
    if extract_byte(pat, 56) ~= 0x11 then return 3 end

    // u64 << and >> across 0, 1, 7, 31, 32, 63, 64 (masked to 0)
    if (pat >> sh0) ~= pat then return 4 end
    if (pat >> sh64) ~= pat then return 5 end
    if (pat << sh64) ~= pat then return 6 end
    if (1 << sh63) ~= 0x8000000000000000 then return 7 end
    if (0x8000000000000000 >> sh63) ~= 1 then return 8 end
    if (pat >> sh32) ~= 0x11223344 then return 9 end
    if (0x12345678 << sh32) ~= 0x1234567800000000 then return 10 end
    if (1 << sh31) ~= 0x80000000 then return 11 end
    if (0x80000000 >> sh31) ~= 1 then return 12 end
    if (3 << sh7) ~= 384 then return 13 end
    if (384 >> sh7) ~= 3 then return 14 end
    if (5 << sh1) ~= 10 then return 15 end

    // Constant shifts (const symbol 0 and 4)
    if (pat >> C_ZERO) ~= pat then return 16 end
    if (0x10 << C_FOUR) ~= 0x100 then return 17 end

    // Complex RHS expression with function call (spills LHS!)
    local v: u64 = 0x1122334455667788
    local r: u64 = (v + 0) >> calc_shift(16, 16)
    if r ~= 0x11223344 then return 18 end

    // Local compound shifts <<= and >>=
    local acc: u64 = 1
    acc <<= sh32
    if acc ~= 0x100000000 then return 19 end
    acc >>= calc_shift(10, 22)
    if acc ~= 1 then return 20 end
    return 0
end

function test_i64_and_subword_shifts(): u64
    // i64 arithmetic right shift (sign-extending)
    local neg64: i64 = -1024
    local sh2_i64: i64 = 2
    local sh63_i64: i64 = 63
    if (neg64 >> sh2_i64) ~= -256 then return 21 end
    if (neg64 >> sh63_i64) ~= -1 then return 22 end
    local s64: i64 = -64
    s64 >>= sh2_i64
    if s64 ~= -16 then return 23 end

    // u32 & i32 (mask & 31)
    local u32v: u32 = 0x80000001
    local sh31_u32: u32 = 31
    local sh32_u32: u32 = 32
    if (u32v >> sh31_u32) ~= 1 then return 24 end
    if (u32v >> sh32_u32) ~= 0x80000001 then return 25 end
    if ((1 as u32) << sh31_u32) ~= 0x80000000 then return 26 end
    if ((1 as u32) << sh32_u32) ~= 1 then return 27 end

    local i32v: i32 = -128
    local sh3_i32: i32 = 3
    local sh31_i32: i32 = 31
    if (i32v >> sh3_i32) ~= -16 then return 28 end
    if (i32v >> sh31_i32) ~= -1 then return 29 end

    // u16 & i16
    local u16v: u16 = 0x8000
    local sh4_u16: u16 = 4
    if (u16v >> sh4_u16) ~= 0x0800 then return 30 end
    local i16v: i16 = -256
    local sh4_i16: i16 = 4
    if (i16v >> sh4_i16) ~= -16 then return 31 end
    local u16l: u16 = 0x1234
    u16l <<= sh4_u16
    if u16l ~= 0x2340 then return 32 end

    // u8 & i8
    local u8v: u8 = 0x80
    local sh1_u8: u8 = 1
    if (u8v >> sh1_u8) ~= 0x40 then return 33 end
    local i8v: i8 = -64
    local sh2_i8: i8 = 2
    if (i8v >> sh2_i8) ~= -16 then return 34 end
    local u8l: u8 = 0x81
    u8l <<= sh1_u8
    if u8l ~= 0x02 then return 35 end

    // Memory lvalue compound shifts: arr[i] >>= sh and arr[i] <<= calc_shift(...)
    local arr: [4]u64
    arr[0] = 0x0000000100000000
    arr[1] = 0x0000000000000005
    local i0: u64 = 0
    local i1: u64 = 1
    local s32: u64 = 32
    arr[i0] >>= s32
    if arr[0] ~= 1 then return 36 end
    arr[i1] <<= calc_shift(1, 3)
    if arr[1] ~= 0x50 then return 37 end

    // Signed memory lvalue compound shift
    local sarr: [2]i32
    sarr[0] = -128
    sarr[i0] >>= sh3_i32
    if sarr[0] ~= -16 then return 38 end

    return 0
end

function shifts_main(): u64
    local rc: u64 = test_u64_shifts()
    if rc ~= 0 then return rc end
    rc = test_i64_and_subword_shifts()
    if rc ~= 0 then return rc end
    return 42
end
end
EOF

run_a64 "$HYDRO_A64" compile "$TMP/shifts.hydro" -o "$TMP/shifts_a64.asm"
run_x64 "$HYDRO_X64" compile "$TMP/shifts.hydro" -o "$TMP/shifts_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/shifts_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/shifts_x64.asm")
cp "$TMP/shifts_x64.asm" "$TMP/shifts_prog.asm"

# Build ELF64 harness and verify strict contracts + dual-arch execution
cat > "$TMP/shifts_harness.asm" << 'EOF'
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
    bl prog.shifts_main
    mov x8, lsys.SYS_EXIT
    svc 0
elseif_arch x86
    and rsp, -16
    call prog.shifts_main
    mov rdi, rax
    mov eax, lsys.SYS_EXIT
    syscall
end

import "shifts_prog.asm" as prog
emit prog.text
file_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/shifts_harness.asm"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/shifts_harness.asm" -o "$TMP/shifts_a64"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/shifts_harness.asm" -o "$TMP/shifts_x64"
chmod +x "$TMP/shifts_a64" "$TMP/shifts_x64"

set +e
run_a64 "$TMP/shifts_a64"
rc_a64=$?
run_x64 "$TMP/shifts_x64"
rc_x64=$?
set -e
if [ "$rc_a64" -ne 42 ] || [ "$rc_x64" -ne 42 ]; then
    echo "  FAIL: shifts execution failed (a64=$rc_a64, x64=$rc_x64, expected 42)"
    exit 1
fi
echo "  PASS: variable shifts byte-identical, contract-proven, and exited 42 on aapcs64 ($A64_MODE) & sysv_x64 ($X64_MODE)"

echo "=== 3. Issue #48: Tight vs Wide Portable GP Clobber Contract Matrix ==="
# Create two imported .asm modules:
#  (a) tight_mod.asm: declares tight portable GP clobbers
#  (b) wide_mod.asm: declares abi.volatile_gp clobbers
cat > "$TMP/tight_mod.asm" << 'EOF'
if_arch x86
    bits 64
end

// hydro: function inc_tight(x: u64): u64
contract inc_tight
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, flags
    stack_net 0
end

region text
align 4
inc_tight:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        r0 := a0
        r0 += 1
        ret
    end
end
EOF

cat > "$TMP/wide_mod.asm" << 'EOF'
if_arch x86
    bits 64
end

// hydro: function inc_wide(x: u64): u64
contract inc_wide
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

region text
align 4
inc_wide:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        if_arch aarch64
            mov x12, x0
            add x0, x12, 2
        elseif_arch x86
            mov rax, rdi
            add rax, 2
        end
        ret
    end
end
EOF

cat > "$TMP/clobber_matrix.hydro" << 'EOF'
import "tight_mod.asm" as tm
import "wide_mod.asm" as wm

extern "c" function ext_c_fn(x: u64): u64

asm [=[
contract ext_c_fn
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
]=]

region text
    asm [=[
align 4
ext_c_fn:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        r0 := a0
        ret
    end
]=]

    function pure_leaf(x: u64): u64
        return x + 10
    end

    function pure_caller(x: u64): u64
        return pure_leaf(x) + tm.inc_tight(x)
    end

    function calls_wide_asm(x: u64): u64
        return wm.inc_wide(x)
    end

    function transitive_wide(x: u64): u64
        return calls_wide_asm(x) + 1
    end

    function calls_extern_c(x: u64): u64
        return ext_c_fn(x)
    end
end
EOF

"$HYDRO_HOST" compile "$TMP/clobber_matrix.hydro" -o "$TMP/clobber_matrix.asm"

# Verify exact emitted clobbers per function (portable tight GP emits x86 abi.volatile_gp +
# AArch64 physical tight x0..x5,x9,x10 so tight callers stay provable and lint-clean).
check_clobbers() {
    local fn="$1"
    local expect="$2"
    local lines
    lines="$(awk -v fn="contract $fn" '{ line=$0; sub(/^[\t ]+/, "", line) } line == fn { in_c=1; next } in_c && line == "end" { in_c=0; next } in_c && line ~ /^clobbers/ { print line }' "$TMP/clobber_matrix.asm")"
    if ! printf '%s\n' "$lines" | grep -qF "$expect"; then
        echo "  FAIL: contract $fn clobbers mismatch: got '$lines', expected substring '$expect'"
        exit 1
    fi
    echo "  PASS: contract $fn -> $(printf '%s' "$lines" | tr '\n' ';')"
}

TIGHT_X86="abi.volatile_gp, flags"
TIGHT_A64="x0, x1, x2, x3, x4, x5, x9, x10, flags"
check_clobbers "pure_leaf"       "$TIGHT_X86"
check_clobbers "pure_leaf"       "$TIGHT_A64"
check_clobbers "pure_caller"     "$TIGHT_X86"
check_clobbers "pure_caller"     "$TIGHT_A64"
check_clobbers "calls_wide_asm"  "abi.volatile_gp, flags"
check_clobbers "transitive_wide" "abi.volatile_gp, flags"
check_clobbers "calls_extern_c"  "abi.volatile, flags"

# Verify Sapphire contract proof on BOTH sysv_x64 and aapcs64 when called from:
#  - a tight-contract Sapphire caller calling pure_caller (MUST PROVE on aapcs64!)
#  - a wide-contract Sapphire caller calling transitive_wide (MUST PROVE on both!)
cat > "$TMP/matrix_harness.asm" << 'EOF'
if_arch aarch64
elseif_arch x86
    bits 64
else
    assert 0
end

import "tight_mod.asm" as tm
import "wide_mod.asm" as wm
import "clobber_matrix.asm" as cm

// Tight Sapphire caller invoking cm.pure_caller (would FAIL on aapcs64 if cm.pure_caller emitted abi.volatile_gp!)
contract ky_tight_caller
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
ky_tight_caller:
    do
        frame save abi.lr, align 16
            invoke cm.pure_caller
        end
        ret
    end

// Wide Sapphire caller invoking cm.transitive_wide and cm.calls_extern_c
contract ky_wide_caller
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
align 4
ky_wide_caller:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        frame save abi.lr, align 16
            invoke cm.transitive_wide
            a0 := r0
            invoke cm.calls_extern_c
        end
        ret
    end

emit tm.text
emit wm.text
emit cm.text
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/matrix_harness.asm"
echo "  PASS: clobber_matrix strict contracts PROVEN on both sysv_x64 and aapcs64"

echo "=== 4. Issue #159: Transitive FP Clobber Propagation Across .asm Imports & while-true Return ==="
cat > "$TMP/fp_provider.hydro" << 'EOF'
region text
export function fp_mix(a: u64, b: u64): u64
    local fa: f64 = a as f64
    local fb: f64 = b as f64
    return (fa + fb) as u64
end
end
EOF
run_x64 "$TMP/hydro_x64" compile "$TMP/fp_provider.hydro" -o "$TMP/fp_provider.asm"

cat > "$TMP/fp_consumer.hydro" << 'EOF'
import "std/math/f64_bits.asm" as fb
import "fp_provider.asm" as fp_prov
region text
export function call_std_fp(x: u64, y: u64): u64
    return fb.add(x, y)
end
export function call_hydro_fp(x: u64, y: u64): u64
    return fp_prov.fp_mix(x, y)
end
export function transitive_fp(x: u64, y: u64): u64
    return call_hydro_fp(x, y)
end
export function unrelated_pure_gp(x: u64): u64
    return x + 1
end
export function while_true_ret(n: u64): u64
    local i: u64 = 0
    while true do
        if i >= n then
            return i
        end
        i += 1
    end
end
end
EOF

run_a64 "$TMP/hydro_a64" compile --reproducible -I "$TMP" "$TMP/fp_consumer.hydro" -o "$TMP/fp_consumer_a64.asm"
run_x64 "$TMP/hydro_x64" compile --reproducible -I "$TMP" "$TMP/fp_consumer.hydro" -o "$TMP/fp_consumer.asm"
cmp "$TMP/fp_consumer_a64.asm" "$TMP/fp_consumer.asm"

check_fp_clobbers() {
    local fn="$1"
    local expect="$2"
    local lines
    lines="$(awk -v fn="contract $fn" '{ line=$0; sub(/^[\t ]+/, "", line) } line == fn { in_c=1; next } in_c && line == "end" { in_c=0; next } in_c && line ~ /^clobbers/ { print line }' "$TMP/fp_consumer.asm")"
    if ! printf '%s\n' "$lines" | grep -qF "$expect"; then
        echo "  FAIL: contract $fn clobbers mismatch: got '$lines', expected '$expect'"
        exit 1
    fi
    echo "  PASS: contract $fn -> $(printf '%s' "$lines" | tr '\n' ';')"
}

check_fp_clobbers "call_std_fp"       "abi.volatile, flags"
check_fp_clobbers "call_hydro_fp"     "abi.volatile, flags"
check_fp_clobbers "transitive_fp"     "abi.volatile, flags"
check_fp_clobbers "unrelated_pure_gp" "$TIGHT_X86"
check_fp_clobbers "unrelated_pure_gp" "$TIGHT_A64"
check_fp_clobbers "while_true_ret"    "$TIGHT_X86"
check_fp_clobbers "while_true_ret"    "$TIGHT_A64"

"$KY" check --target sysv_x64,aapcs64 --check-unemitted --contracts -I "$TMP" "$TMP/fp_consumer.asm" >/dev/null
echo "  PASS: Issue #159 FP clobber propagation & while-true non-void return PROVEN on sysv_x64 and aapcs64"

echo "=== 5. Issue #274: Aliased Imported Function Clobber Fail-Closed (No Local Contract) ==="
cat > "$TMP/alias_fp_sub.asm" << 'EOF'
// Raw assembly target: contract only, no // hydro: function annotation.
contract real_fn
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

region text
align 4
real_fn:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        if_arch x86
            xorpd xmm0, xmm0
        elseif_arch aarch64
            fmov d0, xzr
        end
        r0 := a0
        ret
    end
end
EOF

cat > "$TMP/alias_fp_facade.asm" << 'EOF'
import "alias_fp_sub.asm" as sub
// hydro: function api_fn(x: u64): u64
alias api_fn = sub.real_fn
EOF

cat > "$TMP/alias_fp_app.hydro" << 'EOF'
import "alias_fp_facade.asm" as f
region text
    export function caller(x: u64): u64
        return f.api_fn(x)
    end
end
EOF

run_x64 "$TMP/hydro_x64" compile --reproducible -I "$TMP" "$TMP/alias_fp_app.hydro" -o "$TMP/alias_fp_app_x64.asm"
run_a64 "$TMP/hydro_a64" compile --reproducible -I "$TMP" "$TMP/alias_fp_app.hydro" -o "$TMP/alias_fp_app_a64.asm"
cmp "$TMP/alias_fp_app_x64.asm" "$TMP/alias_fp_app_a64.asm"

CLOBBER_274="$(awk '{ line=$0; sub(/^[\t ]+/, "", line) } line == "contract caller" { in_c=1; next } in_c && line == "end" { in_c=0; next } in_c && line ~ /^clobbers/ { print line }' "$TMP/alias_fp_app_x64.asm")"
if ! printf '%s\n' "$CLOBBER_274" | grep -qF "abi.volatile, flags"; then
    echo "  FAIL: aliased imported function caller clobbers mismatch: got '$CLOBBER_274', expected 'abi.volatile, flags'"
    exit 1
fi
if printf '%s\n' "$CLOBBER_274" | grep -qF "abi.volatile_gp"; then
    echo "  FAIL: aliased imported function caller wrongly narrowed to abi.volatile_gp: '$CLOBBER_274'"
    exit 1
fi
"$KY" check --target sysv_x64,aapcs64 --check-unemitted --contracts -I "$TMP" "$TMP/alias_fp_app_x64.asm" >/dev/null
echo "  PASS: Issue #274 aliased external FP/SIMD callee emits abi.volatile and PROVES on sysv_x64 & aapcs64"

echo "=== ALL HYDRO SHIFTS & CLOBBERS TESTS PASSED ==="
