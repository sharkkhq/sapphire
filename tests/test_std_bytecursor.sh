#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
sap=$(realpath "${SAPPHIRE:-./sapphire}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
abis=sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64
printf 'import "std/ds/bytecursor.asm" as cursor\n' > "$tmp/import.asm"
for target in ${abis//,/ }; do
    "$sap" build -t "$target" "$tmp/import.asm" -o "$tmp/import.bin"
    test ! -s "$tmp/import.bin"
done
"$sap" check --profile stdlib --failures-only -t "$abis" std/ds/bytecursor.asm
for target in sysv_x64 aapcs64; do
    "$sap" build -t "$target" tests/fixtures/track1/cursor.asm -o "$tmp/$target"
    chmod +x "$tmp/$target"
    if [[ $target == sysv_x64 ]]; then run_x64 "$tmp/$target"; else run_a64 "$tmp/$target"; fi
done
echo 'PASS: byte cursor vectors, boundaries, overflow and 6-ABI checks'
