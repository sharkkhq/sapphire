#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
for target in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
 "$SAP" check --target "$target" --check-unemitted --std-pin --pin-safe --lint --fmt std/bifrost/ui2d.hydro | grep -q '0 violated, 0 unproven, 0 findings'
done
bash tests/gfx/bifrost_cpu_ops.sh 2
echo 'PASS: Bifrost SDF batching: rounded gradient, rings, shadow, transparent/invalid boundaries; x64 and QEMU AArch64.'
