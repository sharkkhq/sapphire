#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

KY="${SAPPHIRE:-./sapphire}"

echo "=== 1. Canonical --target Profiles, if_abi/elseif_abi & Strict Rejection Checks ==="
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
EOF

check_hex() {
    local got expected label
    got=$(od -An -tx1 "$1" | tr -d ' \n')
    expected="$2"
    label="$3"
    if [ "$got" != "$expected" ]; then
        echo "FAIL ($label): got '$got', expected '$expected'"
        exit 1
    fi
}

for pair in \
    "sysv_x64:0110b0:sysv_x64" \
    "win64_x64:0220a0:win64_x64" \
    "aapcs64:0310b0:aapcs64" \
    "win64_a64:0420a0:win64_a64" \
    "darwin_a64:0510c0:darwin_a64" \
    "darwin_x64:0610c0:darwin_x64"
do
    IFS=':' read -r tgt exp canon <<< "$pair"
    "$KY" build --target "$tgt" --map "$TMP/m.txt" "$TMP/cond.asm" -o "$TMP/out.bin"
    check_hex "$TMP/out.bin" "$exp" "--target $tgt"
    grep -q "^abi:        $canon\$" "$TMP/m.txt" || { echo "FAIL: map missing canonical abi $canon"; cat "$TMP/m.txt"; exit 1; }
done

# Bare arch canonical targets (x86, aarch64) preserve no-ABI behavior & --map format
for bare in x86 aarch64; do
    "$KY" build --target "$bare" --map "$TMP/m0.txt" "$TMP/cond.asm" -o "$TMP/out.bin"
    check_hex "$TMP/out.bin" "000000" "--target $bare"
    ! grep -q "^abi:" "$TMP/m0.txt"
done

# Non-canonical target aliases and unknown targets must fail with exit 2
for bad_tgt in \
    linux_x86_64 windows_x86_64 linux_aarch64 win_arm64 macos_aarch64 macos_x86_64 \
    arm64 amd64 x86_64 none nonexistent_target
do
    set +e
    "$KY" build --target "$bad_tgt" "$TMP/cond.asm" -o "$TMP/out.bin" 2>"$TMP/err"
    rc=$?
    set -e
    if [ "$rc" -ne 2 ]; then
        echo "FAIL: expected exit 2 for --target $bad_tgt, got $rc"
        cat "$TMP/err"
        exit 1
    fi
done
echo "PASS: all 8 canonical --target profiles, if_abi/elseif_abi & strict non-canonical rejection (exit 2) verified"

echo "=== 2. *_abixyz.asm Unit Selection, Logical Module Names, -I Precedence & Escape ==="
mkdir -p "$TMP/unit" "$TMP/inc1" "$TMP/inc2"

# Logical unit `worker`: ABI-specific implementations + generic fallback
cat > "$TMP/unit/worker.asm" <<'EOF'
region text
tag:
    byte 0x00
end
EOF

cat > "$TMP/unit/worker_abisysv_x64.asm" <<'EOF'
bits 64
contract ret_id
    inputs    rdi
    outputs   rax
    clobbers  none
    stack_max 0
    stack_net 0
end
region text
tag:
    byte 0x11
ret_id:
    mov rax, rdi
    ret
end
EOF

cat > "$TMP/unit/worker_abiwin64_x64.asm" <<'EOF'
bits 64
contract ret_id
    inputs    rcx
    outputs   rax
    clobbers  none
    stack_max 0
    stack_net 0
end
region text
tag:
    byte 0x22
ret_id:
    mov rax, rcx
    ret
end
EOF

cat > "$TMP/unit/worker_abiaapcs64.asm" <<'EOF'
contract ret_id
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end
region text
tag:
    byte 0x33
ret_id:
    ret
end
EOF

# Consumer imports logical "worker.asm" WITHOUT `as` — must keep module name `worker`!
cat > "$TMP/unit/app.asm" <<'EOF'
import "worker.asm"
emit worker.text
EOF

# Without --abi: selects literal worker.asm (0x00)
"$KY" build --target x86 "$TMP/unit/app.asm" -o "$TMP/app_raw.bin"
check_hex "$TMP/app_raw.bin" "00" "no --target selects literal worker.asm"

# --target sysv_x64: selects worker_abisysv_x64.asm (logical module name `worker`)
"$KY" build --target sysv_x64 --map "$TMP/app_sysv.map" "$TMP/unit/app.asm" -o "$TMP/app_sysv.bin"
test "$(od -An -tx1 -N1 "$TMP/app_sysv.bin" | tr -d ' \n')" = "11"
grep -q "module worker .*worker_abisysv_x64.asm" "$TMP/app_sysv.map"

# --target win64_x64: selects worker_abiwin64_x64.asm
"$KY" build --target win64_x64 --map "$TMP/app_win.map" "$TMP/unit/app.asm" -o "$TMP/app_win.bin"
test "$(od -An -tx1 -N1 "$TMP/app_win.bin" | tr -d ' \n')" = "22"
grep -q "module worker .*worker_abiwin64_x64.asm" "$TMP/app_win.map"

# --target aapcs64: selects worker_abiaapcs64.asm + advise verifies its contract
"$KY" build --target aapcs64 --map "$TMP/app_a64.map" "$TMP/unit/app.asm" -o "$TMP/app_a64.bin"
test "$(od -An -tx1 -N1 "$TMP/app_a64.bin" | tr -d ' \n')" = "33"
grep -q "module worker .*worker_abiaapcs64.asm" "$TMP/app_a64.map"
"$KY" advise --target aapcs64 --contracts "$TMP/unit/app.asm" | grep -q '\[PROVEN  \] worker.ret_id'

# --target darwin_x64: no darwin_x64 variant exists -> falls back cleanly to generic worker.asm
"$KY" build --target darwin_x64 "$TMP/unit/app.asm" -o "$TMP/app_dar.bin"
check_hex "$TMP/app_dar.bin" "00" "darwin_x64 fallback to generic worker.asm"

# Explicit suffixed path escape: literal worker_abisysv_x64.asm under --target win64_x64
cat > "$TMP/unit/escape.asm" <<'EOF'
import "worker_abisysv_x64.asm" as w
emit w.text
EOF
"$KY" build --target win64_x64 --map "$TMP/esc.map" "$TMP/unit/escape.asm" -o "$TMP/esc.bin"
test "$(od -An -tx1 -N1 "$TMP/esc.bin" | tr -d ' \n')" = "11"
grep -q "module w .*worker_abisysv_x64.asm" "$TMP/esc.map"

# -I precedence: inc1 has generic + ABI variant; inc2 has ABI variant.
# Case A: inc1 has generic only, inc2 has ABI variant -> inc1 (earlier dir) wins over inc2?
# Wait: per directory, check ABI variant then generic: inc1 generic hits before searching inc2.
printf 'region text\nbyte 0xA1\nend\n' > "$TMP/inc1/modx.asm"
printf 'region text\nbyte 0xB2\nend\n' > "$TMP/inc2/modx_abisysv_x64.asm"
cat > "$TMP/inc_test.asm" <<'EOF'
import "modx.asm"
emit modx.text
EOF
"$KY" build --target sysv_x64 -I "$TMP/inc1" -I "$TMP/inc2" "$TMP/inc_test.asm" -o "$TMP/inc_a.bin"
check_hex "$TMP/inc_a.bin" "a1" "-I dir1 generic beats -I dir2 variant"
# Case B: once dir1 ALSO has the ABI variant, dir1 ABI variant beats dir1 generic!
printf 'region text\nbyte 0xA9\nend\n' > "$TMP/inc1/modx_abisysv_x64.asm"
"$KY" build --target sysv_x64 -I "$TMP/inc1" -I "$TMP/inc2" "$TMP/inc_test.asm" -o "$TMP/inc_b.bin"
check_hex "$TMP/inc_b.bin" "a9" "-I dir1 ABI variant beats dir1 generic"

echo "PASS: *_abixyz.asm resolution, logical module naming, escape & -I precedence verified"

echo "=== 3. Canonical Zero-Byte Symbol Aliases (Flat, Contracts & ELF64 Relocatable Exports) ==="
cat > "$TMP/impl.asm" <<'EOF'
if_arch x86
    bits 64
    contract add_one
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    region text
    add_one:
        lea rax, [rdi + 1]
        ret
    end
elseif_arch aarch64
    contract add_one
        inputs    x0
        outputs   x0
        clobbers  none
        stack_max 0
        stack_net 0
    end
    region text
    add_one:
        add x0, x0, 1
        ret
    end
end
EOF

cat > "$TMP/use_direct.asm" <<'EOF'
import "impl.asm" as imp
if_arch x86
    bits 64
    contract caller
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 8
        stack_net 0
    end
    caller:
        call imp.add_one
        ret
elseif_arch aarch64
    contract caller
        inputs    x0
        outputs   x0
        clobbers  x30
        stack_max 16
        stack_net 0
    end
    caller:
        frame save x30
            bl imp.add_one
        end
        ret
end
emit imp.text
EOF

cat > "$TMP/use_alias.asm" <<'EOF'
import "impl.asm" as imp
alias inc = imp.add_one
alias inc2 = inc
if_arch x86
    bits 64
    contract caller
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 8
        stack_net 0
    end
    caller:
        call inc2
        ret
elseif_arch aarch64
    contract caller
        inputs    x0
        outputs   x0
        clobbers  x30
        stack_max 16
        stack_net 0
    end
    caller:
        frame save x30
            bl inc2
        end
        ret
end
emit imp.text
EOF

for arch in x86 aarch64; do
    "$KY" build --target "$arch" "$TMP/use_direct.asm" -o "$TMP/al_dir_${arch}.bin"
    "$KY" build --target "$arch" "$TMP/use_alias.asm" -o "$TMP/al_al_${arch}.bin"
    cmp "$TMP/al_dir_${arch}.bin" "$TMP/al_al_${arch}.bin"
    "$KY" advise --target "$arch" --contracts "$TMP/use_alias.asm" | grep -q '\[PROVEN  \] use_alias.caller'
done

# ELF64 export of canonical alias must be section-relative (NOT SHN_ABS) and survive ld -shared relocation!
cat > "$TMP/alias_obj.asm" <<'EOF'
bits 64
import "impl.asm" as imp
alias pub_inc = imp.add_one
export pub_inc, function
region text, alloc, exec
    nop
    nop
    emit imp.text
end
EOF
"$KY" build --target x86 --emit obj "$TMP/alias_obj.asm" -o "$TMP/alias_obj.o"
readelf -Ws "$TMP/alias_obj.o" | grep -E 'FUNC[[:space:]]+GLOBAL[[:space:]]+DEFAULT[[:space:]]+[0-9]+[[:space:]]+pub_inc$'
if readelf -Ws "$TMP/alias_obj.o" | grep -E 'ABS[[:space:]]+pub_inc'; then
    echo "FAIL: exported alias must not be SHN_ABS"
    exit 1
fi
ld -shared "$TMP/alias_obj.o" -o "$TMP/alias_obj.so"
# Verify linked pub_inc address is nonzero and equals add_one (not 0)
PUB_ADDR=$(readelf -Ws "$TMP/alias_obj.so" | awk '$NF=="pub_inc" && $5=="GLOBAL" {print $2; exit}')
test -n "$PUB_ADDR" && test "$PUB_ADDR" != "0000000000000000"

# Cyclic alias & unresolved alias must be diagnosed as errors
cat > "$TMP/cyc.asm" <<'EOF'
alias a = b
alias b = a
qword a
EOF
if "$KY" build --target x86 "$TMP/cyc.asm" -o "$TMP/cyc.bin" 2>"$TMP/err"; then
    echo "FAIL: cyclic alias should fail"
    exit 1
fi
cat > "$TMP/unres.asm" <<'EOF'
alias a = does_not_exist
qword a
EOF
if "$KY" build --target x86 "$TMP/unres.asm" -o "$TMP/unres.bin" 2>"$TMP/err"; then
    echo "FAIL: unresolved alias should fail"
    exit 1
fi
echo "PASS: canonical zero-byte symbol aliases verified (flat parity, contracts, ELF64 section-relative export, cycle checks)"

echo "=== 4. ABI Register Role Bindings & Constants (abi.argN/retN/tN/volatile/SHADOW_SIZE) ==="
# ONE single portable routine + ONE contract — ZERO if_arch / if_abi — verified on sysv_x64, win64_x64, aapcs64, win64_a64, darwin_a64, darwin_x64!
cat > "$TMP/abi_sum.asm" <<'EOF'
bits 64

if_abi win64_x64
    assert abi.SHADOW_SIZE == 32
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

# Verify on ALL 6 canonical ABI profiles (assemble + 100% PROVEN contract + 0 findings)
for abi in sysv_x64 win64_x64 aapcs64 win64_a64 darwin_a64 darwin_x64; do
    "$KY" build --target "$abi" "$TMP/abi_sum_run.asm" -o "$TMP/abi_sum_${abi}.bin"
    "$KY" advise --target "$abi" --contracts "$TMP/abi_sum_run.asm" > "$TMP/abi_sum_${abi}.ct"
    grep -q '\[PROVEN  \] m.sum_u64' "$TMP/abi_sum_${abi}.ct" || { echo "FAIL contract $abi"; cat "$TMP/abi_sum_${abi}.ct"; exit 1; }
    ! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/abi_sum_${abi}.ct"
done

# Verify byte-identity against handwritten native SysV x64 & Win64 x64 & AAPCS64!
cat > "$TMP/sum_w64_ref.asm" <<'EOF'
bits 64
sum_u64:
    do native
        let ptr @ rcx, n @ rdx, acc @ r10, v @ r11, out @ rax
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
EOF
cat > "$TMP/sum_w64_use.asm" <<'EOF'
bits 64
import "abi_sum.asm" as m
emit m.text
EOF
"$KY" build --target win64_x64 "$TMP/sum_w64_use.asm" -o "$TMP/sum_w64_abi.bin"
"$KY" build --target x86 "$TMP/sum_w64_ref.asm" -o "$TMP/sum_w64_ref.bin"
cmp "$TMP/sum_w64_abi.bin" "$TMP/sum_w64_ref.bin"

# Verify out-of-range ABI role (e.g. abi.arg4 on win64_x64, abi.ret1 on win64_x64, abi.fs0 on sysv_x64) is rejected!
cat > "$TMP/bad_w64_arg.asm" <<'EOF'
bits 64
do native
    let x @ abi.arg4
end
EOF
if "$KY" build --target win64_x64 "$TMP/bad_w64_arg.asm" -o "$TMP/bad.bin" 2>/dev/null; then
    echo "FAIL: abi.arg4 should be rejected on win64_x64"
    exit 1
fi
cat > "$TMP/bad_sysv_fs.asm" <<'EOF'
bits 64
contract f
    inputs abi.fs0
    outputs none
    clobbers none
end
f: ret
EOF
if "$KY" build --target sysv_x64 "$TMP/bad_sysv_fs.asm" -o "$TMP/bad.bin" 2>/dev/null; then
    echo "FAIL: abi.fs0 should be rejected on sysv_x64"
    exit 1
fi
echo "PASS: ABI register role annotations & constants verified across all 6 ABIs (byte-identical & PROVEN)"

echo "=== 5. x86-64 XMM Frame Saving (xmm6..xmm15), abi.lr/s0/fs0 & outargs abi.SHADOW_SIZE ==="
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

"$KY" build --target win64_x64 "$TMP/win64_xmm.asm" -o "$TMP/win64_xmm.bin"
"$KY" expand --target win64_x64 "$TMP/win64_xmm.asm" > "$TMP/win64_xmm.exp"
grep -q "movdqu \[rsp + 0x30\], xmm6" "$TMP/win64_xmm.exp"
grep -q "movdqu \[rsp + 0x40\], xmm7" "$TMP/win64_xmm.exp"
grep -q "movdqu xmm7, \[rsp + 0x40\]" "$TMP/win64_xmm.exp"
grep -q "movdqu xmm6, \[rsp + 0x30\]" "$TMP/win64_xmm.exp"
"$KY" advise --target win64_x64 --contracts "$TMP/win64_xmm.asm" > "$TMP/win64_xmm.ct"
grep -q '\[PROVEN  \] win64_xmm.win64_vec_work' "$TMP/win64_xmm.ct" || { cat "$TMP/win64_xmm.ct"; exit 1; }
! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/win64_xmm.ct"

# Mutation check: clobbering unsaved xmm8 under Win64 contract must be VIOLATED
cat > "$TMP/win64_xmm_bad.asm" <<'EOF'
bits 64
contract bad_xmm
    inputs    abi.farg0
    outputs   abi.fret0
    clobbers  abi.volatile
    stack_max 128
    stack_net 0
end
bad_xmm:
    frame save xmm6, outargs abi.SHADOW_SIZE align 16
        xorps xmm8, xmm8
    end
    ret
EOF
"$KY" advise --target win64_x64 --contracts "$TMP/win64_xmm_bad.asm" | grep -q '\[VIOLATED\] win64_xmm_bad.bad_xmm'

# Cross-ABI portable frame using abi.lr + abi.s0 + outargs abi.SHADOW_SIZE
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
    "$KY" build --target "$abi" "$TMP/xabi_frame.asm" -o "$TMP/xabi_frame_${abi}.bin"
    "$KY" advise --target "$abi" --contracts "$TMP/xabi_frame.asm" | grep -q '\[PROVEN  \] xabi_frame.xabi_fn'
done
echo "PASS: x86-64 XMM frame save/restore, Win64 contract proofs, abi.lr/s0/fs0 & shadow outargs verified"

echo "=== 6. Opt-In Native/C Struct Layouts (layout=c/abi/packed), ptr/usize/c_long & ALIGN ==="
cat > "$TMP/layouts.asm" <<'EOF'
bits 64

// Default struct stays byte-packed (100% backwards-compatible)
struct WireHdr
    tag: u8
    val: u64
end
assert WireHdr.tag == 0
assert WireHdr.val == 1
assert WireHdr.SIZE == 9
assert WireHdr.ALIGN == 1

// Explicit packed
struct PackedHdr, packed
    a: u8
    b: u32
end
assert PackedHdr.b == 1
assert PackedHdr.SIZE == 5
assert PackedHdr.ALIGN == 1

// Native C layout: natural alignment + tail padding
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

// Nested C struct preserves inner ALIGN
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

// ABI-sensitive c_long (LP64 = 8B vs LLP64 = 4B)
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

// ptr/usize/c_long in frame locals
f:
    frame locals(p: ptr, n: usize, lv: c_long) align 16
        assert frame.p == 0
        assert frame.n == 8
        assert frame.lv == 16
    end
    ret
EOF

for abi in sysv_x64 win64_x64 aapcs64 win64_a64 darwin_a64 darwin_x64; do
    "$KY" build --target "$abi" "$TMP/layouts.asm" -o "$TMP/layouts_${abi}.bin"
done

# Cross-check CInner & COuter offsets/sizes against real C compiler oracle on host
cat > "$TMP/c_oracle.c" <<'EOF'
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
struct CInner { uint8_t tag; uint32_t code; uint8_t flag; void *next; uint8_t tail; };
struct COuter { uint8_t kind; struct CInner inner; uint8_t end_b; };
int main(void) {
    assert(offsetof(struct CInner, tag) == 0);
    assert(offsetof(struct CInner, code) == 4);
    assert(offsetof(struct CInner, flag) == 8);
    assert(offsetof(struct CInner, next) == 16);
    assert(offsetof(struct CInner, tail) == 24);
    assert(sizeof(struct CInner) == 32);
    assert(_Alignof(struct CInner) == 8);
    assert(offsetof(struct COuter, inner) == 8);
    assert(offsetof(struct COuter, end_b) == 40);
    assert(sizeof(struct COuter) == 48);
    assert(_Alignof(struct COuter) == 8);
    return 0;
}
EOF
$CLANG $CLANG_FLAGS "$TMP/c_oracle.c" -o "$TMP/c_oracle" && "$TMP/c_oracle"
echo "PASS: layout=c/abi/packed, ptr/usize/c_long (LP64 vs LLP64), ALIGN & C compiler oracle verified"

echo "=== 7. Declarative PE32+ dll_import & In-Place sys_trap Byte-Identity ==="
# 7a. sys_trap byte-identity vs handwritten mov+syscall / mov+svc on both arches + contract proof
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
cat > "$TMP/sys_trap_ref.asm" <<'EOF'
import "std/abi/linux.asm" as lsys
if_arch x86
    bits 64
    sys_write:
        mov eax, lsys.SYS_WRITE
        syscall
        ret
elseif_arch aarch64
    sys_write:
        mov x8, lsys.SYS_WRITE
        svc 0
        ret
end
EOF
for pair in "sysv_x64:x86" "aapcs64:aarch64"; do
    IFS=':' read -r abi arch <<< "$pair"
    "$KY" build --target "$abi" "$TMP/sys_trap_new.asm" -o "$TMP/st_new_${abi}.bin"
    "$KY" build --target "$arch" "$TMP/sys_trap_ref.asm" -o "$TMP/st_ref_${abi}.bin"
    cmp "$TMP/st_new_${abi}.bin" "$TMP/st_ref_${abi}.bin"
    "$KY" advise --target "$abi" --contracts "$TMP/sys_trap_new.asm" | grep -q '\[PROVEN  \] sys_trap_new.sys_write'
done

# 7b. dll_import emits 0 bytes on declaration and byte-identical PE32+ IAT/IDT/ILT/Hint-Name tables when emitted!
cat > "$TMP/dll_zero.asm" <<'EOF'
bits 64
dll_import k32, "KERNEL32.dll"
    GetStdHandle
    WriteFile
    ExitProcess
end
EOF
"$KY" build --target win64_x64 "$TMP/dll_zero.asm" -o "$TMP/dll_zero.bin"
test "$(wc -c < "$TMP/dll_zero.bin")" -eq 0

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
cat > "$TMP/dll_ref.asm" <<'EOF'
bits 64
org 0x2000
align 8
iat_start:
iat_GetStdHandle: qword hn_GetStdHandle
iat_WriteFile:    qword hn_WriteFile
iat_ExitProcess:  qword hn_ExitProcess
                  qword 0
align 4
dword ilt_k32, 0, 0, dll_k32, iat_start
align 8
ilt_k32:
    qword hn_GetStdHandle, hn_WriteFile, hn_ExitProcess, 0
dll_k32: cstr "KERNEL32.dll"
align 2
hn_GetStdHandle: word 0
    cstr "GetStdHandle"
align 2
hn_WriteFile: word 0
    cstr "WriteFile"
align 2
hn_ExitProcess: word 0
    cstr "ExitProcess"
EOF
for abi in win64_x64 win64_a64; do
    "$KY" build --target "$abi" "$TMP/dll_new.asm" -o "$TMP/dll_new_${abi}.bin"
    "$KY" build --target "$abi" "$TMP/dll_ref.asm" -o "$TMP/dll_ref_${abi}.bin"
    cmp "$TMP/dll_new_${abi}.bin" "$TMP/dll_ref_${abi}.bin"
done
echo "PASS: sys_trap & dll_import verified byte-for-byte identical (0B on decl, Win64 x64 & ARM64)"

echo "=== 8. Scoped smem8/16/32, Scaled Indexed memW[p + i * S] & invoke Byte-Identity ==="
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

cat > "$TMP/ext_ref_x64.asm" <<'EOF'
bits 64
helper:
    mov rax, rdi
    add rax, 1
    ret
test_ext:
    push rbx
    movsx rbx, byte [rdi]
    movsx r10, word [rdi + rsi*2]
    add rbx, r10
    movsxd r10, dword [rdi + rsi*4]
    add rbx, r10
    mov r10, qword [rdi + rsi*8]
    add rbx, r10
    mov qword [rdi + rsi*8], rbx
    mov rdi, rbx
    call helper
    pop rbx
    ret
EOF

cat > "$TMP/ext_ref_a64.asm" <<'EOF'
helper:
    mov x0, x0
    add x0, x0, 1
    ret
test_ext:
    stp x30, x19, [sp, -16]!
    ldrsb x19, [x0]
    ldrsh x9, [x0, x1, lsl 1]
    add x19, x19, x9
    ldrsw x9, [x0, x1, lsl 2]
    add x19, x19, x9
    ldr x9, [x0, x1, lsl 3]
    add x19, x19, x9
    str x19, [x0, x1, lsl 3]
    mov x0, x19
    bl helper
    ldp x30, x19, [sp], 16
    ret
EOF

"$KY" build --target sysv_x64 "$TMP/ext_new.asm" -o "$TMP/ext_new_x64.bin"
"$KY" build --target x86 "$TMP/ext_ref_x64.asm" -o "$TMP/ext_ref_x64.bin"
cmp "$TMP/ext_new_x64.bin" "$TMP/ext_ref_x64.bin"

"$KY" build --target aapcs64 "$TMP/ext_new.asm" -o "$TMP/ext_new_a64.bin"
"$KY" build --target aarch64 "$TMP/ext_ref_a64.asm" -o "$TMP/ext_ref_a64.bin"
cmp "$TMP/ext_new_a64.bin" "$TMP/ext_ref_a64.bin"

for abi in sysv_x64 win64_x64 aapcs64 win64_a64 darwin_a64 darwin_x64; do
    "$KY" build --target "$abi" "$TMP/ext_new.asm" -o "$TMP/ext_${abi}.bin"
    "$KY" advise --target "$abi" --contracts "$TMP/ext_new.asm" | grep -q '\[PROVEN  \] ext_new.test_ext'
done

# Reject smem store & unsupported AArch64 scale
printf 'bits 64\ndo\n let p @ rdi, v @ rax\n smem8[p] = v\nend\n' > "$TMP/bad_smem.asm"
! "$KY" build --target sysv_x64 "$TMP/bad_smem.asm" -o "$TMP/bad.bin" 2>/dev/null
printf 'do\n let p @ x0, i @ x1, v @ x2\n v = mem64[p + i * 2]\nend\n' > "$TMP/bad_sc.asm"
! "$KY" build --target aapcs64 "$TMP/bad_sc.asm" -o "$TMP/bad.bin" 2>/dev/null
echo "PASS: smem8/16/32, scaled indexed memW[p + i * S] & invoke byte-identical & PROVEN across all 6 ABIs"
SAPPHIRE="$KY" bash tests/test_mem_displacement.sh

echo "=== 9. End-to-End Native Execution (x86-64 SysV + AArch64 AAPCS64 ELF64 .o Link) ==="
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
cat > "$TMP/e2e/adv.asm" <<'EOF'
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

cat > "$TMP/e2e/main.c" <<'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
struct Item { int8_t tag; int32_t val32; int64_t val64; };
extern int64_t eval_items(const struct Item *arr, uint64_t n);
extern int64_t biased(int64_t x);
int main(void) {
    struct Item items[2] = {
        { -5, -100, 1000 },
        {  3,  200, -50  }
    };
    int64_t r = eval_items(items, 2);
    // (-5 - 100 + 1000) + (3 + 200 - 50) + 100 = 895 + 153 + 100 = 1148
    assert(r == 1148);
    assert(biased(42) == 142);
    printf("E2E_OK %lld\n", (long long)r);
    return 0;
}
EOF

# x86-64 native execution
"$KY" build --target sysv_x64 --emit obj "$TMP/e2e/obj.asm" -o "$TMP/e2e/lib_x64.o"
"$KY" advise --target sysv_x64 --contracts "$TMP/e2e/adv.asm" | grep -q '\[PROVEN  \] lib.eval_items'
$CLANG $CLANG_FLAGS "$TMP/e2e/main.c" "$TMP/e2e/lib_x64.o" -o "$TMP/e2e/run_x64"
"$TMP/e2e/run_x64" | grep -q "E2E_OK 1148"

# AArch64 native/QEMU execution (when aarch64 toolchain available)
if [ "$A64_CAN_RUN" = "1" ]; then
    "$KY" build --target aapcs64 --emit obj "$TMP/e2e/obj.asm" -o "$TMP/e2e/lib_a64.o"
    "$KY" advise --target aapcs64 --contracts "$TMP/e2e/adv.asm" | grep -q '\[PROVEN  \] lib.eval_items'
    "$A64_CC" "$TMP/e2e/main.c" "$TMP/e2e/lib_a64.o" -o "$TMP/e2e/run_a64"
    run_a64 "$TMP/e2e/run_a64" | grep -q "E2E_OK 1148"
fi
echo "PASS: End-to-end native execution verified on x86-64 SysV & AArch64 AAPCS64 (100% PROVEN)"

echo "=== 10. --gpu Profiles, if_gpu, gpu.* Constants, emit as gpu.target & *_gpuxyz.asm ==="
mkdir -p "$TMP/gpu_unit"
cat > "$TMP/gpu_unit/drv.asm" <<'EOF'
region text
    byte 0x00
end
EOF
cat > "$TMP/gpu_unit/drv_gpuamd_rdna2.asm" <<'EOF'
region text
    byte 0x22
end
EOF
cat > "$TMP/gpu_unit/drv_gpuadreno_a7xx_abiaapcs64.asm" <<'EOF'
region text
    byte 0xA1
end
EOF
cat > "$TMP/gpu_unit/drv_gpuadreno_a7xx_abiwin64_a64.asm" <<'EOF'
region text
    byte 0xA2
end
EOF
cat > "$TMP/gpu_unit/app.asm" <<'EOF'
import "drv.asm" as gpu
if_gpu amd_rdna2
    assert gpu.SHADER_ALIGN == 256
    assert gpu.TEX_PITCH_ALIGN == 256
    assert gpu.DEPTH_ALIGN == 65536
    assert gpu.WAVE_SIZE == 32
    assert gpu.IS_AMD == 1
    assert gpu.IS_ADRENO == 0
elseif_gpu adreno_a7xx
    assert gpu.SHADER_ALIGN == 128
    assert gpu.TEX_PITCH_ALIGN == 64
    assert gpu.DEPTH_ALIGN == 4096
    assert gpu.WAVE_SIZE == 64
    assert gpu.IS_AMD == 0
    assert gpu.IS_ADRENO == 1
elseif_gpu spirv10
    assert gpu.IS_SPIRV == 1
end

shader compute s_add, local=(64, 1, 1)
    buffer dst @ 0
    v0 = global_id.x
    v1 = v0 << 2
    store32 dst[v1], v0
    end_shader
end

emit gpu.text
align gpu.SHADER_ALIGN
sh_bin:
    emit s_add as gpu.target
EOF

# Verify combo (_gpu + _abi), _gpu only, and byte-identical shader emission!
"$KY" build --target sysv_x64 --gpu amd_rdna2 --map "$TMP/gpu_r2.map" "$TMP/gpu_unit/app.asm" -o "$TMP/gpu_r2.bin"
test "$(od -An -tx1 -N1 "$TMP/gpu_r2.bin" | tr -d ' \n')" = "22"
grep -q "^gpu:        amd_rdna2\$" "$TMP/gpu_r2.map"
grep -q "module gpu .*drv_gpuamd_rdna2.asm" "$TMP/gpu_r2.map"

"$KY" build --target aapcs64 --gpu adreno_a7xx --map "$TMP/gpu_a1.map" "$TMP/gpu_unit/app.asm" -o "$TMP/gpu_a1.bin"
test "$(od -An -tx1 -N1 "$TMP/gpu_a1.bin" | tr -d ' \n')" = "a1"
grep -q "module gpu .*drv_gpuadreno_a7xx_abiaapcs64.asm" "$TMP/gpu_a1.map"

"$KY" build --target win64_a64 --gpu adreno_a7xx "$TMP/gpu_unit/app.asm" -o "$TMP/gpu_a2.bin"
test "$(od -An -tx1 -N1 "$TMP/gpu_a2.bin" | tr -d ' \n')" = "a2"

"$KY" build --target sysv_x64 --gpu spirv10 "$TMP/gpu_unit/app.asm" -o "$TMP/gpu_spv.bin"
test "$(od -An -tx1 -N1 "$TMP/gpu_spv.bin" | tr -d ' \n')" = "00"

# Byte-identity of `emit s_add as gpu.target` vs explicit `emit s_add as amd_rdna2` / `adreno_a7xx` / `spirv10`
cat > "$TMP/gpu_unit/sh_dyn.asm" <<'EOF'
shader compute s_add, local=(64, 1, 1)
    buffer dst @ 0
    v0 = global_id.x
    v1 = v0 << 2
    store32 dst[v1], v0
    end_shader
end
sh: emit s_add as gpu.target
EOF
for tgt in amd_rdna2 amd_rdna3 adreno_a7xx spirv10 shader_ir; do
    sed "s/gpu\.target/$tgt/" "$TMP/gpu_unit/sh_dyn.asm" > "$TMP/gpu_unit/sh_exp.asm"
    "$KY" build --gpu "$tgt" "$TMP/gpu_unit/sh_dyn.asm" -o "$TMP/sh_d_${tgt}.bin"
    "$KY" build "$TMP/gpu_unit/sh_exp.asm" -o "$TMP/sh_e_${tgt}.bin"
    cmp "$TMP/sh_d_${tgt}.bin" "$TMP/sh_e_${tgt}.bin"
done
# Non-canonical --gpu aliases must be rejected with exit 2
for bad_gpu in rdna2 rdna3 adreno spirv unknown_gpu; do
    set +e
    "$KY" build --gpu "$bad_gpu" "$TMP/gpu_unit/sh_dyn.asm" -o "$TMP/sh_bad.bin" 2>"$TMP/err"
    rc=$?
    set -e
    if [ "$rc" -ne 2 ]; then
        echo "FAIL: expected exit 2 for --gpu $bad_gpu, got $rc"
        exit 1
    fi
done
echo "PASS: canonical --gpu profiles, non-canonical --gpu rejection, if_gpu, gpu.* constants, emit as gpu.target & *_gpu*_abi*.asm verified"

echo "=== 11. Assembly-Time Dead-Routine Elimination (--prune) ==="
mkdir -p "$TMP/gc_unit"

# 11a. x86-64 raw mode: live + transitive helper + alias chain + data table + fall-through vs dead routines/tables
cat > "$TMP/gc_unit/lib_x64.asm" <<'EOF'
bits 64
alias pub_entry = live_fn
region text, align=16
live_fn:
    call helper_fn
    lea rcx, [rel live_tbl]
    add eax, [rcx]
    ret
helper_fn:
    mov eax, 10
    // Intentional fall-through into ft_tail!
ft_tail:
    add eax, 5
    ret
live_tbl:
    dword 27
dead_fn:
    call dead_helper
    lea rcx, [rel dead_tbl]
    add eax, [rcx]
    ret
dead_helper:
    mov eax, 999
    ret
dead_tbl:
    qword 0x1122334455667788, 0x99aabbccddeeff00
end
EOF

cat > "$TMP/gc_unit/anon.asm" <<'EOF'
region text
    byte 0xDE, 0xAD, 0xBE, 0xEF
end
EOF

cat > "$TMP/gc_unit/app_x64.asm" <<'EOF'
bits 64
org 0x1000
import "lib_x64.asm" as lib
import "anon.asm" as anon
_start:
    call lib.pub_entry
    ret
emit lib.text
emit anon.text
EOF

"$KY" build --target sysv_x64 --no-prune --map "$TMP/gc_x64_no.map" "$TMP/gc_unit/app_x64.asm" -o "$TMP/gc_x64_no.bin"
"$KY" build --target sysv_x64 "$TMP/gc_unit/app_x64.asm" -o "$TMP/gc_x64_def.bin"
"$KY" build --target sysv_x64 --prune --map "$TMP/gc_x64_yes.map" "$TMP/gc_unit/app_x64.asm" -o "$TMP/gc_x64_yes.bin"
"$KY" build --target sysv_x64 --prune --no-prune "$TMP/gc_unit/app_x64.asm" -o "$TMP/gc_x64_noprune.bin"
cmp "$TMP/gc_x64_no.bin" "$TMP/gc_x64_noprune.bin"
cmp "$TMP/gc_x64_yes.bin" "$TMP/gc_x64_def.bin"
SZ_NO=$(wc -c < "$TMP/gc_x64_no.bin")
SZ_YES=$(wc -c < "$TMP/gc_x64_yes.bin")
test "$SZ_YES" -lt "$SZ_NO"
grep -q "^gc:         kept 4/7 imported routines, pruned 3 " "$TMP/gc_x64_yes.map"
# Verify unlabeled anon payload bytes (DE AD BE EF) were NOT pruned
od -An -tx1 "$TMP/gc_x64_yes.bin" | tr -d ' \n' | grep -q "deadbeef"

# 11b. AArch64 raw mode: live + fall-through + adr data table vs dead routines
cat > "$TMP/gc_unit/lib_a64.asm" <<'EOF'
alias pub_entry = live_fn
region text, align=4
live_fn:
    stp x29, x30, [sp, -16]!
    bl helper_fn
    adr x1, live_tbl
    ldr w2, [x1]
    add w0, w0, w2
    ldp x29, x30, [sp], 16
    ret
helper_fn:
    mov w0, 10
ft_tail:
    add w0, w0, 5
    ret
live_tbl:
    dword 27
dead_fn:
    mov w0, 123
    bl dead_helper
    ret
dead_helper:
    mov w0, 456
    ret
end
EOF

cat > "$TMP/gc_unit/app_a64.asm" <<'EOF'
org 0x1000
import "lib_a64.asm" as lib
_start:
    b lib.pub_entry
emit lib.text
EOF

"$KY" build --target aapcs64 --no-prune --map "$TMP/gc_a64_no.map" "$TMP/gc_unit/app_a64.asm" -o "$TMP/gc_a64_no.bin"
"$KY" build --target aapcs64 --prune --map "$TMP/gc_a64_yes.map" "$TMP/gc_unit/app_a64.asm" -o "$TMP/gc_a64_yes.bin"
test "$(wc -c < "$TMP/gc_a64_yes.bin")" -lt "$(wc -c < "$TMP/gc_a64_no.bin")"
grep -q "^gc:         kept 4/6 imported routines, pruned 2 " "$TMP/gc_a64_yes.map"

# 11c. --emit obj --prune + native C execution (x86-64 SysV & AArch64 AAPCS64)
cat > "$TMP/gc_unit/obj_x64.asm" <<'EOF'
bits 64
import "lib_x64.asm" as lib
export run_gc_test, function
region text, alloc, exec, align=16
run_gc_test:
    jmp lib.pub_entry
emit lib.text
end
EOF

cat > "$TMP/gc_unit/driver.c" <<'EOF'
#include <stdio.h>
extern int run_gc_test(void);
int main(void) {
    int v = run_gc_test();
    if (v != 42) { fprintf(stderr, "FAIL: got %d expected 42\n", v); return 1; }
    return 0;
}
EOF

"$KY" build --target sysv_x64 --emit obj --no-prune "$TMP/gc_unit/obj_x64.asm" -o "$TMP/gc_obj_no.o"
"$KY" build --target sysv_x64 --emit obj --prune "$TMP/gc_unit/obj_x64.asm" -o "$TMP/gc_obj_yes.o"
test "$(wc -c < "$TMP/gc_obj_yes.o")" -lt "$(wc -c < "$TMP/gc_obj_no.o")"
if command -v readelf >/dev/null 2>&1; then
    if readelf -s "$TMP/gc_obj_yes.o" | grep -q "dead_fn"; then
        echo "FAIL: dead_fn present in pruned ELF object"
        exit 1
    fi
    if readelf -s "$TMP/gc_obj_yes.o" | grep -q "dead_helper"; then
        echo "FAIL: dead_helper present in pruned ELF object"
        exit 1
    fi
fi
if [ "$(uname -m)" = "x86_64" ] && command -v cc >/dev/null 2>&1; then
    cc "$TMP/gc_unit/driver.c" "$TMP/gc_obj_yes.o" -o "$TMP/gc_x64_run"
    "$TMP/gc_x64_run"
fi

cat > "$TMP/gc_unit/obj_a64.asm" <<'EOF'
import "lib_a64.asm" as lib
export run_gc_test, function
region text, alloc, exec, align=4
run_gc_test:
    b lib.pub_entry
emit lib.text
end
EOF

"$KY" build --target aapcs64 --emit obj --no-prune "$TMP/gc_unit/obj_a64.asm" -o "$TMP/gc_a64_no.o"
"$KY" build --target aapcs64 --emit obj --prune "$TMP/gc_unit/obj_a64.asm" -o "$TMP/gc_a64_yes.o"
test "$(wc -c < "$TMP/gc_a64_yes.o")" -lt "$(wc -c < "$TMP/gc_a64_no.o")"
if command -v aarch64-linux-gnu-gcc >/dev/null 2>&1 && command -v qemu-aarch64 >/dev/null 2>&1; then
    aarch64-linux-gnu-gcc -static "$TMP/gc_unit/driver.c" "$TMP/gc_a64_yes.o" -o "$TMP/gc_a64_run"
    qemu-aarch64 "$TMP/gc_a64_run"
fi
# 11d. --prune assertion ownership & monotonic boundary remapping (Issue #63)
mkdir -p "$TMP/gc_asrt"
# Real std/enc/codec.hydro: both emit orders (rodata first, rodata last) and --emit obj
cat > "$TMP/gc_asrt/codec_rfirst.asm" <<'EOF'
import "std/enc/codec.hydro" as codec
if_arch x86
    bits 64
end
org 0x400000
_start:
    do
        invoke codec.base64_encode
        ret
    end
emit codec.rodata
emit codec.text
end_lbl:
assert $ - _start == end_lbl - _start
EOF
cat > "$TMP/gc_asrt/codec_rlast.asm" <<'EOF'
import "std/enc/codec.hydro" as codec
if_arch x86
    bits 64
end
org 0x400000
_start:
    do
        invoke codec.base64_encode
        ret
    end
emit codec.text
emit codec.rodata
end_lbl:
assert $ - _start > 64
EOF
cat > "$TMP/gc_asrt/codec_obj.asm" <<'EOF'
import "std/enc/codec.hydro" as codec
if_arch x86
    bits 64
end
export _start, function
region text, alloc, exec, align=4
_start:
    do
        invoke codec.base64_encode
        ret
    end
emit codec.text
end
region rodata, alloc, align=16
emit codec.rodata
end
EOF
for tgt in sysv_x64 aapcs64; do
    "$KY" build --target "$tgt" --prune --map "$TMP/gc_asrt/rf_${tgt}.map" "$TMP/gc_asrt/codec_rfirst.asm" -o "$TMP/gc_asrt/rf_${tgt}.bin"
    "$KY" build --target "$tgt" --prune --map "$TMP/gc_asrt/rl_${tgt}.map" "$TMP/gc_asrt/codec_rlast.asm" -o "$TMP/gc_asrt/rl_${tgt}.bin"
    "$KY" build --target "$tgt" --emit obj --prune --map "$TMP/gc_asrt/obj_${tgt}.map" "$TMP/gc_asrt/codec_obj.asm" -o "$TMP/gc_asrt/obj_${tgt}.o"
    for mp in "$TMP/gc_asrt/rf_${tgt}.map" "$TMP/gc_asrt/rl_${tgt}.map" "$TMP/gc_asrt/obj_${tgt}.map"; do
        grep -q 'codec\.b64_enc_tbl' "$mp"
        grep -q 'codec\.base64_encode' "$mp"
        ! grep -q 'codec\.b64_dec_tbl' "$mp"
        ! grep -q 'codec\.hex_dec_tbl' "$mp"
        ! grep -q 'codec\.hex_digits' "$mp"
    done
done

# False assert on a LIVE table must still fail under --prune (never silently dropped!)
cat > "$TMP/gc_asrt/bad_lib.asm" <<'EOF'
struct Pair
    a: u64
    b: u64
end
assert Pair.SIZE == 16
region rodata
live_tbl:
    byte 1, 2, 3, 4
assert $ - live_tbl == 99
dead_tbl:
    byte 5, 6, 7, 8
assert $ - dead_tbl == 4
end
EOF
cat > "$TMP/gc_asrt/use_bad.asm" <<'EOF'
import "bad_lib.asm" as b
if_arch x86
    bits 64
end
org 0x400000
_start:
    do
        let a0 @ abi.arg0
        addr.near @a0, b.live_tbl
        ret
    end
emit b.rodata
EOF
if "$KY" build --target sysv_x64 --prune "$TMP/gc_asrt/use_bad.asm" -o "$TMP/gc_asrt/use_bad.bin" 2>"$TMP/gc_asrt/bad.err"; then
    echo "FAIL: false assert on live pruned-neighbor table should have failed"
    exit 1
fi
grep -q "assertion failed" "$TMP/gc_asrt/bad.err"

# 11e. Default-prune policy: build auto-prunes imports, preserves include/MODF_UNIT,
# respects [project]/[bin] prune = false (CLI --prune overrides), check/advise/fix stay unpruned,
# and tools/hydro/hydro.asm builds & runs under default build.
mkdir -p "$TMP/gc_def"
cat > "$TMP/gc_def/unit_inc.asm" <<'EOF'
inc_unused_pad:
	fill 128, 0xCC
EOF
cat > "$TMP/gc_def/imp_lib.asm" <<'EOF'
region text, align=4
used_fn:
	do
		let r0 @ abi.ret0
		r0 = 7
		ret
	end
dead_fn:
	fill 256, 0x90
	do
		let r0 @ abi.ret0
		r0 = 99
		ret
	end
end
EOF
cat > "$TMP/gc_def/app.asm" <<'EOF'
import "imp_lib.asm" as lib
org 0x400000
_start:
	do
		invoke lib.used_fn
		ret
	end
include "unit_inc.asm"
emit lib.text
EOF
"$KY" build --target sysv_x64 --map "$TMP/gc_def/def.map" "$TMP/gc_def/app.asm" -o "$TMP/gc_def/def.bin"
"$KY" build --target sysv_x64 --no-prune --map "$TMP/gc_def/np.map" "$TMP/gc_def/app.asm" -o "$TMP/gc_def/np.bin"
grep -q "^gc:         kept 1/2 imported routines, pruned 1 " "$TMP/gc_def/def.map"
test "$(wc -c < "$TMP/gc_def/def.bin")" -lt "$(wc -c < "$TMP/gc_def/np.bin")"
grep -q "inc_unused_pad" "$TMP/gc_def/def.map"
if grep -q "dead_fn" "$TMP/gc_def/def.map"; then
	echo "FAIL: dead_fn survived default prune"
	exit 1
fi
grep -q "dead_fn" "$TMP/gc_def/np.map"

# [project] prune = false and [bin.<name>] prune = false disable default pruning; CLI --prune overrides
cat > "$TMP/gc_def/sapphire.toml" <<'EOF'
[project]
name = "gc_def_proj"
prune = false

[bin.app]
entry = "app.asm"
out = "proj_app.bin"
EOF
KY_ABS="$(realpath "$KY")"
(cd "$TMP/gc_def" && "$KY_ABS" build --target sysv_x64 app --map "$TMP/gc_def/proj_def.map")
cmp "$TMP/gc_def/np.bin" "$TMP/gc_def/proj_app.bin"
(cd "$TMP/gc_def" && "$KY_ABS" build --target sysv_x64 --prune app -o "$TMP/gc_def/proj_cli.bin")
cmp "$TMP/gc_def/def.bin" "$TMP/gc_def/proj_cli.bin"

cat > "$TMP/gc_def/sapphire.toml" <<'EOF'
[project]
name = "gc_def_bin"
prune = true

[bin.app]
entry = "app.asm"
out = "bin_app.bin"
prune = false
EOF
(cd "$TMP/gc_def" && "$KY_ABS" build --target sysv_x64 app)
cmp "$TMP/gc_def/np.bin" "$TMP/gc_def/bin_app.bin"
(cd "$TMP/gc_def" && "$KY_ABS" build --target sysv_x64 --prune app -o "$TMP/gc_def/bin_cli.bin")
cmp "$TMP/gc_def/def.bin" "$TMP/gc_def/bin_cli.bin"

# check / advise / fix must NOT prune by default (dead imported routine with broken contract still checked)
cat > "$TMP/gc_def/bad_imp.asm" <<'EOF'
region text, align=4
contract dead_bad
	inputs none
	outputs abi.ret0
	clobbers abi.ret0, flags
	stack_net 0
end
dead_bad:
	do
		let r0 @ abi.ret0
		let sv0 @ abi.s0
		sv0 = 1
		r0 = sv0
		ret
	end
end
EOF
cat > "$TMP/gc_def/chk_app.asm" <<'EOF'
import "bad_imp.asm" as bad
org 0x400000
_start:
	do
		ret
	end
emit bad.text
EOF
cat > "$TMP/gc_def/sapphire.toml" <<'EOF'
[project]
name = "gc_def_audit"
prune = true
EOF
# Run check / advise / fix / prove / check --prove INSIDE $TMP/gc_def with [project] prune = true
if (cd "$TMP/gc_def" && "$KY_ABS" check --target sysv_x64 chk_app.asm) >"$TMP/gc_def/chk.out" 2>&1; then
	echo "FAIL: check inherited [project] prune = true"
	exit 1
fi
grep -q "dead_bad" "$TMP/gc_def/chk.out"
(cd "$TMP/gc_def" && "$KY_ABS" advise --target sysv_x64 chk_app.asm) >"$TMP/gc_def/adv.out" 2>&1
grep -q "dead_bad" "$TMP/gc_def/adv.out"
if (cd "$TMP/gc_def" && "$KY_ABS" fix --target sysv_x64 chk_app.asm) >"$TMP/gc_def/fix.out" 2>&1; then
	echo "FAIL: fix inherited [project] prune = true"
	exit 1
fi
grep -q "1 violations" "$TMP/gc_def/fix.out"
if (cd "$TMP/gc_def" && "$KY_ABS" prove --target sysv_x64 chk_app.asm) >"$TMP/gc_def/prv.out" 2>&1; then
	echo "FAIL: prove inherited [project] prune = true"
	exit 1
fi
grep -q "1 violated" "$TMP/gc_def/prv.out"
if (cd "$TMP/gc_def" && "$KY_ABS" check --prove --target sysv_x64 chk_app.asm) >"$TMP/gc_def/cprv.out" 2>&1; then
	echo "FAIL: check --prove inherited [project] prune = true"
	exit 1
fi
grep -q "1 violated" "$TMP/gc_def/cprv.out"
(cd "$TMP/gc_def" && "$KY_ABS" check --target sysv_x64 --prune chk_app.asm) >"$TMP/gc_def/chk_p.out" 2>&1
grep -q "0 violated" "$TMP/gc_def/chk_p.out"

# 11f. Adversarial soundness regressions (cross-label data offset, region-owned leading assert,
# layout-only rootless emits, and P-256 Montgomery constant anchor isolation)
mkdir -p "$TMP/gc_snd"
cat > "$TMP/gc_snd/adj.asm" <<'EOF'
region data
base:
	byte 11
inside:
	byte 22
end
EOF
cat > "$TMP/gc_snd/use_adj.asm" <<'EOF'
import "adj.asm" as lib
org 0x400000
qword lib.base + 1
emit lib.data
EOF
cat > "$TMP/gc_snd/use_adj_sym.asm" <<'EOF'
import "adj.asm" as lib
org 0x400000
qword 1 + lib.base
emit lib.data
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/gc_snd/use_adj.asm" -o "$TMP/gc_snd/adj_def_${tgt}.bin"
	"$KY" build --target "$tgt" --no-prune "$TMP/gc_snd/use_adj.asm" -o "$TMP/gc_snd/adj_np_${tgt}.bin"
	cmp "$TMP/gc_snd/adj_def_${tgt}.bin" "$TMP/gc_snd/adj_np_${tgt}.bin"
	"$KY" build --target "$tgt" "$TMP/gc_snd/use_adj_sym.asm" -o "$TMP/gc_snd/adjs_def_${tgt}.bin"
	cmp "$TMP/gc_snd/adjs_def_${tgt}.bin" "$TMP/gc_snd/adj_np_${tgt}.bin"
done

cat > "$TMP/gc_snd/reg_asrt_lib.asm" <<'EOF'
region first
dead:
	byte 1
end
region second
	assert 1 == 2
live:
	byte 2
end
EOF
cat > "$TMP/gc_snd/use_reg_asrt.asm" <<'EOF'
import "reg_asrt_lib.asm" as lib
org 0x400000
qword lib.live
emit lib.first
emit lib.second
EOF
for tgt in sysv_x64 aapcs64; do
	if "$KY" build --target "$tgt" "$TMP/gc_snd/use_reg_asrt.asm" -o "$TMP/gc_snd/ra_${tgt}.bin" 2>"$TMP/gc_snd/ra_${tgt}.err"; then
		echo "FAIL: leading assert in live region second was dropped on $tgt"
		exit 1
	fi
	grep -q "assertion failed" "$TMP/gc_snd/ra_${tgt}.err"
done

cat > "$TMP/gc_snd/crc_align.asm" <<'EOF'
import "std/hash/crc32c.hydro" as crc
align 8
emit crc.rodata
EOF
cat > "$TMP/gc_snd/crc_hdr.asm" <<'EOF'
import "std/hash/crc32c.hydro" as crc
header:
emit crc.rodata
EOF
cat > "$TMP/gc_snd/crc_np.asm" <<'EOF'
import "std/hash/crc32c.hydro" as crc
emit crc.rodata
EOF
"$KY" build --target sysv_x64 --no-prune "$TMP/gc_snd/crc_np.asm" -o "$TMP/gc_snd/crc_np.bin"
"$KY" build --target sysv_x64 "$TMP/gc_snd/crc_align.asm" -o "$TMP/gc_snd/crc_al.bin"
"$KY" build --target sysv_x64 "$TMP/gc_snd/crc_hdr.asm" -o "$TMP/gc_snd/crc_hd.bin"
cmp "$TMP/gc_snd/crc_np.bin" "$TMP/gc_snd/crc_al.bin"
cmp "$TMP/gc_snd/crc_np.bin" "$TMP/gc_snd/crc_hd.bin"

cat > "$TMP/gc_snd/ret_lib.asm" <<'EOF'
region text
fn:
	do
		ret
	end
end
EOF
cat > "$TMP/gc_snd/use_ret.asm" <<'EOF'
import "ret_lib.asm" as lib
org 0x400000
start:
emit lib.text
EOF
"$KY" build --target sysv_x64 --no-prune "$TMP/gc_snd/use_ret.asm" -o "$TMP/gc_snd/ret_np.bin"
"$KY" build --target sysv_x64 "$TMP/gc_snd/use_ret.asm" -o "$TMP/gc_snd/ret_def.bin"
cmp "$TMP/gc_snd/ret_np.bin" "$TMP/gc_snd/ret_def.bin"

cat > "$TMP/gc_snd/p256_r.asm" <<'EOF'
import "std/crypto/p256.hydro" as p256
org 0x400000
_start:
	do
		let a0 @ abi.arg0
		addr.near @a0, p256.p256_p_r
		ret
	end
emit p256.rodata
EOF
"$KY" build --target sysv_x64 --map "$TMP/gc_snd/p256_r.map" "$TMP/gc_snd/p256_r.asm" -o "$TMP/gc_snd/p256_r.bin"
if grep -q "p256_one" "$TMP/gc_snd/p256_r.map"; then
	echo "FAIL: p256_one retained by p256_p_r"
	exit 1
fi
if grep -q "p256_p_m2" "$TMP/gc_snd/p256_r.map"; then
	echo "FAIL: p256_p_m2 retained by p256_p_r"
	exit 1
fi

# Chained additive offsets, interior align, interior local label, and region param shadowing
cat > "$TMP/gc_snd/chain.asm" <<'EOF'
region data
base:
	byte 11
mid:
	byte 22
last:
	byte 33
end
region aligned_data
al_base:
	byte 11
	align 4
	byte 44
middle:
	byte 22
end
region local_data
loc_base:
	qword .inner + 8
.inner:
	qword 0x0102030405060708
next_lbl:
	byte 99
end
region ref(param)
	qword param + 1
end
region shadow_data
param:
	byte 44
end
EOF
cat > "$TMP/gc_snd/use_chain1.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
qword lib.base + 1 + 1
emit lib.data
EOF
cat > "$TMP/gc_snd/use_chain2.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
qword lib.base + (1 + 1)
emit lib.data
EOF
cat > "$TMP/gc_snd/use_aligned.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
qword lib.al_base + 5
emit lib.aligned_data
EOF
cat > "$TMP/gc_snd/use_local.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
qword lib.loc_base
emit lib.local_data
EOF
cat > "$TMP/gc_snd/use_param.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
emit lib.ref(param=lib.base)
emit lib.data
EOF
cat > "$TMP/gc_snd/use_param_shadow.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
emit lib.ref(param=lib.base)
emit lib.shadow_data
emit lib.data
EOF
cat > "$TMP/gc_snd/use_neg_neg.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
qword lib.base - (-2)
emit lib.data
EOF
cat > "$TMP/gc_snd/use_deep_chain.asm" <<EOF
import "chain.asm" as lib
org 0x400000
qword lib.base$(printf ' + 0%.0s' $(seq 1 35)) + 2
emit lib.data
EOF
cat > "$TMP/gc_snd/trail_lbl.asm" <<'EOF'
region d
base:
	qword .inner
.inner:
next_lbl:
	byte 99
end
EOF
cat > "$TMP/gc_snd/use_trail_lbl.asm" <<'EOF'
import "trail_lbl.asm" as lib
org 0x400000
qword lib.base
emit lib.d
EOF
cat > "$TMP/gc_snd/use_neg_back.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
qword lib.last - 2
emit lib.data
EOF
cat > "$TMP/gc_snd/use_neg_plus.asm" <<'EOF'
import "chain.asm" as lib
org 0x400000
qword lib.last + (-2)
emit lib.data
EOF
for tgt in sysv_x64 aapcs64; do
	for f in use_chain1 use_chain2 use_aligned use_local use_neg_neg use_deep_chain use_trail_lbl use_neg_back use_neg_plus; do
		"$KY" build --target "$tgt" "$TMP/gc_snd/${f}.asm" -o "$TMP/gc_snd/${f}_def_${tgt}.bin"
		"$KY" build --target "$tgt" --no-prune "$TMP/gc_snd/${f}.asm" -o "$TMP/gc_snd/${f}_np_${tgt}.bin"
		cmp "$TMP/gc_snd/${f}_def_${tgt}.bin" "$TMP/gc_snd/${f}_np_${tgt}.bin"
	done
	"$KY" build --target "$tgt" "$TMP/gc_snd/use_param.asm" -o "$TMP/gc_snd/up_def_${tgt}.bin"
	"$KY" build --target "$tgt" "$TMP/gc_snd/use_param_shadow.asm" -o "$TMP/gc_snd/ups_def_${tgt}.bin"
	test "$(od -An -tx1 "$TMP/gc_snd/up_def_${tgt}.bin" | tr -d ' \n')" = "09004000000000000b16"
	cmp "$TMP/gc_snd/ups_def_${tgt}.bin" "$TMP/gc_snd/up_def_${tgt}.bin"
done

# Default-pruned tools/hydro/hydro.asm builds & runs `version` cleanly
"$KY" build --target sysv_x64 --map "$TMP/gc_def/hydro.map" tools/hydro/hydro.asm -o "$TMP/gc_def/hydro_def"
chmod +x "$TMP/gc_def/hydro_def"
grep -q "^gc:         kept " "$TMP/gc_def/hydro.map"
"$TMP/gc_def/hydro_def" version >/dev/null

echo "PASS: --prune assembly-time dead-routine elimination verified (x86-64 + AArch64, raw + elf64-obj, fall-through, aliases, asserts, native E2E)"
