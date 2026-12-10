#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
FIX="$SCRIPT_DIR/fixtures"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_shader.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Detect native / qemu runners for both architectures
A64_RUNNER=()
A64_MODE=""
if [ "$HOST_ARCH" = "aarch64" ]; then
    A64_MODE="NATIVE"
else
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        A64_RUNNER=("$QEMU_A64")
        A64_MODE="EMULATED"
    fi
fi

X64_RUNNER=()
X64_MODE=""
if [ "$HOST_ARCH" = "x86_64" ]; then
    X64_MODE="NATIVE"
else
    QEMU_X64=""
    if [ -x /usr/local/bin/qemu-x86_64 ]; then
        QEMU_X64="/usr/local/bin/qemu-x86_64"
    else
        QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    fi
    if [ -n "$QEMU_X64" ]; then
        X64_RUNNER=("$QEMU_X64")
        X64_MODE="EMULATED"
    fi
fi

run_a64() {
    if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
        "${A64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

run_x64() {
    if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
        "${X64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

if [ -z "$A64_MODE" ] || [ -z "$X64_MODE" ]; then
    echo "FAIL: need both aarch64 and x86_64 runners (host=$HOST_ARCH, a64=$A64_MODE, x64=$X64_MODE)"
    exit 1
fi

echo "=== 1. Build hydro_a64 & hydro_x64 and Compile shader_compute.hydro (Byte-Identical Check) ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

run_a64 "$HYDRO_A64" compile "$FIX/shader_compute.hydro" -o "$TMP/shader_a64.asm"
run_x64 "$HYDRO_X64" compile "$FIX/shader_compute.hydro" -o "$TMP/shader_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/shader_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/shader_x64.asm")
echo "  PASS: hydro_a64 ($A64_MODE) and hydro_x64 ($X64_MODE) emitted byte-identical shader_compute.asm"

if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 2. Verify Idiomatic Sapphire Shader Syntax in Emitted .asm ==="
grep -q '^shader compute xor_rgba, local=(8, 8, 1)$' "$TMP/shader_a64.asm"
grep -q '^shader compute vec_scale, local=(64, 1, 1), shared=256$' "$TMP/shader_a64.asm"
grep -q 'emit xor_rgba as gpu.target' "$TMP/shader_a64.asm"
grep -q 'emit vec_scale as gpu.target' "$TMP/shader_a64.asm"
grep -q 'end_shader' "$TMP/shader_a64.asm"
echo "  PASS: idiomatic shader compute + emit ... as gpu.target present"

echo "=== 3. Lower Emitted .asm Across ALL 4 GPU Backends via ./sapphire build ==="
cp "$TMP/shader_a64.asm" "$TMP/sh_mod.asm"

# 3a. Adreno A7xx (ir3): verify sh_xor.SIZE > 0, multiple of 128, sh_fadd.SIZE > 0
cat > "$TMP/wrap_adreno.asm" << 'EOF'
org 0x400000
import "sh_mod.asm" as m
emit m.shaders
assert m.sh_xor.SIZE > 0
assert (m.sh_xor.SIZE & 127) == 0
assert m.sh_fadd.SIZE > 0
assert (m.sh_fadd.SIZE & 127) == 0
EOF
"$KY" build --target aapcs64 --gpu adreno_a7xx -I "$TMP" "$TMP/wrap_adreno.asm" -o "$TMP/out_adreno.bin"
sz_adreno="$(wc -c < "$TMP/out_adreno.bin")"
echo "  PASS: adreno_a7xx lowered cleanly ($sz_adreno bytes, sh_xor.SIZE & sh_fadd.SIZE > 0 and multiple of 128)"

# 3b. AMD RDNA 2: verify sh_xor.SIZE > 0 and sh_fadd.SIZE > 0
cat > "$TMP/wrap_rdna.asm" << 'EOF'
org 0x400000
import "sh_mod.asm" as m
emit m.shaders
assert m.sh_xor.SIZE > 0
assert m.sh_fadd.SIZE > 0
EOF
"$KY" build --target sysv_x64 --gpu amd_rdna2 -I "$TMP" "$TMP/wrap_rdna.asm" -o "$TMP/out_rdna2.bin"
sz_rdna2="$(wc -c < "$TMP/out_rdna2.bin")"
echo "  PASS: amd_rdna2 lowered cleanly ($sz_rdna2 bytes, sh_xor.SIZE > 0 & sh_fadd.SIZE > 0)"

# 3c. AMD RDNA 3: verify sh_xor.SIZE > 0 and sh_fadd.SIZE > 0
"$KY" build --target sysv_x64 --gpu amd_rdna3 -I "$TMP" "$TMP/wrap_rdna.asm" -o "$TMP/out_rdna3.bin"
sz_rdna3="$(wc -c < "$TMP/out_rdna3.bin")"
echo "  PASS: amd_rdna3 lowered cleanly ($sz_rdna3 bytes, sh_xor.SIZE > 0 & sh_fadd.SIZE > 0)"

# 3d. SPIR-V 1.0: verify exact SPIR-V magic word 0x07230203 at start of sh_xor!
"$KY" build --target aapcs64 --gpu spirv10 -I "$TMP" "$TMP/wrap_rdna.asm" -o "$TMP/out_spirv.bin"
sz_spirv="$(wc -c < "$TMP/out_spirv.bin")"
magic_hex="$(od -An -tx4 -N4 "$TMP/out_spirv.bin" | tr -d ' \n')"
if [ "$magic_hex" != "07230203" ]; then
    echo "  FAIL: expected SPIR-V magic 07230203, got $magic_hex"
    exit 1
fi
echo "  PASS: spirv10 lowered cleanly ($sz_spirv bytes, SPIR-V magic 0x07230203 verified)"

echo "=== 4. Negative Diagnostics (max_vregs exceeded, readonly write, writeonly read, unknown shader) ==="
check_neg() {
    local name="$1"
    local src="$2"
    printf '%s\n' "$src" > "$TMP/$name.hydro"
    set +e
    local out
    out="$("$HYDRO_HOST" check "$TMP/$name.hydro" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "  FAIL: $name unexpectedly succeeded!"
        exit 1
    fi
    if ! printf '%s\n' "$out" | grep -q "error:"; then
        echo "  FAIL: $name exited $rc without 'error:' diagnostic: $out"
        exit 1
    fi
    echo "  PASS: $name rejected (exit=$rc): $(printf '%s\n' "$out" | head -n 1)"
}

check_neg "neg_max_vregs" '
shader compute tight, local=(8, 8, 1), max_vregs=2
    buffer writeonly dst: [u32] @ 0
    local a: u32 = global_id.x
    local b: u32 = global_id.y
    local c: u32 = a + b
    dst[a] = c
end
'

check_neg "neg_readonly_write" '
shader compute bad_ro, local=(8, 8, 1)
    buffer readonly src: [u32] @ 0
    local i: u32 = global_id.x
    src[i] = i
end
'

check_neg "neg_writeonly_read" '
shader compute bad_wo, local=(8, 8, 1)
    buffer writeonly dst: [u32] @ 0
    local i: u32 = global_id.x
    local v: u32 = dst[i]
    dst[i] = v
end
'

check_neg "neg_unknown_shader" '
region shaders
    sh_bad: emit nonexistent_kernel as adreno_a7xx
end
'

echo "=== ALL HYDRO GPU SHADER TESTS PASSED ==="
