#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

SAPPHIRE="${SAPPHIRE:-./sapphire}"
mkdir -p build
TMP="$(mktemp -d build/mem-displacement.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/source.asm" <<'EOF'
A = 40
B = 7
C = 3
AO_SIZE = 40
AO_A = 6
region text
    do
        let p @ abi.arg0, v @ abi.arg1
        v = mem64[p - A + B]
        mem64[p - A + B] = v
        v = mem64[p - A - B]
        mem64[p - A - B] = v
        v = mem64[p - A + B - C]
        mem64[p - A + B - C] = v
        v = mem64[p - A + B + C]
        v = mem64[p + A - B]
        v = mem64[p - A * C + B]
        v = mem64[p - (A + B)]
        mem64[p - (A + B)] = v
        v = mem64[p - (A - B)]
        v = mem64[p - -A + B]
        v = mem64[p - 8]
        v = mem64[p + A + B]
        v = smem16[p - A + B]
        v = mmio64[p - A + B]
        mmio64[p - A + B] = v
    end
    do
        let op @ abi.arg0, v @ abi.arg1
        v:32 = mem16[op - AO_SIZE + AO_A]
    end
    do
        let t0 @ abi.arg0, v @ abi.arg1
        v:32 = mem16[t0 - AO_SIZE + AO_A]
    end
end
emit text
EOF

sed \
    -e 's/\[p - A + B - C\]/[p + (-36)]/g' \
    -e 's/\[p - A + B + C\]/[p + (-30)]/g' \
    -e 's/\[p - A \* C + B\]/[p + (-113)]/g' \
    -e 's/\[p - A + B\]/[p + (-33)]/g' \
    -e 's/\[p - A - B\]/[p + (-47)]/g' \
    -e 's/\[p + A - B\]/[p + 33]/g' \
    -e 's/\[p - (A + B)\]/[p + (-47)]/g' \
    -e 's/\[p - (A - B)\]/[p + (-33)]/g' \
    -e 's/\[p - -A + B\]/[p + 47]/g' \
    -e 's/\[p - 8\]/[p + (-8)]/g' \
    -e 's/\[p + A + B\]/[p + 47]/g' \
    -e 's/\[op - AO_SIZE + AO_A\]/[op + (-34)]/g' \
    -e 's/\[t0 - AO_SIZE + AO_A\]/[t0 + (-34)]/g' \
    "$TMP/source.asm" > "$TMP/reference.asm"

for mode in portable native; do
    if [ "$mode" = native ]; then
        sed -e 's/^    do$/    do native/' -e 's/v:32 =/v =/' "$TMP/source.asm" > "$TMP/native-source.asm"
        sed -e 's/^    do$/    do native/' -e 's/v:32 =/v =/' "$TMP/reference.asm" > "$TMP/native-reference.asm"
    else
        cp "$TMP/source.asm" "$TMP/native-source.asm"
        cp "$TMP/reference.asm" "$TMP/native-reference.asm"
    fi
    for target in sysv_x64 aapcs64; do
        "$SAPPHIRE" build --target "$target" "$TMP/native-source.asm" -o "$TMP/source.bin"
        "$SAPPHIRE" build --target "$target" "$TMP/native-reference.asm" -o "$TMP/reference.bin"
        test -s "$TMP/source.bin"
        cmp "$TMP/source.bin" "$TMP/reference.bin"
    done
done

cat > "$TMP/stack.asm" <<'EOF'
region text
    do
        frame save abi.lr, locals(space: u8[16]), align 16
            let v @ abi.arg0
            v = mem64[stack - 8 + 16]
            mem64[stack - 8 + 16] = v
        end
    end
end
emit text
EOF
sed 's/stack - 8 + 16/stack + 8/g' "$TMP/stack.asm" > "$TMP/stack-reference.asm"
for target in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$target" "$TMP/stack.asm" -o "$TMP/source.bin"
    "$SAPPHIRE" build --target "$target" "$TMP/stack-reference.asm" -o "$TMP/reference.bin"
    test -s "$TMP/source.bin"
    cmp "$TMP/source.bin" "$TMP/reference.bin"
done

echo 'PASS: memory displacement precedence (portable/native, x86-64/AArch64, stack and MMIO)'
