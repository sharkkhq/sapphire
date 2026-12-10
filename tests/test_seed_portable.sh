#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SEED="./bootstrap/sapphire"
SELF="./sapphire"
FIX="tests/fixtures/portable"

if [ ! -x "$SEED" ] || [ ! -x "$SELF" ]; then
    echo "FAIL: both $SEED and $SELF must be built first"
    exit 1
fi

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_seed_portable.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

SELF_M2="$SELF"

# Counters reported separately for Milestone 1, assert_distinct, Milestone 2, and pin
M1_POS=0; M1_EXP=0; M1_NEG_EXACT=0; M1_NEG_ENC=0
AD_POS=0; AD_EXP=0; AD_NEG_EXACT=0
M2_POS=0; M2_EXP=0; M2_NEG_EXACT=0; M2_ADV=0
PIN_POS=0; PIN_EXP=0; PIN_NEG_EXACT=0; PIN_MAP=0
WP0A_POS=0; WP0A_EXP=0; WP0A_NEG_EXACT=0; WP0A_NEG_ENC=0; WP0A_OBJ=0
FWD_POS=0; FWD_EXP=0; FWD_NEG_EXACT=0; FWD_NEG_ENC=0
CE_POS=0; CE_EXP=0; CE_NEG_EXACT=0; CE_NOTE=0

# Extract first diagnostic message text after "error: "
first_err_msg() {
    head -n 1 "$1" | sed -E 's/^.*error:[[:space:]]*//'
}

# Extract instruction mnemonics (excluding private labels .L*:) in emission order.
# Normalizes x86 condition-code aliases and AArch64 movz/mov alias printed by disasm vs emitter.
expand_mnems() {
    awk '
        /^[[:space:]]*\.L[0-9]+:/ { next }
        /^[[:space:]]*\/\// { next }
        /^[[:space:]]*$/ { next }
        {
            line = $0
            sub(/[[:space:]]*\/\/.*$/, "", line)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
            split(line, parts, /[[:space:]]+/)
            mn = parts[1]
            if (mn == "je")   mn = "jz"
            if (mn == "jne")  mn = "jnz"
            if (mn == "jb")   mn = "jc"
            if (mn == "jae")  mn = "jnc"
            if (mn == "movz") mn = "mov"
            print mn
        }
    ' "$1"
}

# Generic positive parity check (byte-identical + expand mnemonic sequence)
check_pos() {
    local self_bin_exe="$1"
    local group="$2"
    local label="$3"
    shift 3
    local seed_bin="$TMP/seed.bin"
    local self_bin="$TMP/self.bin"
    local seed_exp="$TMP/seed.exp"
    local self_exp="$TMP/self.exp"

    if ! "$SEED" build "$@" -o "$seed_bin" 2>"$TMP/seed.err"; then
        echo "FAIL ($label): seed build failed:" >&2
        cat "$TMP/seed.err" >&2
        exit 1
    fi
    if ! "$SEED" expand "$@" >"$seed_exp" 2>"$TMP/seed.err"; then
        echo "FAIL ($label): seed expand failed:" >&2
        cat "$TMP/seed.err" >&2
        exit 1
    fi
    if ! "$self_bin_exe" build "$@" -o "$self_bin" 2>"$TMP/self.err"; then
        echo "FAIL ($label): self-host build failed:" >&2
        cat "$TMP/self.err" >&2
        exit 1
    fi
    if ! "$self_bin_exe" expand "$@" >"$self_exp" 2>"$TMP/self.err"; then
        echo "FAIL ($label): self-host expand failed:" >&2
        cat "$TMP/self.err" >&2
        exit 1
    fi
    if ! cmp -s "$seed_bin" "$self_bin"; then
        echo "FAIL ($label): byte mismatch between seed and self-host" >&2
        echo "  seed bytes: $(wc -c < "$seed_bin"), self bytes: $(wc -c < "$self_bin")" >&2
        exit 1
    fi
    expand_mnems "$seed_exp" > "$TMP/seed.sig"
    expand_mnems "$self_exp" > "$TMP/self.sig"
    if ! diff -u "$TMP/self.sig" "$TMP/seed.sig" > "$TMP/exp.diff"; then
        echo "FAIL ($label): --expand instruction sequence mismatch:" >&2
        cat "$TMP/exp.diff" >&2
        exit 1
    fi
    case "$group" in
        m1) M1_POS=$((M1_POS + 1)); M1_EXP=$((M1_EXP + 1)) ;;
        ad) AD_POS=$((AD_POS + 1)); AD_EXP=$((AD_EXP + 1)) ;;
        m2) M2_POS=$((M2_POS + 1)); M2_EXP=$((M2_EXP + 1)) ;;
        pin) PIN_POS=$((PIN_POS + 1)); PIN_EXP=$((PIN_EXP + 1)) ;;
        wp0a) WP0A_POS=$((WP0A_POS + 1)); WP0A_EXP=$((WP0A_EXP + 1)) ;;
        fwd) FWD_POS=$((FWD_POS + 1)); FWD_EXP=$((FWD_EXP + 1)) ;;
        ce) CE_POS=$((CE_POS + 1)); CE_EXP=$((CE_EXP + 1)) ;;
    esac
    echo "  PASS (pos+expand): $label ($(wc -c < "$seed_bin") bytes, $(wc -l < "$TMP/seed.sig") insns)"
}

# Require BOTH seed and self-host to reject with the EXACT same diagnostic message text
check_neg_exact() {
    local self_bin_exe="$1"
    local group="$2"
    local label="$3"
    shift 3
    if "$SEED" build "$@" -o "$TMP/neg_seed.bin" 2>"$TMP/seed.err"; then
        echo "FAIL ($label): seed unexpectedly accepted negative case" >&2
        exit 1
    fi
    if "$self_bin_exe" build "$@" -o "$TMP/neg_self.bin" 2>"$TMP/self.err"; then
        echo "FAIL ($label): self-host unexpectedly accepted negative case" >&2
        exit 1
    fi
    local m_seed m_self
    m_seed="$(first_err_msg "$TMP/seed.err")"
    m_self="$(first_err_msg "$TMP/self.err")"
    if [ "$m_seed" != "$m_self" ]; then
        echo "FAIL ($label): diagnostic message mismatch:" >&2
        echo "  seed: $m_seed" >&2
        echo "  self: $m_self" >&2
        exit 1
    fi
    case "$group" in
        m1) M1_NEG_EXACT=$((M1_NEG_EXACT + 1)) ;;
        ad) AD_NEG_EXACT=$((AD_NEG_EXACT + 1)) ;;
        m2) M2_NEG_EXACT=$((M2_NEG_EXACT + 1)) ;;
        pin) PIN_NEG_EXACT=$((PIN_NEG_EXACT + 1)) ;;
        wp0a) WP0A_NEG_EXACT=$((WP0A_NEG_EXACT + 1)) ;;
        fwd) FWD_NEG_EXACT=$((FWD_NEG_EXACT + 1)) ;;
        ce) CE_NEG_EXACT=$((CE_NEG_EXACT + 1)) ;;
    esac
    echo "  PASS (neg exact): $label -> $m_seed"
}

# Require BOTH seed and self-host to reject (for backend encoder/parser diagnostics)
check_neg_enc() {
    local self_bin_exe="$1"
    local label="$2"
    shift 2
    if "$SEED" build "$@" -o "$TMP/neg_seed.bin" 2>"$TMP/seed.err"; then
        echo "FAIL ($label): seed unexpectedly accepted negative case" >&2
        exit 1
    fi
    if "$self_bin_exe" build "$@" -o "$TMP/neg_self.bin" 2>"$TMP/self.err"; then
        echo "FAIL ($label): self-host unexpectedly accepted negative case" >&2
        exit 1
    fi
    M1_NEG_ENC=$((M1_NEG_ENC + 1))
    echo "  PASS (neg enc):   $label -> seed='$(first_err_msg "$TMP/seed.err")' | self='$(first_err_msg "$TMP/self.err")'"
}

# =====================================================================
# Explicit Fixture Manifests (no globs, resilient to future additions)
# =====================================================================

M1_POS_FIXTURES=(
    strlen.asm
    bswap32.asm
    core_ops.asm
    core_ops_ext.asm
    sext_all_roles.asm
    edge_native_arms.asm
)

M1_NEG_EXACT_FIXTURES=(
    neg_alias_ch.asm
    neg_assert_distinct_phys.asm
    neg_assert_distinct_unknown.asm
    neg_assert_distinct_role.asm
    neg_flags.asm
    neg_imm_4096.asm
    neg_mov_imm_range.asm
    neg_phys_reg.asm
    neg_role_arg6.asm
    neg_shift_w32_32.asm
    neg_shift_zero.asm
    neg_movi_no_at.asm
    neg_bad_at_width.asm
    neg_bad_scale_x64.asm
    neg_log_imm_zero.asm
    neg_log_imm_allones.asm
    neg_log_imm_a64_only.asm
    neg_log_imm_x64_only.asm
    neg_log_imm_neither.asm
    neg_log_imm_w32_a64.asm
    neg_log_imm_w32_oob.asm
    neg_unary_not_inplace.asm
    neg_not_not_inplace.asm
    neg_asr_zero.asm
    neg_asr_w32_32.asm
    neg_mul_imm.asm
    neg_sext32_w32.asm
    neg_sext_phys.asm
)

M2_POS_FIXTURES=(
    bb_push_u8.asm
    indexed_mem.asm
    call_leaf.asm
    make_node.asm
)

M2_NEG_EXACT_FIXTURES=(
    neg_frame_align8.asm
    neg_frame_bad_role.asm
    neg_frame_nested.asm
    neg_frame_no_align_invoke.asm
    neg_frame_phys_reg.asm
    neg_idx_phys_reg.asm
    neg_idx_scale_bad.asm
    neg_invoke_phys_reg.asm
    neg_spill_neg.asm
    neg_spill_oob.asm
    neg_stack_outside_frame.asm
)

PIN_POS_FIXTURES=(
    pin_basic.asm
    pin_import.asm
)

PIN_NEG_BOTH_FIXTURES=(
    neg_pin_non_preserved_a64.asm
    neg_pin_non_preserved_x64.asm
    neg_pin_dup_name.asm
    neg_pin_dup_reg.asm
    neg_pin_let_direct.asm
    neg_pin_let_shadow.asm
)

WP0A_POS_FIXTURES=(
    addr_near.asm
    addr_stack.asm
    tail_invoke.asm
    invoke_ind.asm
)

WP0A_NEG_EXACT_FIXTURES=(
    neg_addr_near_phys.asm
    neg_addr_near_w32.asm
    neg_addr_stack_outside_frame.asm
    neg_addr_stack_oob.asm
    neg_addr_stack_neg.asm
    neg_addr_stack_phys.asm
    neg_tail_invoke_in_frame.asm
    neg_tail_invoke_phys.asm
    neg_invoke_ind_no_align.asm
    neg_invoke_ind_phys.asm
    neg_tail_invoke_ind_in_frame.asm
    neg_tail_invoke_ind_phys.asm
)

echo "=== 1. Milestone 1 Positive Fixtures (Byte-Identical + --expand Parity) ==="
for fix in "${M1_POS_FIXTURES[@]}"; do
    for abi in aapcs64 sysv_x64; do
        check_pos "$SELF" m1 "$fix ($abi)" --target "$abi" "$FIX/$fix"
    done
done
echo "=== 2. Milestone 1 Negative Fixtures (Exact Diagnostic Message Parity) ==="
check_neg_exact "$SELF" m1 "assert_distinct.asm (sysv_x64)" --target sysv_x64 "$FIX/assert_distinct.asm"
check_neg_exact "$SELF" m1 "assert_distinct.asm (aapcs64)" --target aapcs64 "$FIX/assert_distinct.asm"

for fix in "${M1_NEG_EXACT_FIXTURES[@]}"; do
    for abi in aapcs64 sysv_x64; do
        check_neg_exact "$SELF" m1 "$fix ($abi)" --target "$abi" "$FIX/$fix"
    done
done

# Profile gate without supported --abi
check_neg_exact "$SELF" m1 "neg_no_abi.asm (--target aarch64)" --target aarch64 "$FIX/neg_no_abi.asm"
check_neg_exact "$SELF" m1 "neg_no_abi.asm (--target x86)" --target x86 "$FIX/neg_no_abi.asm"
check_neg_exact "$SELF" m1 "neg_no_abi.asm (--target win64_x64)" --target win64_x64 "$FIX/neg_no_abi.asm"

# Backend encoder/parser rejections
check_neg_enc "$SELF" "neg_mem_disp_range.asm (aapcs64)" --target aapcs64 "$FIX/neg_mem_disp_range.asm"
check_neg_enc "$SELF" "neg_native_arm_bad_op.asm (aapcs64)" --target aapcs64 "$FIX/neg_native_arm_bad_op.asm"
check_neg_enc "$SELF" "neg_native_arm_bad_op.asm (sysv_x64)" --target sysv_x64 "$FIX/neg_native_arm_bad_op.asm"

echo "=== 3. assert_distinct Parity Suite (do & do portable) ==="

cat > "$TMP/ad_motivating.asm" <<'EOF'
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
check_pos "$SELF" ad "ad motivating (sysv_x64)" --target sysv_x64 "$TMP/ad_motivating.asm"
check_neg_exact "$SELF" ad "ad motivating (aapcs64)" --target aapcs64 "$TMP/ad_motivating.asm"

cat > "$TMP/ad_ret1_arg1.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct abi.ret1, abi.arg1
    end
    ret
EOF
check_pos "$SELF" ad "ad ret1/arg1 (sysv_x64)" --target sysv_x64 "$TMP/ad_ret1_arg1.asm"
check_neg_exact "$SELF" ad "ad ret1/arg1 (aapcs64)" --target aapcs64 "$TMP/ad_ret1_arg1.asm"

cat > "$TMP/ad_ret1_arg2.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct abi.ret1, abi.arg2
    end
    ret
EOF
check_pos "$SELF" ad "ad ret1/arg2 (aapcs64)" --target aapcs64 "$TMP/ad_ret1_arg2.asm"
check_neg_exact "$SELF" ad "ad ret1/arg2 (sysv_x64)" --target sysv_x64 "$TMP/ad_ret1_arg2.asm"

cat > "$TMP/ad_w2_x2.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct w2, x2
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad w2/x2 (aarch64)" --target aarch64 "$TMP/ad_w2_x2.asm"

cat > "$TMP/ad_alias_w2.asm" <<'EOF'
bits 64
f:
    do native
        let p @ x2
        assert_distinct p, w2
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad p/w2 (aapcs64)" --target aapcs64 "$TMP/ad_alias_w2.asm"

cat > "$TMP/ad_colon32.asm" <<'EOF'
bits 64
f:
    do native
        let p @ x2
        assert_distinct p:32, x2
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad p:32/x2 (aapcs64)" --target aapcs64 "$TMP/ad_colon32.asm"

cat > "$TMP/ad_eax_rax.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct eax, rax
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad eax/rax (x86)" --target x86 "$TMP/ad_eax_rax.asm"

cat > "$TMP/ad_ah_rax.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct ah, rax
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad ah/rax (sysv_x64)" --target sysv_x64 "$TMP/ad_ah_rax.asm"

cat > "$TMP/ad_eax_rdx_ok.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct eax, rdx
    end
    ret
EOF
check_pos "$SELF" ad "ad eax/rdx (x86)" --target x86 "$TMP/ad_eax_rdx_ok.asm"

cat > "$TMP/ad_three_ok.asm" <<'EOF'
bits 64
f:
    do native
        let a @ abi.arg0, b @ abi.arg1, c @ abi.arg2
        assert_distinct a, b, c
    end
    ret
EOF
check_pos "$SELF" ad "ad three_ok (sysv_x64)" --target sysv_x64 "$TMP/ad_three_ok.asm"
check_pos "$SELF" ad "ad three_ok (aapcs64)" --target aapcs64 "$TMP/ad_three_ok.asm"

cat > "$TMP/ad_three_bad_ac.asm" <<'EOF'
bits 64
f:
    do native
        let a @ abi.arg0, b @ abi.arg1, c @ abi.ret0
        assert_distinct a, b, c
    end
    ret
EOF
check_pos "$SELF" ad "ad three_bad_ac (sysv_x64)" --target sysv_x64 "$TMP/ad_three_bad_ac.asm"
check_neg_exact "$SELF" ad "ad three_bad_ac (aapcs64)" --target aapcs64 "$TMP/ad_three_bad_ac.asm"

cat > "$TMP/ad_three_bad_bc.asm" <<'EOF'
bits 64
f:
    do native
        let a @ abi.arg0, b @ abi.arg2, c @ abi.ret1
        assert_distinct a, b, c
    end
    ret
EOF
check_pos "$SELF" ad "ad three_bad_bc (aapcs64)" --target aapcs64 "$TMP/ad_three_bad_bc.asm"
check_neg_exact "$SELF" ad "ad three_bad_bc (sysv_x64)" --target sysv_x64 "$TMP/ad_three_bad_bc.asm"

cat > "$TMP/ad_unk_ident.asm" <<'EOF'
bits 64
f:
    do native
        let a @ abi.arg0
        assert_distinct a, nope
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad unk_ident (sysv_x64)" --target sysv_x64 "$TMP/ad_unk_ident.asm"

cat > "$TMP/ad_unk_abi.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct abi.arg6, abi.ret0
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad unk_abi (sysv_x64)" --target sysv_x64 "$TMP/ad_unk_abi.asm"

cat > "$TMP/ad_wrong_arch.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct x0, rax
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad wrong_arch (x86)" --target x86 "$TMP/ad_wrong_arch.asm"

cat > "$TMP/ad_one_arg.asm" <<'EOF'
bits 64
f:
    do native
        assert_distinct rax
    end
    ret
EOF
check_neg_exact "$SELF" ad "ad one_arg (x86)" --target x86 "$TMP/ad_one_arg.asm"

cat > "$TMP/ad_scope_oob.asm" <<'EOF'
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
check_neg_exact "$SELF" ad "ad scope_oob (sysv_x64)" --target sysv_x64 "$TMP/ad_scope_oob.asm"

echo "=== 4. Milestone 2 Positive & Negative Fixtures (Frames, Spills, Indexed Stores, Invoke) ==="
if [ -n "$SELF_M2" ]; then
    echo "  (comparing against M2 self-host: $SELF_M2)"
    for fix in "${M2_POS_FIXTURES[@]}"; do
        for abi in aapcs64 sysv_x64; do
            check_pos "$SELF_M2" m2 "$fix ($abi)" --target "$abi" "$FIX/$fix"
        done
    done
    # Also verify exact golden match for M2 positive fixtures
    for fix in bb_push_u8 indexed_mem call_leaf make_node; do
        "$SEED" build --target aapcs64 "$FIX/$fix.asm" -o "$TMP/m2_a64.bin"
        "$SEED" build --target aarch64 "$FIX/${fix}_golden_a64.asm" -o "$TMP/m2_ga64.bin"
        cmp "$TMP/m2_a64.bin" "$TMP/m2_ga64.bin"
        "$SEED" build --target sysv_x64 "$FIX/$fix.asm" -o "$TMP/m2_x64.bin"
        "$SEED" build --target x86 "$FIX/${fix}_golden_x64.asm" -o "$TMP/m2_gx64.bin"
        cmp "$TMP/m2_x64.bin" "$TMP/m2_gx64.bin"
    done
    for fix in "${M2_NEG_EXACT_FIXTURES[@]}"; do
        for abi in aapcs64 sysv_x64; do
            check_neg_exact "$SELF_M2" m2 "$fix ($abi)" --target "$abi" "$FIX/$fix"
        done
    done
    # Advise-level M2 negative fixtures: assemble byte-identically + caught by advise --contracts
    for abi in aapcs64 sysv_x64; do
        check_pos "$SELF_M2" m2 "neg_invoke_bad_clobbers.asm ($abi)" --target "$abi" "$FIX/neg_invoke_bad_clobbers.asm"
        "$SEED" advise --target "$abi" --contracts "$FIX/neg_invoke_bad_clobbers.asm" | grep -q "\[VIOLATED\]"
        M2_ADV=$((M2_ADV + 1))
        check_pos "$SELF_M2" m2 "neg_invoke_no_contract.asm ($abi)" --target "$abi" "$FIX/neg_invoke_no_contract.asm"
        "$SEED" advise --target "$abi" --contracts "$FIX/neg_invoke_no_contract.asm" | grep -q "\[UNPROVEN\]"
        M2_ADV=$((M2_ADV + 1))
    done
else
    echo "  NOTICE: no M2-capable self-host binary found; verifying M2 seed against goldens only"
    for fix in bb_push_u8 indexed_mem call_leaf make_node; do
        "$SEED" build --target aapcs64 "$FIX/$fix.asm" -o "$TMP/m2_a64.bin"
        "$SEED" build --target aarch64 "$FIX/${fix}_golden_a64.asm" -o "$TMP/m2_ga64.bin"
        cmp "$TMP/m2_a64.bin" "$TMP/m2_ga64.bin"
        M2_POS=$((M2_POS + 1))
        "$SEED" build --target sysv_x64 "$FIX/$fix.asm" -o "$TMP/m2_x64.bin"
        "$SEED" build --target x86 "$FIX/${fix}_golden_x64.asm" -o "$TMP/m2_gx64.bin"
        cmp "$TMP/m2_x64.bin" "$TMP/m2_gx64.bin"
        M2_POS=$((M2_POS + 1))
    done
fi

echo "=== 5. Portable 'pin' Parity Suite ==="
for fix in "${PIN_POS_FIXTURES[@]}"; do
    for abi in aapcs64 sysv_x64; do
        check_pos "$SELF" pin "$fix ($abi)" --target "$abi" "$FIX/$fix"
        "$SEED" build --target "$abi" --map "$TMP/seed.map" "$FIX/$fix" -o "$TMP/seed_m.bin"
        "$SELF" build --target "$abi" --map "$TMP/self.map" "$FIX/$fix" -o "$TMP/self_m.bin"
        if [ "$(grep '^pins:' "$TMP/seed.map")" != "$(grep '^pins:' "$TMP/self.map")" ]; then
            echo "FAIL ($fix $abi): --map pins line mismatch:" >&2
            grep '^pins:' "$TMP/seed.map" >&2
            grep '^pins:' "$TMP/self.map" >&2
            exit 1
        fi
        PIN_MAP=$((PIN_MAP + 1))
    done
done
check_neg_exact "$SELF" pin "neg_pin_missing_profile.asm (aapcs64)" --target aapcs64 "$FIX/neg_pin_missing_profile.asm"
check_neg_exact "$SELF" pin "neg_pin_missing_profile.asm (sysv_x64)" --target sysv_x64 "$FIX/neg_pin_missing_profile.asm"
check_neg_exact "$SELF" pin "neg_pin_role_s5.asm (aapcs64)" --target aapcs64 "$FIX/neg_pin_role_s5.asm"
check_neg_exact "$SELF" pin "neg_pin_role_s5.asm (sysv_x64)" --target sysv_x64 "$FIX/neg_pin_role_s5.asm"
check_neg_exact "$SELF" pin "neg_pin_frame_save.asm (aapcs64)" --target aapcs64 "$FIX/neg_pin_frame_save.asm"
check_neg_exact "$SELF" pin "neg_pin_frame_save.asm (sysv_x64)" --target sysv_x64 "$FIX/neg_pin_frame_save.asm"
check_neg_exact "$SELF" pin "pin_assert_distinct.asm (sysv_x64)" --target sysv_x64 "$FIX/pin_assert_distinct.asm"
check_neg_exact "$SELF" pin "pin_assert_distinct.asm (aapcs64)" --target aapcs64 "$FIX/pin_assert_distinct.asm"
for fix in "${PIN_NEG_BOTH_FIXTURES[@]}"; do
    for abi in aapcs64 sysv_x64; do
        check_neg_exact "$SELF" pin "$fix ($abi)" --target "$abi" "$FIX/$fix"
    done
done

echo "=== 6. WP0-A Parity (addr.near, addr_stack, tail_invoke, invoke_ind, tail_invoke_ind) ==="
for fix in "${WP0A_POS_FIXTURES[@]}"; do
    for abi in aapcs64 sysv_x64; do
        check_pos "$SELF" wp0a "$fix ($abi)" --target "$abi" "$FIX/$fix"
    done
done
for abi in aapcs64 sysv_x64; do
    check_pos "$SELF" wp0a "dispatch_ind.asm ($abi)" --target "$abi" "tests/difftest/fixtures/dispatch_ind.asm"
done
for fix in "${WP0A_NEG_EXACT_FIXTURES[@]}"; do
    for abi in aapcs64 sysv_x64; do
        check_neg_exact "$SELF" wp0a "$fix ($abi)" --target "$abi" "$FIX/$fix"
    done
done
if "$SEED" build --target aapcs64 "$FIX/neg_addr_near_oob.asm" -o "$TMP/neg_seed.bin" 2>"$TMP/seed.err"; then
    echo "FAIL (neg_addr_near_oob.asm): seed unexpectedly accepted" >&2
    exit 1
fi
if "$SELF" build --target aapcs64 "$FIX/neg_addr_near_oob.asm" -o "$TMP/neg_self.bin" 2>"$TMP/self.err"; then
    echo "FAIL (neg_addr_near_oob.asm): self-host unexpectedly accepted" >&2
    exit 1
fi
WP0A_NEG_ENC=$((WP0A_NEG_ENC + 1))
echo "  PASS (neg enc):   neg_addr_near_oob.asm (aapcs64) -> seed='$(first_err_msg "$TMP/seed.err")' | self='$(first_err_msg "$TMP/self.err")'"
for abi in aapcs64 sysv_x64; do
    "$SEED" build --target "$abi" --emit obj "$FIX/addr_near_obj.asm" -o "$TMP/wp0a_seed_${abi}.o"
    "$SELF" build --target "$abi" --emit obj "$FIX/addr_near_obj.asm" -o "$TMP/wp0a_self_${abi}.o"
    cmp "$TMP/wp0a_seed_${abi}.o" "$TMP/wp0a_self_${abi}.o"
    WP0A_OBJ=$((WP0A_OBJ + 1))
    echo "  PASS (elf64-obj): addr_near_obj.asm ($abi) ($(wc -c < "$TMP/wp0a_seed_${abi}.o") bytes, byte-identical)"
done

echo "=== 7. Forward-Referenced Portable Operands Parity ==="
FWD_NEG_EXACT_FIXTURES=(
    neg_fwdref_alu_oob.asm
    neg_fwdref_cmp_oob.asm
    neg_fwdref_mov_oob.asm
    neg_fwdref_log_a64.asm
    neg_fwdref_log_x64.asm
    neg_fwdref_shift_zero.asm
    neg_fwdref_shift_w32.asm
    neg_fwdref_stack_oob.asm
    neg_fwdref_addr_stack_oob.asm
)
for abi in aapcs64 sysv_x64; do
    check_pos "$SELF" fwd "fwdref_pos.asm ($abi)" --target "$abi" "$FIX/fwdref_pos.asm"
    check_pos "$SELF" fwd "fwdref_bwd.asm ($abi)" --target "$abi" "$FIX/fwdref_bwd.asm"
    "$SEED" build --target "$abi" "$FIX/fwdref_pos.asm" -o "$TMP/fwd_p_${abi}.bin"
    "$SEED" build --target "$abi" "$FIX/fwdref_bwd.asm" -o "$TMP/fwd_b_${abi}.bin"
    cmp "$TMP/fwd_p_${abi}.bin" "$TMP/fwd_b_${abi}.bin"
done
for fix in "${FWD_NEG_EXACT_FIXTURES[@]}"; do
    for abi in aapcs64 sysv_x64; do
        check_neg_exact "$SELF" fwd "$fix ($abi)" --target "$abi" "$FIX/$fix"
    done
done
for abi in aapcs64 sysv_x64; do
    if "$SEED" build --target "$abi" "$FIX/neg_fwdref_undef.asm" -o "$TMP/neg_seed.bin" 2>"$TMP/seed.err"; then
        echo "FAIL (neg_fwdref_undef.asm $abi): seed unexpectedly accepted" >&2; exit 1
    fi
    if "$SELF" build --target "$abi" "$FIX/neg_fwdref_undef.asm" -o "$TMP/neg_self.bin" 2>"$TMP/self.err"; then
        echo "FAIL (neg_fwdref_undef.asm $abi): self-host unexpectedly accepted" >&2; exit 1
    fi
    FWD_NEG_ENC=$((FWD_NEG_ENC + 1))
    echo "  PASS (neg enc):   neg_fwdref_undef.asm ($abi) -> seed='$(first_err_msg "$TMP/seed.err")' | self='$(first_err_msg "$TMP/self.err")'"
done
if "$SEED" build --target aapcs64 "$FIX/neg_fwdref_mem_disp.asm" -o "$TMP/neg_seed.bin" 2>"$TMP/seed.err"; then
    echo "FAIL (neg_fwdref_mem_disp.asm): seed unexpectedly accepted" >&2; exit 1
fi
if "$SELF" build --target aapcs64 "$FIX/neg_fwdref_mem_disp.asm" -o "$TMP/neg_self.bin" 2>"$TMP/self.err"; then
    echo "FAIL (neg_fwdref_mem_disp.asm): self-host unexpectedly accepted" >&2; exit 1
fi
FWD_NEG_ENC=$((FWD_NEG_ENC + 1))
echo "  PASS (neg enc):   neg_fwdref_mem_disp.asm (aapcs64) -> seed='$(first_err_msg "$TMP/seed.err")' | self='$(first_err_msg "$TMP/self.err")'"

echo "=== 8. Static-Binding-Elided Copy (:= and :32 :=) Parity ==="
CE_NEG_EXACT_FIXTURES=(
    neg_copy_elide_phys_dst.asm
    neg_copy_elide_phys_rhs.asm
    neg_copy_elide_nonport.asm
    neg_copy_elide_nonport_w32.asm
    neg_copy_elide_imm.asm
    neg_copy_elide_width.asm
)
for abi in aapcs64 sysv_x64; do
    check_pos "$SELF" ce "copy_elide.asm ($abi)" --target "$abi" "$FIX/copy_elide.asm"
    check_pos "$SELF" ce "copy_elide_self_eq.asm ($abi)" --target "$abi" "$FIX/copy_elide_self_eq.asm"
    # Verify exact parity of // := elided: lines between seed and self-host
    "$SEED" expand --target "$abi" "$FIX/copy_elide.asm" | grep '// := elided:' > "$TMP/ce_n_seed.txt"
    "$SELF" expand --target "$abi" "$FIX/copy_elide.asm" | grep '// := elided:' > "$TMP/ce_n_self.txt"
    if ! diff -u "$TMP/ce_n_self.txt" "$TMP/ce_n_seed.txt" > "$TMP/ce_n.diff"; then
        echo "FAIL (copy_elide.asm $abi): --expand elision note mismatch:" >&2
        cat "$TMP/ce_n.diff" >&2
        exit 1
    fi
    CE_NOTE=$((CE_NOTE + 1))
    echo "  PASS (expand notes): copy_elide.asm ($abi) ($(wc -l < "$TMP/ce_n_seed.txt") elision notes identical)"
done
for fix in "${CE_NEG_EXACT_FIXTURES[@]}"; do
    for abi in aapcs64 sysv_x64; do
        check_neg_exact "$SELF" ce "$fix ($abi)" --target "$abi" "$FIX/$fix"
    done
done

echo "=== 9. Cross-Arch Construct Invariants Parity (Leaks 1..7) ==="
cat > "$TMP/xarch_mdisp.asm" <<'ASM'
f:
    do
        let p @ abi.arg0, r @ abi.ret0
        r = mem64[p + 257]
        ret
    end
ASM
cat > "$TMP/xarch_smem_disp.asm" <<'ASM'
f:
    do
        let r @ abi.ret0
        frame locals(b: u8[512]), align 16
            r = mem64[stack + 260]
        end
        ret
    end
ASM
cat > "$TMP/xarch_astk_rng.asm" <<'ASM'
f:
    do
        let p @ abi.ret0
        frame locals(b: u8[8192]), align 16
            addr_stack @p, 4097
        end
        ret
    end
ASM
cat > "$TMP/xarch_frame_sz.asm" <<'ASM'
f:
    do
        frame locals(b: u8[5000]), align 16
        end
        ret
    end
ASM
cat > "$TMP/xarch_match_imm.asm" <<'ASM'
f:
    do
        let x @ abi.arg0
        match x
        when 5000 then
        end
        ret
    end
ASM
cat > "$TMP/xarch_unary_alias.asm" <<'ASM'
f:
    do
        let a @ abi.arg0, r @ abi.ret0
        r = -a
        ret
    end
ASM
cat > "$TMP/xarch_bin_alias.asm" <<'ASM'
f:
    do
        let a @ abi.arg0, r @ abi.ret0
        r = a + 1
        ret
    end
ASM
cat > "$TMP/xarch_nonex_arm.asm" <<'ASM'
f:
    do
        if_arch aarch64
            nop
        end
        ret
    end
ASM
cat > "$TMP/xarch_inact_at.asm" <<'ASM'
f:
    do
        let a @ abi.arg0
        if_arch x86
            nop
        elseif_arch aarch64
            add @nope, @a, 1
        end
        ret
    end
ASM
cat > "$TMP/xarch_label_do.asm" <<'ASM'
if_arch aarch64
foo: do
    ret
end
end
bar: do
    ret
end
ASM
for f in xarch_mdisp.asm xarch_smem_disp.asm xarch_astk_rng.asm xarch_match_imm.asm xarch_unary_alias.asm xarch_nonex_arm.asm xarch_inact_at.asm; do
    for abi in aapcs64 sysv_x64; do
        check_neg_exact "$SELF" ce "$f ($abi)" --target "$abi" "$TMP/$f"
    done
done
for abi in aapcs64 sysv_x64; do
    check_neg_enc "$SELF" ce "xarch_bin_alias.asm ($abi)" --target "$abi" "$TMP/xarch_bin_alias.asm"
    check_neg_enc "$SELF" ce "xarch_frame_sz.asm ($abi)" --target "$abi" "$TMP/xarch_frame_sz.asm"
    check_pos "$SELF" ce "xarch_label_do.asm ($abi)" --target "$abi" "$TMP/xarch_label_do.asm"
done

echo "=== 10. Bitwise XOR assignment (^= and d = d ^ rhs) Parity (#59) ==="
cat > "$TMP/xor_caret.asm" <<'ASM'
if_arch x86
    bits 64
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
ASM
cat > "$TMP/xor_tilde.asm" <<'ASM'
if_arch x86
    bits 64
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
ASM
cat > "$TMP/xor_neg_m1.asm" <<'ASM'
f:
    do
        let dst @ abi.arg0
        dst ^= -1
        ret
    end
ASM
cat > "$TMP/xor_neg_badimm.asm" <<'ASM'
f:
    do
        let dst @ abi.arg0
        dst ^= 0x12345
        ret
    end
ASM
cat > "$TMP/xor_neg_twoaddr.asm" <<'ASM'
f:
    do
        let dst @ abi.arg0, src @ abi.arg1
        dst = src ^ 1
        ret
    end
ASM
for abi in aapcs64 sysv_x64; do
    check_pos "$SELF" ce "xor_caret.asm ($abi)" --target "$abi" "$TMP/xor_caret.asm"
    "$SEED" build --target "$abi" "$TMP/xor_caret.asm" -o "$TMP/xor_c_seed_${abi}.bin"
    "$SEED" build --target "$abi" "$TMP/xor_tilde.asm" -o "$TMP/xor_t_seed_${abi}.bin"
    "$SELF" build --target "$abi" "$TMP/xor_caret.asm" -o "$TMP/xor_c_self_${abi}.bin"
    "$SELF" build --target "$abi" "$TMP/xor_tilde.asm" -o "$TMP/xor_t_self_${abi}.bin"
    cmp "$TMP/xor_c_seed_${abi}.bin" "$TMP/xor_t_seed_${abi}.bin"
    cmp "$TMP/xor_c_self_${abi}.bin" "$TMP/xor_t_self_${abi}.bin"
    echo "  PASS (xor ^= vs ~= identity): $abi ($(wc -c < "$TMP/xor_c_self_${abi}.bin") bytes)"
    check_neg_exact "$SELF" ce "xor_neg_m1.asm ($abi)" --target "$abi" "$TMP/xor_neg_m1.asm"
    check_neg_exact "$SELF" ce "xor_neg_badimm.asm ($abi)" --target "$abi" "$TMP/xor_neg_badimm.asm"
    check_neg_enc "$SELF" "xor_neg_twoaddr.asm ($abi)" --target "$abi" "$TMP/xor_neg_twoaddr.asm"
done

M1_TOT=$((M1_POS + M1_NEG_EXACT + M1_NEG_ENC))
AD_TOT=$((AD_POS + AD_NEG_EXACT))
M2_TOT=$((M2_POS + M2_NEG_EXACT + M2_ADV))
PIN_TOT=$((PIN_POS + PIN_NEG_EXACT + PIN_MAP))
WP0A_TOT=$((WP0A_POS + WP0A_NEG_EXACT + WP0A_NEG_ENC + WP0A_OBJ))
FWD_TOT=$((FWD_POS + FWD_NEG_EXACT + FWD_NEG_ENC))
CE_TOT=$((CE_POS + CE_NEG_EXACT + CE_NOTE))
GRAND=$((M1_TOT + AD_TOT + M2_TOT + PIN_TOT + WP0A_TOT + FWD_TOT + CE_TOT))
echo "================================================================"
echo "PASS: Cross-seed portable (M1 + M2 + pin + WP0-A + fwdref + copy-elide) & assert_distinct parity verified!"
echo "  Milestone 1:     pos=$M1_POS (expand=$M1_EXP), neg_exact=$M1_NEG_EXACT, neg_enc=$M1_NEG_ENC (subtotal=$M1_TOT)"
echo "  assert_distinct: pos=$AD_POS (expand=$AD_EXP), neg_exact=$AD_NEG_EXACT (subtotal=$AD_TOT)"
echo "  Milestone 2:     pos=$M2_POS (expand=$M2_EXP), neg_exact=$M2_NEG_EXACT, advise=$M2_ADV (subtotal=$M2_TOT)"
echo "  pin:             pos=$PIN_POS (expand=$PIN_EXP), neg_exact=$PIN_NEG_EXACT, map=$PIN_MAP (subtotal=$PIN_TOT)"
echo "  WP0-A:           pos=$WP0A_POS (expand=$WP0A_EXP), neg_exact=$WP0A_NEG_EXACT, neg_enc=$WP0A_NEG_ENC, obj=$WP0A_OBJ (subtotal=$WP0A_TOT)"
echo "  fwdref:          pos=$FWD_POS (expand=$FWD_EXP), neg_exact=$FWD_NEG_EXACT, neg_enc=$FWD_NEG_ENC (subtotal=$FWD_TOT)"
echo "  copy-elide:      pos=$CE_POS (expand=$CE_EXP), neg_exact=$CE_NEG_EXACT, notes=$CE_NOTE (subtotal=$CE_TOT)"
echo "  Grand total parity checks: $GRAND"
echo "================================================================"
