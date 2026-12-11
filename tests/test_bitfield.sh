#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_bitfield.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

pass() {
	PASS=$((PASS + 1))
	echo "  [PASS] $1"
}

fail() {
	FAIL=$((FAIL + 1))
	echo "  [FAIL] $1"
}

expect_fail() {
	local name="$1"
	local file="$2"
	local pattern="$3"
	local out
	if out=$("$SAPPHIRE" build --target sysv_x64 "$file" -o "$TMP/neg.bin" 2>&1); then
		fail "$name (unexpectedly succeeded)"
	elif echo "$out" | grep -qiE "$pattern"; then
		pass "$name"
	else
		fail "$name (failed, but output did not match /$pattern/: $out)"
	fi
}

echo "=== Issue #102 Zero-Byte Bitfield Declarations Suite ==="

# ---------------------------------------------------------------------------
# 1. Imported module with u8/u16/u32/u64 bitfields (must emit 0 bytes!)
# ---------------------------------------------------------------------------
cat > "$TMP/defs.asm" <<'ASM'
LO = 2
HI = 5
ASM

cat > "$TMP/regs.asm" <<'ASM'
import "defs.asm" as defs

// Blank lines and comments inside bitfield
bitfield XhciPortSc, u32
	ccs:   0
	ped:   1
	pr:    4
	pls:   5..8

	pp:    9
	speed: 10..13
end

bitfield Flags8, u8
	low:  0
	mid:  2..4
	high: 7
end

bitfield Ctrl16, u16
	MODE:      0..3
	PortSpeed: 8..11
	en:        15
end

bitfield Full64, u64
	raw: 0..63
end

bitfield Split64, u64
	lo:   0
	mid:  31..32
	high: 63
end

bitfield Empty16, u16
end

BASE = 4
bitfield ExprBf, u32
	a: 1 + 1
	b: BASE..BASE + 3
	c: (10 - 2)..(10 + 1)
	d: defs.LO + 14 .. defs.HI + 14
end
ASM

# Zero-byte import check
cat > "$TMP/zero_bytes.asm" <<'ASM'
import "regs.asm" as regs
ASM

# Positive assertions + emitted constant table check
cat > "$TMP/pos_all.asm" <<'ASM'
import "regs.asm" as regs

// Local bitfield + inactive if_const nesting check
if_const 0
	bitfield Inactive, u32
		x: 0..31
	end
end

bitfield LocalReg, u32
	bit0: 0
	nibble: 4..7
end

// XhciPortSc (imported)
assert regs.XhciPortSc.WIDTH == 32
assert regs.XhciPortSc.SIZE == 4
assert regs.XhciPortSc.CCS_SHIFT == 0
assert regs.XhciPortSc.CCS_BITS == 1
assert regs.XhciPortSc.CCS_MASK == 0x1
assert regs.XhciPortSc.CCS_MAX == 1
assert regs.XhciPortSc.PED_SHIFT == 1
assert regs.XhciPortSc.PED_BITS == 1
assert regs.XhciPortSc.PED_MASK == 0x2
assert regs.XhciPortSc.PED_MAX == 1
assert regs.XhciPortSc.PR_SHIFT == 4
assert regs.XhciPortSc.PR_BITS == 1
assert regs.XhciPortSc.PR_MASK == 0x10
assert regs.XhciPortSc.PR_MAX == 1
assert regs.XhciPortSc.PLS_SHIFT == 5
assert regs.XhciPortSc.PLS_BITS == 4
assert regs.XhciPortSc.PLS_MASK == 0x1e0
assert regs.XhciPortSc.PLS_MAX == 0xf
assert regs.XhciPortSc.PP_SHIFT == 9
assert regs.XhciPortSc.PP_BITS == 1
assert regs.XhciPortSc.PP_MASK == 0x200
assert regs.XhciPortSc.PP_MAX == 1
assert regs.XhciPortSc.SPEED_SHIFT == 10
assert regs.XhciPortSc.SPEED_BITS == 4
assert regs.XhciPortSc.SPEED_MASK == 0x3c00
assert regs.XhciPortSc.SPEED_MAX == 0xf
assert regs.XhciPortSc.ALL_MASK == 0x3ff3

// Flags8 (u8)
assert regs.Flags8.WIDTH == 8
assert regs.Flags8.SIZE == 1
assert regs.Flags8.LOW_SHIFT == 0
assert regs.Flags8.LOW_BITS == 1
assert regs.Flags8.LOW_MASK == 0x01
assert regs.Flags8.LOW_MAX == 1
assert regs.Flags8.MID_SHIFT == 2
assert regs.Flags8.MID_BITS == 3
assert regs.Flags8.MID_MASK == 0x1c
assert regs.Flags8.MID_MAX == 7
assert regs.Flags8.HIGH_SHIFT == 7
assert regs.Flags8.HIGH_BITS == 1
assert regs.Flags8.HIGH_MASK == 0x80
assert regs.Flags8.HIGH_MAX == 1
assert regs.Flags8.ALL_MASK == 0x9d

// Ctrl16 (u16, uppercase & mixed-case field names)
assert regs.Ctrl16.WIDTH == 16
assert regs.Ctrl16.SIZE == 2
assert regs.Ctrl16.MODE_SHIFT == 0
assert regs.Ctrl16.MODE_BITS == 4
assert regs.Ctrl16.MODE_MASK == 0x000f
assert regs.Ctrl16.MODE_MAX == 0xf
assert regs.Ctrl16.PORTSPEED_SHIFT == 8
assert regs.Ctrl16.PORTSPEED_BITS == 4
assert regs.Ctrl16.PORTSPEED_MASK == 0x0f00
assert regs.Ctrl16.PORTSPEED_MAX == 0xf
assert regs.Ctrl16.EN_SHIFT == 15
assert regs.Ctrl16.EN_BITS == 1
assert regs.Ctrl16.EN_MASK == 0x8000
assert regs.Ctrl16.EN_MAX == 1
assert regs.Ctrl16.ALL_MASK == 0x8f0f

// Full64 (full-width 0..63 without 64-bit shift overflow)
assert regs.Full64.WIDTH == 64
assert regs.Full64.SIZE == 8
assert regs.Full64.RAW_SHIFT == 0
assert regs.Full64.RAW_BITS == 64
assert regs.Full64.RAW_MASK == 0xffffffffffffffff
assert regs.Full64.RAW_MAX == 0xffffffffffffffff
assert regs.Full64.ALL_MASK == 0xffffffffffffffff

// Split64 (bit 0, 31..32, bit 63)
assert regs.Split64.WIDTH == 64
assert regs.Split64.SIZE == 8
assert regs.Split64.LO_MASK == 0x1
assert regs.Split64.MID_SHIFT == 31
assert regs.Split64.MID_BITS == 2
assert regs.Split64.MID_MASK == 0x180000000
assert regs.Split64.MID_MAX == 3
assert regs.Split64.HIGH_SHIFT == 63
assert regs.Split64.HIGH_BITS == 1
assert regs.Split64.HIGH_MASK == 0x8000000000000000
assert regs.Split64.HIGH_MAX == 1
assert regs.Split64.ALL_MASK == 0x8000000180000001

// Empty16
assert regs.Empty16.WIDTH == 16
assert regs.Empty16.SIZE == 2
assert regs.Empty16.ALL_MASK == 0

// ExprBf (constant expressions in bounds)
assert regs.ExprBf.A_SHIFT == 2
assert regs.ExprBf.A_BITS == 1
assert regs.ExprBf.A_MASK == 0x4
assert regs.ExprBf.B_SHIFT == 4
assert regs.ExprBf.B_BITS == 4
assert regs.ExprBf.B_MASK == 0xf0
assert regs.ExprBf.C_SHIFT == 8
assert regs.ExprBf.C_BITS == 4
assert regs.ExprBf.C_MASK == 0xf00
assert regs.ExprBf.D_SHIFT == 16
assert regs.ExprBf.D_BITS == 4
assert regs.ExprBf.D_MASK == 0xf0000
assert regs.ExprBf.ALL_MASK == 0xf0ff4

// LocalReg
assert LocalReg.WIDTH == 32
assert LocalReg.SIZE == 4
assert LocalReg.BIT0_MASK == 0x1
assert LocalReg.NIBBLE_SHIFT == 4
assert LocalReg.NIBBLE_BITS == 4
assert LocalReg.NIBBLE_MASK == 0xf0
assert LocalReg.NIBBLE_MAX == 0xf
assert LocalReg.ALL_MASK == 0xf1

// Emit binary values to verify exact machine-level constant materialization
qword regs.XhciPortSc.PLS_MASK
qword regs.Full64.ALL_MASK
qword regs.Split64.HIGH_MASK
qword regs.Split64.ALL_MASK
ASM

TARGETS=(sysv_x64 aapcs64 darwin_a64 win64_x64)

for tgt in "${TARGETS[@]}"; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_bytes.asm" -o "$TMP/zb_${tgt}.bin"
	zb_sz=$(wc -c < "$TMP/zb_${tgt}.bin")
	if [ "$zb_sz" -eq 0 ]; then
		pass "zero bytes emitted on import ($tgt)"
	else
		fail "zero bytes emitted on import ($tgt): got $zb_sz bytes"
	fi

	"$SAPPHIRE" build --target "$tgt" "$TMP/pos_all.asm" -o "$TMP/pos_${tgt}.bin"
	python3 - "$TMP/pos_${tgt}.bin" <<'PY'
import struct, sys
data = open(sys.argv[1], "rb").read()
assert len(data) == 32, f"expected 32 bytes, got {len(data)}"
vals = struct.unpack("<4Q", data)
expected = (0x1e0, 0xffffffffffffffff, 0x8000000000000000, 0x8000000180000001)
assert vals == expected, f"got {tuple(hex(v) for v in vals)}, expected {tuple(hex(v) for v in expected)}"
PY
	pass "positive u8/u16/u32/u64 + expr + import + binary check ($tgt)"
done

# ---------------------------------------------------------------------------
# 2. Negative compile-time validation tests
# ---------------------------------------------------------------------------
cat > "$TMP/neg_ovlp_bit.asm" <<'ASM'
bitfield Bad, u32
	a: 3
	b: 3
end
ASM
expect_fail "reject overlapping single bit" "$TMP/neg_ovlp_bit.asm" "overlap"

cat > "$TMP/neg_ovlp_range.asm" <<'ASM'
bitfield Bad, u32
	a: 2..5
	b: 5..8
end
ASM
expect_fail "reject overlapping bit range" "$TMP/neg_ovlp_range.asm" "overlap"

cat > "$TMP/neg_inverted.asm" <<'ASM'
bitfield Bad, u32
	a: 8..5
end
ASM
expect_fail "reject inverted range (hi < lo)" "$TMP/neg_inverted.asm" "out of bounds|inverted"

cat > "$TMP/neg_lo_neg.asm" <<'ASM'
bitfield Bad, u32
	a: -1
end
ASM
expect_fail "reject negative bit index (lo < 0)" "$TMP/neg_lo_neg.asm" "out of bounds|inverted"

cat > "$TMP/neg_lo_neg_range.asm" <<'ASM'
bitfield Bad, u32
	a: -1..3
end
ASM
expect_fail "reject negative range start (-1..3)" "$TMP/neg_lo_neg_range.asm" "out of bounds|inverted"

cat > "$TMP/neg_oob_u8.asm" <<'ASM'
bitfield Bad, u8
	a: 8
end
ASM
expect_fail "reject bit 8 in u8" "$TMP/neg_oob_u8.asm" "out of bounds"

cat > "$TMP/neg_oob_u16.asm" <<'ASM'
bitfield Bad, u16
	a: 12..16
end
ASM
expect_fail "reject bit 16 in u16" "$TMP/neg_oob_u16.asm" "out of bounds"

cat > "$TMP/neg_oob_u32.asm" <<'ASM'
bitfield Bad, u32
	a: 32
end
ASM
expect_fail "reject bit 32 in u32" "$TMP/neg_oob_u32.asm" "out of bounds"

cat > "$TMP/neg_oob_u64.asm" <<'ASM'
bitfield Bad, u64
	a: 64
end
ASM
expect_fail "reject bit 64 in u64" "$TMP/neg_oob_u64.asm" "out of bounds"

cat > "$TMP/neg_oob_u64_range.asm" <<'ASM'
bitfield Bad, u64
	a: 0..64
end
ASM
expect_fail "reject 0..64 in u64" "$TMP/neg_oob_u64_range.asm" "out of bounds"

cat > "$TMP/neg_bad_width_u24.asm" <<'ASM'
bitfield Bad, u24
	a: 0
end
ASM
expect_fail "reject invalid backing width u24" "$TMP/neg_bad_width_u24.asm" "backing type|u8, u16, u32, or u64"

cat > "$TMP/neg_bad_width_i32.asm" <<'ASM'
bitfield Bad, i32
	a: 0
end
ASM
expect_fail "reject invalid backing width i32" "$TMP/neg_bad_width_i32.asm" "backing type|u8, u16, u32, or u64"

cat > "$TMP/neg_dup_field.asm" <<'ASM'
bitfield Bad, u32
	foo: 0
	foo: 1
end
ASM
expect_fail "reject duplicate field name" "$TMP/neg_dup_field.asm" "duplicate"

cat > "$TMP/neg_dup_case.asm" <<'ASM'
bitfield Bad, u32
	foo: 0
	FOO: 1
end
ASM
expect_fail "reject case-colliding duplicate field name" "$TMP/neg_dup_case.asm" "duplicate"

cat > "$TMP/neg_unclosed.asm" <<'ASM'
bitfield Bad, u32
	a: 0
ASM
expect_fail "reject unclosed bitfield before EOF" "$TMP/neg_unclosed.asm" "unterminated"

cat > "$TMP/neg_reserved_name.asm" <<'ASM'
bitfield bitfield, u32
	a: 0
end
ASM
expect_fail "reject reserved keyword as bitfield name" "$TMP/neg_reserved_name.asm" "malformed|reserved"

cat > "$TMP/neg_missing_width.asm" <<'ASM'
bitfield Bad
	a: 0
end
ASM
expect_fail "reject missing backing width" "$TMP/neg_missing_width.asm" "malformed"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
