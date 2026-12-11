#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"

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

echo "=== 5. Explicit Stack-Pivot Reset (// advise:stack-reset [N]) in raw_entry/naked Contracts (#40) ==="
# 5a. x86-64 SYSCALL, boot kstack (mov & lea), and sched_switch_ctx (with depth N)
cat > "$TMP/pivot_x64_ok.asm" <<'EOF'
bits 64
org 0x400000

contract sys_dispatch
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
sys_dispatch:
    sub rsp, 64
    add rsp, 64
    ret

contract kmain_noret
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    noreturn
end
kmain_noret:
    sub rsp, 128
.hlt_lp:
    jmp .hlt_lp

contract syscall_entry
    raw_entry
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 88
    stack_net 0
end
syscall_entry:
    swapgs
    mov [gs:8], rsp
    mov rsp, [gs:16]                // advise:stack-reset
    push rcx
    push r11
    call sys_dispatch
    pop r11
    pop rcx
    mov rsp, [gs:8]                 // advise:stack-reset
    swapgs
    sysretq

contract boot_pivot_reg
    naked
    inputs    rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 136
    noreturn
end
boot_pivot_reg:
    mov rsp, rdx                    // advise:stack-reset
    call kmain_noret

contract boot_pivot_lea
    naked
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 136
    noreturn
end
boot_pivot_lea:
    lea rsp, [rel boot_stk_top]     // advise:stack-reset
    call kmain_noret

contract sched_switch_ctx
    raw_entry
    inputs    rdi, rsi
    outputs   none
    clobbers  rbx, rbp
    stack_max 16
    stack_net 0
end
sched_switch_ctx:
    push rbx
    push rbp
    mov [rdi], rsp
    mov rsp, [rsi]                  // advise:stack-reset 16
    pop rbp
    pop rbx
    ret

align 16
boot_stk: fill 64, 0
boot_stk_top:
EOF
"$KY" check --target sysv_x64 --contracts "$TMP/pivot_x64_ok.asm" > "$TMP/pivot_x64_ok.out"
grep -q '6 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pivot_x64_ok.out"

# Verify build output is byte-identical with vs without // advise:stack-reset
sed 's|// advise:stack-reset.*||g' "$TMP/pivot_x64_ok.asm" > "$TMP/pivot_x64_noann.asm"
"$KY" build --target sysv_x64 "$TMP/pivot_x64_ok.asm" -o "$TMP/pv1.bin"
"$KY" build --target sysv_x64 "$TMP/pivot_x64_noann.asm" -o "$TMP/pv2.bin"
cmp "$TMP/pv1.bin" "$TMP/pv2.bin"

# 5b. AArch64 boot kstack (mov sp, x2 & add sp, x2, #4096) and sched_switch_ctx
cat > "$TMP/pivot_a64_ok.asm" <<'EOF'
org 0x400000

contract kmain_a64
    inputs    none
    outputs   none
    clobbers  x0..x18, flags
    stack_max 128
    noreturn
end
kmain_a64:
    sub sp, sp, #128
.lp:
    b .lp

contract boot_pivot_mov
    naked
    inputs    x2
    outputs   none
    clobbers  x0..x18, x30, flags
    stack_max 128
    noreturn
end
boot_pivot_mov:
    mov sp, x2                      // advise:stack-reset
    bl kmain_a64

contract boot_pivot_add
    raw_entry
    inputs    x2
    outputs   none
    clobbers  x0..x18, x30, flags
    stack_max 128
    noreturn
end
boot_pivot_add:
    add sp, x2, #4096               // advise:stack-reset
    bl kmain_a64

contract sched_switch_a64
    raw_entry
    inputs    x0, x1
    outputs   none
    clobbers  x9, x19, x20
    stack_max 16
    stack_net 0
end
sched_switch_a64:
    stp x19, x20, [sp, #-16]!
    mov x9, sp
    str x9, [x0]
    ldr x9, [x1]
    mov sp, x9                      // advise:stack-reset 16
    ldp x19, x20, [sp], #16
    ret
EOF
"$KY" check --target aapcs64 --contracts "$TMP/pivot_a64_ok.asm" > "$TMP/pivot_a64_ok.out"
grep -q '4 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pivot_a64_ok.out"

# 5c. Negative: post-pivot stack_max budget still enforced (80 < 88)
sed 's/stack_max 88/stack_max 80/' "$TMP/pivot_x64_ok.asm" > "$TMP/pivot_x64_smax.asm"
if "$KY" check --target sysv_x64 --contracts "$TMP/pivot_x64_smax.asm" > "$TMP/pv_neg1.out" 2>&1; then
    echo "FAIL: expected stack_max 80 violation after stack-reset"; exit 1
fi
grep -q 'peak stack 88 exceeds stack_max 80' "$TMP/pv_neg1.out"

# 5d. Negative: old-stack saved slots MUST be invalidated on stack-reset (x64 & a64)
cat > "$TMP/pivot_slot_x64.asm" <<'EOF'
bits 64
org 0x400000
contract bad_ctx
    raw_entry
    inputs    rdi, rsi
    outputs   none
    clobbers  none
    stack_max 16
    stack_net 0
end
bad_ctx:
    push rbx
    push rbp
    mov [rdi], rsp
    mov rsp, [rsi]                  // advise:stack-reset 16
    pop rbp
    pop rbx
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pivot_slot_x64.asm" > "$TMP/pv_neg2.out" 2>&1; then
    echo "FAIL: expected old-stack slot invalidation to reject rbx/rbp preservation on x64"; exit 1
fi
grep -q 'unpermitted register clobber' "$TMP/pv_neg2.out"

cat > "$TMP/pivot_slot_a64.asm" <<'EOF'
org 0x400000
contract bad_ctx_a64
    raw_entry
    inputs    x0, x1
    outputs   none
    clobbers  x9
    stack_max 16
    stack_net 0
end
bad_ctx_a64:
    stp x19, x20, [sp, #-16]!
    mov x9, sp
    str x9, [x0]
    ldr x9, [x1]
    mov sp, x9                      // advise:stack-reset 16
    ldp x19, x20, [sp], #16
    ret
EOF
if "$KY" check --target aapcs64 --contracts "$TMP/pivot_slot_a64.asm" > "$TMP/pv_neg3.out" 2>&1; then
    echo "FAIL: expected old-stack slot invalidation to reject x19/x20 preservation on a64"; exit 1
fi
grep -q 'unpermitted register clobber' "$TMP/pv_neg3.out"

# 5e. Negative: non-raw_entry contract cannot use // advise:stack-reset
cat > "$TMP/pivot_nonraw.asm" <<'EOF'
bits 64
org 0x400000
contract normal_fn
    inputs    rdx
    outputs   none
    clobbers  none
    stack_max 0
    stack_net 0
end
normal_fn:
    mov rsp, rdx                    // advise:stack-reset
    ret
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pivot_nonraw.asm" > "$TMP/pv_neg4.out" 2>&1; then
    echo "FAIL: expected non-raw_entry stack-reset to be UNPROVEN"; exit 1
fi
grep -q 'stack-reset requires naked/raw_entry contract' "$TMP/pv_neg4.out"

# 5f. Negative: unannotated mov rsp / mov sp in raw_entry stays UNPROVEN (including mov rsp, [rsp + 0])
for bad_x64 in \
    'mov rsp, [gs:16]' \
    'mov rsp, [rsp + 0]' \
    'pop rsp // advise:stack-reset' \
    'add rsp, rax // advise:stack-reset' \
    'lea rsp, [rsp + 16] // advise:stack-reset' \
    'mov esp, eax // advise:stack-reset'; do
    cat > "$TMP/pv_bad_op.asm" <<EOF
bits 64
org 0x400000
contract f
    raw_entry
    inputs    rax
    outputs   none
    clobbers  flags
    stack_max 64
    stack_net 0
end
f:
    $bad_x64
    sysretq
EOF
    if "$KY" check --target sysv_x64 --contracts "$TMP/pv_bad_op.asm" > "$TMP/pv_bad_op.out" 2>&1; then
        echo "FAIL: expected '$bad_x64' to be UNPROVEN"; exit 1
    fi
    grep -q 'dynamic stack pointer adjustment' "$TMP/pv_bad_op.out"
done

for bad_a64 in \
    'mov sp, x2' \
    'add sp, sp, x2 // advise:stack-reset'; do
    cat > "$TMP/pv_bad_a64.asm" <<EOF
org 0x400000
contract f
    raw_entry
    inputs    x2
    outputs   none
    clobbers  none
    stack_max 64
    stack_net 0
end
f:
    $bad_a64
    eret
EOF
    if "$KY" check --target aapcs64 --contracts "$TMP/pv_bad_a64.asm" > "$TMP/pv_bad_a64.out" 2>&1; then
        echo "FAIL: expected AArch64 '$bad_a64' to be UNPROVEN"; exit 1
    fi
    grep -q 'dynamic stack pointer adjustment' "$TMP/pv_bad_a64.out"
done

# 5g. Negative: malformed // advise:stack-reset arguments fail closed
for bad_arg in 'foo' '-8' '16 extra'; do
    cat > "$TMP/pv_bad_arg.asm" <<EOF
bits 64
org 0x400000
contract f
    raw_entry
    inputs    rdx
    outputs   none
    clobbers  none
    stack_max 64
    stack_net 0
end
f:
    mov rsp, rdx // advise:stack-reset $bad_arg
    sysretq
EOF
    if "$KY" check --target sysv_x64 --contracts "$TMP/pv_bad_arg.asm" > "$TMP/pv_bad_arg.out" 2>&1; then
        echo "FAIL: expected malformed stack-reset '$bad_arg' to fail"; exit 1
    fi
    grep -q 'malformed advise:stack-reset annotation' "$TMP/pv_bad_arg.out"
done

# 5h. Negative: reading a callee-clobbered (unspecified) register on pivot is still caught
cat > "$TMP/pv_unspec.asm" <<'EOF'
bits 64
org 0x400000
contract clob_rdx
    inputs    none
    outputs   none
    clobbers  rdx
    stack_max 0
    stack_net 0
end
clob_rdx:
    ret
contract f
    raw_entry
    inputs    none
    outputs   none
    clobbers  rdx
    stack_max 8
    stack_net 0
end
f:
    call clob_rdx
    mov rsp, rdx                    // advise:stack-reset
    sysretq
EOF
if "$KY" check --target sysv_x64 --contracts "$TMP/pv_unspec.asm" > "$TMP/pv_unspec.out" 2>&1; then
    echo "FAIL: expected unspecified read of rdx on stack-reset to be VIOLATED"; exit 1
fi
grep -q 'meaningful read of undefined or unspecified register' "$TMP/pv_unspec.out"
grep -q "meaningful read of undefined or unspecified register rdx at $TMP/pv_unspec.asm:22 (clobbered by clob_rdx at line 21)" "$TMP/pv_unspec.out"

echo "PASS: explicit // advise:stack-reset [N] verified on sysv_x64 & aapcs64 (SYSCALL, boot kstack, context switch, slot invalidation, fail-closed rejections)."

echo "=== 6. Cross-Target Portable let Alias Clobber Detection ([alias-clobber], #42) ==="
# 6a. Must catch ALL 5 pre-#41 aapcs64 (x0) patterns + aapcs64 (x1) + sysv_x64 (rdx)
cat > "$TMP/al_clob_a64.asm" <<'EOF'
org 0x400000
helper:
    do
        let r0 @ abi.ret0
        r0 = 1
        ret
    end

// Pattern 1: a0 = ...; loop writes r0; if a0 <=u r0 (std/exe.asm TLS0 bug)
p1_tls0:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        a0 = a1
        r0 = 5
        if a0 <=u r0 then
            r0 = 1
        end
        ret
    end

// Pattern 2: a0 = ptr; r0 = scratch; mem64[a0 + 8] (std/exe.asm segment loop bug)
p2_seg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        a0 = a1
        r0 = 0
        t0 = mem64[a0 + 8]
        r0 = t0
        ret
    end

// Pattern 3: r0 = 0; while ... do a0 = ... end; if r0 == 0 (std/exe.asm EXT_F_MAPPED join bug)
p3_loop_join:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        r0 = 0
        t0 = 0
        while t0 <u a1 do
            a0 = t0
            t0 += 1
        end
        if r0 == 0 then
            r0 = 1
        end
        ret
    end

// Pattern 4: while loop backedge: r0 = mem8[a0 + t0] clobbers a0 for next iteration (src/exe_emit.asm bug)
p4_loop_back:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        a0 = a1
        t0 = 0
        while t0 <u 8 do
            r0 = mem8[a0 + t0]
            t0 += 1
        end
        ret
    end

// Pattern 5: invoke; a0 = 100; a0 -= r0 (tests/test_exe.sh CLI bug)
p5_sub:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke helper
        a0 = 100
        a0 -= r0
        ret
    end

// Pattern 6: aapcs64 (x1) abi.arg1 / abi.ret1 collision
p6_x1:
    do
        let a1 @ abi.arg1, r1 @ abi.ret1, t0 @ abi.t0
        a1 = 42
        r1 = 7
        t0 = a1
        ret
    end
EOF
if "$KY" check --target aapcs64 "$TMP/al_clob_a64.asm" > "$TMP/al_a64.out" 2>&1; then
    echo "FAIL: expected [alias-clobber] findings on aapcs64"; exit 1
fi
test "$(grep -c '\[alias-clobber\]' "$TMP/al_a64.out")" -ge 6
grep -q 'aapcs64 (x0)' "$TMP/al_a64.out"
grep -q 'aapcs64 (x1)' "$TMP/al_a64.out"

# 6b. sysv_x64 (rdx) abi.arg2 / abi.ret1 collision
cat > "$TMP/al_clob_x64.asm" <<'EOF'
bits 64
org 0x400000
p_rdx:
    do
        let a2 @ abi.arg2, r1 @ abi.ret1, t0 @ abi.t0
        a2 = 99
        r1 = 3
        t0 = a2
        ret
    end
EOF
if "$KY" check --target sysv_x64 "$TMP/al_clob_x64.asm" > "$TMP/al_x64.out" 2>&1; then
    echo "FAIL: expected [alias-clobber] finding on sysv_x64 (rdx)"; exit 1
fi
grep -q '\[alias-clobber\]' "$TMP/al_x64.out"
grep -q 'sysv_x64 (rdx)' "$TMP/al_x64.out"

# 6c. Positive clean cases: 0 findings on 64-bit handoff (`:=` and `=`), dead error arms, post-invoke read, same-role rename, ignore/hide
cat > "$TMP/al_clean.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x400000
callee:
    do
        let r0 @ abi.ret0
        r0 = 42
        ret
    end

clean_patterns:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        let p @ abi.s0, q @ abi.s0
        // Same-role rename (s0 == s0 on both targets) -> NEVER flagged
        p = 1
        q = 2
        t0 = p

        // Dead error arm writing r0 before goto MUST NOT poison a0 after the if!
        a0 = a1
        if a1 == 0 then
            r0 = -1
            goto .done
        end
        t0 = mem64[a0]

        // Invoke clears caller-saved state cleanly; 64-bit handoff a0 := r0 allows reading either
        invoke callee
        a0 := r0
        t0 = a0
        t0 += r0

        // Explicit 64-bit copy r0 = a0 allows reading both
        a0 = 7
        r0 = a0                     // advise:ignore redundant-move
        t0 = r0
    .done:
        ret
    end

suppressed_case:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        a0 = 1
        r0 = 2
        t0 = a0                     // advise:ignore alias-clobber
        ret
    end
EOF
"$KY" check --target sysv_x64,aapcs64 "$TMP/al_clean.asm" > "$TMP/al_clean.out"
test "$(grep -c '\[alias-clobber\]' "$TMP/al_clean.out" || true)" -eq 0

# --hide alias-clobber suppresses the finding cleanly
"$KY" check --target sysv_x64 --hide alias-clobber "$TMP/al_clob_x64.asm" > "$TMP/al_hide.out"
test "$(grep -c '\[alias-clobber\]' "$TMP/al_hide.out" || true)" -eq 0

# 6d. Implicit `ret`-time alias clobber detection (#96): live ret0/ret1 overwritten by colliding arg reaching `ret`
cat > "$TMP/al_ret_a64.asm" <<'EOF'
org 0x400000
contract ret0_clob_contracted
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end
// Exact #96 pattern: res += 24; sz = ...; ret (sz @ abi.arg0 overwrites res @ abi.ret0 on aapcs64)
ret0_clob_contracted:
	do
		let sz @ abi.arg0, cur @ abi.arg1, res @ abi.ret0, t0 @ abi.t0
		res = cur
		res += 24
		sz = mem64[cur]
		t0 = sz
		ret
	end

// Uncontracted conditional branch clobber reaching ret
ret0_clob_branch:
	do
		let sz @ abi.arg0, cond @ abi.arg1, res @ abi.ret0, t0 @ abi.t0
		res = 42
		if cond ~= 0 then
			sz = cond
			t0 = sz
		end
		ret
	end

// aapcs64 (x1) ret1 overwritten by arg1 reaching ret
ret1_clob_a64:
	do
		let a1 @ abi.arg1, r1 @ abi.ret1, t0 @ abi.t0
		r1 = 7
		a1 = 99
		t0 = a1
		ret
	end
EOF
if "$KY" check --target aapcs64 "$TMP/al_ret_a64.asm" > "$TMP/al_ret_a64.out" 2>&1; then
	echo "FAIL: expected ret-time [alias-clobber] findings on aapcs64"; exit 1
fi
test "$(grep -c '\[alias-clobber\]' "$TMP/al_ret_a64.out")" -eq 3
grep -q 'aapcs64 (x0)' "$TMP/al_ret_a64.out"
grep -q 'aapcs64 (x1)' "$TMP/al_ret_a64.out"

cat > "$TMP/al_ret_x64.asm" <<'EOF'
org 0x400000
contract ret1_clob_x64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, flags
	stack_max 0
	stack_net 0
end
ret1_clob_x64:
	do
		let a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		r0 = 1
		r1 = 7
		a2 = 99
		t0 = a2
		ret
	end
EOF
if "$KY" check --target sysv_x64 "$TMP/al_ret_x64.asm" > "$TMP/al_ret_x64.out" 2>&1; then
	echo "FAIL: expected ret-time [alias-clobber] finding on sysv_x64 (rdx)"; exit 1
fi
test "$(grep -c '\[alias-clobber\]' "$TMP/al_ret_x64.out")" -eq 1
grep -q 'sysv_x64 (rdx)' "$TMP/al_ret_x64.out"

cat > "$TMP/al_ret_clean.asm" <<'EOF'
org 0x400000
contract void_uses_r0_scratch
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end
void_uses_r0_scratch:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = 0
		a0 = 1
		ret
	end

contract ret0_reestablished
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 0
	stack_net 0
end
ret0_reestablished:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = 1
		a0 = 2
		r0 = 3
		ret
	end

contract ret0_handoff
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 0
	stack_net 0
end
ret0_handoff:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = 5
		a0 := r0
		ret
	end

contract multi_out_arg2
	inputs    abi.arg0
	outputs   abi.ret0, abi.arg2
	clobbers  flags
	stack_max 0
	stack_net 0
end
multi_out_arg2:
	do
		let a2 @ abi.arg2, r0 @ abi.ret0
		r0 = 1
		a2 = 2
		ret
	end
EOF
"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/al_ret_clean.asm" > "$TMP/al_ret_clean.out"
test "$(grep -c '\[alias-clobber\]' "$TMP/al_ret_clean.out" || true)" -eq 0

# 6e. parse_match alias-mask & ALF_WRITTEN restoration across else goto / after_goto_arm / loop arms
cat > "$TMP/al_match_bugs.asm" <<'EOF'
org 0x400000
helper_m:
	do
		let r0 @ abi.ret0
		r0 = 1
		ret
	end

// Case 1: else goto must restore frame.al_exit (not last arm's mask)
match_else_goto:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		r0 = 1
		match a1
			when 0 then
				a0 = 99
			when 1 then
				r0 = 2
			else goto .out
		end
		ret
	.out:
		r0 = 0
		ret
	end

// Case 2: when ... then (terminating with goto) followed by when ... goto -> end must restore al_join(al_exit, al_entry)
match_after_goto_end:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		a0 = 5
		match a1
			when 0 then
				r0 = 1
				goto .done
			when 1 goto .done
		end
		r0 = 9
		t0 = a0
	.done:
		ret
	end

// Case 3: loop ALF_WRITTEN must not leak from one when arm into another / post-match
match_loop_written:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		a0 = a1
		t0 = 0
		while t0 <u 4 do
			match t0
				when 0 then
					a0 = a1
				when 1 then
					r0 = mem8[a0]
			end
			r0 = 7
			t0 += 1
		end
		ret
	end
EOF
if "$KY" check --target aapcs64 "$TMP/al_match_bugs.asm" > "$TMP/al_match_bugs.out" 2>&1; then
	echo "FAIL: expected [alias-clobber] findings for parse_match edge cases"; exit 1
fi
test "$(grep -c '\[alias-clobber\]' "$TMP/al_match_bugs.out")" -eq 3

echo "PASS: [alias-clobber] caught all 5 pre-#41 aapcs64 (x0) patterns, aapcs64 (x1), sysv_x64 (rdx), ret-time clobbers (#96), and parse_match joins with 0 false positives."

echo "=== 7. Contract Unspecified-Read Exact Line, Register & Clobber Attribution (#53) ==="
BOOT="$ROOT/bootstrap/sapphire"

# 7a. Portable invoke clobber attribution on both sysv_x64 and aapcs64 (both ./sapphire and ./bootstrap/sapphire)
cat > "$TMP/unspec_port.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x400000
contract clob_t0
    inputs    none
    outputs   none
    clobbers  abi.t0
    stack_max 0
    stack_net 0
end
clob_t0:
    ret
contract caller_port
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 32
    stack_net 0
end
caller_port:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, align 16
            invoke clob_t0
            r0 = t0
        end
        ret
    end
EOF

# 7b. Asymmetric diamond with two different clobbering callees (must NOT misattribute a single callee)
cat > "$TMP/unspec_diamond_x64.asm" <<'EOF'
bits 64
org 0x400000
contract clob_a
    inputs    none
    outputs   none
    clobbers  rdx
    stack_max 0
    stack_net 0
end
clob_a:
    ret
contract clob_b
    inputs    none
    outputs   none
    clobbers  rdx
    stack_max 0
    stack_net 0
end
clob_b:
    ret
contract diamond_x64
    inputs    rdi
    outputs   rax
    clobbers  rdx, flags
    stack_max 8
    stack_net 0
end
diamond_x64:
    test rdi, rdi
    jz .rhs
    call clob_a
    jmp .join
.rhs:
    nop
    nop
    call clob_b
.join:
    mov rax, rdx
    ret
EOF

cat > "$TMP/unspec_diamond_a64.asm" <<'EOF'
org 0x400000
contract clob_a
    inputs    none
    outputs   none
    clobbers  x1
    stack_max 0
    stack_net 0
end
clob_a:
    ret
contract clob_b
    inputs    none
    outputs   none
    clobbers  x1
    stack_max 0
    stack_net 0
end
clob_b:
    ret
contract diamond_a64
    inputs    x0
    outputs   x0
    clobbers  x1, x30
    stack_max 16
    stack_net 0
end
diamond_a64:
    stp x29, x30, [sp, -16]!
    cbz x0, .rhs
    bl clob_a
    b .join
.rhs:
    nop
    nop
    bl clob_b
.join:
    add x0, x0, x1
    ldp x29, x30, [sp], 16
    ret
EOF

for bin_tag in selfhost boot; do
    if [ "$bin_tag" = "selfhost" ]; then
        BIN="$KY"
    else
        BIN="$BOOT"
    fi

    # 7a: sysv_x64 exact register + file:line + clobbering invoke attribution
    if "$BIN" check --target sysv_x64 --contracts "$TMP/unspec_port.asm" > "$TMP/unspec_port_x64_${bin_tag}.out" 2>&1; then
        echo "FAIL [$bin_tag]: expected unspec_port.asm (sysv_x64) to be VIOLATED"; exit 1
    fi
    grep -Fq "meaningful read of undefined or unspecified register r10 at $TMP/unspec_port.asm:26 (clobbered by clob_t0 at line 25)" "$TMP/unspec_port_x64_${bin_tag}.out"

    # 7a: aapcs64 exact register + file:line + clobbering invoke attribution
    if "$BIN" check --target aapcs64 --contracts "$TMP/unspec_port.asm" > "$TMP/unspec_port_a64_${bin_tag}.out" 2>&1; then
        echo "FAIL [$bin_tag]: expected unspec_port.asm (aapcs64) to be VIOLATED"; exit 1
    fi
    grep -Fq "meaningful read of undefined or unspecified register x9 at $TMP/unspec_port.asm:26 (clobbered by clob_t0 at line 25)" "$TMP/unspec_port_a64_${bin_tag}.out"

    # 7b: sysv_x64 diamond branch — exact reg + file:line, NO bogus callee attribution
    if "$BIN" check --target sysv_x64 --contracts "$TMP/unspec_diamond_x64.asm" > "$TMP/unspec_dia_x64_${bin_tag}.out" 2>&1; then
        echo "FAIL [$bin_tag]: expected unspec_diamond_x64.asm to be VIOLATED"; exit 1
    fi
    grep -Fq "meaningful read of undefined or unspecified register rdx at $TMP/unspec_diamond_x64.asm:38" "$TMP/unspec_dia_x64_${bin_tag}.out"
    if grep -Fq "clobbered by" "$TMP/unspec_dia_x64_${bin_tag}.out"; then
        echo "FAIL [$bin_tag]: diamond branch on sysv_x64 misattributed a single clobbering callee"
        cat "$TMP/unspec_dia_x64_${bin_tag}.out"
        exit 1
    fi

    # 7b: aapcs64 diamond branch — exact reg + file:line, NO bogus callee attribution
    if "$BIN" check --target aapcs64 --contracts "$TMP/unspec_diamond_a64.asm" > "$TMP/unspec_dia_a64_${bin_tag}.out" 2>&1; then
        echo "FAIL [$bin_tag]: expected unspec_diamond_a64.asm to be VIOLATED"; exit 1
    fi
    grep -Fq "meaningful read of undefined or unspecified register x1 at $TMP/unspec_diamond_a64.asm:37" "$TMP/unspec_dia_a64_${bin_tag}.out"
    if grep -Fq "clobbered by" "$TMP/unspec_dia_a64_${bin_tag}.out"; then
        echo "FAIL [$bin_tag]: diamond branch on aapcs64 misattributed a single clobbering callee"
        cat "$TMP/unspec_dia_a64_${bin_tag}.out"
        exit 1
    fi
done

echo "PASS: unspecified-read diagnostics report exact register, file:line, and unambiguous clobber attribution on sysv_x64 & aapcs64 (./sapphire & ./bootstrap/sapphire parity)."
echo "=== ALL SAPPHIRE CHECK KERNEL GATES (#34, #39, #40, #42, #53) TESTS PASSED ==="
