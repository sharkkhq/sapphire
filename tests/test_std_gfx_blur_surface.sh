#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
for target in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
 for module in std/bifrost/drivers/cpu_pixel.hydro std/bifrost/surface.hydro; do
  "$SAP" check --target "$target" --check-unemitted --std-pin --pin-safe --lint --fmt "$module" | grep -q '0 violated, 0 unproven, 0 findings'
 done
done
bash tests/gfx/bifrost_cpu_ops.sh 1
echo 'PASS: Bifrost box/Gaussian blur, odd stride padding, and clipped caller-owned surface; x64 and QEMU AArch64.'
