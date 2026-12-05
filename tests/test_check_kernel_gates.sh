#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"

TMP="$(mktemp -d /tmp/opencode/test_kernel_gates.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. --no-simd Verification Gate (sysv_x64 & aapcs64 + allow_simd + advise:ignore) ==="
cat > "$TMP/clean_int.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x400000
fn_int:
    do
        let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
        r := a
        r += b
        ret
    end
EOF
"$KY" check --no-simd --target sysv_x64,aapcs64 "$TMP/clean_int.asm" > "$TMP/clean_int.out"
test "$(grep -c '0 findings' "$TMP/clean_int.out")" -eq 2

# x86-64 forbidden SIMD/x87/FXSAVE cases
for bad in \
    $'bits 64\nfn:\n addsd xmm0, xmm1\n ret\n' \
    $'bits 64\nfn:\n pxor xmm0, xmm0\n ret\n' \
    $'bits 64\nfn:\n fxsave [rdi]\n ret\n' \
    $'bits 64\nfn:\n vzeroupper\n ret\n' \
    $'bits 64\nfn:\n fninit\n ret\n'
do
    printf '%s' "$bad" > "$TMP/ns_x64.asm"
    if "$KY" check --no-simd --target sysv_x64 "$TMP/ns_x64.asm" > "$TMP/ns_x64.out" 2>&1; then
        echo "FAIL: --no-simd accepted forbidden x86 FP/SIMD:"
        cat "$TMP/ns_x64.asm"
        exit 1
    fi
    grep -q '\[no-simd\]' "$TMP/ns_x64.out"
done

# AArch64 forbidden FP/NEON/FPCR cases
for bad in \
    $'fn:\n fadd d0, d1, d2\n ret\n' \
    $'fn:\n ldr q0, [x0]\n ret\n' \
    $'fn:\n mrs x0, fpcr\n ret\n' \
    $'fn:\n fmov d0, #1.0\n ret\n'
do
    printf '%s' "$bad" > "$TMP/ns_a64.asm"
    if "$KY" check --no-simd --target aapcs64 "$TMP/ns_a64.asm" > "$TMP/ns_a64.out" 2>&1; then
        echo "FAIL: --no-simd accepted forbidden AArch64 FP/NEON:"
        cat "$TMP/ns_a64.asm"
        exit 1
    fi
    grep -q '\[no-simd\]' "$TMP/ns_a64.out"
done

# Allowlist: region allow_simd + per-line advise:ignore no-simd
cat > "$TMP/ns_allow.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x400000
region fpu_ctx, allow_simd
save_fpu:
    if_arch x86_64
        fxsave [rdi]
        pxor xmm0, xmm0
        ret
    elseif_arch aarch64
        str q0, [x0]
        mrs x1, fpcr
        ret
    end
end
emit fpu_ctx
fn_inline_ignore:
    if_arch x86_64
        vzeroupper              // advise:ignore no-simd
        ret
    elseif_arch aarch64
        mrs x0, fpsr            // advise:ignore no-simd
        ret
    end
EOF
"$KY" check --no-simd --target sysv_x64,aapcs64 "$TMP/ns_allow.asm" > "$TMP/ns_allow.out"
test "$(grep -c '0 findings' "$TMP/ns_allow.out")" -eq 2
echo "PASS: --no-simd verified on sysv_x64 & aapcs64 (flags SSE/AVX/x87/FXSAVE/NEON/FPCR; honors allow_simd & advise:ignore)."

echo "=== 2. Whole-Image & Native-Arm [pin-clobber] Enforcement ==="
cat > "$TMP/pin_ok.asm" <<'EOF'
pin kstate @ sysv_x64:r15, aapcs64:x28
if_arch x86
    bits 64
end
org 0x400000
init_pin:
    if_arch x86_64
        mov r15, rdi            // advise:ignore pin-clobber
        mov rax, [r15]
        cmp r15, rax
        push r15
        add rsp, 8
        ret
    elseif_arch aarch64
        mov x28, x0             // advise:ignore pin-clobber
        ldr x0, [x28]
        str x0, [x28]
        cmp x28, x0
        ret
    end
EOF
"$KY" check --target sysv_x64,aapcs64 "$TMP/pin_ok.asm" > "$TMP/pin_ok.out"
test "$(grep -c '0 findings' "$TMP/pin_ok.out")" -eq 2

# Unannotated writes in raw blocks AND portable native arms must trigger [pin-clobber]!
for bad in \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nbits 64\nfn:\n mov r15, rax\n ret\n' \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nbits 64\nfn:\n xor r15d, r15d\n ret\n' \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nbits 64\nfn:\n pop r15\n ret\n' \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nbits 64\nfn:\n xchg rax, r15\n ret\n' \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nbits 64\nfn:\n do\n  if_arch x86_64\n   mov r15, rax\n  elseif_arch aarch64\n   nop\n  end\n  ret\n end\n'
do
    printf '%s' "$bad" > "$TMP/pc_x64.asm"
    if "$KY" check --target sysv_x64 "$TMP/pc_x64.asm" > "$TMP/pc_x64.out" 2>&1; then
        echo "FAIL: [pin-clobber] missed x86-64 write:"
        cat "$TMP/pc_x64.asm"
        exit 1
    fi
    grep -q '\[pin-clobber\]' "$TMP/pc_x64.out"
done

for bad in \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nfn:\n mov x28, x1\n ret\n' \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nfn:\n add w28, w0, 1\n ret\n' \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nfn:\n str x0, [x28], #8\n ret\n' \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nfn:\n ldp x0, x28, [sp]\n ret\n' \
    $'pin kstate @ sysv_x64:r15, aapcs64:x28\nfn:\n do\n  if_arch aarch64\n   mov x28, x1\n  elseif_arch x86_64\n   nop\n  end\n  ret\n end\n'
do
    printf '%s' "$bad" > "$TMP/pc_a64.asm"
    if "$KY" check --target aapcs64 "$TMP/pc_a64.asm" > "$TMP/pc_a64.out" 2>&1; then
        echo "FAIL: [pin-clobber] missed AArch64 write:"
        cat "$TMP/pc_a64.asm"
        exit 1
    fi
    grep -q '\[pin-clobber\]' "$TMP/pc_a64.out"
done
echo "PASS: [pin-clobber] caught raw, partial-width, writeback, ldp-op1, xchg, and portable native-arm writes on both targets!"

echo "=== 3. naked / raw_entry Contracts (iretq, sysretq, eret + call-graph stack_max proof) ==="
cat > "$TMP/naked_x64.asm" <<'EOF'
bits 64
org 0x400000
contract irq_handler
    inputs    none
    outputs   none
    clobbers  rax, rcx, flags
    stack_max 64
    stack_net 0
end
irq_handler:
    sub rsp, 56
    xor eax, eax
    add rsp, 56
    ret

contract irq_entry
    naked
    inputs    none
    outputs   none
    clobbers  none
    stack_max 96
    stack_net 0
end
irq_entry:
    push rax
    push rcx
    call irq_handler
    pop rcx
    pop rax
    iretq

contract sys_entry
    raw_entry
    inputs    none
    outputs   rax
    clobbers  none
    stack_max 16
    stack_net 0
end
sys_entry:
    xor eax, eax
    sysretq
EOF
"$KY" check --target sysv_x64 --contracts "$TMP/naked_x64.asm" > "$TMP/naked_x64.out"
grep -q '3 proven, 0 violated, 0 unproven, 0 findings' "$TMP/naked_x64.out"

cat > "$TMP/naked_a64.asm" <<'EOF'
org 0x400000
contract irq_handler
    inputs    none
    outputs   none
    clobbers  x0, x1, flags
    stack_max 64
    stack_net 0
end
irq_handler:
    sub sp, sp, #64
    mov x0, #0
    add sp, sp, #64
    ret

contract irq_entry
    naked
    inputs    none
    outputs   none
    clobbers  none
    stack_max 96
    stack_net 0
end
irq_entry:
    stp x0, x1, [sp, #-16]!
    stp x29, x30, [sp, #-16]!
    bl irq_handler
    ldp x29, x30, [sp], #16
    ldp x0, x1, [sp], #16
    eret
EOF
"$KY" check --target aapcs64 --contracts "$TMP/naked_a64.asm" > "$TMP/naked_a64.out"
grep -q '2 proven, 0 violated, 0 unproven, 0 findings' "$TMP/naked_a64.out"

# Negative: naked exceeding stack_max -> VIOLATED; non-naked ending in iretq/eret -> UNPROVEN; naked+callback -> parse error
cat > "$TMP/naked_viol.asm" <<'EOF'
bits 64
org 0x400000
contract bad_stack
    naked
    inputs    none
    outputs   none
    clobbers  none
    stack_max 8
    stack_net 0
end
bad_stack:
    push rax
    push rcx
    pop rcx
    pop rax
    iretq
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/naked_viol.asm" > "$TMP/naked_viol.out" 2>&1; then
    echo "FAIL: expected naked stack_max violation"
    exit 1
fi
grep -q '\[VIOLATED\]' "$TMP/naked_viol.out"

cat > "$TMP/nonnaked_eret.asm" <<'EOF'
org 0x400000
contract bad_eret
    inputs    none
    outputs   none
    clobbers  none
    stack_max 0
    stack_net 0
end
bad_eret:
    eret
EOF
if "$KY" check --target aapcs64 --contracts "$TMP/nonnaked_eret.asm" > "$TMP/nonnaked_eret.out" 2>&1; then
    echo "FAIL: expected non-naked eret to be UNPROVEN"
    exit 1
fi
grep -q '\[UNPROVEN\]' "$TMP/nonnaked_eret.out"

cat > "$TMP/bad_combo.asm" <<'EOF'
contract bad_cb
    callback
    naked
    inputs    none
    outputs   none
end
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/bad_combo.asm" >/dev/null 2>&1; then
    echo "FAIL: expected callback+naked to be rejected"
    exit 1
fi

echo "PASS: naked / raw_entry contracts verified on sysv_x64 & aapcs64 (iretq, sysretq, eret, stack_max, violations)."

echo "=== 4. x86-64 pushfq / popfq / pushf / popf / pushfw / popfw Stack-Depth & Slot Invalidation (#39) ==="
cat > "$TMP/pushfq_ok.asm" <<'EOF'
bits 64
org 0x400000

contract read_rflags
    inputs    none
    outputs   rax
    clobbers  none
    stack_max 8
    stack_net 0
end
read_rflags:
    pushfq
    pop rax
    ret

contract write_rflags
    inputs    rdi
    outputs   none
    clobbers  flags
    stack_max 8
    stack_net 0
end
write_rflags:
    push rdi
    popfq
    ret

contract save_restore_flags
    inputs    none
    outputs   none
    clobbers  flags
    stack_max 8
    stack_net 0
end
save_restore_flags:
    pushfq
    stc
    popfq
    ret

contract branch_merge_ok
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 8
    stack_net 0
end
branch_merge_ok:
    xor eax, eax
    test rdi, rdi
    jz .done
    pushfq
    pop rax
.done:
    ret

contract read_flags_pushf
    inputs    none
    outputs   rax
    clobbers  none
    stack_max 8
    stack_net 0
end
read_flags_pushf:
    pushf
    pop rax
    ret

contract word_flags_ok
    inputs    none
    outputs   none
    clobbers  flags
    stack_max 2
    stack_net 0
end
word_flags_ok:
    pushfw
    popfw
    ret
EOF
"$KY" check --target sysv_x64 --contracts "$TMP/pushfq_ok.asm" > "$TMP/pushfq_ok.out"
grep -q '6 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pushfq_ok.out"

# Negative: stack_max 7 too small for pushfq (peak 8)
cat > "$TMP/pushfq_neg_smax.asm" <<'EOF'
bits 64
org 0x400000
contract f
    inputs    none
    outputs   rax
    clobbers  none
    stack_max 7
    stack_net 0
end
f:
    pushfq
    pop rax
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pushfq_neg_smax.asm" > "$TMP/pf_neg1.out" 2>&1; then
    echo "FAIL: expected stack_max 7 violation on pushfq"; exit 1
fi
grep -q 'peak stack 8 exceeds stack_max 7' "$TMP/pf_neg1.out"

# Negative: popfq without clobbers flags
cat > "$TMP/pushfq_neg_flg.asm" <<'EOF'
bits 64
org 0x400000
contract f
    inputs    rdi
    outputs   none
    clobbers  none
    stack_max 8
    stack_net 0
end
f:
    push rdi
    popfq
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pushfq_neg_flg.asm" > "$TMP/pf_neg2.out" 2>&1; then
    echo "FAIL: expected unpermitted flags clobber on popfq"; exit 1
fi
grep -q 'unpermitted flags clobber' "$TMP/pf_neg2.out"

# Negative: word_flags with stack_max 1
cat > "$TMP/pushfw_neg_smax.asm" <<'EOF'
bits 64
org 0x400000
contract f
    inputs    none
    outputs   none
    clobbers  flags
    stack_max 1
    stack_net 0
end
f:
    pushfw
    popfw
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pushfw_neg_smax.asm" > "$TMP/pf_neg3.out" 2>&1; then
    echo "FAIL: expected stack_max 1 violation on pushfw"; exit 1
fi
grep -q 'peak stack 2 exceeds stack_max 1' "$TMP/pf_neg3.out"

# Negative: unbalanced branch merge & unbalanced net displacement
cat > "$TMP/pushfq_neg_merge.asm" <<'EOF'
bits 64
org 0x400000
contract f
    inputs    rdi
    outputs   none
    clobbers  flags
    stack_max 8
    stack_net 0
end
f:
    test rdi, rdi
    jz .d
    pushfq
.d:
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pushfq_neg_merge.asm" > "$TMP/pf_neg4.out" 2>&1; then
    echo "FAIL: expected inconsistent stack depth at control-flow merge"; exit 1
fi
grep -q 'inconsistent stack depth at control-flow merge' "$TMP/pf_neg4.out"

cat > "$TMP/pushfq_neg_net.asm" <<'EOF'
bits 64
org 0x400000
contract f
    inputs    none
    outputs   none
    clobbers  none
    stack_max 8
    stack_net 0
end
f:
    pushfq
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pushfq_neg_net.asm" > "$TMP/pf_neg5.out" 2>&1; then
    echo "FAIL: expected net stack displacement violation on bare pushfq"; exit 1
fi
grep -q 'net stack displacement 8 != expected 0' "$TMP/pf_neg5.out"

# Negative: stale save-slot invalidation (push rbx; pop rax; pushfq; pop rbx MUST clobber rbx!)
cat > "$TMP/pushfq_neg_slot.asm" <<'EOF'
bits 64
org 0x400000
contract f
    inputs    none
    outputs   rax
    clobbers  none
    stack_max 16
    stack_net 0
end
f:
    push rbx
    pop rax
    pushfq
    pop rbx
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pushfq_neg_slot.asm" > "$TMP/pf_neg6.out" 2>&1; then
    echo "FAIL: expected stale save-slot invalidation to catch rbx clobber"; exit 1
fi
grep -q 'unpermitted register clobber (rbx)' "$TMP/pf_neg6.out"

# Negative: partial-overlap stale save-slot invalidation via pushfw
cat > "$TMP/pushfw_neg_slot.asm" <<'EOF'
bits 64
org 0x400000
contract f
    inputs    none
    outputs   rax
    clobbers  none
    stack_max 16
    stack_net 0
end
f:
    push rbx
    pop rax
    pushfw
    sub rsp, 6
    pop rbx
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pushfw_neg_slot.asm" > "$TMP/pf_neg7.out" 2>&1; then
    echo "FAIL: expected partial-overlap pushfw to invalidate rbx save slot"; exit 1
fi
grep -q 'unpermitted register clobber (rbx)' "$TMP/pf_neg7.out"

echo "PASS: pushfq/popfq/pushf/popf/pushfw/popfw stack depth, flags clobber, merge, and save-slot invalidation verified."
echo "=== ALL KYOGRE CHECK KERNEL GATES (#34, #39) TESTS PASSED ==="
