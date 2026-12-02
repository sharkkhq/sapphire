#!/usr/bin/env bash
# WP15: Strict cross-ABI contract verification for ALL 24 routines in src/x86_x87.asm + src/x86_dis.asm
# (17 contracted in src/ + 7 deferred to WP16/17 verified standalone against contracted mocks).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./kyogre"
SEED="./bootstrap/kyogre"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp15_ct.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cp src/x86_x87.asm "$TMP/x86_x87.asm"
cat >> "$TMP/x86_x87.asm" <<'EOF'

contract emit_fixed_x87
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
if_abi aapcs64
contract emit_mem_x87
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, x6, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end
contract try_encode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, x6, abi.t0, abi.t1, flags
    stack_max 240
    stack_net 0
end
else
contract emit_mem_x87
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end
contract try_encode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 240
    stack_net 0
end
end
EOF

cp src/x86_dis.asm "$TMP/x86_dis.asm"
cat >> "$TMP/x86_dis.asm" <<'EOF'

contract disasm_vex
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 480
    stack_net 0
end
contract disasm_0f
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 544
    stack_net 0
end
contract disasm_one
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 688
    stack_net 0
end
contract disasm_buffer
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end
EOF

cat > "$TMP/driver.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp15_env.asm" as kyogre
include once "$ROOT/src/sys.asm" as sys
include once "$ROOT/tests/difftest/fixtures/wp15_mock_x86_enc.asm" as x86_enc
include once "$ROOT/tests/difftest/fixtures/wp15_mock_x86_simd.asm" as x86_simd
include once "$TMP/x86_x87.asm" as x86_x87
include once "$TMP/x86_dis.asm" as x86_dis
EOF

python3 "$SCRIPT_DIR/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp15_env.asm

for abi in aapcs64 sysv_x64; do
    "$KY" advise --abi "$abi" --contracts --strict -I "$TMP/env" -I "$ROOT" "$TMP/driver.asm" > "$TMP/adv_${abi}.txt"
    "$SEED" advise --abi "$abi" --contracts -I "$TMP/env" -I "$ROOT" "$TMP/driver.asm" > "$TMP/adv_${abi}_seed.txt"
    diff -u <(grep '^\[' "$TMP/adv_${abi}_seed.txt") <(grep '^\[' "$TMP/adv_${abi}.txt")
    if grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/adv_${abi}.txt"; then
        echo "FAIL: WP15 contracts ($abi) had VIOLATED/UNPROVEN:"
        grep -E '^\[(VIOLATED|UNPROVEN)' "$TMP/adv_${abi}.txt"
        exit 1
    fi
    if ! grep -q '0 violated, 0 unproven, 0 findings' "$TMP/adv_${abi}.txt"; then
        echo "FAIL: WP15 contracts ($abi) unexpected summary:"
        tail -n 5 "$TMP/adv_${abi}.txt"
        exit 1
    fi
    x87_p=$(grep -c '^\[PROVEN  \] x86_x87\.' "$TMP/adv_${abi}.txt")
    dis_p=$(grep -c '^\[PROVEN  \] x86_dis\.' "$TMP/adv_${abi}.txt")
    if [ "$x87_p" -ne 5 ] || [ "$dis_p" -ne 19 ]; then
        echo "FAIL: expected 5 x86_x87 + 19 x86_dis PROVEN on $abi, got $x87_p + $dis_p"
        exit 1
    fi
    echo "  PASS: WP15 contracts ($abi): x86_x87=$x87_p/5, x86_dis=$dis_p/19 PROVEN (0 violated, 0 unproven, 0 findings; seed == selfhost)"
done
