#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source tests/test_common.sh

KY="./sapphire"
SEED="./bootstrap/sapphire"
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

"$KY" build --target aapcs64 --list "$TMP/strlen_a64.lst" --map "$TMP/strlen_a64.map" \
    "$FIX/strlen.asm" -o "$TMP/strlen_a64.bin"
"$KY" expand --target aapcs64 "$FIX/strlen.asm" > "$TMP/strlen_a64.exp"
"$SEED" build --target aarch64 "$FIX/strlen_golden_a64.asm" -o "$TMP/strlen_golden_a64.bin"
cmp "$TMP/strlen_a64.bin" "$TMP/strlen_golden_a64.bin"
SZ_A64="$(wc -c < "$TMP/strlen_a64.bin")"
[ "$SZ_A64" -eq 36 ] || { echo "FAIL: expected 36 bytes for AArch64 strlen, got $SZ_A64" >&2; exit 1; }

# Extract src/sys.asm's strlen routine in isolation and verify byte identity on AArch64
awk '/^strlen:/{flag=1} flag{print} flag && /^\tend$/{exit}' src/sys.asm > "$TMP/sys_strlen.asm"
"$SEED" build --target aapcs64 "$TMP/sys_strlen.asm" -o "$TMP/sys_strlen.bin"
cmp "$TMP/strlen_a64.bin" "$TMP/sys_strlen.bin"
echo "  PASS: AArch64 strlen = 36 bytes ($(hex_of "$TMP/strlen_a64.bin")), matches seed golden & src/sys.asm"

"$KY" build --target sysv_x64 --list "$TMP/strlen_x64.lst" --map "$TMP/strlen_x64.map" \
    "$FIX/strlen.asm" -o "$TMP/strlen_x64.bin"
"$KY" expand --target sysv_x64 "$FIX/strlen.asm" > "$TMP/strlen_x64.exp"
"$SEED" build --target x86 "$FIX/strlen_golden_x64.asm" -o "$TMP/strlen_golden_x64.bin"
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

"$KY" build --target aapcs64 "$FIX/bswap32.asm" -o "$TMP/bswap_a64.bin"
"$KY" expand --target aapcs64 "$FIX/bswap32.asm" > "$TMP/bswap_a64.exp"
"$SEED" build --target aarch64 "$FIX/bswap32_golden_a64.asm" -o "$TMP/bswap_golden_a64.bin"
cmp "$TMP/bswap_a64.bin" "$TMP/bswap_golden_a64.bin"
grep -qE "rev w2, w2.*bswap32\.asm:14" "$TMP/bswap_a64.exp"
grep -qE "mov x0, x2.*bswap32\.asm:18" "$TMP/bswap_a64.exp"
grep -qE "ret.*bswap32\.asm:19" "$TMP/bswap_a64.exp"
echo "  PASS: AArch64 bswap32 = $(wc -c < "$TMP/bswap_a64.bin") bytes ($(hex_of "$TMP/bswap_a64.bin"))"

"$KY" build --target sysv_x64 "$FIX/bswap32.asm" -o "$TMP/bswap_x64.bin"
"$KY" expand --target sysv_x64 "$FIX/bswap32.asm" > "$TMP/bswap_x64.exp"
"$SEED" build --target x86 "$FIX/bswap32_golden_x64.asm" -o "$TMP/bswap_golden_x64.bin"
cmp "$TMP/bswap_x64.bin" "$TMP/bswap_golden_x64.bin"
grep -qE "bswap edx.*bswap32\.asm:16" "$TMP/bswap_x64.exp"
grep -qE "mov rax, rdx.*bswap32\.asm:18" "$TMP/bswap_x64.exp"
grep -qE "ret.*bswap32\.asm:19" "$TMP/bswap_x64.exp"
echo "  PASS: x86-64 bswap32 = $(wc -c < "$TMP/bswap_x64.bin") bytes ($(hex_of "$TMP/bswap_x64.bin"))"

echo "=== 4. Core milestone-1 operations fixture (ALU, shifts, :32, mem/smem, control flow, if_abi) ==="

"$KY" build --target aapcs64 "$FIX/core_ops.asm" -o "$TMP/core_ops_a64.bin"
"$SEED" build --target aarch64 "$FIX/core_ops_golden_a64.asm" -o "$TMP/core_ops_golden_a64.bin"
cmp "$TMP/core_ops_a64.bin" "$TMP/core_ops_golden_a64.bin"
echo "  PASS: AArch64 core_ops = $(wc -c < "$TMP/core_ops_a64.bin") bytes, matches seed golden"

"$KY" build --target sysv_x64 "$FIX/core_ops.asm" -o "$TMP/core_ops_x64.bin"
"$SEED" build --target x86 "$FIX/core_ops_golden_x64.asm" -o "$TMP/core_ops_golden_x64.bin"
cmp "$TMP/core_ops_x64.bin" "$TMP/core_ops_golden_x64.bin"
echo "  PASS: x86-64 core_ops = $(wc -c < "$TMP/core_ops_x64.bin") bytes, matches seed golden"

echo "=== 5. Contract verification (advise --target <p> --contracts --strict) ==="

for prof in aapcs64 sysv_x64; do
    for fix in "$FIX/strlen.asm" "$FIX/bswap32.asm"; do
        out="$("$KY" check --target "$prof" --contracts "$fix")"
        echo "$out" | grep -q "\[PROVEN  \]" || { echo "FAIL: advise did not PROVE $fix under $prof" >&2; echo "$out" >&2; exit 1; }
        echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || { echo "FAIL: advise reported findings for $fix under $prof" >&2; echo "$out" >&2; exit 1; }
        echo "  PASS: advise --target $prof --contracts --strict $fix -> PROVEN (0 findings)"
    done
done

echo "=== 6. Ordinary 'do ... end' regression check ==="
awk '/^strlen:/{flag=1} flag{print} flag && /^    end$/{exit}' tests/difftest/ref/sys_a64.asm > "$TMP/ord_do_strlen.asm"
"$KY" build --target aarch64 "$TMP/ord_do_strlen.asm" -o "$TMP/ord_do_a64.bin"
cmp "$TMP/ord_do_a64.bin" "$TMP/sys_strlen.bin"
echo "  PASS: ordinary 'do ... end' (including alias 'ch' on AArch64) preserves exact bytes"

echo "=== 7. Negative fixtures (acceptance item 3 + range boundaries) ==="

expect_fail "bare flags.z (aapcs64)" "flags" \
    "$KY" build --target aapcs64 "$FIX/neg_flags.asm"
expect_fail "bare flags.z (sysv_x64)" "flags" \
    "$KY" build --target sysv_x64 "$FIX/neg_flags.asm"

expect_fail "unavailable role abi.arg6 (sysv_x64)" "role" \
    "$KY" build --target sysv_x64 "$FIX/neg_role_arg6.asm"
expect_fail "unsupported portable role abi.arg6 (aapcs64)" "role" \
    "$KY" build --target aapcs64 "$FIX/neg_role_arg6.asm"

expect_fail "physical register outside native arm (sysv_x64)" "physical register" \
    "$KY" build --target sysv_x64 "$FIX/neg_phys_reg.asm"
expect_fail "physical register outside native arm (aapcs64)" "physical register" \
    "$KY" build --target aapcs64 "$FIX/neg_phys_reg.asm"

expect_fail "+= 4096 out of 0..4095 range (aapcs64)" "range" \
    "$KY" build --target aapcs64 "$FIX/neg_imm_4096.asm"
expect_fail "+= 4096 out of 0..4095 range (sysv_x64)" "range" \
    "$KY" build --target sysv_x64 "$FIX/neg_imm_4096.asm"

expect_fail "invalid operand in selected native arm (aapcs64)" "error|invalid|operand|unsupported" \
    "$KY" build --target aapcs64 "$FIX/neg_native_arm_bad_op.asm"
expect_fail "invalid operand in selected native arm (sysv_x64)" "error|invalid|operand|unsupported" \
    "$KY" build --target sysv_x64 "$FIX/neg_native_arm_bad_op.asm"

expect_fail "register-named alias 'ch' (aapcs64)" "invalid alias name" \
    "$KY" build --target aapcs64 "$FIX/neg_alias_ch.asm"
expect_fail "register-named alias 'ch' (sysv_x64)" "invalid alias name" \
    "$KY" build --target sysv_x64 "$FIX/neg_alias_ch.asm"

expect_fail "assert_distinct arg0/ret0 share x0 (sysv_x64 cross-arch)" "both resolve to x0 on aapcs64" \
    "$KY" build --target sysv_x64 "$FIX/assert_distinct.asm"
expect_fail "assert_distinct arg0/ret0 share x0 (aapcs64)" "both resolve to x0 on aapcs64" \
    "$KY" build --target aapcs64 "$FIX/assert_distinct.asm"
expect_fail "assert_distinct with physical register (sysv_x64)" "physical register" \
    "$KY" build --target sysv_x64 "$FIX/neg_assert_distinct_phys.asm"

for abi in aapcs64 sysv_x64; do
    expect_fail "assert_distinct unknown name ($abi)" "unknown register or alias 'nope'" \
        "$KY" build --target "$abi" "$FIX/neg_assert_distinct_unknown.asm"
    expect_fail "assert_distinct non-portable role ($abi)" "unsupported ABI role" \
        "$KY" build --target "$abi" "$FIX/neg_assert_distinct_role.asm"
done

expect_fail "portable block without --target (aarch64)" "requires --(abi|target)" \
    "$KY" build --target aarch64 "$FIX/neg_no_abi.asm"
expect_fail "portable block without --target (x86)" "requires --(abi|target)" \
    "$KY" build --target x86 "$FIX/neg_no_abi.asm"
expect_fail "portable block with unsupported --target win64_x64" "requires --(abi|target)" \
    "$KY" build --target win64_x64 "$FIX/neg_no_abi.asm"

expect_fail "shift count 0 (aapcs64)" "shift count" \
    "$KY" build --target aapcs64 "$FIX/neg_shift_zero.asm"
expect_fail "shift count 0 (sysv_x64)" "shift count" \
    "$KY" build --target sysv_x64 "$FIX/neg_shift_zero.asm"

expect_fail "32-bit shift count 32 (aapcs64)" "shift count" \
    "$KY" build --target aapcs64 "$FIX/neg_shift_w32_32.asm"
expect_fail "32-bit shift count 32 (sysv_x64)" "shift count" \
    "$KY" build --target sysv_x64 "$FIX/neg_shift_w32_32.asm"

expect_fail "d = 65536 out of -65536..65535 (aapcs64)" "range" \
    "$KY" build --target aapcs64 "$FIX/neg_mov_imm_range.asm"
expect_fail "d = 65536 out of -65536..65535 (sysv_x64)" "range" \
    "$KY" build --target sysv_x64 "$FIX/neg_mov_imm_range.asm"

expect_fail "out-of-range memory displacement (aapcs64)" "error|unsupported|range" \
    "$KY" build --target aapcs64 "$FIX/neg_mem_disp_range.asm"

echo "=== 8. Runtime guard-page harness (optional) ==="
if [ -x tests/portable_runtime/run.sh ]; then
    bash tests/portable_runtime/run.sh --impl "$FIX/strlen.asm"
else
    echo "  NOTICE: tests/portable_runtime/run.sh not present in this worktree; skipping runtime guard-page harness"
fi

echo "=== 9. Milestone 2: indexed-store leaf (bb_push_u8, indexed_mem) vs goldens & src/elf64_obj.asm ==="

"$KY" build --target aapcs64 "$FIX/bb_push_u8.asm" -o "$TMP/bb_a64.bin"
"$KY" expand --target aapcs64 "$FIX/bb_push_u8.asm" > "$TMP/bb_a64.exp"
"$SEED" build --target aarch64 "$FIX/bb_push_u8_golden_a64.asm" -o "$TMP/bb_golden_a64.bin"
cmp "$TMP/bb_a64.bin" "$TMP/bb_golden_a64.bin"
{ echo "BB_PTR = 0"; echo "BB_LEN = 8"; awk '/^bb_push_u8:/{f=1} f{print} f && /^\tend$/{exit}' src/elf64_obj.asm; } > "$TMP/orig_bb.asm"
"$SEED" build --target aapcs64 "$TMP/orig_bb.asm" -o "$TMP/orig_bb.bin"
cmp "$TMP/bb_a64.bin" "$TMP/orig_bb.bin"
[ "$(wc -c < "$TMP/bb_a64.bin")" -eq 24 ] || { echo "FAIL: expected 24 bytes for AArch64 bb_push_u8" >&2; exit 1; }
echo "  PASS: AArch64 bb_push_u8 = 24 bytes ($(hex_of "$TMP/bb_a64.bin")), matches seed golden & src/elf64_obj.asm"

"$KY" build --target sysv_x64 "$FIX/bb_push_u8.asm" -o "$TMP/bb_x64.bin"
"$KY" expand --target sysv_x64 "$FIX/bb_push_u8.asm" > "$TMP/bb_x64.exp"
"$SEED" build --target x86 "$FIX/bb_push_u8_golden_x64.asm" -o "$TMP/bb_golden_x64.bin"
cmp "$TMP/bb_x64.bin" "$TMP/bb_golden_x64.bin"
[ "$(wc -c < "$TMP/bb_x64.bin")" -eq 20 ] || { echo "FAIL: expected 20 bytes for x86-64 bb_push_u8" >&2; exit 1; }
echo "  PASS: x86-64 bb_push_u8 = 20 bytes ($(hex_of "$TMP/bb_x64.bin")), matches seed golden"

"$KY" build --target aapcs64 "$FIX/indexed_mem.asm" -o "$TMP/im_a64.bin"
"$SEED" build --target aarch64 "$FIX/indexed_mem_golden_a64.asm" -o "$TMP/im_golden_a64.bin"
cmp "$TMP/im_a64.bin" "$TMP/im_golden_a64.bin"
"$KY" build --target sysv_x64 "$FIX/indexed_mem.asm" -o "$TMP/im_x64.bin"
"$SEED" build --target x86 "$FIX/indexed_mem_golden_x64.asm" -o "$TMP/im_golden_x64.bin"
cmp "$TMP/im_x64.bin" "$TMP/im_golden_x64.bin"
echo "  PASS: indexed_mem matches seed goldens (AArch64=$(wc -c < "$TMP/im_a64.bin")B, x86-64=$(wc -c < "$TMP/im_x64.bin")B)"

echo "=== 10. Milestone 2: portable frame + invoke + stack spills (call_leaf, make_node) ==="

for name in call_leaf make_node; do
    "$KY" build --target aapcs64 "$FIX/${name}.asm" -o "$TMP/${name}_a64.bin"
    "$KY" expand --target aapcs64 "$FIX/${name}.asm" > "$TMP/${name}_a64.exp"
    "$SEED" build --target aarch64 "$FIX/${name}_golden_a64.asm" -o "$TMP/${name}_ga64.bin"
    cmp "$TMP/${name}_a64.bin" "$TMP/${name}_ga64.bin"
    "$KY" build --target sysv_x64 "$FIX/${name}.asm" -o "$TMP/${name}_x64.bin"
    "$KY" expand --target sysv_x64 "$FIX/${name}.asm" > "$TMP/${name}_x64.exp"
    "$SEED" build --target x86 "$FIX/${name}_golden_x64.asm" -o "$TMP/${name}_gx64.bin"
    cmp "$TMP/${name}_x64.bin" "$TMP/${name}_gx64.bin"
    echo "  PASS: $name matches seed goldens (AArch64=$(wc -c < "$TMP/${name}_a64.bin")B, x86-64=$(wc -c < "$TMP/${name}_x64.bin")B)"
done

# Verify exact --expand sequences for call_leaf (sol-v2 abi.lr recipe) and make_node (spill/reload)
for pat in \
    "sub sp, sp, 0x10.*call_leaf\.asm:32" \
    "str x30, \[sp\].*call_leaf\.asm:32" \
    "bl 0x0.*call_leaf\.asm:33" \
    "ldr x30, \[sp\].*call_leaf\.asm:34" \
    "add sp, sp, 0x10.*call_leaf\.asm:34" \
    "ret.*call_leaf\.asm:35"; do
    grep -qE "$pat" "$TMP/call_leaf_a64.exp" || { echo "FAIL: AArch64 call_leaf --expand missing /$pat/" >&2; cat "$TMP/call_leaf_a64.exp" >&2; exit 1; }
done
for pat in \
    "sub rsp, 0x8.*call_leaf\.asm:32" \
    "call 0x0.*call_leaf\.asm:33" \
    "add rsp, 0x8.*call_leaf\.asm:34" \
    "ret.*call_leaf\.asm:35"; do
    grep -qE "$pat" "$TMP/call_leaf_x64.exp" || { echo "FAIL: x86-64 call_leaf --expand missing /$pat/" >&2; cat "$TMP/call_leaf_x64.exp" >&2; exit 1; }
done
grep -qE "str x2, \[sp\].*make_node\.asm:32" "$TMP/make_node_a64.exp"
grep -qE "ldr x2, \[sp\].*make_node\.asm:35" "$TMP/make_node_a64.exp"
grep -qE "mov \[rsp\], rdx.*make_node\.asm:32" "$TMP/make_node_x64.exp"
grep -qE "mov rdx, \[rsp\].*make_node\.asm:35" "$TMP/make_node_x64.exp"
echo "  PASS: Milestone 2 --expand sequences and source spans verified"

for prof in aapcs64 sysv_x64; do
    for fix in "$FIX/bb_push_u8.asm" "$FIX/indexed_mem.asm" "$FIX/call_leaf.asm" "$FIX/make_node.asm"; do
        out="$("$KY" check --target "$prof" --contracts "$fix")"
        echo "$out" | grep -q "\[PROVEN  \]" || { echo "FAIL: advise did not PROVE $fix under $prof" >&2; echo "$out" >&2; exit 1; }
        echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || { echo "FAIL: advise reported findings for $fix under $prof" >&2; echo "$out" >&2; exit 1; }
        echo "  PASS: advise --target $prof --contracts --strict $fix -> PROVEN (0 findings)"
    done
done

echo "=== 11. Milestone 2 negative fixtures ==="

for prof in aapcs64 sysv_x64; do
    expect_fail "physical register in portable frame save ($prof)" "physical register" \
        "$KY" build --target "$prof" "$FIX/neg_frame_phys_reg.asm"
    expect_fail "physical register in portable invoke ($prof)" "physical register" \
        "$KY" build --target "$prof" "$FIX/neg_invoke_phys_reg.asm"
    expect_fail "spill offset outside active frame locals ($prof)" "spill offset outside" \
        "$KY" build --target "$prof" "$FIX/neg_spill_oob.asm"
    expect_fail "negative spill offset on stack base ($prof)" "spill offset outside" \
        "$KY" build --target "$prof" "$FIX/neg_spill_neg.asm"
    expect_fail "stack base used outside frame ($prof)" "only valid inside a 'frame'" \
        "$KY" build --target "$prof" "$FIX/neg_stack_outside_frame.asm"
    expect_fail "misaligned frame align 8 ($prof)" "align 16" \
        "$KY" build --target "$prof" "$FIX/neg_frame_align8.asm"
    expect_fail "invoke in portable frame without align 16 ($prof)" "requires 'align 16'" \
        "$KY" build --target "$prof" "$FIX/neg_frame_no_align_invoke.asm"
    expect_fail "nested portable frame ($prof)" "nested 'frame'" \
        "$KY" build --target "$prof" "$FIX/neg_frame_nested.asm"
    expect_fail "non-portable ABI role in portable frame save ($prof)" "unsupported ABI role" \
        "$KY" build --target "$prof" "$FIX/neg_frame_bad_role.asm"
    expect_fail "invalid index scale ($prof)" "malformed memory" \
        "$KY" build --target "$prof" "$FIX/neg_idx_scale_bad.asm"
    expect_fail "physical register as index ($prof)" "physical register" \
        "$KY" build --target "$prof" "$FIX/neg_idx_phys_reg.asm"

    # Advisor-caught negative fixtures: uncontracted callee & clobber violation
    if "$KY" check --target "$prof" --contracts "$FIX/neg_invoke_no_contract.asm" >"$TMP/adv_neg.txt" 2>&1; then
        echo "FAIL: advise unexpectedly passed neg_invoke_no_contract ($prof)" >&2; exit 1
    fi
    grep -q "\[UNPROVEN\]" "$TMP/adv_neg.txt" || { echo "FAIL: expected [UNPROVEN] for neg_invoke_no_contract ($prof)" >&2; cat "$TMP/adv_neg.txt" >&2; exit 1; }
    echo "  PASS (neg advise): invoke of uncontracted callee ($prof) -> $(grep '\[UNPROVEN\]' "$TMP/adv_neg.txt" | head -n 1)"

    if "$KY" check --target "$prof" --contracts "$FIX/neg_invoke_bad_clobbers.asm" >"$TMP/adv_neg.txt" 2>&1; then
        echo "FAIL: advise unexpectedly passed neg_invoke_bad_clobbers ($prof)" >&2; exit 1
    fi
    grep -q "\[VIOLATED\]" "$TMP/adv_neg.txt" || { echo "FAIL: expected [VIOLATED] for neg_invoke_bad_clobbers ($prof)" >&2; cat "$TMP/adv_neg.txt" >&2; exit 1; }
    echo "  PASS (neg advise): invoke with clobber violation ($prof) -> $(grep '\[VIOLATED\]' "$TMP/adv_neg.txt" | head -n 1)"
done

echo "=== 12. Milestone 2 runtime verification ==="
if [ -x tests/portable_runtime/run_m2.sh ]; then
    bash tests/portable_runtime/run_m2.sh
else
    echo "  NOTICE: tests/portable_runtime/run_m2.sh not present; skipping"
fi

echo "=== 13. Portable 'pin' (basic, import, @pin native arm, --expand, --map, contracts, negatives) ==="

# 13a. pin_basic vs seed-assembled goldens + expand registers + --map active pins
"$KY" build --target aapcs64 --map "$TMP/pin_a64.map" "$FIX/pin_basic.asm" -o "$TMP/pin_a64.bin"
"$KY" expand --target aapcs64 "$FIX/pin_basic.asm" > "$TMP/pin_a64.exp"
"$SEED" build --target aarch64 "$FIX/pin_basic_golden_a64.asm" -o "$TMP/pin_golden_a64.bin"
cmp "$TMP/pin_a64.bin" "$TMP/pin_golden_a64.bin"
grep -qE "ldr x0, \[x28, 0x8\]" "$TMP/pin_a64.exp"
grep -qE "cbz x28," "$TMP/pin_a64.exp"
grep -qE "add x0, x0, x28" "$TMP/pin_a64.exp"
grep -qE "eor w9, w9, w28" "$TMP/pin_a64.exp"
grep -qE "^pins:[[:space:]]+state=x28$" "$TMP/pin_a64.map" || { echo "FAIL: --map missing pins: state=x28" >&2; cat "$TMP/pin_a64.map" >&2; exit 1; }
echo "  PASS: AArch64 pin_basic = $(wc -c < "$TMP/pin_a64.bin") bytes, matches golden, expand & --map"

"$KY" build --target sysv_x64 --map "$TMP/pin_x64.map" "$FIX/pin_basic.asm" -o "$TMP/pin_x64.bin"
"$KY" expand --target sysv_x64 "$FIX/pin_basic.asm" > "$TMP/pin_x64.exp"
"$SEED" build --target x86 "$FIX/pin_basic_golden_x64.asm" -o "$TMP/pin_golden_x64.bin"
cmp "$TMP/pin_x64.bin" "$TMP/pin_golden_x64.bin"
grep -qE "mov rax, \[r15 \+ 0x8\]" "$TMP/pin_x64.exp"
grep -qE "test r15, r15" "$TMP/pin_x64.exp"
grep -qE "add rax, r15" "$TMP/pin_x64.exp"
grep -qE "xor r10d, r15d" "$TMP/pin_x64.exp"
grep -qE "^pins:[[:space:]]+state=r15$" "$TMP/pin_x64.map" || { echo "FAIL: --map missing pins: state=r15" >&2; cat "$TMP/pin_x64.map" >&2; exit 1; }
echo "  PASS: x86-64 pin_basic = $(wc -c < "$TMP/pin_x64.bin") bytes, matches golden, --expand & --map"

# 13b. pin across two modules via import
"$KY" build --target aapcs64 --map "$TMP/pin_imp_a64.map" "$FIX/pin_import.asm" -o "$TMP/pin_imp_a64.bin"
"$SEED" build --target aarch64 "$FIX/pin_import_golden_a64.asm" -o "$TMP/pin_imp_golden_a64.bin"
cmp "$TMP/pin_imp_a64.bin" "$TMP/pin_imp_golden_a64.bin"
grep -qE "^pins:[[:space:]]+state=x28$" "$TMP/pin_imp_a64.map"
"$KY" build --target sysv_x64 --map "$TMP/pin_imp_x64.map" "$FIX/pin_import.asm" -o "$TMP/pin_imp_x64.bin"
"$SEED" build --target x86 "$FIX/pin_import_golden_x64.asm" -o "$TMP/pin_imp_golden_x64.bin"
cmp "$TMP/pin_imp_x64.bin" "$TMP/pin_imp_golden_x64.bin"
grep -qE "^pins:[[:space:]]+state=r15$" "$TMP/pin_imp_x64.map"
echo "  PASS: pin across two modules via import matches goldens & --map on both profiles"

# 13c. Contracts naming the pin (advise --contracts --strict)
for prof in aapcs64 sysv_x64; do
    for fix in "$FIX/pin_basic.asm" "$FIX/pin_import.asm"; do
        out="$("$KY" check --target "$prof" --contracts "$fix")"
        echo "$out" | grep -q "\[PROVEN  \]" || { echo "FAIL: advise did not PROVE $fix under $prof" >&2; echo "$out" >&2; exit 1; }
        echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || { echo "FAIL: advise reported findings for $fix under $prof" >&2; echo "$out" >&2; exit 1; }
        echo "  PASS: advise --target $prof --contracts --strict $fix -> PROVEN (0 findings)"
    done
done

# 13d. Pin cross-arch reservation & assert_distinct checks (rejected on both targets)
for prof in aapcs64 sysv_x64; do
    expect_fail "pin non-preserved AArch64 reg ($prof)" "not a preserved GP register" \
        "$KY" build --target "$prof" "$FIX/neg_pin_non_preserved_a64.asm"
    expect_fail "pin non-preserved x86-64 reg ($prof)" "not a preserved GP register" \
        "$KY" build --target "$prof" "$FIX/neg_pin_non_preserved_x64.asm"
    expect_fail "pin duplicate name ($prof)" "duplicate pin name 'state'" \
        "$KY" build --target "$prof" "$FIX/neg_pin_dup_name.asm"
    expect_fail "pin duplicate register ($prof)" "already pinned by 'a'" \
        "$KY" build --target "$prof" "$FIX/neg_pin_dup_reg.asm"
    expect_fail "let direct to pin ($prof)" "reserved by pin 'state'" \
        "$KY" build --target "$prof" "$FIX/neg_pin_let_direct.asm"
    expect_fail "let shadowing pin name ($prof)" "conflicts with pinned register" \
        "$KY" build --target "$prof" "$FIX/neg_pin_let_shadow.asm"
    expect_fail "pin missing profile at first use ($prof)" "no binding for (active|portable) ABI 'sysv_x64'" \
        "$KY" build --target "$prof" "$FIX/neg_pin_missing_profile.asm"
    expect_fail "let @ abi.s5 under r15 pin ($prof)" "register r15 \(abi\.s5\) is reserved by pin 'state' on sysv_x64" \
        "$KY" build --target "$prof" "$FIX/neg_pin_role_s5.asm"
    expect_fail "frame save abi.s5 under r15 pin ($prof)" "register r15 \(abi\.s5\) is reserved by pin 'state' on sysv_x64" \
        "$KY" build --target "$prof" "$FIX/neg_pin_frame_save.asm"
    expect_fail "assert_distinct pin(x19) vs abi.s0 ($prof)" "both resolve to x19 on aapcs64" \
        "$KY" build --target "$prof" "$FIX/pin_assert_distinct.asm"
done

echo "=== 14. WP0-A recipes: addr.near, addr_stack, tail_invoke, invoke_ind, tail_invoke_ind ==="
for base in addr_near addr_stack tail_invoke invoke_ind; do
    "$KY" build --target aapcs64 "$FIX/${base}.asm" -o "$TMP/${base}_a64.bin"
    "$SEED" build --target aarch64 "$FIX/${base}_golden_a64.asm" -o "$TMP/${base}_gold_a64.bin"
    if ! cmp -s "$TMP/${base}_a64.bin" "$TMP/${base}_gold_a64.bin"; then
        echo "FAIL: AArch64 ${base}.asm differs from golden" >&2
        exit 1
    fi
    "$KY" build --target sysv_x64 "$FIX/${base}.asm" -o "$TMP/${base}_x64.bin"
    "$SEED" build --target x86 "$FIX/${base}_golden_x64.asm" -o "$TMP/${base}_gold_x64.bin"
    if ! cmp -s "$TMP/${base}_x64.bin" "$TMP/${base}_gold_x64.bin"; then
        echo "FAIL: x86-64 ${base}.asm differs from golden" >&2
        exit 1
    fi
    echo "  PASS: ${base} matches seed goldens (AArch64=$(wc -c < "$TMP/${base}_a64.bin")B, x86-64=$(wc -c < "$TMP/${base}_x64.bin")B)"
done

# expand checks for WP0-A recipes
"$KY" expand --target aapcs64 "$FIX/addr_near.asm" > "$TMP/an_a64.exp"
grep -q "adr x9," "$TMP/an_a64.exp"
grep -q "adr x10," "$TMP/an_a64.exp"
"$KY" expand --target sysv_x64 "$FIX/addr_near.asm" > "$TMP/an_x64.exp"
grep -q "lea r10," "$TMP/an_x64.exp"
grep -q "lea r11," "$TMP/an_x64.exp"
"$KY" expand --target aapcs64 "$FIX/addr_stack.asm" > "$TMP/as_a64.exp"
grep -q "add x9, sp," "$TMP/as_a64.exp"
grep -q "add x10, sp," "$TMP/as_a64.exp"
"$KY" expand --target sysv_x64 "$FIX/addr_stack.asm" > "$TMP/as_x64.exp"
grep -q "lea r10, \[rsp" "$TMP/as_x64.exp"
grep -q "lea r11, \[rsp" "$TMP/as_x64.exp"
"$KY" expand --target aapcs64 "$FIX/invoke_ind.asm" > "$TMP/ii_a64.exp"
grep -q "blr x9" "$TMP/ii_a64.exp"
grep -q "br x9" "$TMP/ii_a64.exp"
"$KY" expand --target sysv_x64 "$FIX/invoke_ind.asm" > "$TMP/ii_x64.exp"
grep -q "call r10" "$TMP/ii_x64.exp"
grep -q "jmp r10" "$TMP/ii_x64.exp"
echo "  PASS: WP0-A --expand sequences verified on both targets"

# Contracts: PROVEN for addr_near, addr_stack, tail_invoke; conservative UNPROVEN for invoke_ind/tail_invoke_ind
for abi in aapcs64 sysv_x64; do
    for fx in "$FIX/addr_near.asm" "$FIX/addr_stack.asm" "$FIX/tail_invoke.asm"; do
        out="$("$KY" check --target "$abi" --contracts "$fx")"
        if ! printf '%s\n' "$out" | grep -q '\[PROVEN  \]' || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
            echo "FAIL: advise --target $abi --contracts --strict $fx" >&2
            printf '%s\n' "$out" >&2
            exit 1
        fi
        echo "  PASS: advise --target $abi --contracts --strict $fx -> PROVEN (0 findings)"
    done
    out_ind="$("$KY" advise --target "$abi" --contracts "$FIX/invoke_ind.asm" 2>&1 || true)"
    if ! printf '%s\n' "$out_ind" | grep -q '\[UNPROVEN\].*call_ind_demo.*indirect control transfer cannot be statically verified'; then
        echo "FAIL: invoke_ind call_ind_demo not reported as conservative UNPROVEN ($abi)" >&2
        printf '%s\n' "$out_ind" >&2
        exit 1
    fi
    if ! printf '%s\n' "$out_ind" | grep -q '\[UNPROVEN\].*tail_ind_demo.*indirect control transfer cannot be statically verified'; then
        echo "FAIL: invoke_ind tail_ind_demo not reported as conservative UNPROVEN ($abi)" >&2
        printf '%s\n' "$out_ind" >&2
        exit 1
    fi
    echo "  PASS: advise --target $abi --contracts invoke_ind.asm -> conservative UNPROVEN for blr/br/call/jmp reg"
done

# WP0-A negative fixtures
expect_fail "addr.near out of +/-1 MiB range (aapcs64)" "unknown or unsupported AArch64" "$KY" build --target aapcs64 "$FIX/neg_addr_near_oob.asm"
for abi in aapcs64 sysv_x64; do
    expect_fail "addr.near physical reg ($abi)" "physical register not allowed in portable block outside native arm" "$KY" build --target "$abi" "$FIX/neg_addr_near_phys.asm"
    expect_fail "addr.near :32 rejected ($abi)" "64-bit '@alias' operand required" "$KY" build --target "$abi" "$FIX/neg_addr_near_w32.asm"
    expect_fail "addr_stack outside frame ($abi)" "'addr_stack' is only valid inside a 'frame' block" "$KY" build --target "$abi" "$FIX/neg_addr_stack_outside_frame.asm"
    expect_fail "addr_stack offset oob ($abi)" "stack address offset outside active frame locals" "$KY" build --target "$abi" "$FIX/neg_addr_stack_oob.asm"
    expect_fail "addr_stack offset neg ($abi)" "stack address offset outside active frame locals" "$KY" build --target "$abi" "$FIX/neg_addr_stack_neg.asm"
    expect_fail "addr_stack physical reg ($abi)" "physical register not allowed in portable block outside native arm" "$KY" build --target "$abi" "$FIX/neg_addr_stack_phys.asm"
    expect_fail "tail_invoke inside frame ($abi)" "portable 'tail_invoke' is not allowed inside a 'frame' block" "$KY" build --target "$abi" "$FIX/neg_tail_invoke_in_frame.asm"
    expect_fail "tail_invoke physical reg ($abi)" "physical register not allowed in portable block outside native arm" "$KY" build --target "$abi" "$FIX/neg_tail_invoke_phys.asm"
    expect_fail "invoke_ind without align 16 ($abi)" "portable 'invoke_ind' inside 'frame' requires 'align 16'" "$KY" build --target "$abi" "$FIX/neg_invoke_ind_no_align.asm"
    expect_fail "invoke_ind physical reg ($abi)" "physical register not allowed in portable block outside native arm" "$KY" build --target "$abi" "$FIX/neg_invoke_ind_phys.asm"
    expect_fail "tail_invoke_ind inside frame ($abi)" "portable 'tail_invoke_ind' is not allowed inside a 'frame' block" "$KY" build --target "$abi" "$FIX/neg_tail_invoke_ind_in_frame.asm"
    expect_fail "tail_invoke_ind physical reg ($abi)" "physical register not allowed in portable block outside native arm" "$KY" build --target "$abi" "$FIX/neg_tail_invoke_ind_phys.asm"
done

# WP0-A elf64-obj relocation checks + native x86-64 link & run
"$KY" build --target aapcs64 --emit obj "$FIX/addr_near_obj.asm" -o "$TMP/addr_near_a64.o"
"$KY" build --target sysv_x64 --emit obj "$FIX/addr_near_obj.asm" -o "$TMP/addr_near_x64.o"
"$SEED" build --target aapcs64 --emit obj "$FIX/addr_near_obj.asm" -o "$TMP/addr_near_seed_a64.o"
"$SEED" build --target sysv_x64 --emit obj "$FIX/addr_near_obj.asm" -o "$TMP/addr_near_seed_x64.o"
cmp "$TMP/addr_near_a64.o" "$TMP/addr_near_seed_a64.o"
cmp "$TMP/addr_near_x64.o" "$TMP/addr_near_seed_x64.o"
readelf -rW "$TMP/addr_near_a64.o" | grep -q "R_AARCH64_ADR_PREL_LO21.*ext_value"
readelf -rW "$TMP/addr_near_a64.o" | grep -q "R_AARCH64_ADR_PREL_LO21.*\.rodata"
readelf -rW "$TMP/addr_near_x64.o" | grep -q "R_X86_64_PC32.*ext_value"
readelf -rW "$TMP/addr_near_x64.o" | grep -q "R_X86_64_PC32.*\.rodata"
echo "  PASS: elf64-obj addr.near relocations verified (R_AARCH64_ADR_PREL_LO21 / R_X86_64_PC32) + seed byte-identical"

if [ "$(uname -m)" = "x86_64" ] && command -v ld >/dev/null 2>&1; then
    cat > "$TMP/addr_near_main.asm" <<'EOF'
bits 64
extern get_ext_addr, function
extern get_local_addr, function
export ext_value, object
export _start, function

region data, alloc, write, align=8
ext_value:
    qword 42
end

region text, alloc, exec
_start:
    call get_ext_addr
    mov rbx, [rax]
    call get_local_addr
    movzx rcx, byte [rax]
    // exit code = (ext_value == 42 && local_msg[0] == 's') ? 0 : 1
    xor rdi, rdi
    cmp rbx, 42
    jne .fail
    cmp rcx, 115
    jne .fail
    jmp .exit
.fail:
    mov rdi, 1
.exit:
    mov rax, 60
    syscall
end
EOF
    "$KY" build --target sysv_x64 --emit obj "$TMP/addr_near_main.asm" -o "$TMP/addr_near_main.o"
    ld "$TMP/addr_near_main.o" "$TMP/addr_near_x64.o" -o "$TMP/addr_near_test"
    "$TMP/addr_near_test"
    echo "  PASS: elf64-obj addr.near linked with ld and executed natively on x86-64"
fi

echo "=== 15. WP0-B extended core ops (logical imm, *=, -d/~d, >>>=, sext/zext) ==="
for fix in core_ops_ext sext_all_roles; do
    "$KY" build --target aapcs64 "$FIX/$fix.asm" -o "$TMP/${fix}_a64.bin"
    "$SEED" build --target aarch64 "$FIX/${fix}_golden_a64.asm" -o "$TMP/${fix}_golden_a64.bin"
    cmp "$TMP/${fix}_a64.bin" "$TMP/${fix}_golden_a64.bin"
    "$KY" build --target sysv_x64 "$FIX/$fix.asm" -o "$TMP/${fix}_x64.bin"
    "$SEED" build --target x86 "$FIX/${fix}_golden_x64.asm" -o "$TMP/${fix}_golden_x64.bin"
    cmp "$TMP/${fix}_x64.bin" "$TMP/${fix}_golden_x64.bin"
    echo "  PASS: $fix matches seed goldens (AArch64=$(wc -c < "$TMP/${fix}_a64.bin")B, x86-64=$(wc -c < "$TMP/${fix}_x64.bin")B)"
done

for prof in aapcs64 sysv_x64; do
    out="$("$KY" check --target "$prof" --contracts "$FIX/core_ops_ext.asm")"
    echo "$out" | grep -q "\[PROVEN  \]" || { echo "FAIL: advise did not PROVE core_ops_ext under $prof" >&2; echo "$out" >&2; exit 1; }
    echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || { echo "FAIL: advise reported findings for core_ops_ext under $prof" >&2; echo "$out" >&2; exit 1; }
    echo "  PASS: advise --target $prof --contracts --strict core_ops_ext.asm -> PROVEN (0 findings)"

    expect_fail "logical imm 0 ($prof)" "cannot be encoded on AArch64" \
        "$KY" build --target "$prof" "$FIX/neg_log_imm_zero.asm"
    expect_fail "logical imm -1 ($prof)" "cannot be encoded on AArch64" \
        "$KY" build --target "$prof" "$FIX/neg_log_imm_allones.asm"
    expect_fail "logical imm A64-only 0x80000000 ($prof)" "cannot be encoded on x86-64" \
        "$KY" build --target "$prof" "$FIX/neg_log_imm_a64_only.asm"
    expect_fail "logical imm x64-only 5 ($prof)" "cannot be encoded on AArch64" \
        "$KY" build --target "$prof" "$FIX/neg_log_imm_x64_only.asm"
    expect_fail "logical imm neither 0x123456789 ($prof)" "cannot be encoded on x86-64 or AArch64" \
        "$KY" build --target "$prof" "$FIX/neg_log_imm_neither.asm"
    expect_fail "logical imm :32 x64-only 5 ($prof)" "cannot be encoded on AArch64" \
        "$KY" build --target "$prof" "$FIX/neg_log_imm_w32_a64.asm"
    expect_fail "logical imm :32 OOB ($prof)" "cannot be encoded on x86-64 or AArch64" \
        "$KY" build --target "$prof" "$FIX/neg_log_imm_w32_oob.asm"
    expect_fail "unary negate not in-place ($prof)" "must be in-place" \
        "$KY" build --target "$prof" "$FIX/neg_unary_not_inplace.asm"
    expect_fail "unary not not in-place ($prof)" "must be in-place" \
        "$KY" build --target "$prof" "$FIX/neg_not_not_inplace.asm"
    expect_fail "asr shift count 0 ($prof)" "1..width-1" \
        "$KY" build --target "$prof" "$FIX/neg_asr_zero.asm"
    expect_fail "asr :32 shift count 32 ($prof)" "1..width-1" \
        "$KY" build --target "$prof" "$FIX/neg_asr_w32_32.asm"
    expect_fail "mul immediate rejected ($prof)" "malformed assignment" \
        "$KY" build --target "$prof" "$FIX/neg_mul_imm.asm"
    expect_fail "d:32 = sext32(s) rejected ($prof)" "malformed assignment" \
        "$KY" build --target "$prof" "$FIX/neg_sext32_w32.asm"
    expect_fail "sext8 physical register rejected ($prof)" "physical register" \
        "$KY" build --target "$prof" "$FIX/neg_sext_phys.asm"
done

python3 tests/test_portable_log_imm.py

echo "=== 16. Forward-referenced constants in portable operands (two-module, both profiles) ==="
for prof in aapcs64 sysv_x64; do
    "$KY" build --target "$prof" "$FIX/fwdref_pos.asm" -o "$TMP/fwdref_pos_${prof}.bin"
    "$KY" build --target "$prof" "$FIX/fwdref_bwd.asm" -o "$TMP/fwdref_bwd_${prof}.bin"
    cmp "$TMP/fwdref_pos_${prof}.bin" "$TMP/fwdref_bwd_${prof}.bin"
    echo "  PASS: fwdref_pos == fwdref_bwd ($prof, $(wc -c < "$TMP/fwdref_pos_${prof}.bin") bytes)"
    expect_fail "fwdref ALU >4095 ($prof)" "immediate operand out of single-instruction range" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_alu_oob.asm"
    expect_fail "fwdref cmp >4095 ($prof)" "immediate operand out of single-instruction range" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_cmp_oob.asm"
    expect_fail "fwdref mov >65535 ($prof)" "immediate operand out of single-instruction range" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_mov_oob.asm"
    expect_fail "fwdref log imm A64 ($prof)" "cannot be encoded on AArch64" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_log_a64.asm"
    expect_fail "fwdref log imm x64 ($prof)" "cannot be encoded on x86-64" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_log_x64.asm"
    expect_fail "fwdref shift 0 ($prof)" "shift count in portable block must be an integer literal in 1..width-1" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_shift_zero.asm"
    expect_fail "fwdref :32 shift 32 ($prof)" "shift count in portable block must be an integer literal in 1..width-1" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_shift_w32.asm"
    expect_fail "fwdref stack spill OOB ($prof)" "spill offset outside active frame locals" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_stack_oob.asm"
    expect_fail "fwdref addr_stack OOB ($prof)" "stack address offset outside active frame locals" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_addr_stack_oob.asm"
    expect_fail "fwdref undef symbol ($prof)" "error:" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_undef.asm"
    expect_fail "fwdref mem disp OOB ($prof)" "memory displacement out of portable single-instruction range" \
        "$KY" build --target "$prof" "$FIX/neg_fwdref_mem_disp.asm"
done

echo "=== 16. Static-binding-elided copy (:= and :32 :=) ==="
"$KY" build --target aapcs64 "$FIX/copy_elide.asm" -o "$TMP/ce_a64.bin"
"$KY" expand --target aapcs64 "$FIX/copy_elide.asm" > "$TMP/ce_a64.exp"
"$SEED" build --target aarch64 "$FIX/copy_elide_golden_a64.asm" -o "$TMP/ce_gold_a64.bin"
cmp "$TMP/ce_a64.bin" "$TMP/ce_gold_a64.bin"
for pat in \
    "// := elided: x0≡x0.*copy_elide\.asm:32" \
    "// := elided: x0≡x0.*copy_elide\.asm:33" \
    "mov x1, x0.*copy_elide\.asm:34" \
    "// := elided: x28≡x28.*copy_elide\.asm:35" \
    "mov x1, x28.*copy_elide\.asm:36" \
    "mov w1, w0.*copy_elide\.asm:43" \
    "mov w0, w0.*copy_elide\.asm:44" \
    "mov w0, w0.*copy_elide\.asm:45" \
    "// := elided: x0≡x0.*copy_elide\.asm:54"; do
    grep -qE "$pat" "$TMP/ce_a64.exp" || {
        echo "FAIL: AArch64 copy_elide --expand missing /$pat/:" >&2
        cat "$TMP/ce_a64.exp" >&2
        exit 1
    }
done
echo "  PASS: AArch64 copy_elide = $(wc -c < "$TMP/ce_a64.bin") bytes, matches golden & --expand notes"

"$KY" build --target sysv_x64 "$FIX/copy_elide.asm" -o "$TMP/ce_x64.bin"
"$KY" expand --target sysv_x64 "$FIX/copy_elide.asm" > "$TMP/ce_x64.exp"
"$SEED" build --target x86 "$FIX/copy_elide_golden_x64.asm" -o "$TMP/ce_gold_x64.bin"
cmp "$TMP/ce_x64.bin" "$TMP/ce_gold_x64.bin"
for pat in \
    "mov rax, rdi.*copy_elide\.asm:32" \
    "mov rdi, rax.*copy_elide\.asm:33" \
    "mov rsi, rdi.*copy_elide\.asm:34" \
    "// := elided: r15≡r15.*copy_elide\.asm:35" \
    "mov rsi, r15.*copy_elide\.asm:36" \
    "mov esi, edi.*copy_elide\.asm:43" \
    "mov eax, edi.*copy_elide\.asm:44" \
    "mov eax, eax.*copy_elide\.asm:45" \
    "mov rdi, rax.*copy_elide\.asm:54"; do
    grep -qE "$pat" "$TMP/ce_x64.exp" || {
        echo "FAIL: x86-64 copy_elide --expand missing /$pat/:" >&2
        cat "$TMP/ce_x64.exp" >&2
        exit 1
    }
done
echo "  PASS: x86-64 copy_elide = $(wc -c < "$TMP/ce_x64.bin") bytes, matches golden & --expand notes"

for prof in aapcs64 sysv_x64; do
    out="$("$KY" check --target "$prof" --contracts "$FIX/copy_elide.asm")"
    echo "$out" | grep -q "3 proven, 0 violated, 0 unproven, 0 findings" || {
        echo "FAIL: advise copy_elide ($prof) unexpected output:" >&2
        echo "$out" >&2
        exit 1
    }
    echo "  PASS: advise --target $prof --contracts --strict copy_elide.asm -> 3 proven, 0 findings"
done

# Contrast: `d = s` self-copy still emits `mov` and triggers [redundant-move] with `:=` hint
out_eq="$("$KY" advise --target aapcs64 "$FIX/copy_elide_self_eq.asm" || true)"
echo "$out_eq" | grep -q "\[redundant-move\]" || {
    echo "FAIL: advise did not report [redundant-move] for d = s self-copy:" >&2
    echo "$out_eq" >&2
    exit 1
}
echo "$out_eq" | grep -q "use \`:\=\`" || {
    echo "FAIL: [redundant-move] diagnostic did not suggest ':=' for portable do copies:" >&2
    echo "$out_eq" >&2
    exit 1
}
echo "  PASS: d = s self-copy still reports [redundant-move] with ':=' hint on aapcs64"

for prof in aapcs64 sysv_x64; do
    expect_fail ":= phys dst ($prof)" "physical register not allowed in portable block outside native arm" \
        "$KY" build --target "$prof" "$FIX/neg_copy_elide_phys_dst.asm"
    expect_fail ":= phys rhs ($prof)" "physical register not allowed in portable block outside native arm" \
        "$KY" build --target "$prof" "$FIX/neg_copy_elide_phys_rhs.asm"
    expect_fail ":= outside portable ($prof)" "':=' is only allowed inside portable 'do' blocks" \
        "$KY" build --target "$prof" "$FIX/neg_copy_elide_nonport.asm"
    expect_fail ":32 := outside portable ($prof)" "':=' is only allowed inside portable 'do' blocks" \
        "$KY" build --target "$prof" "$FIX/neg_copy_elide_nonport_w32.asm"
    expect_fail ":= imm rhs ($prof)" "malformed assignment right-hand side" \
        "$KY" build --target "$prof" "$FIX/neg_copy_elide_imm.asm"
    expect_fail ":= width mismatch ($prof)" "malformed assignment right-hand side" \
        "$KY" build --target "$prof" "$FIX/neg_copy_elide_width.asm"
done

echo "=== 17. Multi-target matrix verification (check --target sysv_x64,aapcs64) ==="
"$KY" check --target sysv_x64,aapcs64 --contracts "$FIX/strlen.asm" > "$TMP/mat_self.txt"
"$SEED" check --target sysv_x64,aapcs64 --contracts "$FIX/strlen.asm" > "$TMP/mat_seed.txt"
cmp "$TMP/mat_self.txt" "$TMP/mat_seed.txt"
grep -q '^# target: sysv_x64$' "$TMP/mat_self.txt"
grep -q '^# target: aapcs64$' "$TMP/mat_self.txt"
echo "  PASS: check --target sysv_x64,aapcs64 --contracts strlen.asm matches seed byte-for-byte"
if "$KY" check --target sysv_x64,aapcs64 --contracts "$FIX/neg_addr_near_oob.asm" >"$TMP/mat_oob.out" 2>"$TMP/mat_oob.err"; then
    echo "FAIL: matrix check unexpectedly passed neg_addr_near_oob.asm" >&2
    exit 1
fi
echo "  PASS: matrix check caught AArch64 addr.near OOB even when sysv_x64 listed first"
if "$KY" check --target aapcs64,aapcs64 "$FIX/strlen.asm" >"$TMP/mat_dup.out" 2>"$TMP/mat_dup.err"; then
    echo "FAIL: matrix check unexpectedly accepted duplicate targets" >&2
    exit 1
fi
echo "  PASS: matrix check rejected duplicate targets"

echo "=== 18. Wide PC-relative addr / addr.page / addr.far inside portable do...end (#35) ==="
cat > "$TMP/wide_flat.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x400000
contract get_far
    inputs    none
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1
    stack_max 0
    stack_net 0
end
get_far:
    do
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        addr @r0, far_data + 16
        addr.page @t0, far_data
        addr.far @t1, .local_far
        ret
    end
align 0x1000
fill 0x200000, 0
.local_far:
    qword 42
far_data:
    qword 0x1122334455667788
    qword 0x99aabbccddeeff00
    qword 0xdeadbeefcafebabe
EOF
"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/wide_flat.asm" > "$TMP/wide_chk.out"
test "$(grep -c '1 proven, 0 violated, 0 unproven, 0 findings' "$TMP/wide_chk.out")" -eq 2
"$KY" build --target aapcs64 "$TMP/wide_flat.asm" -o "$TMP/wide_a64.bin"
"$KY" build --target sysv_x64 "$TMP/wide_flat.asm" -o "$TMP/wide_x64.bin"
head -c 28 "$TMP/wide_a64.bin" > "$TMP/wide_a64_head.bin"
"$KY" disasm --target aapcs64 --org 0x400000 "$TMP/wide_a64_head.bin" > "$TMP/wide_a64.dis"
grep -q 'adrp x0, 0x601000' "$TMP/wide_a64.dis"
grep -q 'add x0, x0, 0x18' "$TMP/wide_a64.dis"
grep -q 'adrp x9, 0x601000' "$TMP/wide_a64.dis"
grep -q 'adrp x10, 0x601000' "$TMP/wide_a64.dis"

cat > "$TMP/wide_obj.asm" <<'EOF'
extern ext_sym
export load_ext
if_arch x86
    bits 64
end
region text, alloc, exec, align=16
load_ext:
    do
        let r0 @ abi.ret0
        addr @r0, ext_sym + 24
        ret
    end
end
EOF
"$KY" build --target aapcs64 --emit obj "$TMP/wide_obj.asm" -o "$TMP/wide_a64.o"
"$KY" build --target sysv_x64 --emit obj "$TMP/wide_obj.asm" -o "$TMP/wide_x64.o"
readelf -rW "$TMP/wide_a64.o" | grep -q 'R_AARCH64_ADR_PREL_PG_HI21.*ext_sym + 18'
readelf -rW "$TMP/wide_a64.o" | grep -q 'R_AARCH64_ADD_ABS_LO12_NC.*ext_sym + 18'
readelf -rW "$TMP/wide_x64.o" | grep -q 'R_X86_64_PC32.*ext_sym'

cat > "$TMP/wide_cb.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x400000
contract cb_fn
    callback
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  none
    stack_max 0
    stack_net 0
end
struct S
    fn_p: u64    // advise:callback cb_fn
end
contract my_cb
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  none
    stack_max 0
    stack_net 0
end
my_cb:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        r0 := a0
        ret
    end
contract store_cb
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0
    stack_max 0
    stack_net 0
end
store_cb:
    do
        let s @ abi.arg0, t0 @ abi.t0
        addr @t0, my_cb
        mem64[s + S.fn_p] = t0
        ret
    end
EOF
"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/wide_cb.asm" > "$TMP/wide_cb.out"
test "$(grep -c '2 proven, 0 violated, 0 unproven, 0 findings' "$TMP/wide_cb.out")" -eq 2
echo "  PASS: portable addr / addr.page / addr.far verified (>2 MiB flat, ELF64 obj relocs, callback-slot PROVEN on both targets)"

echo "=== 19. Bitwise XOR assignment (^= and d = d ^ rhs) in portable do...end (#59) ==="
cat > "$TMP/xor_caret.asm" <<'EOF'
if_arch x86
    bits 64
end
contract xor_ops
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
xor_ops:
    do
        let dst @ abi.arg0, src @ abi.arg1, r0 @ abi.ret0
        dst ^= src
        dst:32 ^= src:32
        dst ^= 1
        dst ^= 0xff
        dst:32 ^= 0x55555555
        dst = dst ^ src
        dst = dst ^ 1
        dst:32 = dst:32 ^ src:32
        dst:32 = dst:32 ^ 0x55555555
        r0 := dst
        ret
    end
EOF
cat > "$TMP/xor_tilde.asm" <<'EOF'
if_arch x86
    bits 64
end
contract xor_ops
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
xor_ops:
    do
        let dst @ abi.arg0, src @ abi.arg1, r0 @ abi.ret0
        dst ~= src
        dst:32 ~= src:32
        dst ~= 1
        dst ~= 0xff
        dst:32 ~= 0x55555555
        dst = dst ~ src
        dst = dst ~ 1
        dst:32 = dst:32 ~ src:32
        dst:32 = dst:32 ~ 0x55555555
        r0 := dst
        ret
    end
EOF
"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/xor_caret.asm" > "$TMP/xor_chk.out"
test "$(grep -c '1 proven, 0 violated, 0 unproven, 0 findings' "$TMP/xor_chk.out")" -eq 2
for prof in sysv_x64 aapcs64; do
    "$KY" build --target "$prof" "$TMP/xor_caret.asm" -o "$TMP/xor_caret_${prof}.bin"
    "$KY" build --target "$prof" "$TMP/xor_tilde.asm" -o "$TMP/xor_tilde_${prof}.bin"
    cmp "$TMP/xor_caret_${prof}.bin" "$TMP/xor_tilde_${prof}.bin"
    echo "  PASS: ^= / d = d ^ rhs matches ~= / d = d ~ rhs byte-for-byte on $prof ($(wc -c < "$TMP/xor_caret_${prof}.bin") bytes)"
done

cat > "$TMP/xor_neg_m1.asm" <<'EOF'
f:
    do
        let dst @ abi.arg0
        dst ^= -1
        ret
    end
EOF
cat > "$TMP/xor_neg_badimm.asm" <<'EOF'
f:
    do
        let dst @ abi.arg0
        dst ^= 0x12345
        ret
    end
EOF
cat > "$TMP/xor_neg_twoaddr.asm" <<'EOF'
f:
    do
        let dst @ abi.arg0, src @ abi.arg1
        dst = src ^ 1
        ret
    end
EOF
for prof in sysv_x64 aapcs64; do
    expect_fail "xor ^= -1 invalid AArch64 logical imm ($prof)" "logical immediate cannot be encoded on AArch64" \
        "$KY" build --target "$prof" "$TMP/xor_neg_m1.asm"
    expect_fail "xor ^= 0x12345 invalid AArch64 logical imm ($prof)" "logical immediate cannot be encoded on AArch64" \
        "$KY" build --target "$prof" "$TMP/xor_neg_badimm.asm"
    expect_fail "xor d = s ^ 1 two-address rule ($prof)" "binary operation.*destination" \
        "$KY" build --target "$prof" "$TMP/xor_neg_twoaddr.asm"
done

echo "=== Nested repeat/if alias-clobber summary (Issue #62) ==="
cat > "$TMP/al_repeat_ok.asm" <<'EOF'
if_arch x86
    bits 64
end
contract helper
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract f_ok
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.lr, flags
    stack_max 32
    stack_net 0
end
helper:
    do
        let a0 @ abi.arg0, res @ abi.ret0
        res := a0
        ret
    end
f_ok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, align 16
            res = 0
            a0 = a1
            while a0 ~= 0 do
                if a1 ~= 0 then
                    repeat
                        a0 = a1
                        invoke helper
                    until res ~= 1
                    if res == 0 then
                        a1 = 0
                    end
                end
                a0 = a1
            end
            res = 0
        end
        ret
    end
EOF
"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/al_repeat_ok.asm" > "$TMP/al_rep_ok.out"
test "$(grep -c '2 proven, 0 violated, 0 unproven, 0 findings' "$TMP/al_rep_ok.out")" -eq 2
echo "  PASS: unconditional inner repeat invoke shields post-until read in outer loop"

cat > "$TMP/al_repeat_brk.asm" <<'EOF'
if_arch x86
    bits 64
end
contract helper
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract f_brk
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.lr, flags
    stack_max 32
    stack_net 0
end
helper:
    do
        let a0 @ abi.arg0, res @ abi.ret0
        res := a0
        ret
    end
f_brk:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, align 16
            res = 0
            a0 = a1
            while a0 ~= 0 do
                repeat
                    if a1 == 2 then
                        break
                    end
                    invoke helper
                until res ~= 1
                if res == 0 then
                    a1 = 0
                end
                a0 = a1
            end
        end
        ret
    end
EOF
if "$KY" check --target aapcs64 --contracts "$TMP/al_repeat_brk.asm" > "$TMP/al_rep_brk.out" 2>&1; then
    echo "FAIL: repeat-with-break bypass should still trigger [alias-clobber]"
    exit 1
fi
grep -q '\[alias-clobber\]' "$TMP/al_rep_brk.out"
echo "  PASS: repeat-with-break bypass still flags [alias-clobber]"

cat > "$TMP/al_if_bypass.asm" <<'EOF'
if_arch x86
    bits 64
end
contract helper
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract f_if
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.lr, flags
    stack_max 32
    stack_net 0
end
helper:
    do
        let a0 @ abi.arg0, res @ abi.ret0
        res := a0
        ret
    end
f_if:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, align 16
            res = 0
            a0 = a1
            while a0 ~= 0 do
                if a1 ~= 0 then
                    invoke helper
                end
                if res == 0 then
                    a1 = 0
                end
                a0 = a1
            end
        end
        ret
    end
EOF
if "$KY" check --target aapcs64 --contracts "$TMP/al_if_bypass.asm" > "$TMP/al_if_byp.out" 2>&1; then
    echo "FAIL: 1-armed if bypass should still trigger [alias-clobber]"
    exit 1
fi
grep -q '\[alias-clobber\]' "$TMP/al_if_byp.out"
echo "  PASS: 1-armed if bypass still flags [alias-clobber]"

echo "PASS: all portable assembly milestone-1, milestone-2, pin, WP0-A, WP0-B, fwdref & copy-elide tests succeeded!"
