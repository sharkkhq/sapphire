#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
SCRATCH="$ROOT/build/test_advise_cb_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$SAPPHIRE" ]; then
    echo "ERROR: sapphire not found at $SAPPHIRE" >&2
    exit 1
fi

pass=0
fail=0

expect_grep() {
    local desc="$1"
    local pat="$2"
    local text="$3"
    if echo "$text" | grep -qE "$pat"; then
        pass=$((pass + 1))
    else
        echo "FAIL: $desc (expected /$pat/)" >&2
        echo "$text" >&2
        fail=$((fail + 1))
    fi
}

echo "==> Test 1: x86-64 callback slot stores (positive + negative)..."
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

// Compatible: requires subset of inputs (rdi), produces rax, clobbers subset (rcx), stack_max 16 <= 32
contract fn_good
    inputs    rdi
    outputs   rax
    clobbers  rcx
    stack_max 16
    stack_net 0
end

// Incompatible: requires extra input rdx not provided by cb_io
contract fn_bad_in
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx
    stack_max 16
    stack_net 0
end

// Incompatible: missing required output rax
contract fn_bad_out
    inputs    rdi
    outputs   none
    clobbers  rcx
    stack_max 16
    stack_net 0
end

// Incompatible: clobbers r8 not allowed by cb_io
contract fn_bad_clob
    inputs    rdi
    outputs   rax
    clobbers  rcx, r8
    stack_max 16
    stack_net 0
end

// Incompatible: clobbers flags when cb_io does not
contract fn_bad_flags
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 16
    stack_net 0
end

// Incompatible: stack_max 64 > 32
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

OUT1="$(nice -n 10 "$SAPPHIRE" advise --target sysv_x64 --contracts "$SCRATCH/cb_slots_x64.asm" 2>&1 || true)"
expect_grep "pop_good PROVEN"          '^\[PROVEN  \] cb_slots_x64\.pop_good ' "$OUT1"
expect_grep "pop_null PROVEN"          '^\[PROVEN  \] cb_slots_x64\.pop_null ' "$OUT1"
expect_grep "pop_bad_in VIOLATED"      '^\[VIOLATED\] cb_slots_x64\.pop_bad_in ' "$OUT1"
expect_grep "pop_bad_out VIOLATED"     '^\[VIOLATED\] cb_slots_x64\.pop_bad_out ' "$OUT1"
expect_grep "pop_bad_clob VIOLATED"    '^\[VIOLATED\] cb_slots_x64\.pop_bad_clob ' "$OUT1"
expect_grep "pop_bad_flags VIOLATED"   '^\[VIOLATED\] cb_slots_x64\.pop_bad_flags ' "$OUT1"
expect_grep "pop_bad_stack VIOLATED"   '^\[VIOLATED\] cb_slots_x64\.pop_bad_stack ' "$OUT1"
expect_grep "pop_uncontracted UNPROVEN" '^\[UNPROVEN\] cb_slots_x64\.pop_uncontracted ' "$OUT1"
expect_grep "pop_untyped_reg UNPROVEN" '^\[UNPROVEN\] cb_slots_x64\.pop_untyped_reg ' "$OUT1"
expect_grep "vt_good PROVEN"           '^\[PROVEN  \] cb_slots_x64\.vt_good ' "$OUT1"
expect_grep "vt_null PROVEN"           '^\[PROVEN  \] cb_slots_x64\.vt_null ' "$OUT1"
expect_grep "vt_viol VIOLATED"         '^\[VIOLATED\] cb_slots_x64\.vt_viol ' "$OUT1"
expect_grep "vt_unp UNPROVEN"          '^\[UNPROVEN\] cb_slots_x64\.vt_unp ' "$OUT1"

echo "==> Test 2: AArch64 callback slot stores (positive + negative)..."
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
a64_pop_viol:
    adr x1, a64_bad
    str x1, [x0, A64Ops.fn_slot]
    ret
a64_pop_unp:
    str x1, [x0, A64Ops.fn_slot]
    ret
EOF

OUT2="$(nice -n 10 "$SAPPHIRE" advise --target aarch64 --contracts "$SCRATCH/cb_slots_a64.asm" 2>&1 || true)"
expect_grep "a64_pop_ok PROVEN"     '^\[PROVEN  \] cb_slots_a64\.a64_pop_ok ' "$OUT2"
expect_grep "a64_pop_viol VIOLATED" '^\[VIOLATED\] cb_slots_a64\.a64_pop_viol ' "$OUT2"
expect_grep "a64_pop_unp UNPROVEN"  '^\[UNPROVEN\] cb_slots_a64\.a64_pop_unp ' "$OUT2"

echo "==> Test 3: Indirect jump tables (x86-64 + AArch64, positive + negative)..."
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

OUT3="$(nice -n 10 "$SAPPHIRE" advise --target sysv_x64 --contracts "$SCRATCH/jt_x64.asm" 2>&1 || true)"
expect_grep "dispatch_ok PROVEN"         '^\[PROVEN  \] jt_x64\.dispatch_ok ' "$OUT3"
expect_grep "dispatch_viol VIOLATED"     '^\[VIOLATED\] jt_x64\.dispatch_viol ' "$OUT3"
expect_grep "dispatch_writable UNPROVEN" '^\[UNPROVEN\] jt_x64\.dispatch_writable ' "$OUT3"
expect_grep "dispatch_nonlabel UNPROVEN" '^\[UNPROVEN\] jt_x64\.dispatch_nonlabel ' "$OUT3"
expect_grep "dispatch_unann UNPROVEN"    '^\[UNPROVEN\] jt_x64\.dispatch_unann ' "$OUT3"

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

OUT4="$(nice -n 10 "$SAPPHIRE" advise --target aarch64 --contracts "$SCRATCH/jt_a64.asm" 2>&1 || true)"
expect_grep "a64_jt_ok PROVEN" '^\[PROVEN  \] jt_a64\.a64_jt_ok ' "$OUT4"

echo "==> Test 4: check command (strict exit status & summary counts)..."
OUT5="$(nice -n 10 "$SAPPHIRE" check --target aarch64 --contracts "$SCRATCH/jt_a64.asm" 2>&1)"
expect_grep "check clean summary" '^# check summary: 1 proven, 0 violated, 0 unproven, 0 findings$' "$OUT5"

set +e
OUT6="$(nice -n 10 "$SAPPHIRE" check --target sysv_x64 --contracts "$SCRATCH/jt_x64.asm" 2>&1)"
RC6=$?
set -e
if [ "$RC6" -ne 0 ]; then
    pass=$((pass + 1))
else
    echo "FAIL: check should exit nonzero on VIOLATED/UNPROVEN" >&2
    fail=$((fail + 1))
fi
expect_grep "check violated/unproven summary" '^# check summary: 1 proven, 1 violated, 3 unproven, 4 findings$' "$OUT6"

cat > "$SCRATCH/strict_finding.asm" << 'EOF'
bits 64
f:
    mov rax, 1
    ret
EOF
set +e
OUT7="$(nice -n 10 "$SAPPHIRE" check --target x86 "$SCRATCH/strict_finding.asm" 2>&1)"
RC7=$?
set -e
if [ "$RC7" -ne 0 ]; then
    pass=$((pass + 1))
else
    echo "FAIL: check should exit nonzero on findings without contracts" >&2
    fail=$((fail + 1))
fi
expect_grep "check finding-only summary" '^# check summary: 0 proven, 0 violated, 0 unproven, 1 findings$' "$OUT7"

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
set +e
OUT8="$(nice -n 10 "$SAPPHIRE" check --target x86 "$SCRATCH/strict_unp_only.asm" 2>&1)"
RC8=$?
set -e
if [ "$RC8" -ne 0 ]; then
    pass=$((pass + 1))
else
    echo "FAIL: check should exit nonzero on UNPROVEN even without --contracts" >&2
    fail=$((fail + 1))
fi
expect_grep "check unproven-only summary" '^# check summary: 0 proven, 0 violated, 1 unproven, 1 findings$' "$OUT8"

echo "==> Test 5: PIC-safe relative jump tables (dword/word lbl - tbl) on x86_64 & aarch64..."
cat > "$SCRATCH/jt_rel_x64.asm" << 'EOF'
bits 64

contract rel_dispatch_ok
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract rel_word_ok
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract rel_dispatch_viol
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract rel_dispatch_bad_base
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

region rodata, align=4
rel_tbl_ok:
    dword (rel_ok_c0 - rel_tbl_ok)
    dword (rel_ok_c1 - rel_tbl_ok)

rel_tbl_word:
    word (rel_w_c0 - rel_tbl_word)
    word (rel_w_c1 - rel_tbl_word)

rel_tbl_viol:
    dword (rel_v_c0 - rel_tbl_viol)
    dword (rel_v_c1 - rel_tbl_viol)

rel_tbl_bad_base:
    dword (rel_bb_c0 - rw_base)
end

region data, align=4
rw_base:
    dword 0
end

region text, align=16
rel_dispatch_ok:
    lea rcx, [rel rel_tbl_ok]
    movsxd rax, dword [rcx + rdi*4]
    add rax, rcx
    jmp rax  // advise:jumptable rel_tbl_ok
rel_ok_c0:
    mov eax, 1
    ret
rel_ok_c1:
    mov eax, 2
    ret

rel_word_ok:
    lea rcx, [rel rel_tbl_word]
    movsx rax, word [rcx + rdi*2]
    add rax, rcx
    jmp rax  // advise:jumptable rel_tbl_word
rel_w_c0:
    mov eax, 10
    ret
rel_w_c1:
    mov eax, 20
    ret

rel_dispatch_viol:
    lea rcx, [rel rel_tbl_viol]
    movsxd rax, dword [rcx + rdi*4]
    add rax, rcx
    jmp rax  // advise:jumptable rel_tbl_viol
rel_v_c0:
    mov eax, 1
    ret
rel_v_c1:
    mov r9, rdi
    mov eax, 2
    ret

rel_dispatch_bad_base:
    lea rcx, [rel rel_tbl_bad_base]
    movsxd rax, dword [rcx + rdi*4]
    add rax, rcx
    jmp rax  // advise:jumptable rel_tbl_bad_base
rel_bb_c0:
    mov eax, 1
    ret
end

emit text
emit rodata
emit data
EOF

OUT9="$(nice -n 10 "$SAPPHIRE" advise --target sysv_x64 --contracts "$SCRATCH/jt_rel_x64.asm" 2>&1 || true)"
expect_grep "rel_dispatch_ok PROVEN"         '^\[PROVEN  \] jt_rel_x64\.rel_dispatch_ok ' "$OUT9"
expect_grep "rel_word_ok PROVEN"             '^\[PROVEN  \] jt_rel_x64\.rel_word_ok ' "$OUT9"
expect_grep "rel_dispatch_viol VIOLATED"     '^\[VIOLATED\] jt_rel_x64\.rel_dispatch_viol ' "$OUT9"
expect_grep "rel_dispatch_bad_base UNPROVEN" '^\[UNPROVEN\] jt_rel_x64\.rel_dispatch_bad_base ' "$OUT9"

cat > "$SCRATCH/jt_rel_a64.asm" << 'EOF'
contract a64_rel_ok
    inputs    x0
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

contract a64_rel_viol
    inputs    x0
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end

region rodata, align=4
a64_rel_tbl_ok:
    dword (a64_rel_c0 - a64_rel_tbl_ok)
    dword (a64_rel_c1 - a64_rel_tbl_ok)

a64_rel_tbl_viol:
    dword (a64_rel_v0 - a64_rel_tbl_viol)
    dword (a64_rel_v1 - a64_rel_tbl_viol)
end

region text, align=4
a64_rel_ok:
    adr x1, a64_rel_tbl_ok
    ldrsw x2, [x1, x0, lsl 2]
    add x0, x1, x2
    br x0  // advise:jumptable a64_rel_tbl_ok
a64_rel_c0:
    mov x0, 1
    ret
a64_rel_c1:
    mov x0, 2
    ret

a64_rel_viol:
    adr x1, a64_rel_tbl_viol
    ldrsw x2, [x1, x0, lsl 2]
    add x0, x1, x2
    br x0  // advise:jumptable a64_rel_tbl_viol
a64_rel_v0:
    mov x0, 1
    ret
a64_rel_v1:
    mov x9, x0
    mov x0, 2
    ret
end

emit text
emit rodata
EOF

OUT10="$(nice -n 10 "$SAPPHIRE" advise --target aarch64 --contracts "$SCRATCH/jt_rel_a64.asm" 2>&1 || true)"
expect_grep "a64_rel_ok PROVEN"     '^\[PROVEN  \] jt_rel_a64\.a64_rel_ok ' "$OUT10"
expect_grep "a64_rel_viol VIOLATED" '^\[VIOLATED\] jt_rel_a64\.a64_rel_viol ' "$OUT10"

echo "=== Summary: $pass passed, $fail failed ==="
if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "[PASS] ALL ADVISOR CALLBACK & JUMPTABLE SOUNDNESS TESTS PASSED"
