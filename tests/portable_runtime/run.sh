#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
SEED="./bootstrap/sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_portable_rt.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

CASES=(empty sapphire high_bytes nul_before_guard sole_nul_before_guard)

EXPECTED_X64_HEX="4889fe0fb6164885d2740c4883c6010fb6164885d275f44829fe4889f0c3"
EXPECTED_A64_HEX="e10300aa22004039820000b42104009122004039c2ffffb5210000cbe00301aac0035fd6"

IMPL_FILE=""
SELF_TEST=0

usage() {
    cat <<EOF
Usage: $0 [--impl <file.asm>] [--self-test]
  (default)           Verify native golden bytes and run both targets against native goldens.
  --impl <file.asm>   Run both targets against <file.asm> (must define top-level \`strlen:\`).
  --self-test         Assert harness catches broken goldens (off-by-one + guard-page overrun).
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --impl)
            if [ $# -lt 2 ]; then
                echo "FAIL: --impl requires a file path" >&2
                exit 2
            fi
            IMPL_FILE="$2"
            shift 2
            ;;
        --self-test)
            SELF_TEST=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "FAIL: unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# Resolve target execution runners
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

hex_of() {
    od -An -tx1 "$1" | tr -d ' \n'
}

dump_hex_spaced() {
    od -An -tx1 -v "$1" | sed 's/^ */  /'
}

verify_goldens() {
    echo "=== Golden Byte Verification ==="
    local g_x64="$SCRIPT_DIR/golden_x64.asm"
    local g_a64="$SCRIPT_DIR/golden_a64.asm"

    # x86-64 golden: assemble with ./sapphire and ./bootstrap/sapphire
    "$KY"   build --target x86 "$g_x64" -o "$TMP/g_x64_sh.bin"
    "$SEED" build --target x86 "$g_x64" -o "$TMP/g_x64_c17.bin"
    if ! cmp -s "$TMP/g_x64_sh.bin" "$TMP/g_x64_c17.bin"; then
        echo "FAIL: x86-64 golden differs between ./sapphire and ./bootstrap/sapphire"
        return 1
    fi
    local sz_x64 hex_x64
    sz_x64="$(wc -c < "$TMP/g_x64_sh.bin")"
    hex_x64="$(hex_of "$TMP/g_x64_sh.bin")"
    if [ "$sz_x64" -ne 30 ] || [ "$hex_x64" != "$EXPECTED_X64_HEX" ]; then
        echo "FAIL: x86-64 golden bytes mismatch (size=$sz_x64, expected 30)"
        echo "  got:      $hex_x64"
        echo "  expected: $EXPECTED_X64_HEX"
        return 1
    fi
    echo "PASS [golden_x64]: 30 bytes; ./sapphire == ./bootstrap/sapphire --target x86 == docs/portable-assembly.md table"
    echo "  cmd: ./sapphire build --target x86 tests/portable_runtime/golden_x64.asm vs ./bootstrap/sapphire build --target x86"
    dump_hex_spaced "$TMP/g_x64_sh.bin"

    # AArch64 golden: assemble with ./sapphire and ./bootstrap/sapphire, compare with src/sys.asm's strlen
    "$KY"   build --target aarch64 "$g_a64" -o "$TMP/g_a64_sh.bin"
    "$SEED" build --target aarch64 "$g_a64" -o "$TMP/g_a64_c17.bin"
    if ! cmp -s "$TMP/g_a64_sh.bin" "$TMP/g_a64_c17.bin"; then
        echo "FAIL: AArch64 golden differs between ./sapphire and ./bootstrap/sapphire"
        return 1
    fi

    # Extract strlen from src/sys.asm directly and assemble with both assemblers
    awk '/^strlen:/,/^    end$/' "$ROOT/src/sys.asm" > "$TMP/sys_strlen.asm"
    "$KY"   build --target aapcs64 "$TMP/sys_strlen.asm" -o "$TMP/sys_a64_sh.bin"
    "$SEED" build --target aapcs64 "$TMP/sys_strlen.asm" -o "$TMP/sys_a64_c17.bin"
    if ! cmp -s "$TMP/g_a64_sh.bin" "$TMP/sys_a64_sh.bin" || ! cmp -s "$TMP/g_a64_sh.bin" "$TMP/sys_a64_c17.bin"; then
        echo "FAIL: AArch64 golden differs from src/sys.asm strlen"
        return 1
    fi
    local sz_a64 hex_a64
    sz_a64="$(wc -c < "$TMP/g_a64_sh.bin")"
    hex_a64="$(hex_of "$TMP/g_a64_sh.bin")"
    if [ "$sz_a64" -ne 36 ] || [ "$hex_a64" != "$EXPECTED_A64_HEX" ]; then
        echo "FAIL: AArch64 golden bytes mismatch (size=$sz_a64, expected 36)"
        echo "  got:      $hex_a64"
        echo "  expected: $EXPECTED_A64_HEX"
        return 1
    fi
    echo "PASS [golden_a64]: 36 bytes; ./sapphire == ./bootstrap/sapphire --target aarch64 == src/sys.asm strlen"
    echo "  cmd: ./sapphire build --target aarch64 tests/portable_runtime/golden_a64.asm vs ./bootstrap/sapphire + src/sys.asm extract"
    dump_hex_spaced "$TMP/g_a64_sh.bin"
}

# Build and execute one target driver with a given strlen implementation file.
# Sets global LAST_RC and LAST_OUT.
LAST_RC=0
LAST_OUT=""
LAST_BUILD_FAILED=0

run_target() {
    local target="$1"       # sysv_x64 | aapcs64
    local impl_path="$2"
    local label="$3"        # display tag

    LAST_RC=0
    LAST_OUT=""
    LAST_BUILD_FAILED=0

    local driver mode
    local -a runner=()
    if [ "$target" = "sysv_x64" ]; then
        driver="$SCRIPT_DIR/driver_x64.asm"
        mode="$X64_MODE"
        if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
            runner=("${X64_RUNNER[@]}")
        fi
    else
        driver="$SCRIPT_DIR/driver_a64.asm"
        mode="$A64_MODE"
        if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
            runner=("${A64_RUNNER[@]}")
        fi
    fi

    if [ -z "$mode" ]; then
        echo "FAIL [$target]: no native or qemu runner available on host $HOST_ARCH"
        LAST_RC=127
        return 1
    fi

    local stage="$TMP/stage_${target}_${label}"
    mkdir -p "$stage/inc"
    cp "$impl_path" "$stage/inc/strlen_impl.asm"

    local impl_dir
    impl_dir="$(cd "$(dirname "$impl_path")" && pwd)"
    local bin="$stage/driver"
    local asm_err="$stage/asm.err"

    if ! "$KY" build --target "$target" -I "$stage/inc" -I "$impl_dir" -I "$ROOT" "$driver" -o "$bin" 2>"$asm_err"; then
        echo "FAIL [$target ($mode)] assembly failed for $impl_path:"
        sed 's/^/  /' "$asm_err"
        LAST_BUILD_FAILED=1
        LAST_RC=2
        return 1
    fi
    chmod +x "$bin"

    local out_file="$stage/run.out"
    set +e
    if [ "${#runner[@]}" -gt 0 ]; then
        (ulimit -c 0 2>/dev/null || true; exec "${runner[@]}" "$bin") >"$out_file" 2>&1
    else
        (ulimit -c 0 2>/dev/null || true; exec "$bin") >"$out_file" 2>&1
    fi
    LAST_RC=$?
    set -e
    LAST_OUT="$(cat "$out_file")"

    echo "--- [$target ($mode)] impl=$impl_path ---"
    if [ -n "$LAST_OUT" ]; then
        printf '%s\n' "$LAST_OUT" | sed "s/^/  [$target ($mode)] /"
    fi

    if [ "$LAST_RC" -eq 0 ]; then
        # Ensure every expected case printed PASS
        local c
        for c in "${CASES[@]}"; do
            if ! printf '%s\n' "$LAST_OUT" | grep -qx "PASS $c"; then
                echo "  [$target ($mode)] FAIL $c: missing PASS line"
                LAST_RC=1
                return 1
            fi
        done
        return 0
    fi

    if [ "$LAST_RC" -eq 139 ]; then
        # SIGSEGV (128 + 11): identify which case faulted
        local completed fault_case
        completed="$(printf '%s\n' "$LAST_OUT" | grep -cE '^(PASS|FAIL) ' || true)"
        if [ "$completed" -lt "${#CASES[@]}" ]; then
            fault_case="${CASES[$completed]}"
        else
            fault_case="unknown"
        fi
        echo "  [$target ($mode)] FAIL $fault_case: SIGSEGV (exit 139 — guard-page overrun)"
    else
        echo "  [$target ($mode)] FAIL: driver exited with status $LAST_RC"
    fi
    return 1
}

run_self_test() {
    echo "=== Self-Test: Proving Harness Detects Broken Implementations ==="
    local st_fail=0

    # 1. Off-by-one (x86-64): must fail with non-zero (not SIGSEGV) and report wrong length
    if run_target sysv_x64 "$SCRIPT_DIR/negative/off_by_one_x64.asm" "neg_obo_x64"; then
        echo "SELF-TEST FAIL: off_by_one_x64 unexpectedly passed!"
        st_fail=1
    elif [ "$LAST_BUILD_FAILED" -ne 0 ]; then
        echo "SELF-TEST FAIL: off_by_one_x64 failed to assemble"
        st_fail=1
    elif [ "$LAST_RC" -ne 1 ] || ! printf '%s\n' "$LAST_OUT" | grep -q "FAIL .*wrong length"; then
        echo "SELF-TEST FAIL: off_by_one_x64 expected exit=1 + wrong length, got rc=$LAST_RC"
        st_fail=1
    else
        echo "SELF-TEST PASS: sysv_x64 caught off_by_one (rc=$LAST_RC, wrong length reported)"
    fi

    # 2. Off-by-one (AArch64): must fail with non-zero (not SIGSEGV) and report wrong length
    if run_target aapcs64 "$SCRIPT_DIR/negative/off_by_one_a64.asm" "neg_obo_a64"; then
        echo "SELF-TEST FAIL: off_by_one_a64 unexpectedly passed!"
        st_fail=1
    elif [ "$LAST_BUILD_FAILED" -ne 0 ]; then
        echo "SELF-TEST FAIL: off_by_one_a64 failed to assemble"
        st_fail=1
    elif [ "$LAST_RC" -ne 1 ] || ! printf '%s\n' "$LAST_OUT" | grep -q "FAIL .*wrong length"; then
        echo "SELF-TEST FAIL: off_by_one_a64 expected exit=1 + wrong length, got rc=$LAST_RC"
        st_fail=1
    else
        echo "SELF-TEST PASS: aapcs64 caught off_by_one (rc=$LAST_RC, wrong length reported)"
    fi

    # 3. Guard-page overrun (x86-64): must fail specifically with SIGSEGV (139) on nul_before_guard
    if run_target sysv_x64 "$SCRIPT_DIR/negative/overrun_x64.asm" "neg_ovr_x64"; then
        echo "SELF-TEST FAIL: overrun_x64 unexpectedly passed!"
        st_fail=1
    elif [ "$LAST_BUILD_FAILED" -ne 0 ]; then
        echo "SELF-TEST FAIL: overrun_x64 failed to assemble"
        st_fail=1
    elif [ "$LAST_RC" -ne 139 ]; then
        echo "SELF-TEST FAIL: overrun_x64 expected SIGSEGV (rc=139), got rc=$LAST_RC"
        st_fail=1
    elif ! printf '%s\n' "$LAST_OUT" | grep -qx "PASS high_bytes" || printf '%s\n' "$LAST_OUT" | grep -qx "PASS nul_before_guard"; then
        echo "SELF-TEST FAIL: overrun_x64 did not fault specifically on nul_before_guard"
        st_fail=1
    else
        echo "SELF-TEST PASS: sysv_x64 caught guard-page overrun on nul_before_guard (SIGSEGV, rc=139)"
    fi

    # 4. Guard-page overrun (AArch64): must fail specifically with SIGSEGV (139) on nul_before_guard
    if run_target aapcs64 "$SCRIPT_DIR/negative/overrun_a64.asm" "neg_ovr_a64"; then
        echo "SELF-TEST FAIL: overrun_a64 unexpectedly passed!"
        st_fail=1
    elif [ "$LAST_BUILD_FAILED" -ne 0 ]; then
        echo "SELF-TEST FAIL: overrun_a64 failed to assemble"
        st_fail=1
    elif [ "$LAST_RC" -ne 139 ]; then
        echo "SELF-TEST FAIL: overrun_a64 expected SIGSEGV (rc=139), got rc=$LAST_RC"
        st_fail=1
    elif ! printf '%s\n' "$LAST_OUT" | grep -qx "PASS high_bytes" || printf '%s\n' "$LAST_OUT" | grep -qx "PASS nul_before_guard"; then
        echo "SELF-TEST FAIL: overrun_a64 did not fault specifically on nul_before_guard"
        st_fail=1
    else
        echo "SELF-TEST PASS: aapcs64 caught guard-page overrun on nul_before_guard (SIGSEGV, rc=139)"
    fi

    if [ "$st_fail" -ne 0 ]; then
        echo "SELF-TEST RESULT: FAIL"
        return 1
    fi
    echo "SELF-TEST RESULT: PASS (all 4 negative checks detected as expected)"
    return 0
}

if [ "$SELF_TEST" -eq 1 ]; then
    run_self_test
    exit $?
fi

OVERALL=0

if [ -n "$IMPL_FILE" ]; then
    if [ ! -f "$IMPL_FILE" ]; then
        echo "FAIL: --impl file not found: $IMPL_FILE" >&2
        exit 2
    fi
    echo "=== Portable Runtime Verification (--impl $IMPL_FILE) ==="
    run_target sysv_x64 "$IMPL_FILE" "impl" || OVERALL=1
    run_target aapcs64  "$IMPL_FILE" "impl" || OVERALL=1
else
    verify_goldens || OVERALL=1
    echo "=== Portable Runtime Verification (default native goldens) ==="
    run_target sysv_x64 "$SCRIPT_DIR/golden_x64.asm" "golden" || OVERALL=1
    run_target aapcs64  "$SCRIPT_DIR/golden_a64.asm" "golden" || OVERALL=1
fi

if [ "$OVERALL" -ne 0 ]; then
    echo "RESULT: FAIL"
    exit 1
fi
echo "RESULT: PASS"
exit 0
