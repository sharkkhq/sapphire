#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SEED="$ROOT/bootstrap/sapphire"
SELFHOST="$ROOT/sapphire"
SCRATCH="$ROOT/build/test_seed_advise_cb_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$SEED" ]; then
    echo "ERROR: seed not found at $SEED" >&2
    exit 1
fi
if [ ! -x "$SELFHOST" ]; then
    echo "ERROR: selfhost not found at $SELFHOST" >&2
    exit 1
fi

pass=0
fail=0

# Compare seed vs selfhost advise/check output & exit status byte-for-byte.
check_parity() {
    local desc="$1"
    local verb="$2"
    shift 2
    local out_sh="$SCRATCH/sh.out"
    local out_seed="$SCRATCH/seed.out"
    local rc_sh=0
    local rc_seed=0

    set +e
    if [ "$verb" = "advise" ]; then
        "$SELFHOST" "$verb" --no-lint --no-fmt "$@" > "$out_sh" 2>&1
        rc_sh=$?
        "$SEED" "$verb" --no-lint --no-fmt "$@" > "$out_seed" 2>&1
        rc_seed=$?
    else
        "$SELFHOST" "$verb" "$@" > "$out_sh" 2>&1
        rc_sh=$?
        "$SEED" "$verb" "$@" > "$out_seed" 2>&1
        rc_seed=$?
    fi
    set -e

    if [ "$rc_sh" -ne "$rc_seed" ]; then
        echo "FAIL: $desc — exit status mismatch (selfhost=$rc_sh, seed=$rc_seed)" >&2
        fail=$((fail + 1))
        return
    fi
    if diff -u "$out_sh" "$out_seed" > "$SCRATCH/diff.out"; then
        pass=$((pass + 1))
    else
        echo "FAIL: $desc — output mismatch:" >&2
        cat "$SCRATCH/diff.out" >&2
        fail=$((fail + 1))
    fi
}

echo "==> 1. x86-64 callback slot stores & vtables (test_advise_callbacks.sh fixture 1)..."
cat > "$SCRATCH/cb_slots_x64.asm" << 'EOF'
bits 64

contract cb_io
    callback
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx
    stack_max 32
    stack_net 0
end

struct Ops
    fn_slot: u64  // advise:callback cb_io
    tag:     u64
end

contract fn_good
    inputs    rdi
    outputs   rax
    clobbers  rcx
    stack_max 16
    stack_net 0
end

contract fn_bad_in
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx
    stack_max 16
    stack_net 0
end

contract fn_bad_out
    inputs    rdi
    outputs   none
    clobbers  rcx
    stack_max 16
    stack_net 0
end

contract fn_bad_clob
    inputs    rdi
    outputs   rax
    clobbers  rcx, r8
    stack_max 16
    stack_net 0
end

contract fn_bad_flags
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 16
    stack_net 0
end

contract fn_bad_stack
    inputs    rdi
    outputs   rax
    clobbers  rcx
    stack_max 64
    stack_net 0
end

contract pop_good
    inputs    rdi
    outputs   none
    clobbers  rax
    stack_max 0
    stack_net 0
end

contract pop_null
    inputs    rdi
    outputs   none
    clobbers  rax, flags
    stack_max 0
    stack_net 0
end

contract pop_bad_in
    inputs    rdi
    outputs   none
    clobbers  rax
    stack_max 0
    stack_net 0
end

contract pop_bad_out
    inputs    rdi
    outputs   none
    clobbers  rax
    stack_max 0
    stack_net 0
end

contract pop_bad_clob
    inputs    rdi
    outputs   none
    clobbers  rax
    stack_max 0
    stack_net 0
end

contract pop_bad_flags
    inputs    rdi
    outputs   none
    clobbers  rax
    stack_max 0
    stack_net 0
end

contract pop_bad_stack
    inputs    rdi
    outputs   none
    clobbers  rax
    stack_max 0
    stack_net 0
end

contract pop_uncontracted
    inputs    rdi
    outputs   none
    clobbers  rax
    stack_max 0
    stack_net 0
end

contract pop_untyped_reg
    inputs    rdi, rsi
    outputs   none
    clobbers  none
    stack_max 0
    stack_net 0
end

region rodata, align=8
vt_good:  // advise:vtable Ops
    qword fn_good
    qword 42

vt_null:  // advise:vtable Ops
    qword 0
    qword 1

vt_viol:  // advise:vtable Ops
    qword fn_bad_clob
    qword 0

vt_unp:  // advise:vtable Ops
    qword fn_no_contract
    qword 0
end

region text, align=16
fn_good:
    mov rax, rdi
    mov rcx, rdi
    ret

fn_bad_in:
    mov rax, rdx
    ret

fn_bad_out:
    mov rcx, rdi
    ret

fn_bad_clob:
    mov rax, rdi
    mov r8, rdi
    ret

fn_bad_flags:
    mov rax, rdi
    test rax, rax
    ret

fn_bad_stack:
    sub rsp, 64
    mov rax, rdi
    add rsp, 64
    ret

fn_no_contract:
    mov rax, rdi
    ret

pop_good:
    lea rax, [fn_good]
    mov qword [rdi + Ops.fn_slot], rax
    ret

pop_null:
    xor eax, eax
    mov qword [rdi + Ops.fn_slot], rax
    ret

pop_bad_in:
    lea rax, [fn_bad_in]
    mov qword [rdi + Ops.fn_slot], rax
    ret

pop_bad_out:
    lea rax, [fn_bad_out]
    mov qword [rdi + Ops.fn_slot], rax
    ret

pop_bad_clob:
    lea rax, [fn_bad_clob]
    mov qword [rdi + Ops.fn_slot], rax
    ret

pop_bad_flags:
    lea rax, [fn_bad_flags]
    mov qword [rdi + Ops.fn_slot], rax
    ret

pop_bad_stack:
    lea rax, [fn_bad_stack]
    mov qword [rdi + Ops.fn_slot], rax
    ret

pop_uncontracted:
    lea rax, [fn_no_contract]
    mov qword [rdi + Ops.fn_slot], rax
    ret

pop_untyped_reg:
    mov qword [rdi + Ops.fn_slot], rsi
    ret
end

emit text
emit rodata
EOF

check_parity "cb_slots_x64 (advise --target sysv_x64 --contracts)" advise --target sysv_x64 --contracts "$SCRATCH/cb_slots_x64.asm"
check_parity "cb_slots_x64 (check --target sysv_x64 --contracts)" check --target sysv_x64 --contracts "$SCRATCH/cb_slots_x64.asm"

echo "==> 2. AArch64 callback slot stores (test_advise_callbacks.sh fixture 2)..."
cat > "$SCRATCH/cb_slots_a64.asm" << 'EOF'
contract cb_a64
    callback
    inputs    x0
    outputs   x0
    clobbers  x1
    stack_max 16
    stack_net 0
end

struct A64Ops
    fn_slot: u64  // advise:callback cb_a64
end

contract a64_good
    inputs    x0
    outputs   x0
    clobbers  x1
    stack_max 0
    stack_net 0
end

contract a64_bad
    inputs    x0
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract a64_pop_ok
    inputs    x0
    outputs   none
    clobbers  x1
    stack_max 0
    stack_net 0
end

contract a64_pop_null
    inputs    x0
    outputs   none
    clobbers  none
    stack_max 0
    stack_net 0
end

contract a64_pop_viol
    inputs    x0
    outputs   none
    clobbers  x1
    stack_max 0
    stack_net 0
end

contract a64_pop_unp
    inputs    x0, x1
    outputs   none
    clobbers  none
    stack_max 0
    stack_net 0
end

a64_good:
    mov x1, x0
    ret
a64_bad:
    mov x2, x0
    ret
a64_pop_ok:
    adr x1, a64_good
    str x1, [x0, A64Ops.fn_slot]
    ret
a64_pop_null:
    str xzr, [x0, A64Ops.fn_slot]
    ret
a64_pop_viol:
    adr x1, a64_bad
    str x1, [x0, A64Ops.fn_slot]
    ret
a64_pop_unp:
    str x1, [x0, A64Ops.fn_slot]
    ret
EOF

check_parity "cb_slots_a64 (advise --target aarch64 --contracts)" advise --target aarch64 --contracts "$SCRATCH/cb_slots_a64.asm"
check_parity "cb_slots_a64 (check --target aapcs64 --contracts)" check --target aapcs64 --contracts "$SCRATCH/cb_slots_a64.asm"

echo "==> 3. Indirect jump tables (x86-64 + AArch64, test_advise_callbacks.sh fixture 3)..."
cat > "$SCRATCH/jt_x64.asm" << 'EOF'
bits 64

contract dispatch_ok
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract dispatch_viol
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract dispatch_writable
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract dispatch_nonlabel
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract dispatch_unann
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

region rodata, align=8
jt_good:
    qword ok_case0
    qword ok_case1

jt_bad_clob:
    qword v_case0
    qword v_case1

jt_bad_int:
    qword nl_case0
    qword 0x1234
end

region data, align=8
jt_rw:
    qword rw_case0
end

region text, align=16
dispatch_ok:
    lea rcx, [jt_good]
    jmp [rcx + rdi*8]  // advise:jumptable jt_good
ok_case0:
    mov eax, 1
    ret
ok_case1:
    mov eax, 2
    ret

dispatch_viol:
    lea rcx, [jt_bad_clob]
    jmp [rcx + rdi*8]  // advise:jumptable jt_bad_clob
v_case0:
    mov eax, 1
    ret
v_case1:
    mov r9, rdi
    mov eax, 2
    ret

dispatch_writable:
    lea rcx, [jt_rw]
    jmp [rcx + rdi*8]  // advise:jumptable jt_rw
rw_case0:
    mov eax, 1
    ret

dispatch_nonlabel:
    lea rcx, [jt_bad_int]
    jmp [rcx + rdi*8]  // advise:jumptable jt_bad_int
nl_case0:
    mov eax, 1
    ret

dispatch_unann:
    lea rcx, [jt_good]
    jmp [rcx + rdi*8]
end

emit text
emit rodata
emit data
EOF

check_parity "jt_x64 (advise --target sysv_x64 --contracts)" advise --target sysv_x64 --contracts "$SCRATCH/jt_x64.asm"
check_parity "jt_x64 (check --target sysv_x64 --contracts)" check --target sysv_x64 --contracts "$SCRATCH/jt_x64.asm"

cat > "$SCRATCH/jt_a64.asm" << 'EOF'
contract a64_jt_ok
    inputs    x0
    outputs   x0
    clobbers  x1
    stack_max 0
    stack_net 0
end

region rodata, align=8
a64_tbl:
    qword a64_c0
    qword a64_c1
end

region text, align=4
a64_jt_ok:
    adr x1, a64_tbl
    ldr x1, [x1, x0, lsl 3]
    br x1  // advise:jumptable a64_tbl
a64_c0:
    mov x0, 1
    ret
a64_c1:
    mov x0, 2
    ret
end

emit text
emit rodata
EOF

check_parity "jt_a64 (check --target aarch64 --contracts)" check --target aarch64 --contracts "$SCRATCH/jt_a64.asm"
check_parity "jt_a64 (check --target aapcs64 --contracts)" check --target aapcs64 --contracts "$SCRATCH/jt_a64.asm"

echo "==> 4. check unproven-only & finding-only (test_advise_callbacks.sh fixture 4)..."
cat > "$SCRATCH/strict_unp_only.asm" << 'EOF'
bits 64
contract u
    inputs    rdi
    outputs   rax
    clobbers  none
    stack_max 0
    stack_net 0
end
u:
    call rdi
    ret
EOF
check_parity "strict_unp_only (check --target x86)" check --target x86 "$SCRATCH/strict_unp_only.asm"

cat > "$SCRATCH/strict_finding.asm" << 'EOF'
bits 64
f:
    mov rax, 1
    ret
EOF
set +e
SH_SF="$("$SELFHOST" check --target x86 "$SCRATCH/strict_finding.asm" 2>&1)"
RC_SH_SF=$?
SEED_SF="$("$SEED" check --target x86 "$SCRATCH/strict_finding.asm" 2>&1)"
RC_SEED_SF=$?
set -e
SH_SUM="$(echo "$SH_SF" | grep '^# check summary:')"
SEED_SUM="$(echo "$SEED_SF" | grep '^# check summary:')"
if [ "$RC_SH_SF" -eq "$RC_SEED_SF" ] && [ "$SH_SUM" = "$SEED_SUM" ]; then
    pass=$((pass + 1))
else
    echo "FAIL: strict_finding exit/summary mismatch (sh=$RC_SH_SF '$SH_SUM', seed=$RC_SEED_SF '$SEED_SUM')" >&2
    fail=$((fail + 1))
fi

echo "==> 5. Indirect callsites with advise:contract (x86-64 from test_ktr.sh + AArch64 blr)..."
cat > "$SCRATCH/cb_sound_x64.asm" << 'EOF'
bits 64
contract cb_ok
    callback
    inputs   rdi
    outputs  rax
    clobbers rcx, flags
    stack_max 16
    stack_net 0
end
contract caller_ok
    inputs   rdi, rsi
    outputs  rax
    clobbers rcx, flags
    stack_max 24
    stack_net 0
end
contract caller_viol
    inputs   rdi, rsi
    outputs  rax
    clobbers flags
    stack_max 24
    stack_net 0
end
contract caller_unann
    inputs   rdi, rsi
    outputs  rax
    clobbers rcx, flags
    stack_max 24
    stack_net 0
end
caller_ok:
    call rsi  // advise:contract cb_ok
    ret
caller_viol:
    call rsi  // advise:contract cb_ok
    ret
caller_unann:
    call rsi
    ret
EOF
check_parity "cb_sound_x64 (advise --target sysv_x64 --contracts)" advise --target sysv_x64 --contracts "$SCRATCH/cb_sound_x64.asm"
check_parity "cb_sound_x64 (check --target sysv_x64 --contracts)" check --target sysv_x64 --contracts "$SCRATCH/cb_sound_x64.asm"

cat > "$SCRATCH/cb_sound_a64.asm" << 'EOF'
contract cb_ok
    callback
    inputs   x0
    outputs  x0
    clobbers x1
    stack_max 16
    stack_net 0
end
contract caller_ok
    inputs   x0, x2
    outputs  x0
    clobbers x1, x30
    stack_max 16
    stack_net 0
end
contract caller_viol
    inputs   x0, x2
    outputs  x0
    clobbers x30
    stack_max 16
    stack_net 0
end
contract caller_unann
    inputs   x0, x2
    outputs  x0
    clobbers x1, x30
    stack_max 16
    stack_net 0
end
caller_ok:
    blr x2  // advise:contract cb_ok
    ret
caller_viol:
    blr x2  // advise:contract cb_ok
    ret
caller_unann:
    blr x2
    ret
EOF
check_parity "cb_sound_a64 (advise --target aarch64 --contracts)" advise --target aarch64 --contracts "$SCRATCH/cb_sound_a64.asm"
check_parity "cb_sound_a64 (check --target aapcs64 --contracts)" check --target aapcs64 --contracts "$SCRATCH/cb_sound_a64.asm"

echo "==> 6. Cross-module callback contracts, vtables, data directives, & provenance edge cases..."
cat > "$SCRATCH/cb_iface.asm" << 'EOF'
bits 64

contract cb_handler
    callback
    inputs    rdi
    outputs   rax
    clobbers  rcx
    stack_max 16
    stack_net 0
end

struct HandlerTbl
    run: u64  // advise:callback cb_handler
end
EOF

cat > "$SCRATCH/cb_user_x64.asm" << 'EOF'
bits 64
import "cb_iface.asm" as iface

contract impl_ok
    inputs    rdi
    outputs   rax
    clobbers  rcx
    stack_max 0
    stack_net 0
end

contract impl_bad
    inputs    rdi
    outputs   rax
    clobbers  r9
    stack_max 0
    stack_net 0
end

contract caller_mod
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx
    stack_max 24
    stack_net 0
end

contract pop_copy_reg
    inputs    rdi
    outputs   none
    clobbers  rax, rdx
    stack_max 0
    stack_net 0
end

region rodata, align=8
vt_mod_ok:  // advise:vtable iface.HandlerTbl
    qword impl_ok

vt_mod_bad:  // advise:vtable iface.HandlerTbl
    qword impl_bad

cb_data_ok:
    qword impl_ok, 0  // advise:callback iface.cb_handler

cb_data_bad:
    qword impl_bad  // advise:callback iface.cb_handler
end

region text, align=16
impl_ok:
    mov rax, rdi
    mov rcx, rdi
    ret

impl_bad:
    mov rax, rdi
    mov r9, rdi
    ret

caller_mod:
    call rsi  // advise:contract iface.cb_handler
    ret

pop_copy_reg:
    lea rax, [impl_ok]
    mov rdx, rax
    mov qword [rdi + iface.HandlerTbl.run], rdx
    ret
end

emit text
emit rodata
EOF

check_parity "cb_user_x64 cross-module (advise --target sysv_x64 --contracts -I)" \
    advise --target sysv_x64 --contracts -I "$SCRATCH" "$SCRATCH/cb_user_x64.asm"

echo "=== Seed vs Self-Host Callback Parity Summary: $pass passed, $fail failed ==="
if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "[PASS] ALL SEED VS SELF-HOST ADVISE CALLBACK PARITY CHECKS PASSED"
