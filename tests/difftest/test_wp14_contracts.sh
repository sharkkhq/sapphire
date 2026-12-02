#!/usr/bin/env bash
# Standalone strict contract verification for ALL 15 WP14 routines in src/shader.asm
# on both aapcs64 & sysv_x64 across both self-hosted ./kyogre and C17 seed ./bootstrap/kyogre.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/wp14_contracts.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cp src/shader.asm "$TMP/shader_all.asm"
cat >> "$TMP/shader_all.asm" <<'EOF'

contract sh_eval_const
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

if_arch aarch64
    contract parse_decl
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end

    contract emit_as
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 3584
        stack_net 0
    end
elseif_arch x86
    contract parse_decl
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end

    contract emit_as
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 3584
        stack_net 0
    end
end
EOF

cat > "$TMP/driver.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp14_env.asm" as kyogre
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
include once "src/ieee.asm" as ieee
include once "tests/difftest/fixtures/wp9_expr_stub.asm" as expr
include once "tests/difftest/fixtures/wp14_core.asm" as core
include once "tests/difftest/fixtures/wp14_debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp14_core_decl.asm" as core_decl
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as gpu_ir3
import "std/gpu/spirv.asm" as gpu_spv
import "std/gpu/amd/rdna.asm" as gpu_rdna
emit gpu_ir3.text
emit gpu_spv.text
emit gpu_rdna.text
include once "$TMP/shader_all.asm" as shdr
EOF

python3 "$SCRIPT_DIR/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp14_env.asm

for abi in aapcs64 sysv_x64; do
    out=$(./kyogre advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts --strict "$TMP/driver.asm")
    sh_p=$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] shdr\.' || true)
    if [ "$sh_p" -ne 15 ] || printf '%s\n' "$out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        echo "FAIL: selfhost advise --abi $abi --contracts --strict (shdr=$sh_p/15)"
        printf '%s\n' "$out" | grep -E '^\[(VIOLATED|UNPROVEN)|findings' || true
        exit 1
    fi
    seed_out=$(./bootstrap/kyogre advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts "$TMP/driver.asm")
    s_sh_p=$(printf '%s\n' "$seed_out" | grep -c '^\[PROVEN  \] shdr\.' || true)
    if [ "$s_sh_p" -ne 15 ] || printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' | grep -q 'shdr\.'; then
        echo "FAIL: seed advise --abi $abi --contracts (shdr=$s_sh_p/15)"
        printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' || true
        exit 1
    fi
    echo "  PASS: WP14 strict contracts --abi $abi: shdr=15/15 PROVEN on selfhost + seed, 0 findings"
done
