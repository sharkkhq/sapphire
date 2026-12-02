#!/usr/bin/env bash
# Standalone strict contract verification for ALL 31 WP12 routines in src/frames.asm
# on both --abi aapcs64 and --abi sysv_x64 across both self-hosted ./kyogre (--strict)
# and C17 seed ./bootstrap/kyogre.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${KYOGRE:-./kyogre}"
SEED="${SEED:-./bootstrap/kyogre}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp12_ct.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 "$SCRIPT_DIR/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp12_env.asm >/dev/null

cat > "$TMP/stub_a64.asm" <<'EOF'
RCLS_X = 1
contract parse_reg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract encode_bitmask
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_insn
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
parse_reg:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
encode_bitmask:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        ret
    end
parse_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
EOF

cat > "$TMP/stub_x86.asm" <<'EOF'
XR_GP64 = 4
XR_XMM  = 7
contract parse_reg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_insn
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
parse_reg:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
parse_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
EOF

cat > "$TMP/stub_x86_dis.asm" <<'EOF'
contract gp_name
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
align 4
gp_name:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
EOF

cat > "$TMP/stub_dbg.asm" <<'EOF'
EXP_FRAME = 1
contract record_frame
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract push_exp
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
record_frame:
    do portable
        ret
    end
push_exp:
    do portable
        ret
    end
EOF

cat > "$TMP/stub_cdecl.asm" <<'EOF'
contract lookup_prim_type
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
align 4
lookup_prim_type:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
EOF

cat > "$TMP/stub_cabi.asm" <<'EOF'
PIN_NAME = 0
contract abi_resolve_role
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract pin_find
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract pin_find_by_reg
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract pin_active_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract err_pin_reserved
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract err_pin_unmapped
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
abi_resolve_role:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        ret
    end
pin_find:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
pin_find_by_reg:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
pin_active_reg:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
err_pin_reserved:
    do portable
        ret
    end
err_pin_unmapped:
    do portable
        ret
    end
EOF

cat > "$TMP/stub_core.asm" <<'EOF'
contract emit_insn_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract find_mod_in_scope
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract find_ordinary_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_layout_int
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract expect_eol
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract skip_eol
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract reset_const_caches
    inputs    state
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract resolve_sym
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
emit_insn_stmt:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
find_mod_in_scope:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
find_ordinary_sym:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
sym_ptr:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
eval_layout_int:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2
        r0 = 0
        a1 = 0
        a2 = 1
        ret
    end
expect_eol:
    do portable
        ret
    end
skip_eol:
    do portable
        ret
    end
reset_const_caches:
    do portable
        ret
    end
resolve_sym:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 1
        ret
    end
EOF

cat > "$TMP/driver.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp12_env.asm" as kyogre
include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "src/lexer.asm" as lexer
include once "$TMP/stub_a64.asm" as a64_enc
include once "$TMP/stub_x86.asm" as x86_enc
include once "$TMP/stub_x86_dis.asm" as x86_dis
include once "$TMP/stub_dbg.asm" as debug_info
include once "$TMP/stub_cdecl.asm" as core_decl
include once "$TMP/stub_cabi.asm" as core_abi
include once "$TMP/stub_core.asm" as core
include once "src/expr.asm" as expr
include once "src/frames.asm" as frames
EOF

for abi in aapcs64 sysv_x64; do
    out=$("$KY" advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts --strict "$TMP/driver.asm")
    fr_p=$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] frames\.' || true)
    if [ "$fr_p" -ne 31 ] || printf '%s\n' "$out" | grep -qE '^\[(VIOLATED|UNPROVEN)' || ! printf '%s\n' "$out" | grep -q '0 findings'; then
        echo "FAIL: selfhost advise --abi $abi --contracts --strict (frames=$fr_p/31)"
        printf '%s\n' "$out" | grep -v '^\[PROVEN' || true
        exit 1
    fi
    seed_out=$("$SEED" advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts "$TMP/driver.asm")
    s_fr_p=$(printf '%s\n' "$seed_out" | grep -c '^\[PROVEN  \] frames\.' || true)
    if [ "$s_fr_p" -ne 31 ] || printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' | grep -q 'frames\.'; then
        echo "FAIL: seed advise --abi $abi --contracts (frames=$s_fr_p/31)"
        printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' || true
        exit 1
    fi
    echo "  PASS: WP12 strict contracts --abi $abi: frames=31/31 (PROVEN on selfhost + seed, 0 findings)"
done
