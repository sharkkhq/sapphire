#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SEED="./bootstrap/sapphire"
SELF="./sapphire"

if [ ! -x "$SEED" ] || [ ! -x "$SELF" ]; then
    echo "FAIL: both $SEED and $SELF must be built first"
    exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

POS_RAW=0
POS_OBJ=0
NEG_CNT=0

# Compare byte-identical raw output between C17 seed and self-hosted assembler
parity_raw() {
    local label="$1"
    shift
    local seed_out="$TMP/seed.bin"
    local self_out="$TMP/self.bin"
    if ! "$SEED" build "$@" -o "$seed_out" 2>"$TMP/seed.err"; then
        echo "FAIL ($label): seed failed:"
        cat "$TMP/seed.err"
        exit 1
    fi
    if ! "$SELF" build "$@" -o "$self_out" 2>"$TMP/self.err"; then
        echo "FAIL ($label): self-host failed:"
        cat "$TMP/self.err"
        exit 1
    fi
    if ! cmp -s "$seed_out" "$self_out"; then
        echo "FAIL ($label): raw output mismatch between seed and self-host"
        echo "  seed bytes: $(wc -c < "$seed_out"), self bytes: $(wc -c < "$self_out")"
        exit 1
    fi
    POS_RAW=$((POS_RAW + 1))
}

# Compare byte-identical elf64-obj output between C17 seed and self-hosted assembler
parity_obj() {
    local label="$1"
    shift
    local seed_out="$TMP/seed.o"
    local self_out="$TMP/self.o"
    if ! "$SEED" build --emit obj "$@" -o "$seed_out" 2>"$TMP/seed.err"; then
        echo "FAIL ($label): seed elf64-obj failed:"
        cat "$TMP/seed.err"
        exit 1
    fi
    if ! "$SELF" build --emit obj "$@" -o "$self_out" 2>"$TMP/self.err"; then
        echo "FAIL ($label): self-host elf64-obj failed:"
        cat "$TMP/self.err"
        exit 1
    fi
    if ! cmp -s "$seed_out" "$self_out"; then
        echo "FAIL ($label): elf64-obj output mismatch between seed and self-host"
        echo "  seed bytes: $(wc -c < "$seed_out"), self bytes: $(wc -c < "$self_out")"
        exit 1
    fi
    POS_OBJ=$((POS_OBJ + 1))
}

# Require BOTH seed and self-host to reject an invalid input
parity_neg() {
    local label="$1"
    shift
    if "$SEED" build "$@" -o "$TMP/neg_seed.bin" 2>/dev/null; then
        echo "FAIL ($label): seed unexpectedly accepted negative case"
        exit 1
    fi
    if "$SELF" build "$@" -o "$TMP/neg_self.bin" 2>/dev/null; then
        echo "FAIL ($label): self-host unexpectedly accepted negative case"
        exit 1
    fi
    NEG_CNT=$((NEG_CNT + 1))
}

# Require BOTH seed and self-host to reject a CLI usage error with exit 2
parity_neg_cli() {
    local label="$1"
    shift
    local rc_seed=0 rc_self=0
    set +e
    "$SEED" build "$@" -o "$TMP/neg_seed.bin" 2>/dev/null
    rc_seed=$?
    "$SELF" build "$@" -o "$TMP/neg_self.bin" 2>/dev/null
    rc_self=$?
    set -e
    if [ "$rc_seed" -ne 2 ] || [ "$rc_self" -ne 2 ]; then
        echo "FAIL ($label): expected exit 2 from both seed ($rc_seed) and self-host ($rc_self)"
        exit 1
    fi
    NEG_CNT=$((NEG_CNT + 1))
}

echo "=== 1. Canonical --target Profiles, if_abi/elseif_abi, --map Parity ==="
cat > "$TMP/cond.asm" <<'EOF'
if_abi sysv_x64
    byte 1
elseif_abi win64_x64
    byte 2
elseif_abi aapcs64
    byte 3
elseif_abi win64_a64
    byte 4
elseif_abi darwin_a64
    byte 5
elseif_abi darwin_x64
    byte 6
else
    byte 0
end

if_abi lp64
    byte 0x10
elseif_abi llp64
    byte 0x20
else
    byte 0x00
end

if_abi windows
    byte 0xA0
elseif_abi linux
    byte 0xB0
elseif_abi darwin
    byte 0xC0
else
    byte 0x00
end

if_abi none
    byte 0xFF
end
EOF

for canon in sysv_x64 win64_x64 aapcs64 win64_a64 darwin_a64 darwin_x64; do
    parity_raw "cond --target $canon" --target "$canon" "$TMP/cond.asm"
    "$SEED" build --target "$canon" --map "$TMP/m_seed.txt" "$TMP/cond.asm" -o "$TMP/m_seed.bin"
    "$SELF" build --target "$canon" --map "$TMP/m_self.txt" "$TMP/cond.asm" -o "$TMP/m_self.bin"
    grep -q "^abi:        $canon\$" "$TMP/m_seed.txt"
    grep -q "^abi:        $canon\$" "$TMP/m_self.txt"
done

for bare in x86 aarch64; do
    parity_raw "cond --target $bare" --target "$bare" "$TMP/cond.asm"
    "$SEED" build --target "$bare" --map "$TMP/m0_seed.txt" "$TMP/cond.asm" -o "$TMP/m0_seed.bin"
    "$SELF" build --target "$bare" --map "$TMP/m0_self.txt" "$TMP/cond.asm" -o "$TMP/m0_self.bin"
    ! grep -q "^abi:" "$TMP/m0_seed.txt"
    ! grep -q "^abi:" "$TMP/m0_self.txt"
done

echo "=== 2. *_abixyz.asm Unit Selection, Logical Module Names, -I & Escape ==="
mkdir -p "$TMP/unit" "$TMP/inc1" "$TMP/inc2"
cat > "$TMP/unit/worker.asm" <<'EOF'
region text
tag: byte 0x00
end
EOF
cat > "$TMP/unit/worker_abisysv_x64.asm" <<'EOF'
bits 64
region text
tag: byte 0x11
ret_id: mov rax, rdi
        ret
end
EOF
cat > "$TMP/unit/worker_abiwin64_x64.asm" <<'EOF'
bits 64
region text
tag: byte 0x22
ret_id: mov rax, rcx
        ret
end
EOF
cat > "$TMP/unit/worker_abiaapcs64.asm" <<'EOF'
region text
tag: byte 0x33
ret_id: ret
end
EOF
cat > "$TMP/unit/app.asm" <<'EOF'
import "worker.asm"
emit worker.text
EOF
cat > "$TMP/unit/escape.asm" <<'EOF'
import "worker_abisysv_x64.asm" as w
emit w.text
EOF

parity_raw "unit no --abi" --target x86 "$TMP/unit/app.asm"
parity_raw "unit sysv_x64" --target sysv_x64 "$TMP/unit/app.asm"
parity_raw "unit win64_x64" --target win64_x64 "$TMP/unit/app.asm"
parity_raw "unit aapcs64" --target aapcs64 "$TMP/unit/app.asm"
parity_raw "unit darwin_x64 fallback" --target darwin_x64 "$TMP/unit/app.asm"
parity_raw "unit escape" --target win64_x64 "$TMP/unit/escape.asm"

printf 'region text\nbyte 0xA1\nend\n' > "$TMP/inc1/modx.asm"
printf 'region text\nbyte 0xB2\nend\n' > "$TMP/inc2/modx_abisysv_x64.asm"
cat > "$TMP/inc_test.asm" <<'EOF'
import "modx.asm"
emit modx.text
EOF
parity_raw "-I dir1 generic beats dir2 variant" --target sysv_x64 -I "$TMP/inc1" -I "$TMP/inc2" "$TMP/inc_test.asm"
printf 'region text\nbyte 0xA9\nend\n' > "$TMP/inc1/modx_abisysv_x64.asm"
parity_raw "-I dir1 variant beats dir1 generic" --target sysv_x64 -I "$TMP/inc1" -I "$TMP/inc2" "$TMP/inc_test.asm"

echo "=== 3. Canonical Zero-Byte Symbol Aliases (raw + elf64-obj) ==="
cat > "$TMP/impl.asm" <<'EOF'
if_arch x86
    bits 64
    region text
    add_one:
        lea rax, [rdi + 1]
        ret
    end
elseif_arch aarch64
    region text
    add_one:
        add x0, x0, 1
        ret
    end
end
EOF
cat > "$TMP/use_alias.asm" <<'EOF'
import "impl.asm" as imp
alias inc = imp.add_one
alias inc2 = inc
if_arch x86
    bits 64
    caller:
        call inc2
        ret
elseif_arch aarch64
    caller:
        frame save x30
            bl inc2
        end
        ret
end
emit imp.text
EOF
cat > "$TMP/alias_obj.asm" <<'EOF'
if_arch x86
    bits 64
end
import "impl.asm" as imp
alias pub_inc = imp.add_one
export pub_inc, function
region text, alloc, exec
    if_arch x86
        nop
        nop
    elseif_arch aarch64
        nop
    end
    emit imp.text
end
EOF

parity_raw "alias sysv_x64" --target sysv_x64 "$TMP/use_alias.asm"
parity_raw "alias aapcs64" --target aapcs64 "$TMP/use_alias.asm"
parity_obj "alias elf64-obj sysv_x64" --target sysv_x64 "$TMP/alias_obj.asm"
parity_obj "alias elf64-obj aapcs64" --target aapcs64 "$TMP/alias_obj.asm"

echo "=== 4. ABI Constants, Contracts & let @ abi.<role> Across All 6 Profiles ==="
cat > "$TMP/abi_sum.asm" <<'EOF'
bits 64
if_abi win64_x64
    assert abi.SHADOW_SIZE == 32
    assert abi.STACK_ALIGN == 16
    assert abi.PTR_SIZE == 8
    assert abi.LONG_SIZE == 4
    assert abi.INT_ARGS == 4
    assert abi.FP_ARGS == 4
    assert abi.RED_ZONE == 0
    assert abi.IS_WINDOWS == 1
    assert abi.IS_LP64 == 0
elseif_abi sysv_x64
    assert abi.SHADOW_SIZE == 0
    assert abi.LONG_SIZE == 8
    assert abi.INT_ARGS == 6
    assert abi.FP_ARGS == 8
    assert abi.RED_ZONE == 128
    assert abi.IS_WINDOWS == 0
    assert abi.IS_LP64 == 1
elseif_abi aapcs64
    assert abi.SHADOW_SIZE == 0
    assert abi.LONG_SIZE == 8
    assert abi.INT_ARGS == 8
    assert abi.FP_ARGS == 8
    assert abi.RED_ZONE == 0
    assert abi.IS_WINDOWS == 0
    assert abi.IS_LP64 == 1
elseif_abi win64_a64
    assert abi.SHADOW_SIZE == 0
    assert abi.LONG_SIZE == 4
    assert abi.INT_ARGS == 8
    assert abi.IS_WINDOWS == 1
    assert abi.IS_LP64 == 0
elseif_abi darwin_a64
    assert abi.RED_ZONE == 128
    assert abi.IS_LP64 == 1
elseif_abi darwin_x64
    assert abi.RED_ZONE == 128
    assert abi.INT_ARGS == 6
end

contract sum_u64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp
    stack_max 0
    stack_net 0
end

region text
sum_u64:
    do native
        let ptr @ abi.arg0, n @ abi.arg1, acc @ abi.t0, v @ abi.t1, out @ abi.ret0
        acc = 0
        while n ~= 0 do
            v = mem64[ptr]
            acc += v
            ptr += 8
            n -= 1
        end
        out = acc
    end
    ret
end
EOF
cat > "$TMP/abi_sum_run.asm" <<'EOF'
bits 64
import "abi_sum.asm" as m
emit m.text
EOF

for abi in sysv_x64 win64_x64 aapcs64 win64_a64 darwin_a64 darwin_x64; do
    parity_raw "abi_sum $abi" --target "$abi" "$TMP/abi_sum_run.asm"
done

echo "=== 5. Frame Save (abi.lr, abi.sN, abi.fsN, xmm6..xmm7, outargs abi.SHADOW_SIZE) ==="
cat > "$TMP/win64_xmm.asm" <<'EOF'
bits 64
contract win64_vec_work
    inputs    abi.arg0, abi.farg0
    outputs   abi.fret0
    clobbers  abi.volatile
    stack_max 128
    stack_net 0
end
win64_vec_work:
    frame save abi.s0, abi.s2, abi.s3, xmm6..xmm7, outargs abi.SHADOW_SIZE, locals(tmp: u64) align 16
        assert frame.OUTARGS == 32
        assert frame.tmp == 32
        mov rbx, rcx
        mov rdi, rcx
        mov rsi, rcx
        xorps xmm6, xmm6
        addps xmm6, xmm0
        movaps xmm7, xmm6
        addps xmm0, xmm7
        mov [rsp + frame.tmp], rbx
    end
    ret
EOF
parity_raw "win64_xmm" --target win64_x64 "$TMP/win64_xmm.asm"

cat > "$TMP/xabi_frame.asm" <<'EOF'
bits 64
contract xabi_fn
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp
    stack_max 64
    stack_net 0
end
xabi_fn:
    frame save abi.lr, abi.s0, outargs abi.SHADOW_SIZE, locals(slot: u64) align 16
        do native
            let in0 @ abi.arg0, saved @ abi.s0, out0 @ abi.ret0
            saved = in0
            saved += 7
            out0 = saved
        end
    end
    ret
EOF
for abi in sysv_x64 win64_x64 aapcs64 win64_a64 darwin_a64 darwin_x64; do
    parity_raw "xabi_frame $abi" --target "$abi" "$TMP/xabi_frame.asm"
done

echo "=== 6. Struct layout=c/abi/packed, ALIGN, ptr/usize/c_long ==="
cat > "$TMP/layouts.asm" <<'EOF'
bits 64
struct WireHdr
    tag: u8
    val: u64
end
assert WireHdr.tag == 0
assert WireHdr.val == 1
assert WireHdr.SIZE == 9
assert WireHdr.ALIGN == 1

struct PackedHdr, packed
    a: u8
    b: u32
end
assert PackedHdr.b == 1
assert PackedHdr.SIZE == 5
assert PackedHdr.ALIGN == 1

struct CInner, layout=c
    tag:  u8
    code: u32
    flag: u8
    next: ptr
    tail: u8
end
assert CInner.tag  == 0
assert CInner.code == 4
assert CInner.flag == 8
assert CInner.next == 16
assert CInner.tail == 24
assert CInner.SIZE == 32
assert CInner.ALIGN == 8

struct COuter, layout=c
    kind:  u8
    inner: CInner
    end_b: u8
end
assert COuter.kind  == 0
assert COuter.inner == 8
assert COuter.end_b == 40
assert COuter.SIZE  == 48
assert COuter.ALIGN == 8

struct CLongRec, layout=abi
    tag: u8
    lv:  c_long
end
if_abi llp64
    assert CLongRec.lv == 4
    assert CLongRec.SIZE == 8
    assert CLongRec.ALIGN == 4
elseif_abi lp64
    assert CLongRec.lv == 8
    assert CLongRec.SIZE == 16
    assert CLongRec.ALIGN == 8
end

f:
    frame locals(p: ptr, n: usize, lv: c_long) align 16
        assert frame.p == 0
        assert frame.n == 8
        assert frame.lv == 16
    end
    ret
EOF
for abi in sysv_x64 win64_x64 aapcs64 win64_a64 darwin_a64 darwin_x64; do
    parity_raw "layouts $abi" --target "$abi" "$TMP/layouts.asm"
done

echo "=== 7. sys_trap & dll_import ==="
cat > "$TMP/sys_trap_new.asm" <<'EOF'
import "std/abi/linux.asm" as lsys
if_arch x86
    bits 64
end
contract sys_write
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp
    stack_max 0
    stack_net 0
end
sys_write:
    sys_trap lsys.SYS_WRITE
    ret
EOF
parity_raw "sys_trap sysv_x64" --target sysv_x64 "$TMP/sys_trap_new.asm"
parity_raw "sys_trap aapcs64" --target aapcs64 "$TMP/sys_trap_new.asm"

cat > "$TMP/dll_new.asm" <<'EOF'
bits 64
org 0x2000
dll_import k32, "KERNEL32.dll"
    GetStdHandle
    WriteFile
    ExitProcess
end
emit k32_iat
emit k32_idt
emit k32_rdata
EOF
parity_raw "dll_import win64_x64" --target win64_x64 "$TMP/dll_new.asm"
parity_raw "dll_import win64_a64" --target win64_a64 "$TMP/dll_new.asm"

echo "=== 8. Scoped smem8/16/32, Scaled Indexed memW[p + i * S] & invoke ==="
cat > "$TMP/ext_new.asm" <<'EOF'
if_arch x86
    bits 64
end
contract helper
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp
    stack_max 0
    stack_net 0
end
contract test_ext
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.lr
    stack_max 64
    stack_net 0
end
helper:
    do native
        let a @ abi.arg0, out @ abi.ret0
        out = a
        out += 1
    end
    ret
test_ext:
    frame save abi.lr, abi.s0, outargs abi.SHADOW_SIZE align 16
        do native
            let p @ abi.arg0, idx @ abi.arg1, acc @ abi.s0, t @ abi.t0, out @ abi.ret0
            acc = smem8[p]
            t = smem16[p + idx * 2]
            acc += t
            t = smem32[p + idx * 4]
            acc += t
            t = mem64[p + idx * 8]
            acc += t
            mem64[p + idx * 8] = acc
            p = acc
            invoke helper
        end
    end
    ret
EOF
for abi in sysv_x64 win64_x64 aapcs64 win64_a64 darwin_a64 darwin_x64; do
    parity_raw "scoped_ext $abi" --target "$abi" "$TMP/ext_new.asm"
done

echo "=== 9. E2E Combined Module (raw + elf64-obj) ==="
mkdir -p "$TMP/e2e"
cat > "$TMP/e2e/ops_abisysv_x64.asm" <<'EOF'
bits 64
contract add_bias
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
region text
add_bias:
    lea rax, [rdi + 100]
    ret
end
EOF
cat > "$TMP/e2e/ops_abiaapcs64.asm" <<'EOF'
contract add_bias
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  none
    stack_max 0
    stack_net 0
end
region text
add_bias:
    add x0, x0, 100
    ret
end
EOF
cat > "$TMP/e2e/lib.asm" <<'EOF'
if_arch x86
    bits 64
end
import "ops.asm"
alias biased = ops.add_bias

struct Item, layout=c
    tag:   i8
    val32: i32
    val64: i64
end
assert Item.val32 == 4
assert Item.val64 == 8
assert Item.SIZE  == 16

contract eval_items
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.lr
    stack_max 64
    stack_net 0
end

region text
eval_items:
    frame save abi.lr, abi.s0, abi.s1, abi.s2, outargs abi.SHADOW_SIZE align 16
        do native
            let arr @ abi.s0, n @ abi.s1, acc @ abi.s2, t @ abi.t0, arg0 @ abi.arg0, arg1 @ abi.arg1, out @ abi.ret0
            arr = arg0
            n = arg1
            acc = 0
            while n ~= 0 do
                t = smem8[arr + Item.tag]
                acc += t
                t = smem32[arr + Item.val32]
                acc += t
                t = mem64[arr + Item.val64]
                acc += t
                arr += Item.SIZE
                n -= 1
            end
            arg0 = acc
            invoke biased
        end
    end
    ret
    emit ops.text
end
EOF
cat > "$TMP/e2e/raw.asm" <<'EOF'
if_arch x86
    bits 64
end
import "lib.asm" as lib
emit lib.text
EOF
cat > "$TMP/e2e/obj.asm" <<'EOF'
if_arch x86
    bits 64
end
import "lib.asm" as lib
alias eval_items = lib.eval_items
alias biased = lib.biased
export eval_items, function
export biased, function
region text, alloc, exec
    emit lib.text
end
EOF

for abi in sysv_x64 aapcs64; do
    parity_raw "e2e raw $abi" --target "$abi" "$TMP/e2e/raw.asm"
    parity_obj "e2e elf64-obj $abi" --target "$abi" "$TMP/e2e/obj.asm"
done

echo "=== 10. Repo std/ Modules & tests/fixtures/** Parity ==="
cat > "$TMP/std_math3d.asm" <<'EOF'
import "std/math/math3d.hydro" as m3d
emit m3d.text
EOF
parity_raw "std/math/math3d.hydro sysv_x64 (_abisysv_x64)" --target sysv_x64 "$TMP/std_math3d.asm"
parity_raw "std/math/math3d.hydro aapcs64 (generic)" --target aapcs64 "$TMP/std_math3d.asm"

cat > "$TMP/std_abi_hdrs.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
qword elf.ELFCLASS64, lsys.SYS_WRITE, pe.IMAGE_DOS_SIGNATURE, w32.STD_OUTPUT_HANDLE
EOF
for abi in sysv_x64 win64_x64 aapcs64 win64_a64; do
    parity_raw "std/abi headers $abi" --target "$abi" "$TMP/std_abi_hdrs.asm"
done

for fix in tests/fixtures/*.asm; do
    parity_raw "fixture $fix (no --abi)" --target x86 "$fix"
    parity_raw "fixture $fix (sysv_x64)" --target sysv_x64 "$fix"
    parity_raw "fixture $fix (win64_x64)" --target win64_x64 "$fix"
    parity_raw "fixture $fix (darwin_x64)" --target darwin_x64 "$fix"
done

echo "=== 11. Negative Cases (Both Seed & Self-Host Must Reject) ==="
parity_neg_cli "non-canonical linux_x86_64" --target linux_x86_64 "$TMP/cond.asm"
parity_neg_cli "non-canonical arm64" --target arm64 "$TMP/cond.asm"
parity_neg_cli "non-canonical amd64" --target amd64 "$TMP/cond.asm"
parity_neg_cli "non-canonical none" --target none "$TMP/cond.asm"
parity_neg_cli "unknown --target" --target nonexistent_target "$TMP/cond.asm"

printf 'if_abi bogus_profile\nbyte 1\nend\n' > "$TMP/neg_ifabi.asm"
parity_neg "unknown if_abi pred" --target sysv_x64 "$TMP/neg_ifabi.asm"

printf 'alias a = b\nalias b = a\nqword a\n' > "$TMP/neg_cyc.asm"
parity_neg "cyclic alias" --target x86 "$TMP/neg_cyc.asm"

printf 'alias a = does_not_exist\nqword a\n' > "$TMP/neg_unres.asm"
parity_neg "unresolved alias" --target x86 "$TMP/neg_unres.asm"

printf 'bits 64\ndo\n let x @ abi.arg4\nend\n' > "$TMP/neg_w64_arg4.asm"
parity_neg "win64_x64 abi.arg4" --target win64_x64 "$TMP/neg_w64_arg4.asm"

printf 'bits 64\ndo\n let x @ abi.arg4\nend\n' > "$TMP/neg_w64_arg4.asm"
parity_neg "win64_x64 abi.arg4" --target win64_x64 "$TMP/neg_w64_arg4.asm"

printf 'bits 64\ncontract f\n inputs abi.fs0\n outputs none\n clobbers none\nend\nf: ret\n' > "$TMP/neg_sysv_fs0.asm"
parity_neg "sysv_x64 abi.fs0" --target sysv_x64 "$TMP/neg_sysv_fs0.asm"

printf 'bits 64\ndo\n let x @ abi.arg6\nend\n' > "$TMP/neg_sysv_arg6.asm"
parity_neg "sysv_x64 abi.arg6" --target sysv_x64 "$TMP/neg_sysv_arg6.asm"

printf 'bits 64\ndo\n let x @ abi.arg0\nend\n' > "$TMP/neg_noabi_role.asm"
parity_neg "abi.arg0 without --abi" --target x86 "$TMP/neg_noabi_role.asm"

printf 'bits 64\nmov eax, abi.SHADOW_SIZE\n' > "$TMP/neg_noabi_const.asm"
parity_neg "abi.SHADOW_SIZE without --abi" --target x86 "$TMP/neg_noabi_const.asm"

printf 'bits 64\nmov abi.arg0, 1\n' > "$TMP/neg_raw_op_x64.asm"
parity_neg "raw operand abi.arg0 x64" --target sysv_x64 "$TMP/neg_raw_op_x64.asm"

printf 'mov abi.arg0, 1\n' > "$TMP/neg_raw_op_a64.asm"
parity_neg "raw operand abi.arg0 a64" --target aapcs64 "$TMP/neg_raw_op_a64.asm"

printf 'bits 64\ndo\n let p @ rdi, v @ rax\n smem8[p] = v\nend\n' > "$TMP/neg_smem_store.asm"
parity_neg "smem8 store" --target sysv_x64 "$TMP/neg_smem_store.asm"

printf 'do\n let p @ x0, i @ x1, v @ x2\n v = mem64[p + i * 2]\nend\n' > "$TMP/neg_a64_scale.asm"
parity_neg "a64 bad mem64 scale" --target aapcs64 "$TMP/neg_a64_scale.asm"

TOTAL=$((POS_RAW + POS_OBJ + NEG_CNT))
echo "================================================================"
echo "PASS: Cross-seed ABI parity verified!"
echo "  Positive raw cases:       $POS_RAW (100% byte-identical)"
echo "  Positive elf64-obj cases: $POS_OBJ (100% byte-identical)"
echo "  Negative cases rejected:  $NEG_CNT (100% rejected by both)"
echo "  Total parity checks:      $TOTAL"
echo "================================================================"
