#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source tests/test_common.sh

KY="./kyogre"
SEED="./bootstrap/kyogre"
FIX="tests/fixtures/portable"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_portable.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

hex_of() {
    od -An -tx1 -v "$1" | tr -d ' \n'
}

expect_fail() {
    local desc="$1"
    local expect_pat="$2"
    shift 2
    local err_file="$TMP/err.txt"
    if "$@" -o "$TMP/neg_out.bin" >"$TMP/neg_out.txt" 2>"$err_file"; then
        echo "FAIL: expected failure for [$desc], but command succeeded" >&2
        exit 1
    fi
    if ! grep -qiE "$expect_pat" "$err_file"; then
        echo "FAIL: [$desc] diagnostic did not match /$expect_pat/:" >&2
        cat "$err_file" >&2
        exit 1
    fi
    echo "  PASS (neg): $desc -> $(head -n 1 "$err_file")"
}

echo "=== 1. strlen portable vs seed-assembled goldens & src/sys.asm ==="

"$KY" as --abi aapcs64 --expand --list "$TMP/strlen_a64.lst" --map "$TMP/strlen_a64.map" \
    "$FIX/strlen.asm" -o "$TMP/strlen_a64.bin" > "$TMP/strlen_a64.exp"
"$SEED" as --arch aarch64 "$FIX/strlen_golden_a64.asm" -o "$TMP/strlen_golden_a64.bin"
cmp "$TMP/strlen_a64.bin" "$TMP/strlen_golden_a64.bin"
SZ_A64="$(wc -c < "$TMP/strlen_a64.bin")"
[ "$SZ_A64" -eq 36 ] || { echo "FAIL: expected 36 bytes for AArch64 strlen, got $SZ_A64" >&2; exit 1; }

# Extract src/sys.asm's strlen routine in isolation and verify byte identity on AArch64
awk '/^strlen:/{flag=1} flag{print} flag && /^    end$/{exit}' src/sys.asm > "$TMP/sys_strlen.asm"
"$SEED" as --arch aarch64 "$TMP/sys_strlen.asm" -o "$TMP/sys_strlen.bin"
cmp "$TMP/strlen_a64.bin" "$TMP/sys_strlen.bin"
echo "  PASS: AArch64 strlen = 36 bytes ($(hex_of "$TMP/strlen_a64.bin")), matches seed golden & src/sys.asm"

"$KY" as --abi sysv_x64 --expand --list "$TMP/strlen_x64.lst" --map "$TMP/strlen_x64.map" \
    "$FIX/strlen.asm" -o "$TMP/strlen_x64.bin" > "$TMP/strlen_x64.exp"
"$SEED" as --arch x86 "$FIX/strlen_golden_x64.asm" -o "$TMP/strlen_golden_x64.bin"
cmp "$TMP/strlen_x64.bin" "$TMP/strlen_golden_x64.bin"
SZ_X64="$(wc -c < "$TMP/strlen_x64.bin")"
[ "$SZ_X64" -eq 30 ] || { echo "FAIL: expected 30 bytes for x86-64 strlen, got $SZ_X64" >&2; exit 1; }
echo "  PASS: x86-64 strlen = 30 bytes ($(hex_of "$TMP/strlen_x64.bin")), matches seed golden"

echo "=== 2. --expand sequences, resolved physical registers, spans & --map profile ==="

# Check AArch64 --expand sequence & source spans
for pat in \
    "mov x1, x0.*strlen\.asm:14" \
    "ldrb w2, \[x1\].*strlen\.asm:15" \
    "cbz x2,.*strlen\.asm:16" \
    "add x1, x1, 0x1.*strlen\.asm:18" \
    "ldrb w2, \[x1\].*strlen\.asm:19" \
    "cbnz x2,.*strlen\.asm:20" \
    "sub x1, x1, x0.*strlen\.asm:22" \
    "mov x0, x1.*strlen\.asm:23" \
    "ret.*strlen\.asm:24"; do
    grep -qE "$pat" "$TMP/strlen_a64.exp" || {
        echo "FAIL: AArch64 strlen --expand missing /$pat/:" >&2
        cat "$TMP/strlen_a64.exp" >&2
        exit 1
    }
done

# Check x86-64 --expand sequence & source spans
for pat in \
    "mov rsi, rdi.*strlen\.asm:14" \
    "movzx edx, byte \[rsi\].*strlen\.asm:15" \
    "test rdx, rdx.*strlen\.asm:16" \
    "je short .*strlen\.asm:16" \
    "add rsi, 0x1.*strlen\.asm:18" \
    "movzx edx, byte \[rsi\].*strlen\.asm:19" \
    "test rdx, rdx.*strlen\.asm:20" \
    "jne short .*strlen\.asm:20" \
    "sub rsi, rdi.*strlen\.asm:22" \
    "mov rax, rsi.*strlen\.asm:23" \
    "ret.*strlen\.asm:24"; do
    grep -qE "$pat" "$TMP/strlen_x64.exp" || {
        echo "FAIL: x86-64 strlen --expand missing /$pat/:" >&2
        cat "$TMP/strlen_x64.exp" >&2
        exit 1
    }
done

# Check --map records active ABI profile & byte totals match --list
grep -qE "^abi:[[:space:]]+aapcs64$" "$TMP/strlen_a64.map" || { echo "FAIL: --map missing abi: aapcs64" >&2; cat "$TMP/strlen_a64.map" >&2; exit 1; }
grep -qE "^abi:[[:space:]]+sysv_x64$" "$TMP/strlen_x64.map" || { echo "FAIL: --map missing abi: sysv_x64" >&2; cat "$TMP/strlen_x64.map" >&2; exit 1; }
grep -q "0x0000000000000024" "$TMP/strlen_a64.map" || grep -q "36 bytes" "$TMP/strlen_a64.map"
grep -q "0x000000000000001e" "$TMP/strlen_x64.map" || grep -q "30 bytes" "$TMP/strlen_x64.map"
echo "  PASS: --expand sequences, source spans, and --map profiles verified"

echo "=== 3. Native escape fixture (bswap32) + inactive arm emits nothing ==="

"$KY" as --abi aapcs64 --expand "$FIX/bswap32.asm" -o "$TMP/bswap_a64.bin" > "$TMP/bswap_a64.exp"
"$SEED" as --arch aarch64 "$FIX/bswap32_golden_a64.asm" -o "$TMP/bswap_golden_a64.bin"
cmp "$TMP/bswap_a64.bin" "$TMP/bswap_golden_a64.bin"
grep -qE "rev w2, w2.*bswap32\.asm:14" "$TMP/bswap_a64.exp"
grep -qE "mov x0, x2.*bswap32\.asm:18" "$TMP/bswap_a64.exp"
grep -qE "ret.*bswap32\.asm:19" "$TMP/bswap_a64.exp"
echo "  PASS: AArch64 bswap32 = $(wc -c < "$TMP/bswap_a64.bin") bytes ($(hex_of "$TMP/bswap_a64.bin"))"

"$KY" as --abi sysv_x64 --expand "$FIX/bswap32.asm" -o "$TMP/bswap_x64.bin" > "$TMP/bswap_x64.exp"
"$SEED" as --arch x86 "$FIX/bswap32_golden_x64.asm" -o "$TMP/bswap_golden_x64.bin"
cmp "$TMP/bswap_x64.bin" "$TMP/bswap_golden_x64.bin"
grep -qE "bswap edx.*bswap32\.asm:16" "$TMP/bswap_x64.exp"
grep -qE "mov rax, rdx.*bswap32\.asm:18" "$TMP/bswap_x64.exp"
grep -qE "ret.*bswap32\.asm:19" "$TMP/bswap_x64.exp"
echo "  PASS: x86-64 bswap32 = $(wc -c < "$TMP/bswap_x64.bin") bytes ($(hex_of "$TMP/bswap_x64.bin"))"

echo "=== 4. Core milestone-1 operations fixture (ALU, shifts, :32, mem/smem, control flow, if_abi) ==="

"$KY" as --abi aapcs64 "$FIX/core_ops.asm" -o "$TMP/core_ops_a64.bin"
"$SEED" as --arch aarch64 "$FIX/core_ops_golden_a64.asm" -o "$TMP/core_ops_golden_a64.bin"
cmp "$TMP/core_ops_a64.bin" "$TMP/core_ops_golden_a64.bin"
echo "  PASS: AArch64 core_ops = $(wc -c < "$TMP/core_ops_a64.bin") bytes, matches seed golden"

"$KY" as --abi sysv_x64 "$FIX/core_ops.asm" -o "$TMP/core_ops_x64.bin"
"$SEED" as --arch x86 "$FIX/core_ops_golden_x64.asm" -o "$TMP/core_ops_golden_x64.bin"
cmp "$TMP/core_ops_x64.bin" "$TMP/core_ops_golden_x64.bin"
echo "  PASS: x86-64 core_ops = $(wc -c < "$TMP/core_ops_x64.bin") bytes, matches seed golden"

echo "=== 5. Contract verification (advise --abi <p> --contracts --strict) ==="

for prof in aapcs64 sysv_x64; do
    for fix in "$FIX/strlen.asm" "$FIX/bswap32.asm"; do
        out="$("$KY" advise --abi "$prof" --contracts --strict "$fix")"
        echo "$out" | grep -q "\[PROVEN  \]" || { echo "FAIL: advise did not PROVE $fix under $prof" >&2; echo "$out" >&2; exit 1; }
        echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || { echo "FAIL: advise reported findings for $fix under $prof" >&2; echo "$out" >&2; exit 1; }
        echo "  PASS: advise --abi $prof --contracts --strict $fix -> PROVEN (0 findings)"
    done
done

echo "=== 6. Ordinary 'do ... end' regression check ==="
"$KY" as --arch aarch64 "$TMP/sys_strlen.asm" -o "$TMP/ord_do_a64.bin"
cmp "$TMP/ord_do_a64.bin" "$TMP/sys_strlen.bin"
echo "  PASS: ordinary 'do ... end' (including alias 'ch' on AArch64) preserves exact bytes"

echo "=== 7. Negative fixtures (acceptance item 3 + range boundaries) ==="

expect_fail "bare flags.z (aapcs64)" "flags" \
    "$KY" as --abi aapcs64 "$FIX/neg_flags.asm"
expect_fail "bare flags.z (sysv_x64)" "flags" \
    "$KY" as --abi sysv_x64 "$FIX/neg_flags.asm"

expect_fail "unavailable role abi.arg6 (sysv_x64)" "role" \
    "$KY" as --abi sysv_x64 "$FIX/neg_role_arg6.asm"
expect_fail "unsupported portable role abi.arg6 (aapcs64)" "role" \
    "$KY" as --abi aapcs64 "$FIX/neg_role_arg6.asm"

expect_fail "physical register outside native arm (sysv_x64)" "physical register" \
    "$KY" as --abi sysv_x64 "$FIX/neg_phys_reg.asm"
expect_fail "physical register outside native arm (aapcs64)" "physical register" \
    "$KY" as --abi aapcs64 "$FIX/neg_phys_reg.asm"

expect_fail "+= 4096 out of 0..4095 range (aapcs64)" "range" \
    "$KY" as --abi aapcs64 "$FIX/neg_imm_4096.asm"
expect_fail "+= 4096 out of 0..4095 range (sysv_x64)" "range" \
    "$KY" as --abi sysv_x64 "$FIX/neg_imm_4096.asm"

expect_fail "invalid operand in selected native arm (aapcs64)" "error|invalid|operand|unsupported" \
    "$KY" as --abi aapcs64 "$FIX/neg_native_arm_bad_op.asm"
expect_fail "invalid operand in selected native arm (sysv_x64)" "error|invalid|operand|unsupported" \
    "$KY" as --abi sysv_x64 "$FIX/neg_native_arm_bad_op.asm"

expect_fail "register-named alias 'ch' (aapcs64)" "invalid alias name" \
    "$KY" as --abi aapcs64 "$FIX/neg_alias_ch.asm"
expect_fail "register-named alias 'ch' (sysv_x64)" "invalid alias name" \
    "$KY" as --abi sysv_x64 "$FIX/neg_alias_ch.asm"

"$KY" as --abi sysv_x64 "$FIX/assert_distinct.asm" -o "$TMP/ad_x64.bin" \
    || { echo "FAIL: assert_distinct of distinct roles rejected on sysv_x64"; exit 1; }
echo "PASS: assert_distinct of rdi/rax accepted (sysv_x64)"
expect_fail "assert_distinct arg0/ret0 share x0 (aapcs64)" "both resolve to x0" \
    "$KY" as --abi aapcs64 "$FIX/assert_distinct.asm"
expect_fail "assert_distinct with physical register (sysv_x64)" "physical register" \
    "$KY" as --abi sysv_x64 "$FIX/neg_assert_distinct_phys.asm"

expect_fail "portable block without --abi (aarch64)" "requires --abi" \
    "$KY" as --arch aarch64 "$FIX/neg_no_abi.asm"
expect_fail "portable block without --abi (x86)" "requires --abi" \
    "$KY" as --arch x86 "$FIX/neg_no_abi.asm"
expect_fail "portable block with unsupported --abi win64_x64" "requires --abi" \
    "$KY" as --abi win64_x64 "$FIX/neg_no_abi.asm"

expect_fail "shift count 0 (aapcs64)" "shift count" \
    "$KY" as --abi aapcs64 "$FIX/neg_shift_zero.asm"
expect_fail "shift count 0 (sysv_x64)" "shift count" \
    "$KY" as --abi sysv_x64 "$FIX/neg_shift_zero.asm"

expect_fail "32-bit shift count 32 (aapcs64)" "shift count" \
    "$KY" as --abi aapcs64 "$FIX/neg_shift_w32_32.asm"
expect_fail "32-bit shift count 32 (sysv_x64)" "shift count" \
    "$KY" as --abi sysv_x64 "$FIX/neg_shift_w32_32.asm"

expect_fail "d = 65536 out of -65536..65535 (aapcs64)" "range" \
    "$KY" as --abi aapcs64 "$FIX/neg_mov_imm_range.asm"
expect_fail "d = 65536 out of -65536..65535 (sysv_x64)" "range" \
    "$KY" as --abi sysv_x64 "$FIX/neg_mov_imm_range.asm"

expect_fail "out-of-range memory displacement (aapcs64)" "error|unsupported|range" \
    "$KY" as --abi aapcs64 "$FIX/neg_mem_disp_range.asm"

echo "=== 8. Runtime guard-page harness (optional) ==="
if [ -x tests/portable_runtime/run.sh ]; then
    bash tests/portable_runtime/run.sh --impl "$FIX/strlen.asm"
else
    echo "  NOTICE: tests/portable_runtime/run.sh not present in this worktree; skipping runtime guard-page harness"
fi

echo "PASS: all portable assembly milestone-1 tests succeeded!"
