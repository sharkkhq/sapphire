#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_portable_m2_rt.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

CASES=(bb_push_u8 call_leaf make_node)

X64_RUNNER=()
X64_MODE=""
if [ "$HOST_ARCH" = "x86_64" ]; then
    X64_MODE="NATIVE"
else
    QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    if [ -n "$QEMU_X64" ]; then
        X64_RUNNER=("$QEMU_X64")
        X64_MODE="EMULATED"
    fi
fi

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

run_m2_target() {
    local target="$1"
    local driver mode
    local -a runner=()
    if [ "$target" = "sysv_x64" ]; then
        driver="$SCRIPT_DIR/driver_m2_x64.asm"
        mode="$X64_MODE"
        if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
            runner=("${X64_RUNNER[@]}")
        fi
    else
        driver="$SCRIPT_DIR/driver_m2_a64.asm"
        mode="$A64_MODE"
        if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
            runner=("${A64_RUNNER[@]}")
        fi
    fi

    if [ -z "$mode" ]; then
        echo "FAIL [$target]: no native or qemu runner available on host $HOST_ARCH"
        return 1
    fi

    local bin="$TMP/driver_m2_${target}"
    "$KY" build --target "$target" -I "$ROOT" "$driver" -o "$bin"
    chmod +x "$bin"

    local out_file="$TMP/out_${target}.txt"
    if [ "${#runner[@]}" -gt 0 ]; then
        "${runner[@]}" "$bin" >"$out_file" 2>&1
    else
        "$bin" >"$out_file" 2>&1
    fi

    echo "--- [$target ($mode)] milestone-2 fixtures (bb_push_u8, call_leaf, make_node) ---"
    sed "s/^/  [$target ($mode)] /" "$out_file"

    local c
    for c in "${CASES[@]}"; do
        if ! grep -qx "PASS $c" "$out_file"; then
            echo "  [$target ($mode)] FAIL: missing PASS $c"
            return 1
        fi
    done
}

echo "=== Portable Milestone 2 Runtime Verification ==="
run_m2_target sysv_x64
run_m2_target aapcs64
echo "RESULT: PASS"
