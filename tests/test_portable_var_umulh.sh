#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source tests/test_common.sh

SAPPHIRE="${SAPPHIRE:-./sapphire}"
FIX="tests/fixtures/portable"
ALL6="sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_varops.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

expect_fail() {
	local desc="$1"
	local target="$2"
	local pat="$3"
	local src="$4"
	local err="$TMP/neg.err"
	if "$SAPPHIRE" build --target "$target" "$src" -o "$TMP/neg.bin" >"$TMP/neg.out" 2>"$err"; then
		echo "FAIL: expected failure for [$desc] ($target), but build succeeded" >&2
		exit 1
	fi
	if ! grep -qiE "$pat" "$err"; then
		echo "FAIL: [$desc] ($target) diagnostic did not match /$pat/:" >&2
		cat "$err" >&2
		exit 1
	fi
	echo "  PASS (neg $target): $desc"
}

echo "=== 1. Variable shift + umulh contract checks and builds across all 6 ABIs ==="
for abi in $ALL6; do
	out="$("$SAPPHIRE" check --target "$abi" --contracts "$FIX/var_ops_6abi.asm")"
	if ! printf '%s\n' "$out" | grep -q '8 proven, 0 violated, 0 unproven, 0 findings'; then
		echo "FAIL: contract check failed on $abi:" >&2
		printf '%s\n' "$out" >&2
		exit 1
	fi
	"$SAPPHIRE" build --target "$abi" "$FIX/var_ops_6abi.asm" -o "$TMP/var_ops_${abi}.bin"
	if [ ! -s "$TMP/var_ops_${abi}.bin" ]; then
		echo "FAIL: empty image for $abi" >&2
		exit 1
	fi
done
cmp "$TMP/var_ops_sysv_x64.bin" "$TMP/var_ops_darwin_x64.bin"
cmp "$TMP/var_ops_aapcs64.bin" "$TMP/var_ops_darwin_a64.bin"
cmp "$TMP/var_ops_aapcs64.bin" "$TMP/var_ops_win64_a64.bin"
echo "  PASS: 8 contracts proven and clean builds on all 6 ABIs (LP64 x64 and A64 variants byte-identical)"

for abi in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" check --profile strict --target "$abi" "$FIX/var_ops_6abi.asm")"
	if ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
		echo "FAIL: strict check findings on $abi:" >&2
		printf '%s\n' "$out" >&2
		exit 1
	fi
done
echo "  PASS: strict check (contracts + lint + fmt) clean on sysv_x64 and aapcs64"

echo "=== 2. Expand oracle: exact shift/umulh sequences ==="
"$SAPPHIRE" expand --target aapcs64 "$FIX/var_ops_6abi.asm" -o "$TMP/var_ops_a64.exp"
"$SAPPHIRE" expand --target sysv_x64 "$FIX/var_ops_6abi.asm" -o "$TMP/var_ops_x64.exp"

for pat in \
	'\blsl x[0-9]+, x[0-9]+, x[0-9]+' \
	'\blsr x[0-9]+, x[0-9]+, x[0-9]+' \
	'\basr x[0-9]+, x[0-9]+, x[0-9]+' \
	'\blsl w[0-9]+, w[0-9]+, w[0-9]+' \
	'\blsr w[0-9]+, w[0-9]+, w[0-9]+' \
	'\basr w[0-9]+, w[0-9]+, w[0-9]+' \
	'\bumulh x[0-9]+, x[0-9]+, x[0-9]+'; do
	grep -qE "$pat" "$TMP/var_ops_a64.exp" || {
		echo "FAIL: AArch64 expand missing /$pat/:" >&2
		cat "$TMP/var_ops_a64.exp" >&2
		exit 1
	}
done

for pat in \
	'\bpush rcx' \
	'\bpop rcx' \
	'\bxchg rcx, ' \
	'\bshl (e|r)[a-z0-9]+, cl' \
	'\bshr (e|r)[a-z0-9]+, cl' \
	'\bsar (e|r)[a-z0-9]+, cl' \
	'\bmul (r[a-z0-9]+)' \
	'\bpush rax' \
	'\bpop rdx'; do
	grep -qE "$pat" "$TMP/var_ops_x64.exp" || {
		echo "FAIL: x86-64 expand missing /$pat/:" >&2
		cat "$TMP/var_ops_x64.exp" >&2
		exit 1
	}
done
if grep -qE '\bumulh\b' "$TMP/var_ops_x64.exp"; then
	echo "FAIL: x86-64 expand unexpectedly contains umulh" >&2
	exit 1
fi
echo "  PASS: AArch64 uses lsl/lsr/asr/umulh; x86-64 uses safe rcx save/restore, cl shifts, and mul high-half lowering"

echo "=== 3. Runtime oracle: native x86-64 and AArch64 (QEMU) ==="
for abi in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" check --profile strict --target "$abi" "$FIX/var_ops_runtime.asm")"
	if ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
		echo "FAIL: runtime fixture strict check findings on $abi:" >&2
		printf '%s\n' "$out" >&2
		exit 1
	fi
done
"$SAPPHIRE" build --target sysv_x64 "$FIX/var_ops_runtime.asm" -o "$TMP/var_ops_x64"
"$SAPPHIRE" build --target aapcs64 "$FIX/var_ops_runtime.asm" -o "$TMP/var_ops_a64"
chmod +x "$TMP/var_ops_x64" "$TMP/var_ops_a64"

if [ "$HOST_ARCH" = x86_64 ] || [ -n "${X64_QEMU:-}" ]; then
	run_x64 "$TMP/var_ops_x64"
	echo "  PASS: sysv_x64 runtime oracle ($([ "$HOST_ARCH" = x86_64 ] && echo NATIVE || echo EMULATED))"
else
	echo "  SKIP: sysv_x64 runtime (no x86-64 host/qemu)"
fi

if [ "$HOST_ARCH" = aarch64 ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$TMP/var_ops_a64"
	echo "  PASS: aapcs64 runtime oracle ($([ "$HOST_ARCH" = aarch64 ] && echo NATIVE || echo EMULATED))"
else
	echo "  SKIP: aapcs64 runtime (qemu-aarch64 not installed)"
fi

echo "=== 4. Negative diagnostics for variable shift widths and umulh shape ==="
for abi in sysv_x64 aapcs64; do
	expect_fail "LSH :32 with 64-bit count" "$abi" "width" "$FIX/neg_var_shift_width_dst.asm"
	expect_fail ">>s= with :32 count on 64-bit dest" "$abi" "width" "$FIX/neg_var_shift_width_rhs.asm"
	expect_fail "umulh :32 destination" "$abi" "32-bit view" "$FIX/neg_umulh_w32_dst.asm"
	expect_fail "umulh :32 source" "$abi" "32-bit view" "$FIX/neg_umulh_w32_src.asm"
	expect_fail "umulh missing second operand" "$abi" "malformed umulh" "$FIX/neg_umulh_shape.asm"
done

echo '=== 5. Scratch saves preserve the undefined state of call-clobbered registers ==='
cat > "$TMP/save.asm" <<'EOF'
contract invalidate
	inputs none
	outputs none
	clobbers rax, rcx, rdx
	stack_net 0
end
invalidate:
	ret
contract after_call
	inputs none
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
after_call:
	do
		let value @ abi.t0, count @ abi.t1, answer @ abi.ret0
		frame save abi.lr, align 16
			invoke invalidate
			value = 51
			count = 3
			value >>= count
			value = umulh(value, count)
			answer = value
		end
		ret
	end
EOF
"$SAPPHIRE" check --contracts -t sysv_x64 "$TMP/save.asm"
for reg in rcx rax rdx; do
	sed "s/answer = value/if_arch x86_64\nmov @answer, $reg\nelseif_arch aarch64\nmov @answer, @value\nend/" "$TMP/save.asm" > "$TMP/reuse.asm"
	if "$SAPPHIRE" check --contracts -t sysv_x64 "$TMP/reuse.asm" > "$TMP/report" 2>&1; then
		echo "FAIL: $reg treated as defined after scratch restore" >&2
		exit 1
	fi
	grep -E "unspecified register $reg .*clobbered by invalidate" "$TMP/report"
done
echo "PASS: all portable variable shift and umulh tests succeeded!"
