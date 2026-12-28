#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
SAPPHIRE=${SAPPHIRE:-./sapphire}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

"$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
	--no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/audio/whismur_output.hydro
printf 'import "std/audio/whismur_output.hydro" as output\n' > "$tmp/import.asm"
for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$target" "$tmp/import.asm" -o "$tmp/import.bin"
	test ! -s "$tmp/import.bin"
	"$SAPPHIRE" build --target "$target" tests/test_whismur_output.asm -o "$tmp/$target"
	chmod +x "$tmp/$target"
done
run_x64 "$tmp/sysv_x64"
run_a64 "$tmp/aapcs64"
echo 'PASS: Whismur output (x86-64, AArch64)'
