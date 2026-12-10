#!/usr/bin/env bash
set -euo pipefail

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== Oracle Verification: x86-64 ==="
cat > "$TMP/x64_our.asm" <<'EOF'
bits 64
start:
    push rbp
    mov rbp, rsp
    mov eax, 0x28
    bsf ecx, eax
    add rax, -1
    add rax, 255
    mov r8, 0x1122334455667788
    mov [rdi + rcx*4 + 8], eax
    movzx eax, byte [rsi]
    movsx rax, word [rsi + 2]
    movsxd rax, dword [rsi]
    lea rdx, [target]
    imul rax, rcx, 7
    shl rax, 3
    ror rdx, cl
    cmovne rax, rdx
    setz al
    bswap rax
    lock add qword [rdi], 1
    rep movsb
    pop rbp
    ret
target:
    hlt
EOF

./sapphire build --target x86 "$TMP/x64_our.asm" -o "$TMP/x64_our.bin"
echo "Disassembly (x86-64 via GNU objdump):"
objdump -D -b binary -m i386:x86-64 -M intel "$TMP/x64_our.bin" | sed -n '8,35p'
if objdump -D -b binary -m i386:x86-64 -M intel "$TMP/x64_our.bin" | grep -qiE '<unknown>|\(bad\)'; then
    echo "FAIL: objdump found bad instruction in x86-64 output"
    exit 1
fi

# Compare x86-64 against clang!
cat > "$TMP/x64_clang.s" <<'EOF'
.intel_syntax noprefix
.text
start:
    push rbp
    mov rbp, rsp
    mov eax, 0x28
    bsf ecx, eax
    add rax, -1
    add rax, 255
    movabs r8, 0x1122334455667788
    mov [rdi + rcx*4 + 8], eax
    movzx eax, byte ptr [rsi]
    movsx rax, word ptr [rsi + 2]
    movsxd rax, dword ptr [rsi]
    lea rdx, [rip + target]
    imul rax, rcx, 7
    shl rax, 3
    ror rdx, cl
    cmovne rax, rdx
    setz al
    bswap rax
    lock add qword ptr [rdi], 1
    rep movsb
    pop rbp
    ret
target:
    hlt
EOF
clang -x assembler --target=x86_64-linux-gnu -c "$TMP/x64_clang.s" -o "$TMP/x64_clang.o"
objcopy -O binary -j .text "$TMP/x64_clang.o" "$TMP/x64_clang.bin"
if cmp -s "$TMP/x64_our.bin" "$TMP/x64_clang.bin"; then
    echo "PASS: x86-64 23-instruction program matches clang --target=x86_64 BYTE-FOR-BYTE!"
else
    echo "FAIL: x86-64 mismatch against clang!"
    echo "--- ours ---"
    objdump -D -b binary -m i386:x86-64 -M intel "$TMP/x64_our.bin"
    echo "--- clang ---"
    objdump -D -b binary -m i386:x86-64 -M intel "$TMP/x64_clang.bin"
    exit 1
fi

echo "=== Oracle Verification: x86-32 ==="
cat > "$TMP/x32_our.asm" <<'EOF'
bits 32
start:
    push ebp
    mov ebp, esp
    mov eax, 0x12345678
    add eax, [ebp + 8]
    inc ecx
    dec edx
    lea edi, [esi + ecx*2 + 4]
    jmp .done
    nop
.done:
    pop ebp
    ret
EOF
./sapphire build --target x86 "$TMP/x32_our.asm" -o "$TMP/x32_our.bin"
./sapphire disasm --target x86 --bits 32 --format asm "$TMP/x32_our.bin" -o "$TMP/x32_rt.asm"
./sapphire build --target x86 "$TMP/x32_rt.asm" -o "$TMP/x32_rt.bin"
cmp "$TMP/x32_our.bin" "$TMP/x32_rt.bin"
echo "PASS: x86-32 CLI assemble -> disasm -> re-assemble byte-identical!"

echo "=== Oracle Verification: x86-16 boot sector ==="
./sapphire build tests/fixtures/boot.asm -o "$TMP/boot.bin"
SIZE=$(wc -c < "$TMP/boot.bin")
if [ "$SIZE" -ne 512 ]; then
    echo "FAIL: boot.bin size is $SIZE, expected 512"
    exit 1
fi
./sapphire disasm --target x86 --bits 16 --org 0x7c00 --format asm "$TMP/boot.bin" -o "$TMP/boot_rt.asm"
./sapphire build --target x86 "$TMP/boot_rt.asm" -o "$TMP/boot_rt.bin"
cmp "$TMP/boot.bin" "$TMP/boot_rt.bin"
echo "PASS: boot.asm CLI assemble -> disasm -> re-assemble byte-identical (512 bytes)!"

echo "=== Oracle Verification: AArch64 ==="
cat > "$TMP/a64_our.asm" <<'EOF'
bits 64
start:
    stp x29, x30, [sp, -16]!
    mov x29, sp
    mov x0, 1
    mov x1, -1
    mov x2, 0x00ff00ff00ff00ff
    movz x3, 0x1234
    movk x3, 0x5678, lsl 16
    add x4, x0, x1, lsl 3
    subs x5, x4, 0x1000
    cmp x5, 0
    b.eq done
    and x6, x2, 0xff
    orr x7, x6, x3
    eor x8, x7, x4, ror 5
    mul x9, x7, x8
    madd x10, x9, x0, x1
    udiv x11, x10, x3
    sdiv x12, x10, x3
    lsl x13, x11, 4
    lsr x14, x13, 2
    asr x15, x14, 1
    ror x16, x15, 7
    rbit x17, x16
    clz x18, x17
    csel x0, x17, x18, gt
    cset x1, ne
    ldr x19, [x29, 8]
    str x19, [x29, 16]
    ldr x20, [x29, x3, lsl 3]
    ldur x21, [x29, -8]
    ldaxr x22, [x29]
    stlxr w23, x22, [x29]
    mrs x24, nzcv
    msr tpidr_el0, x24
    dmb ish
    dsb sy
    isb
    cbnz x0, done
    tbz x1, 3, done
    bl helper
done:
    ldp x29, x30, [sp], 16
    ret
helper:
    svc 0
    ret
EOF

./sapphire build --target aarch64 "$TMP/a64_our.asm" -o "$TMP/a64_our.bin"

cat > "$TMP/a64_clang.s" <<'EOF'
.text
start:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    mov x0, #1
    mov x1, #-1
    mov x2, #0x00ff00ff00ff00ff
    movz x3, #0x1234
    movk x3, #0x5678, lsl #16
    add x4, x0, x1, lsl #3
    subs x5, x4, #0x1000
    cmp x5, #0
    b.eq done
    and x6, x2, #0xff
    orr x7, x6, x3
    eor x8, x7, x4, ror #5
    mul x9, x7, x8
    madd x10, x9, x0, x1
    udiv x11, x10, x3
    sdiv x12, x10, x3
    lsl x13, x11, #4
    lsr x14, x13, #2
    asr x15, x14, #1
    ror x16, x15, #7
    rbit x17, x16
    clz x18, x17
    csel x0, x17, x18, gt
    cset x1, ne
    ldr x19, [x29, #8]
    str x19, [x29, #16]
    ldr x20, [x29, x3, lsl #3]
    ldur x21, [x29, #-8]
    ldaxr x22, [x29]
    stlxr w23, x22, [x29]
    mrs x24, nzcv
    msr tpidr_el0, x24
    dmb ish
    dsb sy
    isb
    cbnz x0, done
    tbz x1, #3, done
    bl helper
done:
    ldp x29, x30, [sp], #16
    ret
helper:
    svc #0
    ret
EOF

clang -x assembler --target=aarch64-linux-gnu -c "$TMP/a64_clang.s" -o "$TMP/a64_clang.o" 2>/dev/null
objcopy -O binary -j .text "$TMP/a64_clang.o" "$TMP/a64_clang.bin" 2>/dev/null || \
    llvm-objcopy -O binary -j .text "$TMP/a64_clang.o" "$TMP/a64_clang.bin"

if cmp -s "$TMP/a64_our.bin" "$TMP/a64_clang.bin"; then
    echo "PASS: AArch64 44-instruction program matches clang --target=aarch64 BYTE-FOR-BYTE!"
else
    echo "FAIL: AArch64 mismatch against clang!"
    echo "--- ours ---"
    llvm-objdump -d --triple=aarch64 "$TMP/a64_clang.o"
    echo "--- hex diff ---"
    xxd "$TMP/a64_our.bin" > "$TMP/h1"
    xxd "$TMP/a64_clang.bin" > "$TMP/h2"
    diff -u "$TMP/h1" "$TMP/h2" || true
    exit 1
fi

./sapphire disasm --target aarch64 --format asm "$TMP/a64_our.bin" -o "$TMP/a64_rt.asm"
./sapphire build --target aarch64 "$TMP/a64_rt.asm" -o "$TMP/a64_rt.bin"
cmp "$TMP/a64_our.bin" "$TMP/a64_rt.bin"
echo "PASS: AArch64 CLI assemble -> disasm -> re-assemble byte-identical!"

echo "=== Multi-module / Include / Error-case CLI checks ==="
cat > "$TMP/mod_a.asm" <<'EOF'
fa:
    call mod_b.fb
    ret
EOF
cat > "$TMP/mod_b.asm" <<'EOF'
fb:
    call mod_a.fa
    ret
EOF
cat > "$TMP/mutual.asm" <<'EOF'
bits 64
main:
    call mod_a.fa
.after:
    include "mod_a.asm"
    include "mod_b.asm"
    jmp .after
EOF
./sapphire build --target x86 "$TMP/mutual.asm" -o "$TMP/mutual.bin"
echo "PASS: Mutual module references and caller scope preservation after include!"

cat > "$TMP/dup.asm" <<'EOF'
include "mod_a.asm"
include "mod_a.asm"
EOF
if ./sapphire build --target x86 "$TMP/dup.asm" -o "$TMP/dup.bin" 2>"$TMP/dup.err"; then
    echo "FAIL: duplicate include should have failed"
    exit 1
fi
grep -qi "duplicate" "$TMP/dup.err"
echo "PASS: Duplicate include rejected with diagnostic!"

cat > "$TMP/cyc1.asm" <<'EOF'
include "cyc2.asm"
EOF
cat > "$TMP/cyc2.asm" <<'EOF'
include "cyc1.asm"
EOF
if ./sapphire build --target x86 "$TMP/cyc1.asm" -o "$TMP/cyc.bin" 2>"$TMP/cyc.err"; then
    echo "FAIL: include cycle should have failed"
    exit 1
fi
grep -qi "cycle" "$TMP/cyc.err"
echo "PASS: Include cycle rejected with diagnostic!"

echo "=== Assembly Guidance CLI checks (sapphire advise) ==="
cat > "$TMP/adv_x64.asm" <<'EOF'
bits 64
entry:
	mov rax, 1
	mov rax, -1
	do native
		let n @ rcx
		repeat
			sub rcx, 1
		until n == 0
	end
	cmp rax, rdx
	ret
EOF
cp "$TMP/adv_x64.asm" "$TMP/adv_x64_orig.asm"
./sapphire build --target x86 "$TMP/adv_x64.asm" -o "$TMP/adv_before.bin"
./sapphire advise --target x86 "$TMP/adv_x64.asm" > "$TMP/adv_out1.txt"
./sapphire advise --target x86 "$TMP/adv_x64.asm" --explain > "$TMP/adv_exp.txt"
./sapphire advise --no-lint --no-fmt --target x86 "$TMP/adv_x64.asm" --hide smaller-immediate --hide repeat-zero-test > "$TMP/adv_hidden.txt"
./sapphire build --target x86 "$TMP/adv_x64.asm" -o "$TMP/adv_after.bin"

cmp "$TMP/adv_x64.asm" "$TMP/adv_x64_orig.asm"
cmp "$TMP/adv_before.bin" "$TMP/adv_after.bin"
grep -q "\[smaller-immediate\]" "$TMP/adv_out1.txt"
grep -q "\[repeat-zero-test\]" "$TMP/adv_out1.txt"
grep -q "cost scope:" "$TMP/adv_exp.txt"
test ! -s "$TMP/adv_hidden.txt"

# Invalid assembly gets stderr diagnostic and nonzero exit
printf 'not_a_real_insn ???\n' > "$TMP/adv_bad.asm"
if ./sapphire advise --target x86 "$TMP/adv_bad.asm" > "$TMP/adv_bad.out" 2> "$TMP/adv_bad.err"; then
    echo "FAIL: sapphire advise should fail on invalid assembly"
    exit 1
fi
test ! -s "$TMP/adv_bad.out"
test -s "$TMP/adv_bad.err"

# AArch64 --intent vs default + clean exit on src/sapphire.asm!
cat > "$TMP/adv_a64.asm" <<'EOF'
bits 64
scan:
	do native
		let n @ x1
		repeat
			sub x1, x1, #1
		until flags.z
	end
	ret
EOF
./sapphire advise --no-lint --no-fmt --target aarch64 "$TMP/adv_a64.asm" > "$TMP/adv_a64_def.txt"
./sapphire advise --target aarch64 "$TMP/adv_a64.asm" --intent > "$TMP/adv_a64_int.txt"
test ! -s "$TMP/adv_a64_def.txt"
grep -q "\[flag-source\]" "$TMP/adv_a64_int.txt"
grep -q "until n == 0" "$TMP/adv_a64_int.txt"

# Run sapphire advise on our entire self-hosted src/sapphire.asm!
./sapphire advise --target aapcs64 src/sapphire.asm > "$TMP/adv_sh.txt"
echo "PASS: sapphire advise CLI (default, --intent, --explain, --hide, error handling, selfhost scan)!"
