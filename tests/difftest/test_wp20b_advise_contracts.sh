#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${KYOGRE:-./kyogre}"
SEED="./bootstrap/kyogre"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp20b_advise_contracts.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

python3 "$ROOT/tests/difftest/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" >/dev/null

# 1. Cross-ABI strict contract verification for ALL 39 routines in src/advise_contracts.asm
#    (26 contracted directly in src/advise_contracts.asm + 13 deferred contracts verified
#     against contracted portable stubs for advise.* and core.*)
cat > "$TMP/wp20b_contracts.asm" <<'EOF'
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/wp18b_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp20b_a64_enc_consts.asm" as a64_enc
import "tests/difftest/fixtures/wp20b_x86_enc_consts.asm" as x86_enc
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp20b_core_stub.asm" as core
include once "tests/difftest/fixtures/wp20b_advise_stub.asm" as advise

contract check_unsp_x86_reads
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract verify_data_item_against_cb
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

if_arch aarch64
    contract cc_push_finding
        inputs    abi.arg0
        clobbers  x0, x1, x2, x3, x4, x5, x6, x7, x9, x10, x11, flags
        stack_max 128
        stack_net 0
    end
elseif_arch x86
    contract cc_push_finding
        inputs    abi.arg0
        clobbers  rax, rdi, rsi, rdx, rcx, r8, r9, r10, r11, flags
        stack_max 128
        stack_net 0
    end
end

if_arch aarch64
    contract check_callback_vtables
        inputs    abi.arg0, state
        clobbers  x0, x1, x2, x3, x4, x5, x6, x7, x9, x10, x11, flags
        stack_max 1536
        stack_net 0
    end
elseif_arch x86
    contract check_callback_vtables
        inputs    abi.arg0, state
        clobbers  rax, rdi, rsi, rdx, rcx, r8, r9, r10, r11, flags
        stack_max 1536
        stack_net 0
    end
end

contract cc_step_a64_ctrl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

contract cc_step_a64_mem
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end

contract cc_step_a64_gen
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract cc_step_x86_ctrl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

contract cc_step_x86_mem
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end

contract cc_step_x86_gen
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract cc_try_jumptable
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 768
    stack_net 0
end

if_arch aarch64
    contract cc_eval_and_report
        inputs    abi.arg0, state
        clobbers  x0, x1, x2, x3, x4, x5, x6, x7, x9, x10, x11, flags
        stack_max 640
        stack_net 0
    end
    contract check_contracts
        inputs    abi.arg0, state
        clobbers  x0, x1, x2, x3, x4, x5, x6, x7, x9, x10, x11, flags
        stack_max 3584
        stack_net 0
    end
elseif_arch x86
    contract cc_eval_and_report
        inputs    abi.arg0, state
        clobbers  rax, rdi, rsi, rdx, rcx, r8, r9, r10, r11, flags
        stack_max 640
        stack_net 0
    end
    contract check_contracts
        inputs    abi.arg0, state
        clobbers  rax, rdi, rsi, rdx, rcx, r8, r9, r10, r11, flags
        stack_max 3584
        stack_net 0
    end
end
EOF
cat "$ROOT/src/advise_contracts.asm" >> "$TMP/wp20b_contracts.asm"

for abi in aapcs64 sysv_x64; do
    "$KY" advise --abi "$abi" --contracts --strict -I "$TMP/env" -I "$ROOT" "$TMP/wp20b_contracts.asm" > "$TMP/sh_${abi}.out"
    "$SEED" advise --abi "$abi" --contracts --strict --hide smaller-immediate -I "$TMP/env" -I "$ROOT" "$TMP/wp20b_contracts.asm" > "$TMP/seed_${abi}.out"
    diff -u "$TMP/seed_${abi}.out" "$TMP/sh_${abi}.out"
    ac_cnt="$(grep -c '^\[PROVEN  \] wp20b_contracts\.' "$TMP/sh_${abi}.out")"
    if [ "$ac_cnt" -ne 39 ]; then
        echo "FAIL: expected 39 PROVEN advise_contracts routines on $abi, got $ac_cnt" >&2
        exit 1
    fi
    if ! grep -q '0 violated, 0 unproven, 0 findings' "$TMP/sh_${abi}.out"; then
        echo "FAIL: non-zero violations/unproven/findings on $abi" >&2
        cat "$TMP/sh_${abi}.out" >&2
        exit 1
    fi
    echo "  PASS: wp20b_contracts ($abi): $ac_cnt/39 advise_contracts PROVEN, 0 findings, seed==selfhost byte-identical"
done
