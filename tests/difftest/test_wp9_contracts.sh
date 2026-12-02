#!/usr/bin/env bash
# Standalone strict contract verification for ALL 44 WP9 routines
# (17 in src/core_abi.asm + 27 in src/core_decl.asm) on both aapcs64 & sysv_x64
# across both self-hosted ./kyogre and C17 seed ./bootstrap/kyogre.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/wp9_contracts.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Copy real src/core_abi.asm and append contracts for its 5 external-callee routines
cp src/core_abi.asm "$TMP/core_abi_all.asm"
cat >> "$TMP/core_abi_all.asm" <<'EOF'

contract parse_contract_reg_num
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

if_arch aarch64
    contract parse_contract_reg_list
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 640
        stack_net 0
    end
    contract parse_contract_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
    contract parse_dll_import
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 2048
        stack_net 0
    end
    contract parse_pin_decl
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
elseif_arch x86
    contract parse_contract_reg_list
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 640
        stack_net 0
    end
    contract parse_contract_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract parse_dll_import
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 2048
        stack_net 0
    end
    contract parse_pin_decl
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
end
EOF

# Copy real src/core_decl.asm and append contracts for its 10 external-callee routines
cp src/core_decl.asm "$TMP/core_decl_all.asm"
cat >> "$TMP/core_decl_all.asm" <<'EOF'

contract add_cli_define
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

contract find_or_create_region
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 160
    stack_net 0
end

if_arch aarch64
    contract eval_const_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
    contract add_const_int
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
    contract parse_struct_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
    contract parse_enum_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
    contract validate_asserts
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
    contract emit_region_into_current
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, flags
        stack_max 512
        stack_net 0
    end
    contract parse_reserve_type
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
    contract parse_region_attrs
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
elseif_arch x86
    contract eval_const_cond
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
    contract add_const_int
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
    contract parse_struct_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract parse_enum_decl
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract validate_asserts
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
    contract emit_region_into_current
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
    contract parse_reserve_type
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
    contract parse_region_attrs
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
end
EOF

cat > "$TMP/driver.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp9_env.asm" as kyogre
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
include once "src/ieee.asm" as ieee
include once "tests/difftest/fixtures/wp9_a64_enc.asm" as a64_enc
include once "tests/difftest/fixtures/wp9_x86_enc.asm" as x86_enc
include once "tests/difftest/fixtures/wp9_core.asm" as core
include once "tests/difftest/fixtures/wp9_frames.asm" as frames
include once "tests/difftest/fixtures/wp9_ext.asm" as ext
include once "tests/difftest/fixtures/wp9_advise_contracts.asm" as advise_contracts
include once "tests/difftest/fixtures/wp9_debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp9_core_emit.asm" as core_emit
include once "tests/difftest/fixtures/wp9_expr_stub.asm" as expr
include once "$TMP/core_decl_all.asm" as core_decl
include once "$TMP/core_abi_all.asm" as core_abi
EOF

python3 "$SCRIPT_DIR/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp9_env.asm

for abi in aapcs64 sysv_x64; do
    out=$(./kyogre advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts --strict "$TMP/driver.asm")
    abi_p=$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] core_abi\.' || true)
    decl_p=$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] core_decl\.' || true)
    if [ "$abi_p" -ne 17 ] || [ "$decl_p" -ne 27 ] || printf '%s\n' "$out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        echo "FAIL: selfhost advise --abi $abi --contracts --strict (core_abi=$abi_p/17, core_decl=$decl_p/27)"
        printf '%s\n' "$out" | grep -E '^\[(VIOLATED|UNPROVEN)|findings' || true
        exit 1
    fi
    seed_out=$(./bootstrap/kyogre advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts "$TMP/driver.asm")
    s_abi_p=$(printf '%s\n' "$seed_out" | grep -c '^\[PROVEN  \] core_abi\.' || true)
    s_decl_p=$(printf '%s\n' "$seed_out" | grep -c '^\[PROVEN  \] core_decl\.' || true)
    if [ "$s_abi_p" -ne 17 ] || [ "$s_decl_p" -ne 27 ] || printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' | grep -qE 'core_abi\.|core_decl\.'; then
        echo "FAIL: seed advise --abi $abi --contracts (core_abi=$s_abi_p/17, core_decl=$s_decl_p/27)"
        printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' || true
        exit 1
    fi
    echo "  PASS: WP9 strict contracts --abi $abi: core_abi=17/17, core_decl=27/27 (44/44 PROVEN on selfhost + seed, 0 findings)"
done
