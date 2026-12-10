#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

KY="./sapphire"

expect_fail_diag() {
    local label="$1"
    local file="$2"
    shift 2
    # Remaining args: --target flags, then "--", then expected substrings
    local flags=()
    while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
        flags+=("$1")
        shift
    done
    shift # consume "--"

    if "$KY" build "${flags[@]}" "$file" -o "$TMP/out.bin" 2>"$TMP/err"; then
        echo "FAIL ($label): expected assembly failure, but succeeded"
        exit 1
    fi
    for sub in "$@"; do
        if ! grep -Fq "$sub" "$TMP/err"; then
            echo "FAIL ($label): diagnostic missing '$sub'"
            echo "--- stderr ---"
            cat "$TMP/err"
            exit 1
        fi
    done
}

echo "=== 1. Motivating Example (addr_in @ abi.arg0, result @ abi.ret0) ==="
cat > "$TMP/motivating.asm" <<'EOF'
bits 64
load_or_zero:
    do native
        let addr_in @ abi.arg0, result @ abi.ret0
        assert_distinct addr_in, result
        result = 0
        result = mem64[addr_in]
    end
    ret
EOF

"$KY" build --target sysv_x64 "$TMP/motivating.asm" -o "$TMP/mot_x64.bin"
expect_fail_diag "motivating aapcs64" "$TMP/motivating.asm" --target aapcs64 -- \
    "addr_in" "result" "x0" "aapcs64"
echo "PASS: motivating example passes on sysv_x64 and fails on aapcs64 with clear diagnostic"

echo "=== 2. ABI Role Cross-Target Collisions (ret1/arg1 vs ret1/arg2) ==="
cat > "$TMP/ret1_arg1.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct abi.ret1, abi.arg1
    end
    ret
EOF
"$KY" build --target sysv_x64 "$TMP/ret1_arg1.asm" -o "$TMP/out.bin"
expect_fail_diag "ret1/arg1 aapcs64" "$TMP/ret1_arg1.asm" --target aapcs64 -- \
    "abi.ret1" "abi.arg1" "x1" "aapcs64"

cat > "$TMP/ret1_arg2.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct abi.ret1, abi.arg2
    end
    ret
EOF
"$KY" build --target aapcs64 "$TMP/ret1_arg2.asm" -o "$TMP/out.bin"
expect_fail_diag "ret1/arg2 sysv_x64" "$TMP/ret1_arg2.asm" --target sysv_x64 -- \
    "abi.ret1" "abi.arg2" "rdx" "sysv_x64"
echo "PASS: ret1/arg1 and ret1/arg2 collisions verified"

echo "=== 3. Width-View Collisions (w2/x2, eax/rax, alias + subreg, :32) ==="
cat > "$TMP/w2_x2.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct w2, x2
    end
    ret
EOF
expect_fail_diag "w2/x2 aarch64" "$TMP/w2_x2.asm" --target aarch64 -- \
    "w2" "x2" "aarch64"

cat > "$TMP/alias_w2.asm" <<'EOF'
bits 64
f:
    do native
        let p @ x2
        assert_distinct p, w2
    end
    ret
EOF
expect_fail_diag "p/w2 aapcs64" "$TMP/alias_w2.asm" --target aapcs64 -- \
    "p" "w2" "x2" "aapcs64"

cat > "$TMP/colon32.asm" <<'EOF'
bits 64
f:
    do native
        let p @ x2
        assert_distinct p:32, x2
    end
    ret
EOF
expect_fail_diag "p:32/x2 aapcs64" "$TMP/colon32.asm" --target aapcs64 -- \
    "p:32" "x2" "aapcs64"

cat > "$TMP/eax_rax.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct eax, rax
    end
    ret
EOF
expect_fail_diag "eax/rax x86" "$TMP/eax_rax.asm" --target x86 -- \
    "eax" "rax" "x86_64"

cat > "$TMP/ah_rax.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct ah, rax
    end
    ret
EOF
expect_fail_diag "ah/rax sysv_x64" "$TMP/ah_rax.asm" --target sysv_x64 -- \
    "ah" "rax" "sysv_x64"

cat > "$TMP/eax_rdx_ok.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct eax, rdx
    end
    ret
EOF
"$KY" build --target x86 "$TMP/eax_rdx_ok.asm" -o "$TMP/out.bin"
echo "PASS: width-view collisions verified"

echo "=== 4. Three-Name Form ==="
cat > "$TMP/three_ok.asm" <<'EOF'
bits 64
f:
    do native
        let a @ abi.arg0, b @ abi.arg1, c @ abi.arg2
        assert_distinct a, b, c
    end
    ret
EOF
"$KY" build --target sysv_x64 "$TMP/three_ok.asm" -o "$TMP/out.bin"
"$KY" build --target aapcs64 "$TMP/three_ok.asm" -o "$TMP/out.bin"

cat > "$TMP/three_bad_ac.asm" <<'EOF'
bits 64
f:
    do native
        let a @ abi.arg0, b @ abi.arg1, c @ abi.ret0
        assert_distinct a, b, c
    end
    ret
EOF
"$KY" build --target sysv_x64 "$TMP/three_bad_ac.asm" -o "$TMP/out.bin"
expect_fail_diag "three_bad_ac aapcs64" "$TMP/three_bad_ac.asm" --target aapcs64 -- \
    "a" "c" "x0" "aapcs64"

cat > "$TMP/three_bad_bc.asm" <<'EOF'
bits 64
f:
    do native
        let a @ abi.arg0, b @ abi.arg2, c @ abi.ret1
        assert_distinct a, b, c
    end
    ret
EOF
"$KY" build --target aapcs64 "$TMP/three_bad_bc.asm" -o "$TMP/out.bin"
expect_fail_diag "three_bad_bc sysv_x64" "$TMP/three_bad_bc.asm" --target sysv_x64 -- \
    "b" "c" "rdx" "sysv_x64"
echo "PASS: three-name form verified"

echo "=== 5. Unknown Names & Malformed Forms ==="
cat > "$TMP/unk_ident.asm" <<'EOF'
bits 64
f:
    do native
        let a @ abi.arg0
        assert_distinct a, nope
    end
    ret
EOF
expect_fail_diag "unknown ident" "$TMP/unk_ident.asm" --target sysv_x64 -- "nope"

cat > "$TMP/unk_abi.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct abi.arg6, abi.ret0
    end
    ret
EOF
expect_fail_diag "unavailable abi.arg6 on sysv_x64" "$TMP/unk_abi.asm" --target sysv_x64 -- "abi.arg6"

cat > "$TMP/wrong_arch_reg.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct x0, rax
    end
    ret
EOF
expect_fail_diag "x0 on x86_64" "$TMP/wrong_arch_reg.asm" --target x86 -- "x0"

cat > "$TMP/one_arg.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct rax
    end
    ret
EOF
expect_fail_diag "single operand" "$TMP/one_arg.asm" --target x86 -- "assert_distinct"
echo "PASS: unknown names and malformed forms rejected"

echo "=== 6. Lexical Scope ==="
cat > "$TMP/scope_ok.asm" <<'EOF'
bits 64
f:
    do native
        let outer @ abi.arg0
        if outer ~= 0 then
            let inner @ abi.arg1
            assert_distinct outer, inner
        end
    end
    ret
EOF
"$KY" build --target sysv_x64 "$TMP/scope_ok.asm" -o "$TMP/out.bin"
"$KY" build --target aapcs64 "$TMP/scope_ok.asm" -o "$TMP/out.bin"

cat > "$TMP/scope_oob.asm" <<'EOF'
bits 64
f:
    do native
        let outer @ abi.arg0
        if outer ~= 0 then
            let inner @ abi.arg1
        end
        assert_distinct outer, inner
    end
    ret
EOF
expect_fail_diag "out-of-scope alias" "$TMP/scope_oob.asm" --target sysv_x64 -- "inner"
echo "PASS: lexical scope verified"

echo "=== 7. Zero-Byte Check & expand / --list ==="
cat > "$TMP/zb_without.asm" <<'EOF'
bits 64
sum2:
    do native
        let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
        r = a
        r += b
    end
    ret
EOF

cat > "$TMP/zb_with.asm" <<'EOF'
bits 64
sum2:
    do native
        let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
        assert_distinct a, b
        assert_distinct abi.arg0, abi.arg1, abi.t0
        r = a
        r += b
    end
    ret
EOF

for abi in sysv_x64 aapcs64; do
    "$KY" build --target "$abi" --list "$TMP/lst_no.txt" "$TMP/zb_without.asm" -o "$TMP/no.bin"
    "$KY" expand --target "$abi" "$TMP/zb_without.asm" > "$TMP/exp_no.txt"
    "$KY" build --target "$abi" --list "$TMP/lst_yes.txt" "$TMP/zb_with.asm" -o "$TMP/yes.bin"
    "$KY" expand --target "$abi" "$TMP/zb_with.asm" > "$TMP/exp_yes.txt"
    cmp "$TMP/no.bin" "$TMP/yes.bin" || { echo "FAIL: bytes differ on $abi"; exit 1; }
    if grep -q "assert_distinct" "$TMP/exp_yes.txt"; then
        echo "FAIL: expand emitted assert_distinct on $abi"
        cat "$TMP/exp_yes.txt"
        exit 1
    fi
    if grep -q "assert_distinct" "$TMP/lst_yes.txt"; then
        echo "FAIL: --list emitted assert_distinct on $abi"
        cat "$TMP/lst_yes.txt"
        exit 1
    fi
    # Check identical number of instruction lines in expand
    n_no=$(grep -vc '^#' "$TMP/exp_no.txt" || true)
    n_yes=$(grep -vc '^#' "$TMP/exp_yes.txt" || true)
    if [ "$n_no" != "$n_yes" ]; then
        echo "FAIL: expand line count differs on $abi ($n_no vs $n_yes)"
        exit 1
    fi
done
echo "PASS: zero-byte identity and clean expand/--list verified"

echo "=== 8. check --contracts Unaffected ==="
cat > "$TMP/adv_fix.asm" <<'EOF'
bits 64

contract add_pair
    inputs   abi.arg0, abi.arg1
    outputs  abi.ret0
    clobbers abi.arg1, flags
    stack_max 0
    stack_net 0
end

add_pair:
    do native
        let a @ abi.arg0, b @ abi.arg1, res @ abi.ret0
        assert_distinct a, b
        b += a
        res = b
    end
    ret
EOF

for abi in sysv_x64 aapcs64; do
    "$KY" check --target "$abi" --contracts "$TMP/adv_fix.asm" > "$TMP/adv.out"
    grep -q "PROVEN" "$TMP/adv.out" || { echo "FAIL: check not PROVEN on $abi"; cat "$TMP/adv.out"; exit 1; }
done
echo "PASS: check --contracts unaffected on sysv_x64 and aapcs64"

echo "ALL assert_distinct TESTS PASSED!"
