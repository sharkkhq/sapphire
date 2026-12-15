#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-/tmp/opencode/sapphire_s2}"
[ -x "$SAPPHIRE" ] || SAPPHIRE="./sapphire"
DEFOGGER="${DEFOGGER:-/tmp/opencode/defogger_new}"
[ -x "$DEFOGGER" ] || DEFOGGER="./defogger"
HYDRO="./hydro"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_167.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== Issue #167: Hydro Provenance (@loc / @hydro-local -> Defogger) & Portable hydro test ==="

# ---------------------------------------------------------------------------
# 1. Build ./hydro (sysv_x64) and verify // @loc + // @hydro-local -> Defogger
# ---------------------------------------------------------------------------
echo "--- 1. Hydro @loc & @hydro-local provenance -> Sapphire --defogger -> Defogger locals ---"

cat > "$TMP/prov_demo.hydro" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys

asm [=[
org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss_end)

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		a0 = 10
		a1 = 20
		invoke compute_sum
		a0 = 0
		sys_trap lsys.SYS_EXIT_GROUP
	end
]=]

export function compute_sum(n: u64, stride: u64): u64
    local acc: u64 = 0
    local i: u64 = 0
    local arr: [4]u64
    arr[0] = stride
    while i < n do
        acc += i * stride
        i += 1
    end
    return acc + arr[0]
end

asm [=[
_text_end:
align 0x1000
_bss_end:
]=]
EOF

"$HYDRO" compile -t sysv_x64 "$TMP/prov_demo.hydro" -o "$TMP/prov_demo.asm"

# Verify exact // @loc and // @hydro-local comment formats
grep -q "^// @loc $TMP/prov_demo\.hydro:20$" "$TMP/prov_demo.asm" \
    || { echo "FAIL: missing function // @loc comment"; cat "$TMP/prov_demo.asm"; exit 1; }
grep -q "^// @hydro-local compute_sum n u64 $TMP/prov_demo\.hydro 20 " "$TMP/prov_demo.asm" \
    || { echo "FAIL: missing // @hydro-local for param n"; cat "$TMP/prov_demo.asm"; exit 1; }
grep -q "^// @hydro-local compute_sum stride u64 $TMP/prov_demo\.hydro 20 " "$TMP/prov_demo.asm" \
    || { echo "FAIL: missing // @hydro-local for param stride"; cat "$TMP/prov_demo.asm"; exit 1; }
grep -q "^// @hydro-local compute_sum acc u64 $TMP/prov_demo\.hydro 21 " "$TMP/prov_demo.asm" \
    || { echo "FAIL: missing // @hydro-local for local acc"; cat "$TMP/prov_demo.asm"; exit 1; }
grep -q "^// @hydro-local compute_sum arr \[4\]u64 $TMP/prov_demo\.hydro 23 0 0 " "$TMP/prov_demo.asm" \
    || { echo "FAIL: missing stack-homed // @hydro-local for array local arr"; cat "$TMP/prov_demo.asm"; exit 1; }
echo "  PASS: hydro compile emitted exact // @loc and // @hydro-local comments"

# Assemble with Sapphire --defogger to produce .defogger sidecar
"$SAPPHIRE" build --target sysv_x64 --defogger "$TMP/prov_demo.defogger" "$TMP/prov_demo.asm" -o "$TMP/prov_demo.bin"
chmod +x "$TMP/prov_demo.bin"

# Query Defogger `locals compute_sum` on the real sidecar!
DFG_OUT="$("$DEFOGGER" -g "$TMP/prov_demo.defogger" -e "locals compute_sum" -e "quit" 2>&1)"
printf '%s\n' "$DFG_OUT" | grep -q "n: u64" \
    || { echo "FAIL: defogger locals missing 'n: u64'"; printf '%s\n' "$DFG_OUT"; exit 1; }
printf '%s\n' "$DFG_OUT" | grep -q "stride: u64" \
    || { echo "FAIL: defogger locals missing 'stride: u64'"; printf '%s\n' "$DFG_OUT"; exit 1; }
printf '%s\n' "$DFG_OUT" | grep -q "acc: u64" \
    || { echo "FAIL: defogger locals missing 'acc: u64'"; printf '%s\n' "$DFG_OUT"; exit 1; }
printf '%s\n' "$DFG_OUT" | grep -q "arr: \[4\]u64" \
    || { echo "FAIL: defogger locals missing 'arr: [4]u64'"; printf '%s\n' "$DFG_OUT"; exit 1; }
printf '%s\n' "$DFG_OUT" | grep -q "prov_demo\.hydro:20" \
    || { echo "FAIL: defogger locals missing 'prov_demo.hydro:20'"; printf '%s\n' "$DFG_OUT"; exit 1; }
printf '%s\n' "$DFG_OUT" | grep -q "prov_demo\.hydro:23" \
    || { echo "FAIL: defogger locals missing 'prov_demo.hydro:23'"; printf '%s\n' "$DFG_OUT"; exit 1; }
echo "  PASS: defogger locals compute_sum printed exact Hydro names, types, locations, and .hydro:<line>"

# ---------------------------------------------------------------------------
# 2. Portable `hydro test` subcommand (sysv_x64 native + aapcs64 QEMU + --filter)
# ---------------------------------------------------------------------------
echo "--- 2. Portable hydro test (--target sysv_x64,aapcs64, recursive discovery, --filter) ---"

mkdir -p "$TMP/suite/sub" "$TMP/suite/.hidden"

cat > "$TMP/suite/test_alpha.hydro" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys

asm [=[
org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss_end)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke check_alpha
		a0 := r0
		sys_trap lsys.SYS_EXIT_GROUP
	end
]=]

export function check_alpha(): u64
    local x: u64 = 19 + 23
    if x == 42 then
        return 0
    end
    return 1
end

asm [=[
_text_end:
align 0x1000
_bss_end:
]=]
EOF

cat > "$TMP/suite/sub/beta_test.hydro" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys

asm [=[
org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss_end)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke check_beta
		a0 := r0
		sys_trap lsys.SYS_EXIT_GROUP
	end
]=]

export function check_beta(): u64
    local s: u64 = 0
    local i: u64 = 1
    while i <= 5 do
        s += i
        i += 1
    end
    if s == 15 then
        return 0
    end
    return 2
end

asm [=[
_text_end:
align 0x1000
_bss_end:
]=]
EOF

# Non-test file and hidden dir test file must be ignored by discovery
cat > "$TMP/suite/helper.hydro" <<'EOF'
export function unused(): u64
    return 0
end
EOF

cat > "$TMP/suite/.hidden/test_ignored.hydro" <<'EOF'
syntax error should never be compiled!
EOF

TEST_OUT="$("$HYDRO" test "$TMP/suite" --target sysv_x64,aapcs64)"
printf '%s\n' "$TEST_OUT"
printf '%s\n' "$TEST_OUT" | grep -q "PASS  sysv_x64  $TMP/suite/test_alpha.hydro" \
    || { echo "FAIL: missing PASS sysv_x64 test_alpha.hydro"; exit 1; }
printf '%s\n' "$TEST_OUT" | grep -q "PASS  aapcs64  $TMP/suite/test_alpha.hydro" \
    || { echo "FAIL: missing PASS aapcs64 test_alpha.hydro"; exit 1; }
printf '%s\n' "$TEST_OUT" | grep -q "PASS  sysv_x64  $TMP/suite/sub/beta_test.hydro" \
    || { echo "FAIL: missing PASS sysv_x64 sub/beta_test.hydro"; exit 1; }
printf '%s\n' "$TEST_OUT" | grep -q "PASS  aapcs64  $TMP/suite/sub/beta_test.hydro" \
    || { echo "FAIL: missing PASS aapcs64 sub/beta_test.hydro"; exit 1; }
printf '%s\n' "$TEST_OUT" | grep -q "^# test summary: 4 passed, 0 failed, 0 skipped$" \
    || { echo "FAIL: unexpected test summary"; exit 1; }
echo "  PASS: hydro test discovered test_*.hydro + *_test.hydro recursively and passed on sysv_x64 + aapcs64"

# Test --filter
FLT_OUT="$("$HYDRO" test "$TMP/suite" --target sysv_x64,aapcs64 --filter beta)"
printf '%s\n' "$FLT_OUT" | grep -q "beta_test.hydro" \
    || { echo "FAIL: --filter beta did not run beta_test.hydro"; exit 1; }
if printf '%s\n' "$FLT_OUT" | grep -q "test_alpha.hydro"; then
    echo "FAIL: --filter beta unexpectedly ran test_alpha.hydro"
    exit 1
fi
printf '%s\n' "$FLT_OUT" | grep -q "^# test summary: 2 passed, 0 failed, 0 skipped$" \
    || { echo "FAIL: unexpected filtered summary"; exit 1; }
echo "  PASS: hydro test --filter beta ran only matching tests (2 passed, 0 failed, 0 skipped)"

echo "=== ALL ISSUE #167 HYDRO TOOLING TESTS PASSED ==="
