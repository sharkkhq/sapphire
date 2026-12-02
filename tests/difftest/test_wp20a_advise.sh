#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${KYOGRE:-./kyogre}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp20a_advise.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 "$ROOT/tests/difftest/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" >/dev/null

# Cross-ABI strict contract verification for all 63 WP20a routines
# (51 contracted directly in src/advise*.asm + 12 deferred contracts verified against contracted stubs)

cat > "$TMP/advise_contracted.asm" <<'EOF'
contract eval_pure_i64
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract eval_pure_u32
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract run_advise
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
EOF
cat "$ROOT/src/advise.asm" >> "$TMP/advise_contracted.asm"

cat > "$TMP/advise_rules_contracted.asm" <<'EOF'
contract check_zero_branch
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end
contract check_x86_proven_rules
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end
contract check_address_arithmetic
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end
contract check_constant_materialization
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 640
    stack_net 0
end
EOF
cat "$ROOT/src/advise_rules.asm" >> "$TMP/advise_rules_contracted.asm"

cat > "$TMP/advise_intent_contracted.asm" <<'EOF'
contract check_paired_memory
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end
contract a64_extract_base_bump
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
contract check_indexed_memory
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end
contract check_leaf_frame
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end
contract check_vectorization
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end
EOF
cat "$ROOT/src/advise_intent.asm" >> "$TMP/advise_intent_contracted.asm"

cat > "$TMP/wp20a_all_contracts.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/wp20a_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp20a_x86_consts.asm" as x86_enc
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp20a_core_stub.asm" as core
include once "tests/difftest/fixtures/wp20a_core_decl_stub.asm" as core_decl
include once "tests/difftest/fixtures/wp20a_a64_enc_stub.asm" as a64_enc
include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
include once "tests/difftest/fixtures/wp20a_advise_contracts_stub.asm" as advise_contracts
include once "$TMP/advise_contracted.asm" as advise
include once "$TMP/advise_rules_contracted.asm" as advise_rules
include once "$TMP/advise_intent_contracted.asm" as advise_intent
EOF

for abi in aapcs64 sysv_x64; do
    set +e
    out="$("$KY" advise --abi "$abi" --contracts --strict -I "$TMP/env" -I "$ROOT" "$TMP/wp20a_all_contracts.asm" 2>&1)"
    rc=$?
    set -e
    if [ "$rc" -ne 0 ] || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
        echo "FAIL: WP20a cross-ABI contracts ($abi, rc=$rc)"
        printf '%s\n' "$out" | grep -E '\[(VIOLATED|UNPROVEN)\]|error:|finding|advise summary|Contract ' | tail -n 40
        exit 1
    fi
    summary="$(printf '%s\n' "$out" | grep '^# advise summary:')"
    echo "  PASS: WP20a all 63/63 routines ($abi) -> $summary"
done

echo "[PASS] WP20a cross-ABI strict contracts verified on aapcs64 and sysv_x64!"
