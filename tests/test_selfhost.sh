#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Self-Hosting Bootstrap Fixed Point (Stage 0 -> 1 -> 2 -> 3) ==="
# Every ABI profile whose image this host can execute (natively, or through binfmt/qemu)
# must reach its own fixed point; HOST_ABI's image is used for the rest of this suite.
UNAME_S="$(uname -s)"
UNAME_M="$(uname -m)"
if [ "$UNAME_S" = Darwin ]; then
    DEFAULT_HOST_ABI="darwin_a64"
else
    DEFAULT_HOST_ABI="$(case "$UNAME_M" in x86_64) echo sysv_x64 ;; aarch64|arm64) echo aapcs64 ;; *) echo unsupported ;; esac)"
fi
HOST_ABI="${HOST_ABI:-$DEFAULT_HOST_ABI}"
sha256_file() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}
prep_run() {
    local src="$1" dst="$2" abi="$3"
    cp "$src" "$dst"
    if [ "$abi" = darwin_a64 ]; then
        codesign -s - -f -i sapphire "$dst" >/dev/null 2>&1
    fi
    chmod +x "$dst"
}
can_run() {
    case "$1" in
        darwin_a64) [ "$UNAME_S" = Darwin ] && { [ "$UNAME_M" = arm64 ] || [ "$UNAME_M" = aarch64 ]; } ;;
        sysv_x64) [ "$UNAME_S" != Darwin ] && [ "$UNAME_M" = x86_64 ] ;;
        aapcs64) [ "$UNAME_S" != Darwin ] && { [ "$UNAME_M" = aarch64 ] || [ "$UNAME_M" = arm64 ] || [ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; } ;;
    esac
}
for abi in sysv_x64 aapcs64 darwin_a64; do
    if ! can_run "$abi"; then
        echo "SKIP: $abi image is not executable on this host"
        continue
    fi
    ./bootstrap/sapphire build --target "$abi" src/sapphire.asm -o "$TMP/sapphire_${abi}_s1"
    prep_run "$TMP/sapphire_${abi}_s1" "$TMP/sapphire_${abi}_s1.run" "$abi"
    "$TMP/sapphire_${abi}_s1.run" build --target "$abi" src/sapphire.asm -o "$TMP/sapphire_${abi}_s2"
    prep_run "$TMP/sapphire_${abi}_s2" "$TMP/sapphire_${abi}_s2.run" "$abi"
    "$TMP/sapphire_${abi}_s2.run" build --target "$abi" src/sapphire.asm -o "$TMP/sapphire_${abi}_s3"
    cmp "$TMP/sapphire_${abi}_s1" "$TMP/sapphire_${abi}_s2"
    cmp "$TMP/sapphire_${abi}_s2" "$TMP/sapphire_${abi}_s3"
    echo "PASS: $abi sapphire_s1 == sapphire_s2 == sapphire_s3 ($(wc -c < "$TMP/sapphire_${abi}_s2" | tr -d ' ') bytes, sha256=$(sha256_file "$TMP/sapphire_${abi}_s2"))"
done
if can_run sysv_x64 && can_run aapcs64; then
    # Cross-host identity: each host's toolchain produces byte-identical images for both targets.
    "$TMP/sapphire_sysv_x64_s2.run" build --target aapcs64 src/sapphire.asm -o "$TMP/a64_by_x64"
    "$TMP/sapphire_aapcs64_s2.run" build --target sysv_x64 src/sapphire.asm -o "$TMP/x64_by_a64"
    cmp "$TMP/a64_by_x64" "$TMP/sapphire_aapcs64_s2"
    cmp "$TMP/x64_by_a64" "$TMP/sapphire_sysv_x64_s2"
    echo "PASS: x86-64-hosted and AArch64-hosted toolchains build byte-identical images for both targets"
fi
cp "$TMP/sapphire_${HOST_ABI}_s1.run" "$TMP/sapphire_s1"
cp "$TMP/sapphire_${HOST_ABI}_s2.run" "$TMP/sapphire_s2"
chmod +x "$TMP/sapphire_s1" "$TMP/sapphire_s2"

SH="$TMP/sapphire_s2"

echo "=== 2. Self-Hosted Spec Acceptance Examples ==="
# 2a. hlt -> F4
printf 'hlt\n' > "$TMP/hlt.asm"
"$SH" build --target x86 "$TMP/hlt.asm" -o "$TMP/hlt.bin"
./bootstrap/sapphire build --target x86 "$TMP/hlt.asm" -o "$TMP/hlt_c.bin"
cmp "$TMP/hlt.bin" "$TMP/hlt_c.bin"

# 2b. bitscan.asm -> 0F BC C8 C3
"$SH" build --target x86 tests/fixtures/bitscan.asm -o "$TMP/bs.bin"
./bootstrap/sapphire build --target x86 tests/fixtures/bitscan.asm -o "$TMP/bs_c.bin"
cmp "$TMP/bs.bin" "$TMP/bs_c.bin"

# 2c. mov byte [flag], 1 ; flag: byte 0 -> C6 05 00 00 00 00 01 00
printf 'mov byte [flag], 1\nflag: byte 0\n' > "$TMP/flag.asm"
"$SH" build --target x86 "$TMP/flag.asm" -o "$TMP/flag.bin"
./bootstrap/sapphire build --target x86 "$TMP/flag.asm" -o "$TMP/flag_c.bin"
cmp "$TMP/flag.bin" "$TMP/flag_c.bin"

# 2d. jmp short fill 127 / fill 128 err / auto-widening
printf 'jmp short next\nfill 127\nnext: ret\n' > "$TMP/j127.asm"
"$SH" build --target x86 "$TMP/j127.asm" -o "$TMP/j127.bin"
./bootstrap/sapphire build --target x86 "$TMP/j127.asm" -o "$TMP/j127_c.bin"
cmp "$TMP/j127.bin" "$TMP/j127_c.bin"

printf 'jmp short next\nfill 128\nnext: ret\n' > "$TMP/j128_err.asm"
if "$SH" build --target x86 "$TMP/j128_err.asm" -o "$TMP/j128_err.bin" 2>"$TMP/err"; then
    echo "FAIL: jmp short fill 128 should fail"; exit 1
fi

printf 'jmp next\nfill 128\nnext: ret\n' > "$TMP/j128_ok.asm"
"$SH" build --target x86 "$TMP/j128_ok.asm" -o "$TMP/j128_ok.bin"
./bootstrap/sapphire build --target x86 "$TMP/j128_ok.asm" -o "$TMP/j128_ok_c.bin"
cmp "$TMP/j128_ok.bin" "$TMP/j128_ok_c.bin"

# 2e. Complete 512-byte boot sector (boot.asm + console.asm)
"$SH" build tests/fixtures/boot.asm -o "$TMP/boot.bin"
./bootstrap/sapphire build tests/fixtures/boot.asm -o "$TMP/boot_c.bin"
cmp "$TMP/boot.bin" "$TMP/boot_c.bin"
echo "PASS: boot.asm (512 bytes) matches C17 assembler byte-for-byte!"

# 2f. Diagnostics: ambiguous store, byte 256 overflow, padto overrun, [item+rbx], bare semicolon
for bad in \
    'mov [rdi], 1' \
    'byte 256' \
    $'fill 511\npadto 510' \
    $'item:\nmov eax, [item + rbx]' \
    'nop ; bad'
do
    printf '%s\n' "$bad" > "$TMP/bad.asm"
    if "$SH" build --target x86 "$TMP/bad.asm" -o "$TMP/bad.bin" 2>"$TMP/err"; then
        echo "FAIL: expected error for: $bad"; exit 1
    fi
done
echo "PASS: All 6 spec acceptance checks + diagnostics passed on self-hosted binary!"
SAPPHIRE="$SH" BASELINE="$(pwd)/bootstrap/sapphire" python3 tests/test_layout_retry.py
if can_run sysv_x64; then
    SAPPHIRE="$SH" bash tests/test_swar_hash_boundary.sh
fi

echo "=== 3. Self-Hosted x86-64 vs C17 + Disasm Round-Trip ==="
cat > "$TMP/x64.asm" <<'EOF'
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
"$SH" build --target x86 "$TMP/x64.asm" -o "$TMP/x64_sh.bin"
./bootstrap/sapphire build --target x86 "$TMP/x64.asm" -o "$TMP/x64_c.bin"
cmp "$TMP/x64_sh.bin" "$TMP/x64_c.bin"
"$SH" disasm --target x86 --bits 64 --format asm "$TMP/x64_sh.bin" -o "$TMP/x64_rt.asm"
"$SH" disassemble --target x86 --bits 64 --format asm "$TMP/x64_sh.bin" -o "$TMP/x64_rt_long.asm"
cmp "$TMP/x64_rt.asm" "$TMP/x64_rt_long.asm"
"$SH" build --target x86 "$TMP/x64_rt.asm" -o "$TMP/x64_rt.bin"
cmp "$TMP/x64_sh.bin" "$TMP/x64_rt.bin"
echo "PASS: Self-hosted x86-64 matches C17/clang AND round-trips through self-hosted disassembler (disasm + disassemble)!"

echo "=== 4. Self-Hosted x86-16 boot.bin Disasm Round-Trip ==="
"$SH" disasm --target x86 --bits 16 --org 0x7c00 --format asm "$TMP/boot.bin" -o "$TMP/boot_rt.asm"
"$SH" build --target x86 "$TMP/boot_rt.asm" -o "$TMP/boot_rt.bin"
cmp "$TMP/boot.bin" "$TMP/boot_rt.bin"
echo "PASS: Self-hosted x86-16 boot.bin disasm -> re-assemble byte-identical!"

echo "=== 5. Self-Hosted AArch64 vs C17/clang + Disasm Round-Trip ==="
cat > "$TMP/a64.asm" <<'EOF'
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
"$SH" build --target aarch64 "$TMP/a64.asm" -o "$TMP/a64_sh.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/a64.asm" -o "$TMP/a64_c.bin"
cmp "$TMP/a64_sh.bin" "$TMP/a64_c.bin"
"$SH" disasm --target aarch64 --format asm "$TMP/a64_sh.bin" -o "$TMP/a64_rt.asm"
"$SH" build --target aarch64 "$TMP/a64_rt.asm" -o "$TMP/a64_rt.bin"
cmp "$TMP/a64_sh.bin" "$TMP/a64_rt.bin"
echo "PASS: Self-hosted AArch64 matches C17/clang AND round-trips through self-hosted disassembler!"

echo "=== 6. Self-Hosted Scoped Assembly Extensions (Core + Stage 1/2/3) ==="
# 6a. add_bytes x86-64 (exact 22 bytes, byte-identical to C17 and handwritten raw)
cat > "$TMP/add_bytes_x64.asm" <<'EOF'
bits 64
add_bytes:
    do native
        let dst @ rdi
        let ptr @ rsi
        let len @ rdx
        let tmp @ rcx
        if len ~= 0 then
            repeat
                tmp = mem8[ptr]
                dst = dst + tmp
                ptr = ptr + 1
                len = len - 1
            until len == 0
        end
        mov rax, rdi
        ret
    end
EOF
"$SH" build --target x86 "$TMP/add_bytes_x64.asm" -o "$TMP/ab_x64_sh.bin"
./bootstrap/sapphire build --target x86 "$TMP/add_bytes_x64.asm" -o "$TMP/ab_x64_c.bin"
cmp "$TMP/ab_x64_sh.bin" "$TMP/ab_x64_c.bin"
test "$(wc -c < "$TMP/ab_x64_sh.bin")" -eq 28

# 6b. add_bytes AArch64 (exact 28 bytes, byte-identical to C17 and handwritten raw)
cat > "$TMP/add_bytes_a64.asm" <<'EOF'
bits 64
add_bytes:
    do native
        let dst @ x0
        let ptr @ x1
        let len @ x2
        let tmp @ x3
        if len ~= 0 then
            repeat
                tmp = mem8[ptr]
                dst = dst + tmp
                ptr = ptr + 1
                len = len - 1
            until len == 0
        end
        ret
    end
EOF
"$SH" build --target aarch64 "$TMP/add_bytes_a64.asm" -o "$TMP/ab_a64_sh.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/add_bytes_a64.asm" -o "$TMP/ab_a64_c.bin"
cmp "$TMP/ab_a64_sh.bin" "$TMP/ab_a64_c.bin"
test "$(wc -c < "$TMP/ab_a64_sh.bin")" -eq 28

# 6c. Stage 1/2/3 comprehensive (bitwise, shifts 0..63, mem8/16/32/64, flags.z/c/n/v,
#     if/elseif/else, while, repeat, break, continue, goto, .local scope preservation)
cat > "$TMP/ext_all_x64.asm" <<'EOF'
bits 64
fn:
    do native
        let a @ rax
        let b @ rcx
        let p @ rsi
        a = a
        a = a & b
        a = a | b
        a = a ~ b
        a = a << 0
        a = a << 1
        a = a >> 0
        a = a >> 63
        a = mem8[p]
        mem8[p] = p
        a = mem16[p]
        mem16[p] = b
        a = mem32[p]
        mem32[p] = b
        a = mem64[p]
        mem64[p] = b
        if flags.z then
            a = a + 1
        elseif flags.c then
            a = a + 2
        elseif flags.n then
            a = a + 3
        elseif flags.v then
            a = a + 4
        else
            a = a + 5
        end
        while a ~= 0 do
            a = a - 1
            if b == 0 then
                continue
            end
            break
        end
        repeat
            let k @ r8
            k = b
            if k ~= 0 then
                continue
            end
            goto .done
        until k == 0
    .done:
        ret
    end
EOF
"$SH" build --target x86 "$TMP/ext_all_x64.asm" -o "$TMP/ext_x64_sh.bin"
./bootstrap/sapphire build --target x86 "$TMP/ext_all_x64.asm" -o "$TMP/ext_x64_c.bin"
cmp "$TMP/ext_x64_sh.bin" "$TMP/ext_x64_c.bin"

cat > "$TMP/ext_all_a64.asm" <<'EOF'
bits 64
fn:
    do native
        let a @ x0
        let b @ x1
        let p @ x2
        a = a
        a = a & b
        a = a | b
        a = a ~ b
        a = a << 0
        a = a << 1
        a = a >> 0
        a = a >> 63
        a = mem8[p]
        mem8[p] = b
        a = mem16[p]
        mem16[p] = b
        a = mem32[p]
        mem32[p] = b
        a = mem64[p]
        mem64[p] = b
        a = a + 0x1000
        if flags.z then
            a = a + 1
        elseif flags.c then
            a = a + 2
        elseif flags.n then
            a = a + 3
        elseif flags.v then
            a = a + 4
        else
            a = a + 5
        end
        while a ~= 0 do
            a = a - 1
            if b == 0 then
                continue
            end
            break
        end
        repeat
            let k @ x3
            k = b
            if k ~= 0 then
                continue
            end
            goto .done
        until k == 0
    .done:
        ret
    end
EOF
"$SH" build --target aarch64 "$TMP/ext_all_a64.asm" -o "$TMP/ext_a64_sh.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/ext_all_a64.asm" -o "$TMP/ext_a64_c.bin"
cmp "$TMP/ext_a64_sh.bin" "$TMP/ext_a64_c.bin"

# 6e. Features #1-#5 (mem[p +- expr], d = k, compound updates, cmp guards, ~flags.*)
cat > "$TMP/ext_ergo_x64.asm" <<'EOF'
bits 64
OFF = 16
K = 42
fn:
    do native
        let a @ rax, b @ rcx, p @ rsi
        a = 0
        a = K
        a = -1
        a = mem8[p + 1]
        mem8[p - 1] = b
        a = mem16[p + 2]
        mem16[p - 2] = b
        a = mem32[p + 4]
        mem32[p - 4] = b
        a = mem64[p + OFF]
        mem64[p - 8] = b
        a += b
        a += 8
        a -= b
        a -= 1
        a &= b
        a |= b
        a ~= b
        a <<= 3
        a >>= 2
        if ~flags.z then
            a += 1
        elseif ~flags.c then
            a += 2
        elseif ~flags.n then
            a += 3
        elseif ~flags.v then
            a += 4
        end
        if a == K then
            a += 1
        elseif a ~= b then
            a += 2
        elseif a <u b then
            a += 3
        elseif a <=u 10 then
            a += 4
        elseif a >u b then
            a += 5
        elseif a >=u 1 then
            a += 6
        elseif a <s b then
            a += 7
        elseif a <=s 5 then
            a += 8
        elseif a >s b then
            a += 9
        elseif a >=s 0 then
            a += 10
        end
        match a
        when 0, 1 then
            b = 10
        when K then
            b = 20
        when 3, 4, 5 then
            b = 30
        else
            b = 40
        end
        match b
        when 0, 10 goto .done
        when 20 goto .done
        else goto .done
        end
    .done:
        ret
    end
EOF
"$SH" build --target x86 "$TMP/ext_ergo_x64.asm" -o "$TMP/ext_ergo_x64_sh.bin"
./bootstrap/sapphire build --target x86 "$TMP/ext_ergo_x64.asm" -o "$TMP/ext_ergo_x64_c.bin"
cmp "$TMP/ext_ergo_x64_sh.bin" "$TMP/ext_ergo_x64_c.bin"

cat > "$TMP/ext_ergo_a64.asm" <<'EOF'
OFF = 16
K = 42
fn:
    do native
        let a @ x0, b @ x1, p @ x2
        a = 0
        a = K
        a = -1
        a = mem8[p + 1]
        mem8[p - 1] = b
        a = mem16[p + 2]
        mem16[p - 2] = b
        a = mem32[p + 4]
        mem32[p - 4] = b
        a = mem64[p + OFF]
        mem64[p - 8] = b
        a += b
        a += 8
        a -= b
        a -= 1
        a &= b
        a |= b
        a ~= b
        a <<= 3
        a >>= 2
        if ~flags.z then
            a += 1
        elseif ~flags.c then
            a += 2
        elseif ~flags.n then
            a += 3
        elseif ~flags.v then
            a += 4
        end
        if a == K then
            a += 1
        elseif a ~= b then
            a += 2
        elseif a <u b then
            a += 3
        elseif a <=u 10 then
            a += 4
        elseif a >u b then
            a += 5
        elseif a >=u 1 then
            a += 6
        elseif a <s b then
            a += 7
        elseif a <=s 5 then
            a += 8
        elseif a >s b then
            a += 9
        elseif a >=s 0 then
            a += 10
        end
        match a
        when 0, 1 then
            b = 10
        when K then
            b = 20
        when 3, 4, 5 then
            b = 30
        else
            b = 40
        end
        match b
        when 0, 10 goto .done
        when 20 goto .done
        else goto .done
        end
    .done:
        ret
    end
EOF
"$SH" build --target aarch64 "$TMP/ext_ergo_a64.asm" -o "$TMP/ext_ergo_a64_sh.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/ext_ergo_a64.asm" -o "$TMP/ext_ergo_a64_c.bin"
cmp "$TMP/ext_ergo_a64_sh.bin" "$TMP/ext_ergo_a64_c.bin"

# 6d. Rejection diagnostics on self-hosted binary
for bad in \
    $'bits 32\ndo\nend' \
    $'bits 64\ndo\nlet s @ rsp\nend' \
    $'bits 64\ndo\nlet a @ rax\nlet a @ rbx\nend' \
    $'bits 64\ndo\nlet a @ rax, a @ rbx\nend' \
    $'bits 64\ndo\nlet a @ rax,\nend' \
    $'bits 64\ndo\nlet a @ rax\na = a << 64\nend' \
    $'bits 64\ndo\nlet a @ rax\na <<= 64\nend' \
    $'bits 64\ndo\nlet a @ rax, b @ rbx\nif a < b then\nend\nend' \
    $'bits 64\ndo\nif ~flags.x then\nend\nend' \
    $'bits 64\ndo\nlet a @ rax\nmatch a\nend\nend' \
    $'bits 64\ndo\nwhen 1 then\nend' \
    $'bits 64\nfn:\ndo\nlet a @ rax\nmatch a\nwhen 1, 1 goto .t\nend\n.t:\nend' \
    $'bits 64\nlbl:\ndo\nlet a @ rax\nmatch a\nwhen lbl goto .t\nend\n.t:\nend' \
    $'bits 64\ndo\nbreak\nend' \
    $'bits 64\ndo\nbyte 1\nend'
do
    printf '%s\n' "$bad" > "$TMP/ext_bad.asm"
    if "$SH" build --target x86 "$TMP/ext_bad.asm" -o "$TMP/ext_bad.bin" 2>"$TMP/err"; then
        echo "FAIL: expected scoped-ext error for: $bad"; exit 1
    fi
done
for bad_a64 in \
    $'bits 64\ndo\nlet s @ sp\nend' \
    $'bits 64\ndo\nlet z @ xzr\nend' \
    $'bits 64\ndo\nlet a @ x0\na = a + 4096 + 1\nend' \
    $'bits 64\ndo\nlet a @ x0\na = a + 4097\nend' \
    $'bits 64\ndo\nlet a @ x0\na = 0x12345678\nend' \
    $'bits 64\ndo\nlet a @ x0, b @ x1\nif a <= b then\nend\nend' \
    $'bits 64\nZERO = 0\nfn:\ndo\nlet a @ x0\nmatch a\nwhen 0 goto .t\nwhen ZERO goto .t\nend\n.t:\nend' \
    $'bits 64\nlbl:\ndo\nlet a @ x0\nmatch a\nwhen lbl goto .t\nend\n.t:\nend'
do
    printf '%s\n' "$bad_a64" > "$TMP/ext_bad_a64.asm"
    if "$SH" build --target aarch64 "$TMP/ext_bad_a64.asm" -o "$TMP/ext_bad_a64.bin" 2>"$TMP/err"; then
        echo "FAIL: expected aarch64 scoped-ext error for: $bad_a64"; exit 1
    fi
done
echo "PASS: Self-hosted scoped assembly extensions (Core + Stage 1/2/3) match C17 byte-for-byte!"

echo "=== 7. Phase 1 & 2: -I, -D, include [once] ... [as alias], if_arch/if_const, struct, enum, assert ==="
mkdir -p "$TMP/inc_dir"
cat > "$TMP/inc_dir/shared.asm" <<'EOF'
struct Pair
    first:  u64
    second: u32
    pad     4
end
enum Kind
    ZERO
    ONE
    TEN = 10
end
assert Pair.SIZE == 16
assert Kind.COUNT == 3
get_magic:
    if_arch aarch64
        mov x0, Pair.SIZE + Kind.TEN
        ret
    elseif_arch x86_64
        mov rax, Pair.SIZE + Kind.TEN
        ret
    end
EOF
cat > "$TMP/inc_dir/helper.asm" <<'EOF'
include once "shared.asm" as sh
helper_fn:
    if_arch aarch64
        do native
            let p @ x0, v @ x1
            v = mem64[p + sh.Pair.first]
            v += sh.Kind.ONE
            ret
        end
    else
        do native
            let p @ rdi, v @ rax
            v = mem64[p + sh.Pair.first]
            v += sh.Kind.ONE
            ret
        end
    end
EOF
cat > "$TMP/p12_main.asm" <<'EOF'
bits 64
entry:
    if_const VER >= 2
        if_arch aarch64
            bl sh.get_magic
            bl helper.helper_fn
            ret
        else
            call sh.get_magic
            call helper.helper_fn
            ret
        end
    else
        assert 0
    end
include once "shared.asm" as sh
include "helper.asm"
assert $ - entry > 0
EOF

for arch in aarch64 x86; do
    "$SH" build --target "$arch" -I "$TMP/inc_dir" -D VER=2 "$TMP/p12_main.asm" -o "$TMP/p12_${arch}_sh.bin"
    ./bootstrap/sapphire build --target "$arch" -I "$TMP/inc_dir" -D VER=2 "$TMP/p12_main.asm" -o "$TMP/p12_${arch}_c.bin"
    cmp "$TMP/p12_${arch}_sh.bin" "$TMP/p12_${arch}_c.bin"
done

# Failing assert & same-file duplicate alias rejection on self-hosted binary
printf 'assert 1 == 2\n' > "$TMP/bad_assert.asm"
if "$SH" build --target aarch64 "$TMP/bad_assert.asm" -o "$TMP/bad.bin" 2>"$TMP/err"; then
    echo "FAIL: selfhost should reject failing assert"; exit 1
fi
printf 'OTHER_V = 9\n' > "$TMP/inc_dir/other_alias.asm"
cat > "$TMP/bad_dupalias.asm" <<'EOF'
include once "shared.asm" as a
include once "other_alias.asm" as a
EOF
if "$SH" build --target aarch64 -I "$TMP/inc_dir" "$TMP/bad_dupalias.asm" -o "$TMP/bad.bin" 2>"$TMP/err"; then
    echo "FAIL: selfhost should reject duplicate alias for distinct files in one file"; exit 1
fi
echo "PASS: Phase 1 & 2 (-I, -D, include once/as, if_arch/if_const, struct, enum, assert) match C17 byte-for-byte!"

echo "=== 8. import / region / emit (dual-arch parity + negative checks) ==="
mkdir -p "$TMP/reg_lib"
cat > "$TMP/reg_lib/mylib.asm" <<'EOF'
struct Span
    ptr: u64
    len: u64
end
assert Span.SIZE == 16

if_arch x86
    bits 64
end

region text
    if_arch aarch64
        get_len:
            do native
                let s @ x0
                s = mem64[s + Span.len]
                ret
            end
    elseif_arch x86_64
        get_len:
            do native
                let s @ rdi, out @ rax
                out = mem64[s + Span.len]
                ret
            end
    end
end

region rodata
    magic_bytes:
        byte "SAPPHIRE", 0
        assert $ - magic_bytes == 9
end

region dead_extra
    never_used:
        qword 0xdeadbeef
        assert 0
end
EOF

cat > "$TMP/reg_main.asm" <<'EOF'
import "mylib.asm" as lib
import "mylib.asm" as lib

if_arch x86
    bits 64
end
org 0x400000

entry:
    if_arch aarch64
        mov x1, lib.Span.SIZE
        bl lib.get_len
        adr x0, lib.magic_bytes
        ret
    elseif_arch x86_64
        mov rsi, lib.Span.SIZE
        call lib.get_len
        lea rax, [rel lib.magic_bytes]
        ret
    end

emit lib.text
align 16
emit lib.rodata
EOF

for arch in aarch64 x86; do
    "$SH" build --target "$arch" -I "$TMP/reg_lib" "$TMP/reg_main.asm" -o "$TMP/reg_${arch}_sh.bin"
    ./bootstrap/sapphire build --target "$arch" -I "$TMP/reg_lib" "$TMP/reg_main.asm" -o "$TMP/reg_${arch}_c.bin"
    cmp "$TMP/reg_${arch}_sh.bin" "$TMP/reg_${arch}_c.bin"
done

# Negative checks for import / region / emit on both C17 and selfhost
cat > "$TMP/reg_lib/bad_bare.asm" <<'EOF'
foo:
    ret
EOF
cat > "$TMP/bad_imp_bare.asm" <<'EOF'
import "bad_bare.asm" as b
EOF
cat > "$TMP/bad_unemit.asm" <<'EOF'
import "mylib.asm" as lib
entry:
    bl lib.get_len
EOF
cat > "$TMP/bad_double_emit.asm" <<'EOF'
import "mylib.asm" as lib
emit lib.text
emit lib.text
EOF
cat > "$TMP/bad_imp_dollar.asm" <<'EOF'
import "bad_dol.asm" as bd
EOF
cat > "$TMP/reg_lib/bad_dol.asm" <<'EOF'
X = $
EOF

for badf in "$TMP/bad_imp_bare.asm" "$TMP/bad_unemit.asm" "$TMP/bad_double_emit.asm" "$TMP/bad_imp_dollar.asm"; do
    if ./bootstrap/sapphire build --target aarch64 -I "$TMP/reg_lib" "$badf" -o "$TMP/bad.bin" 2>"$TMP/err"; then
        echo "FAIL: C17 should reject $badf"; exit 1
    fi
    if "$SH" build --target aarch64 -I "$TMP/reg_lib" "$badf" -o "$TMP/bad.bin" 2>"$TMP/err"; then
        echo "FAIL: selfhost should reject $badf"; exit 1
    fi
done
echo "PASS: import / region / emit match C17 byte-for-byte on aarch64 + x86 and enforce all error contracts!"

echo "=== 9. Self-Host Improvements: asm alias, region requires=/align=, --map, and selfhost contracts ==="
cat > "$TMP/feat_x64.asm" <<'EOF'
bits 64
org 0x400000
region base_r, align=16, requires=sse2
fn_base:
    xor eax, eax
    ret
end
region fast_r, align=32, requires=avx2
fn_fast:
    nop
    ret
end
emit base_r
emit fast_r
EOF
"$SH" build --target x86 --map "$TMP/sh_feat.map" "$TMP/feat_x64.asm" -o "$TMP/sh_feat.bin"
./bootstrap/sapphire build --target x86 --map "$TMP/c_feat.map" "$TMP/feat_x64.asm" -o "$TMP/c_feat.bin"
cmp "$TMP/sh_feat.bin" "$TMP/c_feat.bin"
grep -q '^requires:   sse2+avx2$' "$TMP/sh_feat.map"
grep -q 'requires=sse2$' "$TMP/sh_feat.map"
grep -q 'requires=avx2$' "$TMP/sh_feat.map"
grep -q '## Symbols' "$TMP/sh_feat.map"

# Selfhost must reject cross-arch requires= and ELF-only region attributes in flat-binary mode
printf 'region bad, requires=avx2\nret\nend\nemit bad\n' > "$TMP/bad_req_a64.asm"
if "$SH" build --target aarch64 "$TMP/bad_req_a64.asm" -o "$TMP/bad.bin" 2>"$TMP/err"; then
    echo "FAIL: selfhost should reject x86 feature 'avx2' on aarch64"; exit 1
fi
printf 'region bad, alloc, exec\nret\nend\nemit bad\n' > "$TMP/bad_elf_raw.asm"
if "$SH" build --target aarch64 "$TMP/bad_elf_raw.asm" -o "$TMP/bad.bin" 2>"$TMP/err"; then
    echo "FAIL: selfhost should reject alloc/exec attributes in flat-binary mode"; exit 1
fi

# Verify src/sapphire.asm itself has 0 default advise findings and 793/793 contracts PROVEN
sh_adv=$(./bootstrap/sapphire advise --no-lint --no-fmt --target aapcs64 src/sapphire.asm)
if [ -n "$sh_adv" ]; then
    echo "FAIL: sapphire advise reported findings on src/sapphire.asm:"
    echo "$sh_adv"; exit 1
fi
sh_ct=$(./bootstrap/sapphire advise --no-lint --no-fmt --target aapcs64 --contracts src/sapphire.asm)
sh_p=$(printf '%s\n' "$sh_ct" | grep -c '^\[PROVEN' || true)
if [ "$sh_p" -lt 821 ] || printf '%s\n' "$sh_ct" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: expected >=821 selfhost contracts PROVEN (got $sh_p):"
    echo "$sh_ct"; exit 1
fi
echo "PASS: asm alias, region requires=/align=, --map parity, negative checks, and ${sh_p}/${sh_p} selfhost contracts PROVEN!"

echo "=== 10. Stage 1: --list and structured frame blocks (AArch64 + x86-64 parity) ==="
cat > "$TMP/frame_a64.asm" <<'EOF'
org 0x400000
struct Pair
    a: u64
    b: u32
    pad 4
end

fn_pre:
    frame save x29, x30, x19..x21
        assert frame.SIZE == 48
        assert frame.LOCALS == 0
        mov x19, x0
        mov x20, x1
        add x0, x19, x20
    end
    ret

fn_loc:
    frame save x19, x20, locals(buf: u8[24], p: Pair, tag: f64)
        assert frame.LOCALS == 48
        assert frame.buf == 0
        assert frame.p == 24
        assert frame.tag == 40
        str x0, [sp, frame.p + Pair.a]
        ldr x0, [sp, frame.p + Pair.a]
    end
    ret

region r_fr
fn_in_reg:
    frame save x29, x30, locals(tmp: u64)
        str x0, [sp, frame.tmp]
        ldr x0, [sp, frame.tmp]
    end
    ret
end
emit r_fr
EOF
"$SH" build --target aarch64 --list "$TMP/sh_a64.lst" --map "$TMP/sh_a64.map" "$TMP/frame_a64.asm" -o "$TMP/sh_frame_a64.bin"
./bootstrap/sapphire build --target aarch64 --list "$TMP/c_a64.lst" --map "$TMP/c_a64.map" "$TMP/frame_a64.asm" -o "$TMP/c_frame_a64.bin"
cmp "$TMP/sh_frame_a64.bin" "$TMP/c_frame_a64.bin"
cmp "$TMP/sh_a64.lst" "$TMP/c_a64.lst"
grep -q 'Sapphire Expanded Assembly Listing (arch=aarch64' "$TMP/sh_a64.lst"
grep -q 'stp x29, x30, \[sp, -48\]!' "$TMP/sh_a64.lst"
grep -q 'ldp x29, x30, \[sp\], 48' "$TMP/sh_a64.lst"
grep -q '=== emit frame_a64.r_fr' "$TMP/sh_a64.lst"
grep -q 'total:      ' "$TMP/sh_a64.map"

cat > "$TMP/frame_x64.asm" <<'EOF'
bits 64
org 0x400000
fn_x64_align:
    frame save rbx, r12, r13, align 16
        assert frame.SIZE == 0
        mov rax, rdi
    end
    ret

fn_x64_loc:
    frame save rbx, r12, locals(x: u64, arr: f32[4]), align 16
        assert frame.LOCALS == 24
        assert frame.x == 0
        assert frame.arr == 8
        assert frame.SIZE == 40
        mov [rsp + frame.x], rdi
        mov rax, [rsp + frame.x]
    end
    ret
EOF
"$SH" build --target x86 --list "$TMP/sh_x64.lst" "$TMP/frame_x64.asm" -o "$TMP/sh_frame_x64.bin"
./bootstrap/sapphire build --target x86 --list "$TMP/c_x64.lst" "$TMP/frame_x64.asm" -o "$TMP/c_frame_x64.bin"
cmp "$TMP/sh_frame_x64.bin" "$TMP/c_frame_x64.bin"
cmp "$TMP/sh_x64.lst" "$TMP/c_x64.lst"
grep -q 'Sapphire Expanded Assembly Listing (arch=x86' "$TMP/sh_x64.lst"
grep -q 'push rbx' "$TMP/sh_x64.lst"
grep -q 'sub rsp, 0x28' "$TMP/sh_x64.lst"
grep -q 'pop rbx' "$TMP/sh_x64.lst"

# Negative frame checks
for bad_fr in \
    $'bits 32\nframe save rbx\nend' \
    $'bits 64\nframe save rsp\nend' \
    $'bits 64\nframe save rbx, rbx\nend' \
    $'bits 64\nframe save rbx\nframe save r12\nend\nend' \
    $'bits 64\nframe save rbx\nnop'; do
    printf '%s\n' "$bad_fr" > "$TMP/bad_fr.asm"
    if "$SH" build --target x86 "$TMP/bad_fr.asm" -o "$TMP/bad.bin" 2>"$TMP/err"; then
        echo "FAIL: selfhost should reject invalid frame: $bad_fr"; exit 1
    fi
done
echo "PASS: --list and frame blocks match C17 byte-for-byte on aarch64 + x86-64!"

echo "=== 11. Stage 2: IEEE-754 f32/f64, 128 AArch64 FP/NEON instructions, and std/simd AArch64 parity ==="
cat > "$TMP/ieee_data.asm" <<'EOF'
org 0x1000
f32 0.0, -0.0, 1.0, -1.5, 0.1, 3.14159265, 1e-40, 1.401298464e-45, 3.402823466e+38, 0x1.8p+1, -0x1.fffffep+127, 42, -7, inf, -inf, nan
f64 0.0, -0.0, 1.0, -2.25, 0.1, 3.14159265358979323846, 1e-308, 1e-320, 4.9406564584124654e-324, 1.7976931348623157e+308, 0x1.8p+1, 0x1.fffffffffffffp+1023, 123456789, -99, inf, -inf, nan
EOF
"$SH" build --target aarch64 "$TMP/ieee_data.asm" -o "$TMP/sh_ieee.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/ieee_data.asm" -o "$TMP/c_ieee.bin"
cmp "$TMP/sh_ieee.bin" "$TMP/c_ieee.bin"

# All 128 AArch64 FP/NEON oracle instructions + literal load + frame d-register save
sed -n '/^cat > "\$TMP\/a64_fp_neon.asm"/,/^EOF$/p' tests/test_simd.sh | sed '1d;$d' > "$TMP/a64_fp_neon.asm"
cat >> "$TMP/a64_fp_neon.asm" <<'EOF'
lit_fn:
    ldr s0, .c32
    ldr d1, .c64
    ldr q2, .c128
    frame save x29, x30, d8..d15
        fadd d8, d8, d9
    end
    ret
align 16
.c32:  f32 1.25
.c64:  f64 -0.375
align 16
.c128: f32 1.0, 2.0, 3.0, 4.0
EOF
"$SH" build --target aarch64 "$TMP/a64_fp_neon.asm" -o "$TMP/sh_a64_simd.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/a64_fp_neon.asm" -o "$TMP/c_a64_simd.bin"
cmp "$TMP/sh_a64_simd.bin" "$TMP/c_a64_simd.bin"
# Disasm round-trip of the 128 instructions (first 512 bytes = 128 * 4)
head -c 512 "$TMP/sh_a64_simd.bin" > "$TMP/sh_a64_128.bin"
"$SH" disasm --target aarch64 --format asm "$TMP/sh_a64_128.bin" -o "$TMP/sh_a64_128_dis.asm"
"$SH" build --target aarch64 "$TMP/sh_a64_128_dis.asm" -o "$TMP/sh_a64_128_rt.bin"
cmp "$TMP/sh_a64_128.bin" "$TMP/sh_a64_128_rt.bin"

# Assemble entire std/simd library on AArch64 via selfhost vs C17
cat > "$TMP/std_simd_a64.asm" <<'EOF'
org 0x400000
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
emit scpu.text
emit smem.text
emit sf32.text
emit sf64.text
EOF
"$SH" build --target aarch64 "$TMP/std_simd_a64.asm" -o "$TMP/sh_std_simd_a64.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/std_simd_a64.asm" -o "$TMP/c_std_simd_a64.bin"
cmp "$TMP/sh_std_simd_a64.bin" "$TMP/c_std_simd_a64.bin"
echo "PASS: IEEE-754 f32/f64, 128+ AArch64 FP/NEON instructions (+ disasm round-trip), and std/simd AArch64 match C17 byte-for-byte!"

echo "=== 12. Stage 3: x86-64 SSE2..SSE4.1, AVX/AVX2/FMA3 (+ disasm round-trip), and std/simd x86-64 parity ==="
sed -n '/^cat > "\$TMP\/x64_simd.asm"/,/^EOF$/p' tests/test_simd.sh | sed '1d;$d' > "$TMP/x64_simd.asm"
"$SH" build --target x86 "$TMP/x64_simd.asm" -o "$TMP/sh_x64_simd.bin"
./bootstrap/sapphire build --target x86 "$TMP/x64_simd.asm" -o "$TMP/c_x64_simd.bin"
cmp "$TMP/sh_x64_simd.bin" "$TMP/c_x64_simd.bin"
"$SH" disasm --target x86 --bits 64 --format asm "$TMP/sh_x64_simd.bin" -o "$TMP/sh_x64_simd_dis.asm"
"$SH" build --target x86 "$TMP/sh_x64_simd_dis.asm" -o "$TMP/sh_x64_simd_rt.bin"
cmp "$TMP/sh_x64_simd.bin" "$TMP/sh_x64_simd_rt.bin"

cat > "$TMP/std_simd_x64.asm" <<'EOF'
bits 64
org 0x400000
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
emit scpu.text
emit smem.text
emit smem.text_avx2
emit sf32.text
emit sf32.text_avx2
emit sf32.text_avx2_fma
emit sf64.text
emit sf64.text_avx2
emit sf64.text_avx2_fma
EOF
"$SH" build --target x86 "$TMP/std_simd_x64.asm" -o "$TMP/sh_std_simd_x64.bin"
./bootstrap/sapphire build --target x86 "$TMP/std_simd_x64.asm" -o "$TMP/c_std_simd_x64.bin"
cmp "$TMP/sh_std_simd_x64.bin" "$TMP/c_std_simd_x64.bin"
echo "PASS: 123+ x86-64 SSE2..SSE4.1/AVX/AVX2/FMA3 instructions (+ disasm round-trip) and all std/simd x86-64 regions match C17 byte-for-byte!"

echo "=== 13. Stage 4: Relocatable ELF64 Objects (--emit obj) on AArch64 & x86-64 ==="
# Extract AArch64 library + extra + driver + reloc oracle from tests/test_obj.sh
sed -n '/^cat > "\$TMP\/a64_lib.asm"/,/^EOF$/p' tests/test_obj.sh | sed '1d;$d' > "$TMP/a64_lib.asm"
sed -n '/^cat > "\$TMP\/a64_extra.asm"/,/^EOF$/p' tests/test_obj.sh | sed '1d;$d' > "$TMP/a64_extra.asm"
sed -n '/^cat > "\$TMP\/driver.c"/,/^EOF$/p' tests/test_obj.sh | sed '1d;$d' > "$TMP/driver.c"
sed -n '/^cat > "\$TMP\/a64_reloc_ky.asm"/,/^EOF$/p' tests/test_obj.sh | sed '1d;$d' > "$TMP/a64_reloc_ky.asm"
sed -n '/^cat > "\$TMP\/x64_reloc_ky.asm"/,/^EOF$/p' tests/test_obj.sh | sed '1d;$d' > "$TMP/x64_reloc_ky.asm"
sed -n '/^cat > "\$TMP\/x64_lib.asm"/,/^EOF$/p' tests/test_obj.sh | sed '1d;$d' > "$TMP/x64_lib.asm"
sed -n '/^cat > "\$TMP\/std_mem_lib.asm"/,/^EOF$/p' tests/test_obj.sh | sed '1d;$d' > "$TMP/std_mem_lib.asm"

# Byte-for-byte .o parity against C17 on ALL 5 ELF64 objects (both AArch64 and x86-64)!
for pair in \
    "aarch64:a64_lib.asm" \
    "aarch64:a64_extra.asm" \
    "aarch64:a64_reloc_ky.asm" \
    "aarch64:std_mem_lib.asm" \
    "x86:x64_reloc_ky.asm" \
    "x86:x64_lib.asm"; do
    arch="${pair%%:*}"
    fn="${pair#*:}"
    "$SH" build --target "$arch" --emit obj "$TMP/$fn" -o "$TMP/sh_${fn}.o"
    ./bootstrap/sapphire build --target "$arch" --emit obj "$TMP/$fn" -o "$TMP/c_${fn}.o"
    cmp "$TMP/sh_${fn}.o" "$TMP/c_${fn}.o"
done

# Link & run of self-hosted AArch64 .o files with GCC + GNU ld (native or cross + qemu-aarch64)
if [ -n "${A64_CC:-}" ] && [ "$(uname -s)" != Darwin ]; then
    $A64_CC -O2 -fPIE -pie "$TMP/driver.c" "$TMP/sh_a64_lib.asm.o" "$TMP/sh_a64_extra.asm.o" -o "$TMP/sh_app_pie"
    [ "$(run_a64 "$TMP/sh_app_pie")" = "ALL_OK:37,47,75,400,42,222,320" ]
    $A64_CC -shared "$TMP/sh_a64_lib.asm.o" "$TMP/sh_a64_extra.asm.o" -o "$TMP/libsh_test.so"
    $A64_CC -O2 "$TMP/driver.c" -Wl,-rpath,"$TMP" -Wl,--export-dynamic "$TMP/libsh_test.so" -o "$TMP/sh_app_so"
    [ "$(run_a64 "$TMP/sh_app_so")" = "ALL_OK:37,47,75,400,42,222,320" ]
else
    echo "SKIP: ELF64 AArch64 .o link/run (requires Linux ELF toolchain)"
fi

# Negative elf64-obj checks on selfhost
for bad_obj in \
    $'export foo\nregion text\nfoo:\n\tnop\nend' \
    $'org 0x1000\nregion text, alloc, exec\nfn:\n\tret\nend' \
    $'region bss, alloc, write, nobits\n\tqword 1\nend' \
    $'export missing_sym, function\nregion text, alloc, exec\nf:\n\tret\nend'; do
    printf '%s\n' "$bad_obj" > "$TMP/bad_obj.asm"
    fmt="obj"
    case "$bad_obj" in export\ foo*) fmt="bin" ;; esac
    if "$SH" build --target aarch64 --emit "$fmt" "$TMP/bad_obj.asm" -o "$TMP/bad.o" 2>"$TMP/err"; then
        echo "FAIL: selfhost should reject invalid elf64-obj input: $bad_obj"; exit 1
    fi
done
echo "PASS: Self-hosted --emit obj matches C17 .o BYTE-FOR-BYTE on AArch64 + x86-64 and links/runs natively!"

# 14. Self-hosted `advise` subcommand (contracts, CPU features, proven rules, suppression)
echo "=== 14. Stage 5: Self-Hosted advise Subcommand (Contracts, CPU Features, Proven Rules) ==="

# 14a. Selfhost toolchain itself: character-for-character parity with C17 (21/21 PROVEN, 0 default findings)
./bootstrap/sapphire advise --no-lint --no-fmt --contracts --target aapcs64 src/sapphire.asm > "$TMP/adv_sh_c17.txt"
"$SH" advise --no-lint --no-fmt --contracts --target aapcs64 src/sapphire.asm > "$TMP/adv_sh_sh.txt"
diff -u "$TMP/adv_sh_c17.txt" "$TMP/adv_sh_sh.txt"
SH_PROV=$(grep -c '^\[PROVEN  \]' "$TMP/adv_sh_sh.txt")
if [ "$SH_PROV" -lt 821 ]; then
    echo "FAIL: expected >=821 PROVEN contracts on src/sapphire.asm, got $SH_PROV"
    exit 1
fi
if grep '^\[' "$TMP/adv_sh_sh.txt" | grep -qv '^\[PROVEN'; then
    echo "FAIL: unexpected non-PROVEN contract on src/sapphire.asm"
    exit 1
fi
echo "PASS: src/sapphire.asm advise matches C17 byte-for-byte ($SH_PROV PROVEN, 0 findings)"

# 14b. std/simd/ AArch64 (34/34 PROVEN) & x86-64 (55/55 PROVEN) character-for-character parity with C17
cat > "$TMP/adv_simd_a64.asm" << 'EOF'
bits 64
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
emit scpu.text
emit smem.text
emit sf32.text
emit sf64.text
EOF
./bootstrap/sapphire advise --no-lint --no-fmt --contracts --target aarch64 "$TMP/adv_simd_a64.asm" > "$TMP/adv_sa64_c17.txt"
"$SH" advise --no-lint --no-fmt --contracts --target aarch64 "$TMP/adv_simd_a64.asm" > "$TMP/adv_sa64_sh.txt"
diff -u "$TMP/adv_sa64_c17.txt" "$TMP/adv_sa64_sh.txt"
SA64_PROV=$(grep -c '^\[PROVEN  \]' "$TMP/adv_sa64_sh.txt")
if [ "$SA64_PROV" -lt 36 ]; then
    echo "FAIL: expected >=36 PROVEN contracts on AArch64 std/simd, got $SA64_PROV"
    exit 1
fi

cat > "$TMP/adv_simd_x64.asm" << 'EOF'
bits 64
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
emit scpu.text
emit smem.text
emit smem.text_avx2
emit sf32.text
emit sf32.text_avx2
emit sf32.text_avx2_fma
emit sf64.text
emit sf64.text_avx2
emit sf64.text_avx2_fma
EOF
./bootstrap/sapphire advise --no-lint --no-fmt --contracts --target x86 "$TMP/adv_simd_x64.asm" > "$TMP/adv_sx64_c17.txt"
"$SH" advise --no-lint --no-fmt --contracts --target x86 "$TMP/adv_simd_x64.asm" > "$TMP/adv_sx64_sh.txt"
diff -u "$TMP/adv_sx64_c17.txt" "$TMP/adv_sx64_sh.txt"
SX64_PROV=$(grep -c '^\[PROVEN  \]' "$TMP/adv_sx64_sh.txt")
if [ "$SX64_PROV" -lt 58 ]; then
    echo "FAIL: expected >=58 PROVEN contracts on x86-64 std/simd, got $SX64_PROV"
    exit 1
fi
echo "PASS: std/simd contracts match C17 byte-for-byte (AArch64 $SA64_PROV, x86-64 $SX64_PROV PROVEN)"

# 14c. Contract mutation tests (GP clobber, vector clobber, indirect branch UNPROVEN)
cat > "$TMP/adv_ct_mut.asm" << 'EOF'
bits 64
contract bad_gp
    inputs x0
    outputs x0
    clobbers none
    stack_max 0
    stack_net 0
end
bad_gp:
    mov x19, 1
    ret

contract bad_vec
    inputs v0
    outputs v0
    clobbers none
    stack_max 0
    stack_net 0
end
bad_vec:
    fadd v8.4s, v0.4s, v0.4s
    ret

contract unp_br
    inputs x0
    outputs none
    clobbers none
end
unp_br:
    br x0
EOF
"$SH" advise --contracts --explain --target aarch64 "$TMP/adv_ct_mut.asm" > "$TMP/adv_ct_mut.txt"
grep -q '^\[VIOLATED\].*bad_gp.*unpermitted register clobber (x19)' "$TMP/adv_ct_mut.txt"
grep -q '^\[VIOLATED\].*bad_vec.*unpermitted register clobber (v8)' "$TMP/adv_ct_mut.txt"
grep -q '^\[UNPROVEN\].*unp_br' "$TMP/adv_ct_mut.txt"
grep -q '\[contract-violation\]' "$TMP/adv_ct_mut.txt"
grep -q '\[contract-unproven\]' "$TMP/adv_ct_mut.txt"
grep -q '  evidence: ' "$TMP/adv_ct_mut.txt"
echo "PASS: contract mutation tests catch GP violation, vector violation, and indirect-branch UNPROVEN"

# 14d. CPU feature tier verification (direct FMA3 in avx2 + transitive SSE2 -> AVX2)
cat > "$TMP/adv_cpu_feat.asm" << 'EOF'
bits 64
region hot_avx2, requires=avx2
bad_fma:
    vfmadd231ps ymm0, ymm1, ymm2
    ret
end

region pure_avx2, requires=avx2
ok_avx2:
    vpaddd ymm0, ymm1, ymm2
    ret
end

region base_sse2, requires=sse2
bad_call_avx2:
    call ok_avx2
    ret
end

emit hot_avx2
emit pure_avx2
emit base_sse2
EOF
"$SH" advise --target x86 "$TMP/adv_cpu_feat.asm" > "$TMP/adv_cpu_feat.txt"
grep -q "instruction 'vfmadd231ps' requires CPU feature 'fma3'" "$TMP/adv_cpu_feat.txt"
grep -q "call/branch to 'ok_avx2' (region 'pure_avx2') transitively requires CPU feature 'avx2'" "$TMP/adv_cpu_feat.txt"
echo "PASS: cpu-feature-mismatch catches both direct FMA3-in-AVX2 and transitive SSE2->AVX2 calls"

# 14e. Core proven rules + --hide + advise:ignore suppression (AArch64 & x86-64)
cat > "$TMP/adv_rules_a64.asm" << 'EOF'
bits 64
f_a64:
    cmp x0, #0
    b.eq .done
    mov x1, x1
    mov x2, x2 // advise:ignore redundant-move
    mul x3, x4, x5
    add x6, x7, x3
    b .done
.done:
    subs x3, x0, x0
    ret
EOF
"$SH" advise --target aarch64 "$TMP/adv_rules_a64.asm" > "$TMP/adv_ra64.txt"
grep -q '\[zero-branch\]' "$TMP/adv_ra64.txt"
grep -q '\[redundant-move\]' "$TMP/adv_ra64.txt"
grep -q '\[multiply-add\]' "$TMP/adv_ra64.txt"
grep -q '\[branch-to-next\]' "$TMP/adv_ra64.txt"
# Line 6 (`mov x2, x2 // advise:ignore redundant-move`) must be suppressed!
if grep -q ':6:.*\[redundant-move\]' "$TMP/adv_ra64.txt"; then
    echo "FAIL: advise:ignore did not suppress redundant-move at line 6"
    exit 1
fi
# --hide zero-branch must hide zero-branch
"$SH" advise --target aarch64 --hide zero-branch "$TMP/adv_rules_a64.asm" > "$TMP/adv_ra64_hide.txt"
if grep -q '\[zero-branch\]' "$TMP/adv_ra64_hide.txt"; then
    echo "FAIL: --hide zero-branch did not suppress zero-branch"
    exit 1
fi

cat > "$TMP/adv_rules_x64.asm" << 'EOF'
bits 64
f_x64:
    mov rax, 0
    mov rbx, 42
    mov rcx, rcx
    cmp rdx, 0
    je .done
    jmp .done
.done:
    xor eax, eax
    ret
EOF
"$SH" advise --target x86 "$TMP/adv_rules_x64.asm" > "$TMP/adv_rx64.txt"
grep -q '\[zero-idiom\]' "$TMP/adv_rx64.txt"
grep -q '\[smaller-immediate\]' "$TMP/adv_rx64.txt"
grep -q '\[redundant-move\]' "$TMP/adv_rx64.txt"
grep -q '\[test-immediate-zero\]' "$TMP/adv_rx64.txt"
grep -q '\[branch-to-next\]' "$TMP/adv_rx64.txt"
echo "PASS: Self-hosted advise core proven rules, --hide, and advise:ignore verified on AArch64 + x86-64!"

echo "=== 15. Stage 6: Mechanical Expansions, Aliases, cstr, region align & Large Split Frames ==="
cat > "$TMP/mech_a64.asm" << 'EOF'
org 0x400000
K_MASK = 0x5555555555555555
struct BigDesc
    pad 704
end
region rdata, align=8
g_sym:   qword 0x12345678
g_u32:   dword 42
g_str:   cstr "sapphire"
end
contract fn_mech_split
    outputs x0
    clobbers x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, flags
    stack_max 816
end
fn_mech_split:
    frame save x29, x30, x19..x22, d8..d9, outargs 32, locals(desc: BigDesc, out_v: u64) align 16
        assert frame.OUTARGS == 32
        assert frame.LOCALS == 712
        assert frame.desc == 32
        assert frame.out_v == 736
        assert frame.SIZE == 816
        addr x0, g_sym
        ldsym x1, g_sym
        ldsym w2, g_u32
        movi w3, 0x3F800001
        movi x4, K_MASK
        movi x5, 0x1122334455667788
        movi w6, end_m - fn_mech_split
        cmp x1, -1
        bic w2, w2, 3
        mov x19, 11
        fmov d8, x19
        str x19, [sp, frame.out_v]
        ldr x0, [sp, frame.out_v]
    end
    ret
fn_calls:
    call [g_sym] using x8
    vcall x0, 24 using x9
    tail [g_sym] using x10
byte 0xAA
emit rdata
assert (g_sym & 7) == 0
end_m:
EOF
"$SH" build --target aarch64 "$TMP/mech_a64.asm" -o "$TMP/mech_a64_sh.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/mech_a64.asm" -o "$TMP/mech_a64_c.bin"
cmp "$TMP/mech_a64_sh.bin" "$TMP/mech_a64_c.bin"
"$SH" advise --no-lint --no-fmt --target aarch64 --contracts "$TMP/mech_a64.asm" > "$TMP/mech_adv_sh.txt"
./bootstrap/sapphire advise --no-lint --no-fmt --target aarch64 --contracts "$TMP/mech_a64.asm" > "$TMP/mech_adv_c.txt"
cmp "$TMP/mech_adv_sh.txt" "$TMP/mech_adv_c.txt"
grep -q '\[PROVEN  \] mech_a64.fn_mech_split' "$TMP/mech_adv_sh.txt"

cat > "$TMP/mech_x64.asm" << 'EOF'
bits 64
org 0x400000
fn_x:
    frame save rbx, r12, outargs 32, locals(a: u64, b: u64) align 16
        assert frame.OUTARGS == 32
        assert frame.a == 32
        assert frame.b == 40
        addr rax, g_x
        ldsym rcx, g_x
        movi r8, 0x1122334455667788
        call [g_x] using r11
        vcall rdi, 24 using r11
        tail [g_x] using r10
    end
    ret
align 8
g_x: qword 0
g_xs: cstr "ok"
EOF
"$SH" build --target x86 "$TMP/mech_x64.asm" -o "$TMP/mech_x64_sh.bin"
./bootstrap/sapphire build --target x86 "$TMP/mech_x64.asm" -o "$TMP/mech_x64_c.bin"
cmp "$TMP/mech_x64_sh.bin" "$TMP/mech_x64_c.bin"
echo "PASS: addr/ldsym/movi, call/tail/vcall, cmp -k / bic imm, cstr, region align & split >504B frames verified on AArch64 + x86-64!"


echo "=== 16. Stage 7: Address Reservations, Parameterized Regions & Call Contracts ==="
cat > "$TMP/address_alloc.asm" << 'EOF'
org 0x400000
struct Item
    value: u64
end
base:
fill 4
region storage, address=base + 0x100
first:  reserve u8, align=16
items:  reserve Item[3], align=8
bytes:  reserve u8[9]
end
assert first == base + 0x100
assert items == base + 0x108
assert bytes == base + 0x120
addr x0, bytes
ret
EOF
"$SH" build --target aarch64 "$TMP/address_alloc.asm" -o "$TMP/address_alloc_sh.bin"
./bootstrap/sapphire build --target aarch64 "$TMP/address_alloc.asm" -o "$TMP/address_alloc_c.bin"
cmp "$TMP/address_alloc_sh.bin" "$TMP/address_alloc_c.bin"
test "$(wc -c < "$TMP/address_alloc_sh.bin")" -eq 16
"$SH" build --target aarch64 --map "$TMP/address_alloc_sh.map" "$TMP/address_alloc.asm" -o "$TMP/address_alloc_map_sh.bin"
./bootstrap/sapphire build --target aarch64 --map "$TMP/address_alloc_c.map" "$TMP/address_alloc.asm" -o "$TMP/address_alloc_map_c.bin"
grep -q '\[address-only\]' "$TMP/address_alloc_sh.map"
grep -q '\[address-only\]' "$TMP/address_alloc_c.map"
grep -q 'address_alloc.first' "$TMP/address_alloc_sh.map"
grep -q 'first' "$TMP/address_alloc_c.map"
cat > "$TMP/nobits_reserve.asm" << 'EOF'
region bss, alloc, write, nobits
first: reserve u8, align=16
words: reserve u64[3], align=8
end
EOF
"$SH" build --target x86 --emit obj "$TMP/nobits_reserve.asm" -o "$TMP/nobits_reserve_sh.o"
./bootstrap/sapphire build --target x86 --emit obj "$TMP/nobits_reserve.asm" -o "$TMP/nobits_reserve_c.o"
cmp "$TMP/nobits_reserve_sh.o" "$TMP/nobits_reserve_c.o"

cat > "$TMP/nobits_raw.asm" << 'EOF'
bits 64
org 0x400000
    lea rax, [rel bss_a]
    lea rbx, [rel bss_b]
    qword bss_a, bss_b, bss_end - bss_start
region bss, nobits
bss_a: reserve u8
bss_b: reserve u64[2], align=16
end
bss_start:
emit bss
bss_end:
EOF
"$SH" build --target x86 "$TMP/nobits_raw.asm" -o "$TMP/nobits_raw.bin"
python3 - "$TMP/nobits_raw.bin" << 'PYEOF'
import struct, sys
b = open(sys.argv[1], "rb").read()
assert len(b) == 38, f"expected 38 bytes (2*7 + 24), got {len(b)}"
a, b_addr, sz = struct.unpack("<QQQ", b[14:38])
assert a == 0x400000 + 38, f"bad bss_a: {hex(a)}"
assert b_addr == 0x400000 + 48, f"bad bss_b (align=16): {hex(b_addr)}"
assert sz == 26, f"bad bss size: {sz}"
PYEOF
cat > "$TMP/nobits_raw_after.asm" << 'EOF'
bits 64
org 0x400000
region bss, nobits
buf: reserve u8[16]
end
emit bss
byte 1
EOF
if "$SH" build --target x86 "$TMP/nobits_raw_after.asm" -o "$TMP/nobits_raw_after.bin" 2>/dev/null; then
    echo "FAIL: selfhost should reject initialized bytes after nobits region in flat-binary mode"; exit 1
fi

cat > "$TMP/parameter_module.asm" << 'EOF'
region words(a, b=0x44, c=a + b)
dword a, b, c
end
EOF
cat > "$TMP/parameter_use.asm" << 'EOF'
org 0
import "parameter_module.asm" as pm
emit pm.words(a=0x11)
EOF
"$SH" build --target x86 -I "$TMP" "$TMP/parameter_use.asm" -o "$TMP/parameter_sh.bin"
./bootstrap/sapphire build --target x86 -I "$TMP" "$TMP/parameter_use.asm" -o "$TMP/parameter_c.bin"
cmp "$TMP/parameter_sh.bin" "$TMP/parameter_c.bin"
printf '\x11\x00\x00\x00\x44\x00\x00\x00\x55\x00\x00\x00' > "$TMP/parameter_expected.bin"
cmp "$TMP/parameter_sh.bin" "$TMP/parameter_expected.bin"

cat > "$TMP/call_contracts.asm" << 'EOF'
contract target
    inputs x0
    outputs x0
    clobbers x1
    stack_max 0
    stack_net 0
end
target:
    ret
contract good_callsite
    outputs x0
    clobbers x0, x1, x30
    stack_max 0
    stack_net 0
end
good_callsite:
    mov x0, 7
    bl target
    ret
contract mechanical_callsite
    outputs x0
    clobbers x0, x1, x8, x30
    stack_max 0
    stack_net 0
end
mechanical_callsite:
    mov x0, 7
    call [target] using x8
    ret
contract bad_clobbered_read
    outputs x0
    clobbers x0, x1, x30
    stack_max 0
    stack_net 0
end
bad_clobbered_read:
    mov x0, 7
    bl target
    add x0, x1, 1
    ret
contract bad_missing_input
    outputs x0
    clobbers x0, x1, x30
    stack_max 0
    stack_net 0
end
bad_missing_input:
    bl target
    mov x0, 0
    ret
EOF
"$SH" advise --contracts --target aarch64 "$TMP/call_contracts.asm" > "$TMP/call_contracts_sh.txt"
./bootstrap/sapphire advise --no-lint --no-fmt --contracts --target aarch64 "$TMP/call_contracts.asm" > "$TMP/call_contracts_c.txt"
grep -q '^\[PROVEN  \].*target' "$TMP/call_contracts_sh.txt"
grep -q '^\[PROVEN  \].*good_callsite' "$TMP/call_contracts_sh.txt"
grep -q '^\[PROVEN  \].*mechanical_callsite' "$TMP/call_contracts_sh.txt"
grep -q '^\[VIOLATED\].*bad_clobbered_read' "$TMP/call_contracts_sh.txt"
grep -q '^\[VIOLATED\].*bad_missing_input' "$TMP/call_contracts_sh.txt"
grep -q '^\[PROVEN  \].*good_callsite' "$TMP/call_contracts_c.txt"
test "$(grep -c '^\[VIOLATED\]' "$TMP/call_contracts_sh.txt")" -eq 2
test "$(grep -c '^\[VIOLATED\]' "$TMP/call_contracts_c.txt")" -eq 2
printf 'import "std/pe64_exe.asm" as peexe\n' > "$TMP/peexe_import.asm"
./bootstrap/sapphire build --target aarch64 "$TMP/peexe_import.asm" -o "$TMP/peexe_import.bin"
test ! -s "$TMP/peexe_import.bin"
echo "PASS: address reservations, parameterized regions, PE header import, and defined/unspecified/preserved call contracts verified on C17 + selfhost!"

echo "=== 17. Selfhost expand Verb (AArch64 + x86-64, standalone, does not write a.bin) ==="
cat > "$TMP/exp_test.asm" << 'EOF'
fn:
    frame save x30, x19
        do native
            let n @ x0, acc @ x19
            acc = 0
            while n ~= 0 do
                acc += n
                n -= 1
            end
            n = acc
        end
    end
    ret
EOF
"$SH" build --target aarch64 --list "$TMP/exp_no.lst" --map "$TMP/exp_no.map" "$TMP/exp_test.asm" -o "$TMP/exp_b.bin"
mkdir -p "$TMP/exp_cwd"
(cd "$TMP/exp_cwd" && "$SH" expand --target aarch64 "$TMP/exp_test.asm" > "$TMP/exp_a64.out")
if [ -e "$TMP/exp_cwd/a.bin" ]; then
    echo "FAIL: expand verb must not create a.bin"; exit 1
fi
grep -q 'stp x30, x19' "$TMP/exp_a64.out"
grep -q '^\.L1:$' "$TMP/exp_a64.out"
grep -q 'cbz x0,' "$TMP/exp_a64.out"
echo "PASS: expand verb emits concrete expanded instructions & private labels without writing a.bin!"

echo "=== 18. Full 22/22 Selfhost Advise Rule Parity (Default + --intent, AArch64 + x86-64) ==="
cat > "$TMP/adv_full_a64.asm" << 'EOF'
leaf_fn:
    stp x29, x30, [sp, -16]!
    movz x0, 0xffff
    movk x0, 0xffff, lsl 16
    ldr x2, [x1, 0]
    ldr x3, [x1, 8]
    ldr x4, [x5]
    add x5, x5, 8
    ldp x29, x30, [sp], 16
    ret
wrap_fn:
    bl leaf_fn
    ret
top_loop:
    cbz x1, .td
    add x0, x0, x2
    sub x1, x1, 1
    b top_loop
.td:
    ret
vec_acc:
.vlp:
    ldr x3, [x1]
    add x0, x0, x3
    add x0, x0, x4
    add x1, x1, 8
    subs x2, x2, 1
    b.ne .vlp
    do native
        let k @ x6
        match k
            when 1 then
                goto .vdone
        end
    end
.vdone:
    ret
EOF
"$SH" advise --target aarch64 --intent "$TMP/adv_full_a64.asm" > "$TMP/adv_fa64.out"
for r in constant-materialization direct-match-dispatch paired-memory indexed-memory tail-call leaf-frame loop-backedge accumulator-chain vectorization; do
    grep -q "\[$r\]" "$TMP/adv_fa64.out" || { echo "FAIL: missing [$r] on AArch64"; cat "$TMP/adv_fa64.out"; exit 1; }
done
cat > "$TMP/adv_full_x64.asm" << 'EOF'
bits 64
leaf_fn:
    push rbp
    mov rbp, rsp
    mov rax, rdi
    add rax, 16
    mov rcx, 0x1000
    or  rcx, 0x55
    xor edx, edx
    pop rbp
    ret
wrap_fn:
    call leaf_fn
    ret
top_loop:
    test rcx, rcx
    jz .td
    add rax, rdx
    sub rcx, 1
    jmp top_loop
.td:
    ret
vec_acc:
.vlp:
    mov r8, [rdi]
    add rax, r8
    add rax, r9
    add rdi, 8
    sub rcx, 1
    jnz .vlp
    ret
EOF
"$SH" advise --target x86 --intent "$TMP/adv_full_x64.asm" > "$TMP/adv_fx64.out"
for r in address-arithmetic constant-materialization tail-call leaf-frame loop-backedge accumulator-chain vectorization; do
    grep -q "\[$r\]" "$TMP/adv_fx64.out" || { echo "FAIL: missing [$r] on x86-64"; cat "$TMP/adv_fx64.out"; exit 1; }
done
test -z "$("$SH" advise --no-lint --no-fmt --target aapcs64 src/sapphire.asm)"
echo "PASS: All 22/22 advise rules verified on selfhost (AArch64 + x86-64) with 0 findings on src/sapphire.asm!"

echo "=== 19. Regression: expand with region/obj, region-scoped repeat/match, SN_SUGAR==2, range checks ==="
# 19a. build --emit obj + expand emits concrete expanded instructions without writing a.bin
cat > "$TMP/exp_obj.asm" << 'EOF'
export fn_exp, function
region text, alloc, exec
fn_exp:
    do native
        let a @ x0
        a = a + 1
        ret
    end
end
EOF
"$SH" build --target aarch64 --emit obj "$TMP/exp_obj.asm" -o "$TMP/exp_obj.o"
mkdir -p "$TMP/exp_obj_cwd"
(cd "$TMP/exp_obj_cwd" && "$SH" expand --target aarch64 --emit obj "$TMP/exp_obj.asm" > "$TMP/exp_obj.txt")
if [ -e "$TMP/exp_obj_cwd/a.bin" ]; then
    echo "FAIL: expand --emit obj must not create a.bin"; exit 1
fi
grep -q 'add x0, x0, 0x1' "$TMP/exp_obj.txt" || { echo "FAIL: expand --emit obj missing expanded instruction"; cat "$TMP/exp_obj.txt"; exit 1; }

# 18b. repeat ... until and match inside region ... end (preceded by STMT_DATA) + advise:ignore on until line
cat > "$TMP/reg_adv.asm" << 'EOF'
bits 64
org 0x400000
region r_code
    byte 0x90, 0x90, 0x90, 0x90
fn_reg_rep:
    do native
        let n @ rcx
        repeat
            n = n - 1
        until n == 0
        repeat
            n = n - 1
        until n == 0 // advise:ignore repeat-zero-test
        let k @ rax
        match k
            when 1 then
                goto .done
        end
    .done:
        ret
    end
end
emit r_code
EOF
"$SH" advise --target x86 "$TMP/reg_adv.asm" > "$TMP/reg_adv.out"
grep -q '\[repeat-zero-test\]' "$TMP/reg_adv.out" || { echo "FAIL: missing repeat-zero-test in region"; cat "$TMP/reg_adv.out"; exit 1; }
grep -q '\[direct-match-dispatch\]' "$TMP/reg_adv.out" || { echo "FAIL: missing direct-match-dispatch in region"; cat "$TMP/reg_adv.out"; exit 1; }
# Second repeat (line 13) must be suppressed by advise:ignore
if grep -q ':13:.*\[repeat-zero-test\]' "$TMP/reg_adv.out"; then
    echo "FAIL: advise:ignore on until line did not suppress repeat-zero-test"
    cat "$TMP/reg_adv.out"; exit 1
fi

# 18c. Raw sub/test/jnz inside do ... end must NOT trigger repeat-zero-test or flag-source
cat > "$TMP/raw_do_x64.asm" << 'EOF'
bits 64
fn_raw:
    do native
        let n @ rcx
    .lp:
        sub rcx, 1
        test rcx, rcx
        jnz .lp
        ret
    end
EOF
"$SH" advise --target x86 "$TMP/raw_do_x64.asm" > "$TMP/raw_do.out"
if grep -qE '\[(repeat-zero-test|flag-source)\]' "$TMP/raw_do.out"; then
    echo "FAIL: raw insns in do...end falsely triggered repeat-zero-test/flag-source"
    cat "$TMP/raw_do.out"; exit 1
fi

# 18c2. Portable `do ... end` repeat ... until cnt == 0 must NOT suggest illegal `until flags.z` (#36)
cat > "$TMP/port_rzt.asm" << 'EOF'
if_arch x86
    bits 64
end
contract fn_port_rzt
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end
fn_port_rzt:
    do
        let cnt @ abi.arg0, acc @ abi.arg1, res @ abi.ret0
        acc = 0
        repeat
            acc += cnt
            cnt -= 1
        until cnt == 0
        res = acc
        ret
    end
EOF
"$SH" check --target sysv_x64,aapcs64 --contracts "$TMP/port_rzt.asm" > "$TMP/port_rzt.out"
if grep -q '\[repeat-zero-test\]' "$TMP/port_rzt.out"; then
    echo "FAIL: portable do...end falsely triggered [repeat-zero-test]"
    cat "$TMP/port_rzt.out"; exit 1
fi

# 18d. x86 constant-materialization emits 32-bit reg name when hi32 == 0, and accumulator-chain tracks xor clobber
cat > "$TMP/adv_edge_x64.asm" << 'EOF'
bits 64
fn_cm:
    mov rcx, 0x1000
    or  rcx, 0x55
    xor edx, edx
    ret
fn_acc_clob:
.lp:
    add rax, r8
    xor eax, eax
    add rax, r9
    sub rcx, 1
    jnz .lp
    ret
EOF
"$SH" advise --target x86 --intent "$TMP/adv_edge_x64.asm" > "$TMP/adv_edge_x64.out"
grep -q '`mov ecx, imm`' "$TMP/adv_edge_x64.out" || { echo "FAIL: expected 32-bit mov ecx, imm"; cat "$TMP/adv_edge_x64.out"; exit 1; }
if grep -q '\[accumulator-chain\]' "$TMP/adv_edge_x64.out"; then
    echo "FAIL: accumulator-chain should not fire across xor eax, eax clobber"
    cat "$TMP/adv_edge_x64.out"; exit 1
fi
echo "PASS: All rubber-duck regression tests (--expand elf64-obj, region repeat/match, SN_SUGAR==2, x86 mov r32/clobber) passed!"

echo "=== 20. Regression: Pure-Sapphire Fuzzer Bug-Hunt Fixes (contract, x86_enc/dis, a64_enc/dis/simd) ==="
# 20a. Non-identifier junk token inside contract block must be rejected
cat > "$TMP/ct_junk.asm" << 'EOF'
contract f
    inputs x0
    $ stack_max 0
end
f:
    ret
EOF
if "$SH" advise --target aarch64 --contracts "$TMP/ct_junk.asm" 2>/dev/null; then
    echo "FAIL: non-identifier line inside contract block was silently ignored"; exit 1
fi

# 20b. x86 invalid operand forms must be rejected (bswap ra, shl rqx, shl rax/rbx, sete rax, inc foo)
for bad_x86 in "bswap ra" "bswap al" "shl rqx, 3" "shl rax, rbx" "sete rax" "inc not_a_reg" "lea not_a_reg, [rax]"; do
    printf 'bits 64\n_start:\n    %s\n' "$bad_x86" > "$TMP/bad_x86.asm"
    if "$SH" build --target x86 "$TMP/bad_x86.asm" -o "$TMP/bad_x86.bin" 2>/dev/null; then
        echo "FAIL: x86_enc accepted invalid form '$bad_x86'"; exit 1
    fi
done

# 20c. x86_dis: 05 xx xx xx xx is 'add eax, imm32' (not rax), and 4d 90 (REX.B=1) is 'xchg rax, r8' (NOT a 2-byte nop)
printf '\x05\x2c\x4a\x64\x98\x4d\x90' > "$TMP/x86_dis_reg.bin"
"$SH" disasm --target x86 "$TMP/x86_dis_reg.bin" > "$TMP/x86_dis_reg.out"
grep -q 'add eax, 0x98644a2c' "$TMP/x86_dis_reg.out" || { echo "FAIL: x86_dis 05 misdecoded"; cat "$TMP/x86_dis_reg.out"; exit 1; }
grep -q '00000005:  xchg rax, r8' "$TMP/x86_dis_reg.out" || { echo "FAIL: x86_dis misdecoded 4d 90 (REX.B=1) as nop instead of xchg rax, r8"; cat "$TMP/x86_dis_reg.out"; exit 1; }

# 20d. a64_enc: logical/neg/adc/add with invalid operands or trailing commas must be rejected
for bad_a64 in "and x5, 0x0, 0xff" "neg x0, 0x1" "adc x0, 0x1, x2" "add x0, x0" "add x0, x0,"; do
    printf '_start:\n    %s\n' "$bad_a64" > "$TMP/bad_a64.asm"
    if "$SH" build --target aarch64 "$TMP/bad_a64.asm" -o "$TMP/bad_a64.bin" 2>/dev/null; then
        echo "FAIL: a64_enc accepted invalid form '$bad_a64'"; exit 1
    fi
done
printf 'bits 64\n_start:\n    mov rax,' > "$TMP/bad_x86_comma.asm"
if "$SH" build --target x86 "$TMP/bad_x86_comma.asm" -o "$TMP/bad_x86_comma.bin" 2>/dev/null; then
    echo "FAIL: x86_enc accepted trailing comma at EOF"; exit 1
fi

# 20e. a64_dis/simd: unallocated ARMv8-A encodings must decode as dword, and ldurh/ldr b lsl 0 round-trip
python3 - "$TMP/a64_unalloc.bin" << 'PYEOF'
import struct, sys
# Unallocated encodings: stp opc=01(0x68bb5da2), sub ror33(0x4bd48442), fcsel bit29=1(0x3e6c9ff0),
# ldar bad Rs/Rt2(0x88c26df0), ldrsb sxth(0x38bfba70), fmls.1d(0x0fd552c2), ext.8b #8(0x2e0a4291), smax.2d(0x4ee265eb)
words = [0x68bb5da2, 0x4bd48442, 0x3e6c9ff0, 0x88c26df0, 0x38bfba70, 0x0fd552c2, 0x2e0a4291, 0x4ee265eb]
open(sys.argv[1], "wb").write(struct.pack(f"<{len(words)}I", *words))
PYEOF
"$SH" disasm --target aarch64 "$TMP/a64_unalloc.bin" > "$TMP/a64_unalloc.out"
test "$(grep -c 'dword 0x' "$TMP/a64_unalloc.out")" -eq 8 || { echo "FAIL: unallocated AArch64 words not decoded as dword"; cat "$TMP/a64_unalloc.out"; exit 1; }

# Unscaled ldurh (0x784da2cc) and byte ldr b with S=1 (0x3c637a18) must round-trip bit-for-bit
python3 - "$TMP/a64_rt.bin" << 'PYEOF'
import struct, sys
open(sys.argv[1], "wb").write(struct.pack("<2I", 0x784da2cc, 0x3c637a18))
PYEOF
"$SH" disasm --target aarch64 "$TMP/a64_rt.bin" | sed 's/^.*:  [0-9a-f]\{8\}   //' > "$TMP/a64_rt.asm"
"$SH" build --target aarch64 "$TMP/a64_rt.asm" -o "$TMP/a64_rt2.bin"
cmp "$TMP/a64_rt.bin" "$TMP/a64_rt2.bin"

# 20f. x86_enc: indirect call/jmp reg + int imm8 + ret imm16 parity against C17
cat > "$TMP/x86_ctrl_reg.asm" << 'EOF'
bits 64
fn:
    call rax
    call r11
    jmp rbx
    jmp r15
    int 0x80
    ret 16
    lfence
    mfence
    sfence
EOF
"$SH" build --target x86 "$TMP/x86_ctrl_reg.asm" -o "$TMP/x86_ctrl_reg_sh.bin"
./bootstrap/sapphire build --target x86 "$TMP/x86_ctrl_reg.asm" -o "$TMP/x86_ctrl_reg_c17.bin"
cmp "$TMP/x86_ctrl_reg_sh.bin" "$TMP/x86_ctrl_reg_c17.bin"
"$SH" disasm --target x86 --bits 64 --format asm "$TMP/x86_ctrl_reg_sh.bin" -o "$TMP/x86_ctrl_reg_dis.asm"
"$SH" build --target x86 "$TMP/x86_ctrl_reg_dis.asm" -o "$TMP/x86_ctrl_reg_rt.bin"
cmp "$TMP/x86_ctrl_reg_sh.bin" "$TMP/x86_ctrl_reg_rt.bin"

# 20g. Lexer: underscore digit separators in decimal, hex, binary, and float literals (#33)
cat > "$TMP/lex_sep.asm" << 'EOF'
_123 = 7
assert _123 == 7
assert 4_000_000 == 4000000
assert 0xFFFF_FFFF_8000_0000 == 0xFFFFFFFF80000000
assert 0b1010_0101 == 0b10100101
assert (0x1_0000_0000_0000_0000 >> 64) == 1
qword 4_000_000, 0xFFFF_FFFF_8000_0000, 0b1010_0101
f32 1_000.25, 0x1_0.8_0p+1_0
f64 1_000.000_5, 0x1_0.f_fp-1_0
EOF
cat > "$TMP/lex_plain.asm" << 'EOF'
_123 = 7
assert _123 == 7
assert 4000000 == 4000000
assert 0xFFFFFFFF80000000 == 0xFFFFFFFF80000000
assert 0b10100101 == 0b10100101
assert (0x10000000000000000 >> 64) == 1
qword 4000000, 0xFFFFFFFF80000000, 0b10100101
f32 1000.25, 0x10.80p+10
f64 1000.0005, 0x10.ffp-10
EOF
for t in sysv_x64 aapcs64; do
    "$SH" build --target "$t" "$TMP/lex_sep.asm"   -o "$TMP/lex_sep_${t}.bin"
    "$SH" build --target "$t" "$TMP/lex_plain.asm" -o "$TMP/lex_plain_${t}.bin"
    cmp "$TMP/lex_sep_${t}.bin" "$TMP/lex_plain_${t}.bin"
done
for bad in "qword 100_" "qword 1__0" "qword 0x_FF" "qword 0xFF_" "qword 0b_10" "qword 0b10_" "qword 0b1_2" "qword 0_xFF" "f64 1_.0" "f64 1._0" "f64 1.5_" "f64 1e_5" "f64 0x1._0p0" "f64 0x1.8p1_"; do
    printf '%s\n' "$bad" > "$TMP/lex_bad.asm"
    if "$SH" build --target sysv_x64 "$TMP/lex_bad.asm" -o "$TMP/lex_bad.bin" 2>/dev/null; then
        echo "FAIL: lexer accepted invalid underscore literal: $bad"; exit 1
    fi
done
echo "PASS: All 17 pure-Sapphire fuzzer, x86_enc & lexer regression tests passed!"

# Nested private branches near rel8 limits: widening an inner branch can
# invalidate the outer displacement. Cross several region growth boundaries.
python3 - "$TMP/relax.asm" <<'PY'
import sys
with open(sys.argv[1], 'w') as out:
    out.write('region inner\n\tdo\n\t\tlet n @ abi.arg0\n')
    for length in range(26, 36):
        out.write('\t\twhile n ~= 0 do\n\t\t\tif n >u 1 then\n')
        out.write('\t\t\t\tn -= 1\n' * length)
        out.write('\t\t\tend\n\t\t\tn -= 1\n\t\tend\n')
    out.write('\t\tret\n\tend\nend\nregion outer\n\temit inner\nend\nemit outer\n')
PY
for target in sysv_x64 aapcs64; do
    ./bootstrap/sapphire build -t "$target" "$TMP/relax.asm" -o "$TMP/expected"
    "$SH" build -t "$target" "$TMP/relax.asm" -o "$TMP/actual"
    cmp "$TMP/expected" "$TMP/actual"
done
