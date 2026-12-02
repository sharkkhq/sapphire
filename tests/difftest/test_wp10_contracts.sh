#!/usr/bin/env bash
# Standalone strict contract verification for all 16 routines in src/core_emit.asm
# on both --abi aapcs64 and --abi sysv_x64 (selfhost --strict + C17 seed).
# The 10 self-contained routines are contracted directly in src/core_emit.asm;
# this harness injects contracts for the 6 routines whose callees live in
# not-yet-migrated modules (WP11/WP13/WP15/WP16/WP18) against contracted stubs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp10_ct.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/deferred_contracts.asm" <<'EOF'
// Deferred contracts for the 6 core_emit routines with uncontracted callees in src/
if_arch aarch64
    contract assemble_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x8, x11, x12, x13, x14, x15, flags
        stack_max 1280
        stack_net 0
    end
    contract layout_and_emit_obj
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x8, x11, x12, x13, x14, x15, flags
        stack_max 1024
        stack_net 0
    end
    contract validate_match_cases
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
    contract write_expand_stdout
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract write_list_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
elseif_arch x86
    contract assemble_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1280
        stack_net 0
    end
    contract layout_and_emit_obj
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract validate_match_cases
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
    contract write_expand_stdout
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract write_list_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
end

contract we_emit_one_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
EOF

cat "$TMP/deferred_contracts.asm" src/core_emit.asm > "$TMP/core_emit_all.asm"

cat > "$TMP/driver.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp10_env.asm" as kyogre
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp10/shdr.asm" as shdr
include once "tests/difftest/fixtures/wp10/core.asm" as core
include once "tests/difftest/fixtures/wp10/core_abi.asm" as core_abi
include once "tests/difftest/fixtures/wp10/core_decl.asm" as core_decl
include once "tests/difftest/fixtures/wp10/core_gc.asm" as core_gc
include once "tests/difftest/fixtures/wp10/debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp10/elf64_obj.asm" as elf64_obj
include once "tests/difftest/fixtures/wp10/expr.asm" as expr
include once "tests/difftest/fixtures/wp10/ext.asm" as ext
include once "tests/difftest/fixtures/wp10/a64_enc.asm" as a64_enc
include once "tests/difftest/fixtures/wp10/x86_enc.asm" as x86_enc
include once "tests/difftest/fixtures/wp10/a64_dis.asm" as a64_dis
include once "tests/difftest/fixtures/wp10/x86_dis.asm" as x86_dis
include once "$TMP/core_emit_all.asm" as core_emit
EOF

python3 "$SCRIPT_DIR/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp10_env.asm

for abi in aapcs64 sysv_x64; do
    out=$(./kyogre advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts --strict "$TMP/driver.asm")
    ce_p=$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] core_emit\.' || true)
    if [ "$ce_p" -ne 16 ] || printf '%s\n' "$out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        echo "FAIL: selfhost advise --abi $abi --contracts --strict (core_emit=$ce_p/16)"
        printf '%s\n' "$out" | grep -E '^\[(VIOLATED|UNPROVEN)|findings' || true
        exit 1
    fi
    seed_out=$(./bootstrap/kyogre advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts "$TMP/driver.asm")
    s_ce_p=$(printf '%s\n' "$seed_out" | grep -c '^\[PROVEN  \] core_emit\.' || true)
    if [ "$s_ce_p" -ne 16 ] || printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' | grep -qE 'core_emit\.'; then
        echo "FAIL: seed advise --abi $abi --contracts (core_emit=$s_ce_p/16)"
        printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' || true
        exit 1
    fi
    echo "  PASS: WP10 strict contracts --abi $abi: core_emit=16/16 (PROVEN on selfhost + seed, 0 findings)"
done
