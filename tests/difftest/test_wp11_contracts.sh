#!/usr/bin/env bash
# Standalone strict contract verification for all 53 routines in src/core.asm
# on both --abi aapcs64 and --abi sysv_x64 (selfhost --strict + C17 seed).
# 32 self-contained routines are contracted directly in src/core.asm;
# this harness injects contracts for the 21 deferred routines whose callees live
# in not-yet-migrated modules (WP12/WP13/WP16/WP19/WP20) against contracted stubs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp11_ct.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 "$ROOT/tests/difftest/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp11_env.asm >/dev/null

cat > "$TMP/deferred_contracts.asm" <<'EOF'
// Deferred contracts for the 21 core.asm routines awaiting WP12/WP13/WP16/WP19/WP20
contract is_reserved
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract alloc_unique_mod_name
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

if_arch aarch64
    contract try_eval_region_param
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract resolve_sym
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract define_user_label
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract eval_layout_int
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_include
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, flags
        stack_net 0
    end
    contract parse_include_ex
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, flags
        stack_net 0
    end
    contract pft_handle_inactive
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_handle_cond
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_parse_labels
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_dir_reserve
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_dir_layout
        inputs    abi.arg0, abi.arg1, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_dir_inc_imp
        inputs    abi.arg0, abi.arg1, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, flags
        stack_net 0
    end
    contract pft_dir_region
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_dir_emit
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_dir_alias
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_dir_export_extern
        inputs    abi.arg0, abi.arg1, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract pft_parse_insn
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x8, flags
        stack_net 0
    end
    contract parse_file_tokens
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, flags
        stack_net 0
    end
    contract layout_address_regions
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract try_eval_region_param
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract resolve_sym
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract define_user_label
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract eval_layout_int
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_include
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_include_ex
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_handle_inactive
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_handle_cond
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_parse_labels
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_dir_reserve
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_dir_layout
        inputs    abi.arg0, abi.arg1, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_dir_inc_imp
        inputs    abi.arg0, abi.arg1, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_dir_region
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_dir_emit
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_dir_alias
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_dir_export_extern
        inputs    abi.arg0, abi.arg1, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract pft_parse_insn
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_file_tokens
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract layout_address_regions
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end
EOF

cat "$TMP/deferred_contracts.asm" src/core.asm > "$TMP/core_all.asm"

cat > "$TMP/stub_frames.asm" <<'EOF'
FR_ACTIVE = 0
FR_CDEPTH = 8
FR_LINE   = 16
FR_SIZE   = 128

contract lookup_const
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract emit_epilogue
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract try_expand_mech_insn
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_open
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
lookup_const:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
emit_epilogue:
    do portable
        ret
    end
try_expand_mech_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
parse_open:
    do portable
        let r0 @ abi.ret0
        r0 = 1
        ret
    end
EOF

cat > "$TMP/stub_ext.asm" <<'EOF'
contract parse_do_block
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
parse_do_block:
    do portable
        ret
    end
EOF

cat > "$TMP/stub_shdr.asm" <<'EOF'
EAA_MID        = 0
EAA_SCOPE      = 8
EAA_BITS       = 16
EAA_TARGET_MOD = 24
EAA_SH_NAME    = 32
EAA_TOKS       = 40
EAA_NTOKS      = 48
EAA_POS_PTR    = 56
EAA_FILE       = 64
EAA_LINE       = 72
EAA_PREV_LBL   = 80
EAA_CUR_REGION = 88
EAA_SIZE       = 96

contract parse_decl
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract emit_as
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
parse_decl:
    do portable
        ret
    end
emit_as:
    do portable
        ret
    end
EOF

cat > "$TMP/stub_enc.asm" <<'EOF'
contract is_reg
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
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
is_reg:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
parse_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
EOF

cat > "$TMP/stub_core_abi.asm" <<'EOF'
CDA_MOD     = 0
CDA_SCOPE   = 8
CDA_TOKS    = 16
CDA_NTOKS   = 24
CDA_POS_PTR = 32
CDA_FILE    = 40
CDA_LINE    = 48
CDA_SIZE    = 56

DIA_MOD     = 0
DIA_SCOPE   = 8
DIA_BITS    = 16
DIA_TOKS    = 24
DIA_NTOKS   = 32
DIA_POS_PTR = 40
DIA_FILE    = 48
DIA_KW_LINE = 56
DIA_SIZE    = 64

contract abi_lookup_const
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract gpu_lookup_const
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract parse_contract_decl
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_pin_decl
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_dll_import
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
abi_lookup_const:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
gpu_lookup_const:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
parse_contract_decl:
    do portable
        ret
    end
parse_pin_decl:
    do portable
        ret
    end
parse_dll_import:
    do portable
        ret
    end
EOF

cat > "$TMP/stub_core_decl.asm" <<'EOF'
DBA_MOD     = 0
DBA_SCOPE   = 8
DBA_BITS    = 16
DBA_TOKS    = 24
DBA_NTOKS   = 32
DBA_POS_PTR = 40
DBA_FILE    = 48
DBA_KW_LINE = 56
DBA_SIZE    = 64

RAA_MOD       = 0
RAA_SCOPE     = 8
RAA_LHS       = 16
RAA_OP        = 24
RAA_RHS       = 32
RAA_LINE      = 40
RAA_FILE      = 48
RAA_NO_DOLLAR = 56
RAA_SIZE      = 64

BRPA_TOKS    = 0
BRPA_NTOKS   = 8
BRPA_POS_PTR = 16
BRPA_FILE    = 24
BRPA_RID     = 32
BRPA_MOD     = 40
BRPA_SCOPE   = 48
BRPA_SIZE    = 56

contract find_cli_define
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract is_end_closed_opener
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_arch_cond
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_abi_cond
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_gpu_cond
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract eval_const_cond
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract resolve_inc_path
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract parse_reserve_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract parse_region_params
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract parse_region_attrs
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract find_or_create_region
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract find_region
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract bind_region_params
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract emit_region_into_current
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract is_cmp_op
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract record_assert
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract parse_struct_decl
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract parse_enum_decl
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end

find_cli_define:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2
        r0 = 0
        a1 = 0
        a2 = 0
        ret
    end
is_end_closed_opener:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
eval_arch_cond:
eval_abi_cond:
eval_gpu_cond:
eval_const_cond:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
resolve_inc_path:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
parse_reserve_type:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2
        r0 = 0
        a1 = 0
        a2 = 0
        ret
    end
parse_region_params:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
parse_region_attrs:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        a4 = 0
        a5 = 0
        ret
    end
find_or_create_region:
find_region:
bind_region_params:
is_cmp_op:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
emit_region_into_current:
record_assert:
parse_struct_decl:
parse_enum_decl:
    do portable
        ret
    end
EOF

cat > "$TMP/stub_dbg.asm" <<'EOF'
EXP_INCLUDE      = 1
EXP_REGION_EMIT  = 2
EXP_REGION_PARAM = 3

contract push_exp
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract pop_exp
    inputs    abi.arg0, state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
contract pop_frame_exp
    inputs    state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
push_exp:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
pop_exp:
pop_frame_exp:
    do portable
        ret
    end
EOF

cat > "$TMP/stub_expr.asm" <<'EOF'
contract parse
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract eval
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
parse:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
eval:
    do portable
        let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        r0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        ret
    end
EOF

cp "$TMP/stub_enc.asm" "$TMP/stub_x86_enc.asm"

cat > "$TMP/driver.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp11_env.asm" as kyogre
include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "src/lexer.asm" as lexer
include once "$TMP/stub_expr.asm" as expr
include once "$TMP/stub_core_abi.asm" as core_abi
include once "$TMP/stub_core_decl.asm" as core_decl
include once "$TMP/stub_dbg.asm" as debug_info
include once "$TMP/stub_frames.asm" as frames
include once "$TMP/stub_ext.asm" as ext
include once "$TMP/stub_shdr.asm" as shdr
include once "$TMP/stub_enc.asm" as a64_enc
include once "$TMP/stub_x86_enc.asm" as x86_enc
include once "$TMP/core_all.asm" as core
EOF

for abi in aapcs64 sysv_x64; do
    out=$(./kyogre advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts --strict "$TMP/driver.asm" 2>&1) || true
    c_p=$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] core\.' || true)
    if [ "$c_p" -ne 54 ] || printf '%s\n' "$out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        echo "FAIL: selfhost advise --abi $abi --contracts --strict (core=$c_p/54)"
        printf '%s\n' "$out" | grep -E '^\[(VIOLATED|UNPROVEN)|findings|error:' || true
        exit 1
    fi
    seed_out=$(./bootstrap/kyogre advise -I "$TMP/env" -I "$ROOT" --abi "$abi" --contracts "$TMP/driver.asm" 2>&1) || true
    s_c_p=$(printf '%s\n' "$seed_out" | grep -c '^\[PROVEN  \] core\.' || true)
    if [ "$s_c_p" -ne 54 ] || printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)' | grep -qE 'core\.'; then
        echo "FAIL: seed advise --abi $abi --contracts (core=$s_c_p/54)"
        printf '%s\n' "$seed_out" | grep -E '^\[(VIOLATED|UNPROVEN)|error:' || true
        exit 1
    fi
    echo "  PASS: WP11 strict contracts --abi $abi: core=54/54 (PROVEN on selfhost + seed, 0 findings)"
done
