#!/usr/bin/env bash
# tests/hydro/test_opt_m4b.sh — Milestone 4B Store-RHS Cast Elision Verification Suite
# Covers:
#   - classify_simple_store_rhs zero-spill cast store (`dst[off + 1] = g as u8` -> 0 spills, no zext8)
#   - expr_store_rhs trailing normalization skip (`dst[off] = (val >> 8) as u8`, `s.b = (val >> 8) as u8` -> no zext8)
#   - general scalar-store path (`local p: Pair; p.b = x as u8` -> no zext8, no extra address spill)
#   - negative adversarial cases: widening/sign-extending casts and float->int casts MUST keep conversions
#     (`dst32[i] = b_u8 as u32` keeps zext8, `dst32[i] = s_i8 as i32` keeps sext8,
#      `dst32[i] = (x as u8) as u32` keeps zext8, `dst32[i] = f as u32` keeps float conversion)
#   - byte-identical hydro_x64 / hydro_a64 emission, strict portable contracts, dual-arch runtime execution
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_opt_m4b.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Build hydro_x64 + hydro_a64 ==="
HYDRO_X64="$TMP/hydro_x64"
HYDRO_A64="$TMP/hydro_a64"
"$SAP" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
"$SAP" build --target aapcs64  tools/hydro/hydro.asm -o "$HYDRO_A64"
chmod +x "$HYDRO_X64" "$HYDRO_A64"

echo "=== 2. Compile M4B Positive + Negative Suite ==="
cat > "$TMP/m4b.hydro" <<'EOF'
module_version 1, 0, 0

export struct Pair
	a: u64
	b: u8
end

// Positive: classify_simple_store_rhs zero-spill runtime indexed store with cast RHS
export function pos_store_byte(dst: *u8, off: u64, g: u64): u64
	dst[off + 1] = g as u8
	return 0
end

// Positive: expr_store_rhs skips redundant zext8 after (val >> 8) as u8
export function pos_store_shift(dst: *u8, off: u64, val: u64): u64
	dst[off] = (val >> 8) as u8
	return 0
end

// Positive: fused base+off struct field store (expr_store_rhs)
export function pos_field_shift(s: *Pair, val: u64): u64
	s.b = (val >> 8) as u8
	return 0
end

// Positive: fused base+off simple cast RHS
export function pos_struct_field(s: *Pair, g: u64): u64
	s.b = g as u8
	return 0
end

// Positive: general scalar-store path (local struct field, non-register base)
export function pos_local_struct(x: u64): u64
	local p: Pair = { a = 0, b = 0 }
	p.b = x as u8
	return p.b as u64
end

// Positive: local array indexed store (expr_store_rhs on core memory path)
export function pos_local_array(x: u64, off: u64): u64
	local arr: [8]u8
	arr[off + 1] = x as u8
	return arr[off + 1] as u64
end

// Negative: u8 -> u32 widening requires zext8 (must NOT elide)
export function neg_u8_u32(dst: *u32, i: u64, b: u8): u64
	dst[i] = b as u32
	return 0
end

// Negative: i8 -> i32 widening requires sext8 (must NOT elide)
export function neg_i8_i32(dst: *i32, i: u64, s: i8): u64
	dst[i] = s as i32
	return 0
end

// Negative: float -> u32 requires conversion instructions (must NOT elide)
export function neg_float_u32(dst: *u32, i: u64, f: f32): u64
	dst[i] = f as u32
	return 0
end

// Negative: explicit narrowing cast then widening cast must keep inner zext8
export function neg_u64_u8_u32(dst: *u32, i: u64, x: u64): u64
	dst[i] = (x as u8) as u32
	return 0
end

export function hydro_main(): u64
	local buf: [8]u8
	buf[0] = 0
	buf[1] = 0
	buf[2] = 0
	pos_store_byte(&buf[0], 0, 0x1234)
	if buf[1] ~= 0x34 then return 1 end
	pos_store_shift(&buf[0], 2, 0xABCD)
	if buf[2] ~= 0xAB then return 2 end
	local p: Pair = { a = 0, b = 0 }
	pos_field_shift(&p, 0x5678)
	if p.b ~= 0x56 then return 3 end
	p.b = 0
	pos_struct_field(&p, 0x9A)
	if p.b ~= 0x9A then return 4 end
	if pos_local_struct(0x1234) ~= 0x34 then return 5 end
	if pos_local_array(0x1234, 0) ~= 0x34 then return 6 end
	local u: [4]u32
	neg_u8_u32(&u[0], 1, 200 as u8)
	if u[1] ~= 200 then return 7 end
	local si: [2]i32
	neg_i8_i32(&si[0], 1, (200 as i8))
	if si[1] ~= -56 then return 8 end
	neg_float_u32(&u[0], 2, 7.0)
	if u[2] ~= 7 then return 9 end
	neg_u64_u8_u32(&u[0], 3, 0x1234)
	if u[3] ~= 0x34 then return 10 end
	return 42
end
EOF

run_x64 "$HYDRO_X64" compile --reproducible "$TMP/m4b.hydro" -o "$TMP/m4b_x64.asm"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$HYDRO_A64" compile --reproducible "$TMP/m4b.hydro" -o "$TMP/m4b_a64.asm"
	cmp "$TMP/m4b_x64.asm" "$TMP/m4b_a64.asm"
	echo "  PASS: hydro_x64 and hydro_a64 emit byte-identical m4b.asm"
else
	echo "  PASS: hydro_x64 compiled m4b.asm (hydro_a64 build verified; qemu-aarch64 not on PATH)"
fi

cp "$TMP/m4b_x64.asm" "$TMP/m4b.asm"
cp "$TMP/m4b_x64.asm" "$TMP/prog.asm"

echo "=== 3. Strict Contracts on All Portable ABIs ==="
"$SAP" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/m4b.asm" >/dev/null
echo "  PASS: m4b.asm proven on sysv_x64, aapcs64, darwin_a64 (0 violations)"

echo "=== 4. Codegen Assertions (Positive Elision + Negative Preserved Normalization) ==="
python3 - "$TMP/m4b.asm" <<'PY'
import re, sys
asm = open(sys.argv[1]).read()

def get_fn(name):
    m = re.search(rf"^{re.escape(name)}:\n(.*?)(?=\n[a-zA-Z_][a-zA-Z0-9_]*:\n|\n// @hydro-provenance)", asm, re.S | re.M)
    assert m, f"missing function {name}"
    return m.group(1)

# Positive: zero frame.e spills and no zext8
b = get_fn("pos_store_byte")
assert "frame.e" not in b, f"FAIL: pos_store_byte still spills expression slots:\n{b}"
assert "zext8" not in b, f"FAIL: pos_store_byte still emits zext8:\n{b}"
assert "mem8[" in b and "+= 1" in b, f"FAIL: pos_store_byte unexpected codegen:\n{b}"

b = get_fn("pos_store_shift")
assert "zext8" not in b, f"FAIL: pos_store_shift still emits zext8:\n{b}"
assert ">>= 8" in b and "mem8[" in b, f"FAIL: pos_store_shift unexpected codegen:\n{b}"

b = get_fn("pos_field_shift")
assert "zext8" not in b, f"FAIL: pos_field_shift still emits zext8:\n{b}"
assert ">>= 8" in b and "mem8[" in b, f"FAIL: pos_field_shift unexpected codegen:\n{b}"

b = get_fn("pos_struct_field")
assert "zext8" not in b, f"FAIL: pos_struct_field still emits zext8:\n{b}"
assert "mem8[" in b, f"FAIL: pos_struct_field unexpected codegen:\n{b}"

b = get_fn("pos_local_struct")
assert "zext8" not in b, f"FAIL: pos_local_struct still emits zext8:\n{b}"
assert b.count("frame.e0] = t0") <= 1, f"FAIL: pos_local_struct still spills address per store:\n{b}"

b = get_fn("pos_local_array")
assert "zext8" not in b, f"FAIL: pos_local_array still emits zext8:\n{b}"

# Negative: conversions must be preserved
b = get_fn("neg_u8_u32")
assert "zext8" in b, f"FAIL: neg_u8_u32 lost zext8:\n{b}"
assert "mem32[" in b, f"FAIL: neg_u8_u32 missing mem32 store:\n{b}"

b = get_fn("neg_i8_i32")
assert "sext8" in b, f"FAIL: neg_i8_i32 lost sext8:\n{b}"
assert "mem32[" in b, f"FAIL: neg_i8_i32 missing mem32 store:\n{b}"

b = get_fn("neg_float_u32")
assert ("cvttss2si" in b or "fcvtzs" in b), f"FAIL: neg_float_u32 lost float->int conversion:\n{b}"
assert "mem32[" in b, f"FAIL: neg_float_u32 missing mem32 store:\n{b}"

b = get_fn("neg_u64_u8_u32")
assert "zext8" in b, f"FAIL: neg_u64_u8_u32 lost zext8:\n{b}"

print("  PASS: positive cast stores elide redundant zext/normalization; adversarial casts keep conversions")
PY

echo "=== 5. Dual-Arch Runtime Execution (sysv_x64 native + aapcs64 QEMU) ==="
"$SAP" build --target sysv_x64 -I "$TMP" "$ROOT/tests/hydro/fixtures/harness.asm" -o "$TMP/m4b_x64_bin"
"$SAP" build --target aapcs64  -I "$TMP" "$ROOT/tests/hydro/fixtures/harness.asm" -o "$TMP/m4b_a64_bin"
chmod +x "$TMP/m4b_x64_bin" "$TMP/m4b_a64_bin"

set +e
run_x64 "$TMP/m4b_x64_bin"; RC_X64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: m4b_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	set +e
	run_a64 "$TMP/m4b_a64_bin"; RC_A64=$?
	set -e
	[ "$RC_A64" -eq 42 ] || { echo "FAIL: m4b_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
	echo "  PASS: m4b_x64 == 42 and m4b_a64 == 42"
else
	echo "  PASS: m4b_x64 == 42 (aapcs64 build verified; qemu-aarch64 not on PATH)"
fi

echo "=== ALL M4B STORE-RHS CAST OPTIMIZATION TESTS PASSED ==="
