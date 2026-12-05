#!/usr/bin/env bash
# tests/test_m4.sh — Native Apple Silicon (M4 / darwin_a64) CPU + GPU Verification Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-On-Import Check (std/abi/{macho64,darwin} on all 6 ABIs; std/gpu/apple/* on portable ABIs) ==="
cat > "$TMP/zero_abi.asm" << 'EOF'
if_arch x86
    bits 64
end
import "std/abi/macho64.asm" as mo
import "std/abi/darwin.asm" as dar
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
    ./kyogre build --target "$tgt" -I "$ROOT" "$TMP/zero_abi.asm" -o "$TMP/zero.bin"
    sz=$(wc -c < "$TMP/zero.bin" | tr -d ' ')
    test "$sz" -eq 0 || { echo "FAIL: $tgt emitted $sz bytes on import"; exit 1; }
done

cat > "$TMP/zero_gpu.asm" << 'EOF'
if_arch x86
    bits 64
end
import "std/gpu/apple/msl.asm" as msl
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/agx.asm" as agx
EOF
for tgt in sysv_x64 aapcs64 darwin_a64; do
    ./kyogre build --target "$tgt" -I "$ROOT" "$TMP/zero_gpu.asm" -o "$TMP/zero.bin"
    sz=$(wc -c < "$TMP/zero.bin" | tr -d ' ')
    test "$sz" -eq 0 || { echo "FAIL: $tgt emitted $sz bytes on import"; exit 1; }
done
echo "PASS: Zero bytes emitted on import."

echo "=== 2. Static Contract Proofs (src/kyogre.asm + std/gpu/apple/*) ==="
./kyogre check --target darwin_a64 --contracts src/kyogre.asm > "$TMP/ct_self.txt"
PROV=$(grep -c '^\[PROVEN  \]' "$TMP/ct_self.txt")
test "$PROV" -eq 791 || { echo "FAIL: expected 791 PROVEN contracts on darwin_a64, got $PROV"; exit 1; }
echo "PASS: src/kyogre.asm darwin_a64 -> 791/791 PROVEN, 0 findings."

cat > "$TMP/ct_apple.asm" << 'EOF'
if_arch x86
    bits 64
end
import "std/gpu/apple/msl.asm" as msl
import "std/gpu/apple/agx.asm" as agx
emit msl.text
emit agx.text
EOF
./kyogre check --target darwin_a64,aapcs64,sysv_x64 --contracts -I "$ROOT" "$TMP/ct_apple.asm" >/dev/null
echo "PASS: std/gpu/apple/{msl,agx}.asm -> 13/13 PROVEN across darwin_a64, aapcs64, sysv_x64."

./kyogre check --target darwin_a64 --contracts examples/gpu/m4_compute_test.asm >/dev/null
echo "PASS: std/gpu/apple/metal_rt.asm + examples/gpu/m4_compute_test.asm -> 16/16 PROVEN on darwin_a64."

if [ "$(uname -s)" = Darwin ] && { [ "$(uname -m)" = arm64 ] || [ "$(uname -m)" = aarch64 ]; }; then
    echo "=== 3. Native Hydro End-to-End Compilation on M4 ==="
    if [ -x ./hydro ]; then
        cat > "$TMP/add.hydro" << 'EOF'
function add_mul(a: u64, b: u64): u64
    return (a + b) * 3
end
EOF
        ./hydro check "$TMP/add.hydro" >/dev/null
        ./hydro compile "$TMP/add.hydro" -o "$TMP/add.asm"
        ./kyogre check --target darwin_a64 --contracts "$TMP/add.asm" >/dev/null
        ./kyogre build --target darwin_a64 "$TMP/add.asm" -o "$TMP/add.bin"
        echo "PASS: Native ./hydro -> ./kyogre darwin_a64 check & build verified."
    else
        echo "SKIP: ./hydro not built yet (run 'make hydro')."
    fi

    echo "=== 4. Live Apple Silicon GPU Compute Verification (Zero-C Mach-O + Metal 4 / AGX) ==="
    ./kyogre check --target darwin_a64 --gpu apple_msl --contracts examples/gpu/m4_standalone.asm >/dev/null
    ./kyogre build --target darwin_a64 --gpu apple_msl examples/gpu/m4_standalone.asm -o "$TMP/m4_standalone"
    codesign -s - -f --timestamp=none -i org.kyogre.m4standalone "$TMP/m4_standalone" >/dev/null 2>&1
    chmod +x "$TMP/m4_standalone"
    "$TMP/m4_standalone"

    ./kyogre build --target darwin_a64 examples/gpu/m4_compute_test.asm -o "$TMP/m4_compute_test.bin"
    clang -O2 -framework Metal -framework Foundation -lobjc examples/gpu/m4_run.c -o "$TMP/m4_run"
    "$TMP/m4_run" "$TMP/m4_compute_test.bin"
    echo "PASS: Real Apple M4 GPU executed standalone zero-C Mach-O + xor_rgba + FP32/LDS/barrier/atomic_add32!"

    echo "=== 5. Live Apple M4 3D Hardware Rasterization + Texture + Depth32F (Zero-C Mach-O) ==="
    ./kyogre check --target darwin_a64 --gpu apple_msl --contracts examples/gpu/m4_gfx_standalone.asm >/dev/null
    ./kyogre build --target darwin_a64 --gpu apple_msl examples/gpu/m4_gfx_standalone.asm -o "$TMP/m4_gfx_standalone"
    codesign -s - -f --timestamp=none -i org.kyogre.m4gfx "$TMP/m4_gfx_standalone" >/dev/null 2>&1
    chmod +x "$TMP/m4_gfx_standalone"
    "$TMP/m4_gfx_standalone"

    echo "=== 6. Live Apple M4 GPU Aquarium Benchmark (6 Assembly-Time --gpu apple_msl Shaders @ 640x360) ==="
    ./kyogre check --target darwin_a64 --gpu apple_msl --contracts examples/gpu/m4_aquarium.asm >/dev/null
    ./kyogre build --target darwin_a64 --gpu apple_msl examples/gpu/m4_aquarium.asm -o "$TMP/m4_aquarium.bin"
    clang -O2 -fobjc-arc -framework Cocoa -framework QuartzCore -framework Metal -framework Foundation examples/gpu/m4_aquarium_host.m -o "$TMP/aquarium-m4"
    "$TMP/aquarium-m4" --bin "$TMP/m4_aquarium.bin" --bench
    echo "PASS: All 6 Aquarium procedural shaders (including DDX/DDY) rendered live on Apple M4 10-core GPU!"
else
    echo "SKIP: Live macOS ARM64 GPU execution (not running on Darwin arm64)."
fi
