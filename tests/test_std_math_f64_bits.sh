#!/usr/bin/env bash
# tests/test_std_math_f64_bits.sh — Dual-Arch (sysv_x64 + aapcs64) Test Suite for
#   std/math/f64_bits.hydro and std/math/math3d_f64.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_math_f64_bits.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_math_f64_bits.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import, Freestanding, Pin-Safe & Structural Checks ==="

for mod in std/math/f64_bits.hydro std/math/math3d_f64.hydro; do
    if grep -qE '^\s*region\s+(data|bss)\b' "$mod"; then
        echo "FAIL: $mod must have zero mutable globals (no data/bss regions)"
        exit 1
    fi
    if grep -vE '^\s*//' "$mod" | grep -qE '\babi\.s5\b'; then
        echo "FAIL: $mod must be pin-safe (must not reference abi.s5)"
        exit 1
    fi
done

if grep -qE '^\s*(if_arch|elseif_arch)\b' std/math/math3d_f64.hydro; then
    echo "FAIL: std/math/math3d_f64.hydro must be pure portable Hydro with ZERO if_arch"
    exit 1
fi

"${HYDRO:-./hydro}" compile --reproducible std/math/f64_bits.hydro -o "$TMP/f64_bits.asm"
C_FB=$(grep -c '^contract ' "$TMP/f64_bits.asm")
H_FB=$(grep -c '^[[:space:]]*// hydro: function ' "$TMP/f64_bits.asm")
if [ "$C_FB" -ne 45 ] || [ "$H_FB" -ne 45 ]; then
    echo "FAIL: std/math/f64_bits.hydro expected 45 contracts & 45 hydro annotations (got $C_FB, $H_FB)"
    exit 1
fi

"${HYDRO:-./hydro}" compile --reproducible std/math/math3d_f64.hydro -o "$TMP/math3d_f64.asm"
C_M3D=$(grep -cE '^[[:space:]]*contract ' "$TMP/math3d_f64.asm")
H_M3D=$(grep -cE '^[[:space:]]*// hydro: function ' "$TMP/math3d_f64.asm")
if [ "$C_M3D" -lt 27 ] || [ "$H_M3D" -ne 27 ]; then
    echo "FAIL: std/math/math3d_f64.hydro expected >=27 contracts & 27 hydro annotations (got $C_M3D, $H_M3D)"
    exit 1
fi

cat > "$TMP/imp_fb.asm" <<'EOF'
import "std/math/f64_bits.hydro" as fb
EOF

cat > "$TMP/imp_m3d.asm" <<'EOF'
import "std/math/math3d_f64.hydro" as m3d
EOF

for tgt in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/imp_fb.asm" -o "$TMP/imp_fb_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_fb_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: std/math/f64_bits.hydro import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi

    "$SAPPHIRE" build --target "$tgt" "$TMP/imp_m3d.asm" -o "$TMP/imp_m3d_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_m3d_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: std/math/math3d_f64.hydro import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: 0-byte import on $tgt for both std/math/f64_bits.hydro and std/math/math3d_f64.hydro"
done

echo "=== 2. Strict Dual-Target Contract Verification with Pin (sysv_x64, aapcs64) ==="

cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/math/f64_bits.hydro" as fb
import "std/math/math3d_f64.hydro" as m3d
pin rt @ sysv_x64:r15, aapcs64:x28
org 0x400000
emit fb.text
emit m3d.text
EOF

CHECK_OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_contracts.asm")

for tgt in sysv_x64 aapcs64; do
    summary=$(printf '%s\n' "$CHECK_OUT" | awk -v t="# target: $tgt" '
        $0 == t { in_t = 1; next }
        /^# target: / { in_t = 0 }
        in_t && /^# check summary:/ { print }
    ')
    if [ -z "$summary" ]; then
        echo "FAIL: missing check summary for $tgt"
        exit 1
    fi
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected check summary for $tgt: $summary"
        printf '%s\n' "$CHECK_OUT"
        exit 1
    fi
    echo "PASS: $tgt -> $summary"
done

echo "=== 3. Dual-Arch W^X ELF64 Runtime Verification (sysv_x64 + aapcs64) ==="

python3 - "$TMP/runtime_test.asm" "$TMP/expected.json" <<'PYEOF'
import json
import math
import struct
import sys

asm_path, exp_path = sys.argv[1], sys.argv[2]

def f64_bits(x: float) -> int:
    return struct.unpack("<Q", struct.pack("<d", x))[0]

def f32_bits(x: float) -> int:
    return struct.unpack("<I", struct.pack("<f", x))[0]

def bits_f64(u: int) -> float:
    return struct.unpack("<d", struct.pack("<Q", u & 0xffffffffffffffff))[0]

# Collect scalar & 3D test cases; each writes qwords sequentially into out_buf
out_specs = []   # list of dicts: {name, kind: "bits"|"f64"|"u64"|"i64", exp, tol}
data_entries = []
asm_calls = []

def emit_data_qwords(label, vals):
    lines = [f"{label}:"]
    for v in vals:
        lines.append(f"    qword 0x{v & 0xffffffffffffffff:016x}")
    data_entries.append("\n".join(lines))

def emit_store_r0():
    asm_calls.append("            mem64[outp] = r0")
    asm_calls.append("            outp += 8")

def load_qword_to(reg, label):
    asm_calls.append(f"            addr.near @{reg}, {label}")
    asm_calls.append(f"            {reg} = mem64[{reg}]")

const_idx = 0
def make_const(val):
    global const_idx
    lbl = f"c_{const_idx}"
    const_idx += 1
    emit_data_qwords(lbl, [val])
    return lbl

def test_u1(name, fn, a_val, exp_val, kind="f64", tol=1e-12):
    la = make_const(a_val)
    load_qword_to("a0", la)
    asm_calls.append(f"            invoke fb.{fn}")
    emit_store_r0()
    out_specs.append({"name": name, "kind": kind, "exp": exp_val, "tol": tol})

def test_u2(name, fn, a_val, b_val, exp_val, kind="f64", tol=1e-12):
    la = make_const(a_val)
    lb = make_const(b_val)
    load_qword_to("a0", la)
    load_qword_to("a1", lb)
    asm_calls.append(f"            invoke fb.{fn}")
    emit_store_r0()
    out_specs.append({"name": name, "kind": kind, "exp": exp_val, "tol": tol})

def test_u3(name, fn, a_val, b_val, c_val, exp_val, kind="f64", tol=1e-12):
    la = make_const(a_val)
    lb = make_const(b_val)
    lc = make_const(c_val)
    load_qword_to("a0", la)
    load_qword_to("a1", lb)
    load_qword_to("a2", lc)
    asm_calls.append(f"            invoke fb.{fn}")
    emit_store_r0()
    out_specs.append({"name": name, "kind": kind, "exp": exp_val, "tol": tol})

def test_fb_const(name, sym, exp_bits):
    lbl = f"fb_const_{name}"
    data_entries.append(f"{lbl}:\n    qword fb.{sym}")
    load_qword_to("r0", lbl)
    emit_store_r0()
    out_specs.append({"name": f"const fb.{sym}", "kind": "bits", "exp": exp_bits, "tol": 0})

QNAN = 0x7ff8000000000000
NQNAN = 0xfff8000000000000
SNAN = 0x7ff0000000000001
PINF = 0x7ff0000000000000
NINF = 0xfff0000000000000
NZERO = 0x8000000000000000

# ---- A0. Exported prefix-free IEEE-754 constants ----
test_fb_const("zero", "ZERO", 0x0000000000000000)
test_fb_const("half", "HALF", 0x3FE0000000000000)
test_fb_const("one", "ONE", 0x3FF0000000000000)
test_fb_const("neg_one", "NEG_ONE", 0xBFF0000000000000)
test_fb_const("two", "TWO", 0x4000000000000000)
test_fb_const("pi", "PI", 0x400921FB54442D18)
test_fb_const("tau", "TAU", 0x401921FB54442D18)
test_fb_const("pos_inf", "POS_INF", 0x7FF0000000000000)
test_fb_const("neg_inf", "NEG_INF", 0xFFF0000000000000)
test_fb_const("abs_mask", "ABS_MASK", 0x7FFFFFFFFFFFFFFF)
test_fb_const("sign_bit", "SIGN_BIT", 0x8000000000000000)

# ---- A. Basic arithmetic & bit ops ----
test_u2("add(1.5, 2.25)", "add", f64_bits(1.5), f64_bits(2.25), 3.75, "f64", 0.0)
test_u2("sub(1.5, 2.25)", "sub", f64_bits(1.5), f64_bits(2.25), -0.75, "f64", 0.0)
test_u2("mul(-3.5, 4.0)", "mul", f64_bits(-3.5), f64_bits(4.0), -14.0, "f64", 0.0)
test_u2("div(7.0, 2.0)", "div", f64_bits(7.0), f64_bits(2.0), 3.5, "f64", 0.0)
test_u1("sqrt(2.0)", "sqrt", f64_bits(2.0), math.sqrt(2.0), "f64", 1e-15)
test_u1("neg(3.25)", "neg", f64_bits(3.25), f64_bits(-3.25), "bits", 0)
test_u1("neg(+0.0)", "neg", 0, NZERO, "bits", 0)
test_u1("abs(-3.25)", "abs", f64_bits(-3.25), f64_bits(3.25), "bits", 0)
test_u1("abs(-0.0)", "abs", NZERO, 0, "bits", 0)
test_u2("min(3.0, -2.0)", "min", f64_bits(3.0), f64_bits(-2.0), -2.0, "f64", 0.0)
test_u2("min(NaN, 5.0)", "min", QNAN, f64_bits(5.0), 5.0, "f64", 0.0)
test_u2("max(3.0, -2.0)", "max", f64_bits(3.0), f64_bits(-2.0), 3.0, "f64", 0.0)
test_u2("max(5.0, NaN)", "max", f64_bits(5.0), QNAN, 5.0, "f64", 0.0)
test_u3("clamp(5.0, 0.0, 10.0)", "clamp", f64_bits(5.0), f64_bits(0.0), f64_bits(10.0), 5.0, "f64", 0.0)
test_u3("clamp(-3.0, 0.0, 10.0)", "clamp", f64_bits(-3.0), f64_bits(0.0), f64_bits(10.0), 0.0, "f64", 0.0)
test_u3("clamp(15.0, 0.0, 10.0)", "clamp", f64_bits(15.0), f64_bits(0.0), f64_bits(10.0), 10.0, "f64", 0.0)
test_u3("clamp(0.0, 0.0, 10.0)", "clamp", f64_bits(0.0), f64_bits(0.0), f64_bits(10.0), 0.0, "f64", 0.0)
test_u3("clamp(10.0, 0.0, 10.0)", "clamp", f64_bits(10.0), f64_bits(0.0), f64_bits(10.0), 10.0, "f64", 0.0)
test_u3("lerp(2.0, 10.0, 0.0)", "lerp", f64_bits(2.0), f64_bits(10.0), f64_bits(0.0), 2.0, "f64", 0.0)
test_u3("lerp(2.0, 10.0, 1.0)", "lerp", f64_bits(2.0), f64_bits(10.0), f64_bits(1.0), 10.0, "f64", 0.0)
test_u3("lerp(2.0, 10.0, 0.25)", "lerp", f64_bits(2.0), f64_bits(10.0), f64_bits(0.25), 4.0, "f64", 0.0)
test_u3("lerp(-4.0, 6.0, 0.5)", "lerp", f64_bits(-4.0), f64_bits(6.0), f64_bits(0.5), 1.0, "f64", 0.0)

# ---- B. Comparisons & predicates ----
test_u2("cmp_lt(1.0, 2.0)", "cmp_lt", f64_bits(1.0), f64_bits(2.0), 1, "u64", 0)
test_u2("cmp_lt(2.0, 2.0)", "cmp_lt", f64_bits(2.0), f64_bits(2.0), 0, "u64", 0)
test_u2("cmp_lt(NaN, 2.0)", "cmp_lt", QNAN, f64_bits(2.0), 0, "u64", 0)
test_u2("cmp_lt(1.0, NaN)", "cmp_lt", f64_bits(1.0), QNAN, 0, "u64", 0)
test_u2("cmp_le(1.0, 2.0)", "cmp_le", f64_bits(1.0), f64_bits(2.0), 1, "u64", 0)
test_u2("cmp_le(2.0, 2.0)", "cmp_le", f64_bits(2.0), f64_bits(2.0), 1, "u64", 0)
test_u2("cmp_le(3.0, 2.0)", "cmp_le", f64_bits(3.0), f64_bits(2.0), 0, "u64", 0)
test_u2("cmp_le(NaN, NaN)", "cmp_le", QNAN, QNAN, 0, "u64", 0)
test_u2("cmp_gt(2.0, 1.0)", "cmp_gt", f64_bits(2.0), f64_bits(1.0), 1, "u64", 0)
test_u2("cmp_gt(2.0, 2.0)", "cmp_gt", f64_bits(2.0), f64_bits(2.0), 0, "u64", 0)
test_u2("cmp_gt(1.0, 2.0)", "cmp_gt", f64_bits(1.0), f64_bits(2.0), 0, "u64", 0)
test_u2("cmp_gt(NaN, 1.0)", "cmp_gt", QNAN, f64_bits(1.0), 0, "u64", 0)
test_u2("cmp_gt(1.0, NaN)", "cmp_gt", f64_bits(1.0), QNAN, 0, "u64", 0)
test_u2("cmp_ge(2.0, 1.0)", "cmp_ge", f64_bits(2.0), f64_bits(1.0), 1, "u64", 0)
test_u2("cmp_ge(2.0, 2.0)", "cmp_ge", f64_bits(2.0), f64_bits(2.0), 1, "u64", 0)
test_u2("cmp_ge(1.0, 2.0)", "cmp_ge", f64_bits(1.0), f64_bits(2.0), 0, "u64", 0)
test_u2("cmp_ge(-0.0, +0.0)", "cmp_ge", NZERO, 0, 1, "u64", 0)
test_u2("cmp_ge(NaN, NaN)", "cmp_ge", QNAN, QNAN, 0, "u64", 0)
test_u2("cmp_ge(1.0, NaN)", "cmp_ge", f64_bits(1.0), QNAN, 0, "u64", 0)
test_u2("cmp_eq(2.0, 2.0)", "cmp_eq", f64_bits(2.0), f64_bits(2.0), 1, "u64", 0)
test_u2("cmp_eq(-0.0, +0.0)", "cmp_eq", NZERO, 0, 1, "u64", 0)
test_u2("cmp_eq(1.0, 2.0)", "cmp_eq", f64_bits(1.0), f64_bits(2.0), 0, "u64", 0)
test_u2("cmp_eq(NaN, NaN)", "cmp_eq", QNAN, QNAN, 0, "u64", 0)
test_u1("is_nan(qNaN)", "is_nan", QNAN, 1, "u64", 0)
test_u1("is_nan(sNaN)", "is_nan", SNAN, 1, "u64", 0)
test_u1("is_nan(+Inf)", "is_nan", PINF, 0, "u64", 0)
test_u1("is_nan(1.0)", "is_nan", f64_bits(1.0), 0, "u64", 0)
test_u1("is_finite(0.0)", "is_finite", 0, 1, "u64", 0)
test_u1("is_finite(-42.5)", "is_finite", f64_bits(-42.5), 1, "u64", 0)
test_u1("is_finite(+Inf)", "is_finite", PINF, 0, "u64", 0)
test_u1("is_finite(-Inf)", "is_finite", NINF, 0, "u64", 0)
test_u1("is_finite(qNaN)", "is_finite", QNAN, 0, "u64", 0)

# ---- C. Conversions ----
test_u1("from_i64(-1234567890123)", "from_i64", (-1234567890123) & 0xffffffffffffffff, -1234567890123.0, "f64", 0.0)
test_u1("to_i64(3.9)", "to_i64", f64_bits(3.9), 3, "i64", 0)
test_u1("to_i64(-3.9)", "to_i64", f64_bits(-3.9), -3, "i64", 0)
test_u1("to_i64(+qNaN)", "to_i64", QNAN, 0, "i64", 0)
test_u1("to_i64(-qNaN)", "to_i64", NQNAN, 0, "i64", 0)
test_u1("to_i64(sNaN)", "to_i64", SNAN, 0, "i64", 0)
big_u64 = (1 << 63) + 123456789
test_u1("from_u64(42)", "from_u64", 42, 42.0, "f64", 0.0)
test_u1("from_u64(2^63+123456789)", "from_u64", big_u64, float(big_u64), "f64", 0.0)
test_u1("to_u64(42.9)", "to_u64", f64_bits(42.9), 42, "u64", 0)
big_f64_u = float((1 << 63) + 4096)
test_u1("to_u64(2^63+4096)", "to_u64", f64_bits(big_f64_u), int(big_f64_u), "u64", 0)
test_u1("to_u64(-5.0)", "to_u64", f64_bits(-5.0), 0, "u64", 0)
test_u1("to_u64(NaN)", "to_u64", QNAN, 0, "u64", 0)
test_u1("to_f32(-0.125)", "to_f32", f64_bits(-0.125), f32_bits(-0.125), "bits", 0)
test_u1("from_f32(-0.125f)", "from_f32", f32_bits(-0.125), f64_bits(-0.125), "bits", 0)

# ---- D. Rounding & Transcendentals ----
test_u1("floor(2.7)", "floor", f64_bits(2.7), math.floor(2.7), "f64", 0.0)
test_u1("floor(-2.3)", "floor", f64_bits(-2.3), math.floor(-2.3), "f64", 0.0)
test_u1("ceil(2.3)", "ceil", f64_bits(2.3), math.ceil(2.3), "f64", 0.0)
test_u1("ceil(-2.7)", "ceil", f64_bits(-2.7), math.ceil(-2.7), "f64", 0.0)
test_u1("trunc(2.9)", "trunc", f64_bits(2.9), math.trunc(2.9), "f64", 0.0)
test_u1("trunc(-2.9)", "trunc", f64_bits(-2.9), math.trunc(-2.9), "f64", 0.0)
test_u1("round(2.5)", "round", f64_bits(2.5), 3.0, "f64", 0.0)
test_u1("round(-2.5)", "round", f64_bits(-2.5), -3.0, "f64", 0.0)
test_u1("round(1.5)", "round", f64_bits(1.5), 2.0, "f64", 0.0)
test_u1("round(-1.5)", "round", f64_bits(-1.5), -2.0, "f64", 0.0)
test_u1("round(0.5)", "round", f64_bits(0.5), 1.0, "f64", 0.0)
test_u1("round(-0.5)", "round", f64_bits(-0.5), -1.0, "f64", 0.0)
test_u1("round(2.4)", "round", f64_bits(2.4), 2.0, "f64", 0.0)
test_u1("round(-2.4)", "round", f64_bits(-2.4), -2.0, "f64", 0.0)
test_u1("round(0.5-ulp)", "round", 0x3fdfffffffffffff, 0x0000000000000000, "bits", 0)
test_u1("round(-(0.5-ulp))", "round", 0xbfdfffffffffffff, NZERO, "bits", 0)
test_u1("round(+0.0)", "round", 0x0000000000000000, 0x0000000000000000, "bits", 0)
test_u1("round(-0.0)", "round", NZERO, NZERO, "bits", 0)
test_u1("round(+Inf)", "round", PINF, PINF, "bits", 0)
test_u1("round(-Inf)", "round", NINF, NINF, "bits", 0)
test_u1("round(qNaN)", "round", QNAN, QNAN, "bits", 0)
test_u1("round(2^52-1)", "round", f64_bits(float((1 << 52) - 1)), f64_bits(float((1 << 52) - 1)), "bits", 0)
test_u1("round(2^52)", "round", f64_bits(float(1 << 52)), f64_bits(float(1 << 52)), "bits", 0)
test_u2("fmod(5.5, 2.0)", "fmod", f64_bits(5.5), f64_bits(2.0), math.fmod(5.5, 2.0), "f64", 1e-13)
test_u2("hypot(3.0, 4.0)", "hypot", f64_bits(3.0), f64_bits(4.0), math.hypot(3.0, 4.0), "f64", 1e-13)
test_u1("cbrt(27.0)", "cbrt", f64_bits(27.0), 3.0, "f64", 1e-12)
test_u1("cbrt(-8.0)", "cbrt", f64_bits(-8.0), -2.0, "f64", 1e-12)
test_u1("sin(1.0)", "sin", f64_bits(1.0), math.sin(1.0), "f64", 1e-12)
test_u1("cos(1.0)", "cos", f64_bits(1.0), math.cos(1.0), "f64", 1e-12)
test_u1("tan(0.5)", "tan", f64_bits(0.5), math.tan(0.5), "f64", 1e-12)
test_u1("asin(0.5)", "asin", f64_bits(0.5), math.asin(0.5), "f64", 1e-12)
test_u1("acos(0.5)", "acos", f64_bits(0.5), math.acos(0.5), "f64", 1e-12)
test_u1("atan(1.0)", "atan", f64_bits(1.0), math.atan(1.0), "f64", 1e-12)
test_u2("atan2(1.0, -1.0)", "atan2", f64_bits(1.0), f64_bits(-1.0), math.atan2(1.0, -1.0), "f64", 1e-12)
test_u1("exp(1.5)", "exp", f64_bits(1.5), math.exp(1.5), "f64", 1e-12)
test_u1("exp2(3.5)", "exp2", f64_bits(3.5), 2.0 ** 3.5, "f64", 1e-12)
test_u1("log(2.5)", "log", f64_bits(2.5), math.log(2.5), "f64", 1e-12)
test_u1("log2(8.0)", "log2", f64_bits(8.0), math.log2(8.0), "f64", 1e-12)
test_u2("pow(2.5, 3.2)", "pow", f64_bits(2.5), f64_bits(3.2), 2.5 ** 3.2, "f64", 1e-11)
test_u1("tanh(0.7)", "tanh", f64_bits(0.7), math.tanh(0.7), "f64", 1e-12)
test_u1("sigmoid(0.5)", "sigmoid", f64_bits(0.5), 1.0 / (1.0 + math.exp(-0.5)), "f64", 1e-12)

# ---- E. std/math/math3d_f64.hydro: Vec3, Quat, Mat4 ----
def emit_vec3(lbl, v):
    emit_data_qwords(lbl, [f64_bits(c) for c in v])

def emit_quat(lbl, q):
    emit_data_qwords(lbl, [f64_bits(c) for c in q])

def expect_vec3(name, v, tol=1e-11):
    for idx, ch in enumerate("xyz"):
        out_specs.append({"name": f"{name}.{ch}", "kind": "f64", "exp": v[idx], "tol": tol})
    asm_calls.append("            outp += 24")

def expect_quat(name, q, tol=1e-11):
    for idx, ch in enumerate("xyzw"):
        out_specs.append({"name": f"{name}.{ch}", "kind": "f64", "exp": q[idx], "tol": tol})
    asm_calls.append("            outp += 32")

def expect_mat4(name, m, tol=1e-11):
    for idx in range(16):
        out_specs.append({"name": f"{name}[{idx}]", "kind": "f64", "exp": m[idx], "tol": tol})
    asm_calls.append("            outp += 128")

def emit_mat3(lbl, m):
    emit_data_qwords(lbl, [f64_bits(c) for c in m])

def expect_mat3(name, m, tol=1e-11):
    for idx in range(9):
        out_specs.append({"name": f"{name}[{idx}]", "kind": "f64", "exp": m[idx], "tol": tol})
    asm_calls.append("            outp += 72")

def expect_dualquat(name, dq, tol=1e-11):
    for idx, ch in enumerate("xyzw"):
        out_specs.append({"name": f"{name}.real.{ch}", "kind": "f64", "exp": dq[0][idx], "tol": tol})
    for idx, ch in enumerate("xyzw"):
        out_specs.append({"name": f"{name}.dual.{ch}", "kind": "f64", "exp": dq[1][idx], "tol": tol})
    asm_calls.append("            outp += 64")

# Reference Python 3D math
def v3_add(a, b): return [a[i] + b[i] for i in range(3)]
def v3_sub(a, b): return [a[i] - b[i] for i in range(3)]
def v3_scale(a, s): return [c * s for c in a]
def v3_dot(a, b): return sum(a[i] * b[i] for i in range(3))
def v3_cross(a, b):
    return [a[1]*b[2] - a[2]*b[1], a[2]*b[0] - a[0]*b[2], a[0]*b[1] - a[1]*b[0]]
def v3_len(a): return math.sqrt(v3_dot(a, a))
def v3_norm(a):
    l = v3_len(a)
    return [0.0, 0.0, 0.0] if l == 0.0 else [c / l for c in a]
def v3_lerp(a, b, t): return [a[i] + (b[i] - a[i]) * t for i in range(3)]

def q_norm(q):
    l = math.sqrt(sum(c * c for c in q))
    return [0.0, 0.0, 0.0, 1.0] if l == 0.0 else [c / l for c in q]
def q_from_aa(axis, angle):
    n = v3_norm(axis)
    s = math.sin(angle * 0.5)
    c = math.cos(angle * 0.5)
    return [n[0]*s, n[1]*s, n[2]*s, c]
def q_mul(a, b):
    return [
        a[3]*b[0] + a[0]*b[3] + a[1]*b[2] - a[2]*b[1],
        a[3]*b[1] - a[0]*b[2] + a[1]*b[3] + a[2]*b[0],
        a[3]*b[2] + a[0]*b[1] - a[1]*b[0] + a[2]*b[3],
        a[3]*b[3] - a[0]*b[0] - a[1]*b[1] - a[2]*b[2],
    ]
def q_rot(q, v):
    t = v3_scale(v3_cross(q[:3], v), 2.0)
    return v3_add(v3_add(v, v3_scale(t, q[3])), v3_cross(q[:3], t))
def q_slerp(a, b, t):
    dot = sum(a[i]*b[i] for i in range(4))
    b2 = list(b)
    if dot < 0.0:
        dot = -dot
        b2 = [-c for c in b2]
    if dot > 0.9995:
        s0, s1 = 1.0 - t, t
    else:
        th0 = math.acos(dot)
        sth0 = math.sin(th0)
        th = th0 * t
        s0 = math.sin(th0 - th) / sth0
        s1 = math.sin(th) / sth0
    return q_norm([s0*a[i] + s1*b2[i] for i in range(4)])

def m4_trs(pos, rot, sc):
    x, y, z, w = q_norm(rot)
    x2, y2, z2 = 2*x, 2*y, 2*z
    sx, sy, sz = sc
    return [
        (1 - (y*y2 + z*z2))*sx, (x*y2 + w*z2)*sx, (x*z2 - w*y2)*sx, 0.0,
        (x*y2 - w*z2)*sy, (1 - (x*x2 + z*z2))*sy, (y*z2 + w*x2)*sy, 0.0,
        (x*z2 + w*y2)*sz, (y*z2 - w*x2)*sz, (1 - (x*x2 + y*y2))*sz, 0.0,
        pos[0], pos[1], pos[2], 1.0,
    ]
def m4_mul(a, b):
    res = [0.0]*16
    for col in range(4):
        for row in range(4):
            res[col*4 + row] = sum(a[k*4 + row] * b[col*4 + k] for k in range(4))
    return res
def m4_pt(m, v):
    return [m[0+r]*v[0] + m[4+r]*v[1] + m[8+r]*v[2] + m[12+r] for r in range(3)]
def m4_dir(m, v):
    return [m[0+r]*v[0] + m[4+r]*v[1] + m[8+r]*v[2] for r in range(3)]
def m4_look_at(eye, target, up):
    f = v3_norm(v3_sub(target, eye))
    s = v3_norm(v3_cross(f, up))
    u = v3_cross(s, f)
    return [
        s[0], u[0], -f[0], 0.0,
        s[1], u[1], -f[1], 0.0,
        s[2], u[2], -f[2], 0.0,
        -v3_dot(s, eye), -v3_dot(u, eye), v3_dot(f, eye), 1.0,
    ]
def m4_persp(fovy, aspect, near, far):
    f = 1.0 / math.tan(fovy * 0.5)
    m = [0.0]*16
    m[0] = f / aspect
    m[5] = f
    m[10] = far / (near - far)
    m[11] = -1.0
    m[14] = (near * far) / (near - far)
    return m

def m3_det(m):
    return (
        m[0] * (m[4]*m[8] - m[5]*m[7])
        - m[1] * (m[3]*m[8] - m[5]*m[6])
        + m[2] * (m[3]*m[7] - m[4]*m[6])
    )
def m3_inv(m):
    d = m3_det(m)
    inv_d = 1.0 / d
    return [
        (m[4]*m[8] - m[7]*m[5]) * inv_d,
        (m[7]*m[2] - m[1]*m[8]) * inv_d,
        (m[1]*m[5] - m[4]*m[2]) * inv_d,
        (m[6]*m[5] - m[3]*m[8]) * inv_d,
        (m[0]*m[8] - m[6]*m[2]) * inv_d,
        (m[3]*m[2] - m[0]*m[5]) * inv_d,
        (m[3]*m[7] - m[6]*m[4]) * inv_d,
        (m[6]*m[1] - m[0]*m[7]) * inv_d,
        (m[0]*m[4] - m[3]*m[1]) * inv_d,
    ]
def m3_mul(a, b):
    res = [0.0]*9
    for col in range(3):
        for row in range(3):
            res[col*3 + row] = sum(a[k*3 + row] * b[col*3 + k] for k in range(3))
    return res
def m3_vec3(m, v):
    return [m[0+r]*v[0] + m[3+r]*v[1] + m[6+r]*v[2] for r in range(3)]
def dq_from_rt(rot, trans):
    ht = [0.5*trans[0], 0.5*trans[1], 0.5*trans[2], 0.0]
    return (list(rot), q_mul(ht, rot))
def dq_xform_pt(rot, trans, p):
    return v3_add(q_rot(rot, p), trans)

va = [1.0, 2.0, 3.0]
vb = [4.0, -5.0, 6.0]
vzero = [0.0, 0.0, 0.0]
emit_vec3("d_va", va)
emit_vec3("d_vb", vb)
emit_vec3("d_vzero", vzero)

# vec3_add
asm_calls.append("            a0 = outp; addr.near @a1, d_va; addr.near @a2, d_vb; invoke m3d.vec3_add")
expect_vec3("vec3_add", v3_add(va, vb))

# vec3_sub
asm_calls.append("            a0 = outp; addr.near @a1, d_va; addr.near @a2, d_vb; invoke m3d.vec3_sub")
expect_vec3("vec3_sub", v3_sub(va, vb))

# vec3_scale
ls = make_const(f64_bits(2.5))
asm_calls.append("            a0 = outp; addr.near @a1, d_va")
load_qword_to("a2", ls)
asm_calls.append("            invoke m3d.vec3_scale")
expect_vec3("vec3_scale", v3_scale(va, 2.5))

# vec3_dot
asm_calls.append("            addr.near @a0, d_va; addr.near @a1, d_vb; invoke m3d.vec3_dot")
emit_store_r0()
out_specs.append({"name": "vec3_dot", "kind": "f64", "exp": v3_dot(va, vb), "tol": 1e-12})

# vec3_cross
asm_calls.append("            a0 = outp; addr.near @a1, d_va; addr.near @a2, d_vb; invoke m3d.vec3_cross")
expect_vec3("vec3_cross", v3_cross(va, vb))

# vec3_len
asm_calls.append("            addr.near @a0, d_va; invoke m3d.vec3_len")
emit_store_r0()
out_specs.append({"name": "vec3_len", "kind": "f64", "exp": v3_len(va), "tol": 1e-12})

# vec3_normalize (normal + zero)
asm_calls.append("            a0 = outp; addr.near @a1, d_va; invoke m3d.vec3_normalize")
expect_vec3("vec3_normalize", v3_norm(va))
asm_calls.append("            a0 = outp; addr.near @a1, d_vzero; invoke m3d.vec3_normalize")
expect_vec3("vec3_normalize_zero", [0.0, 0.0, 0.0])

# vec3_lerp
lt = make_const(f64_bits(0.25))
asm_calls.append("            a0 = outp; addr.near @a1, d_va; addr.near @a2, d_vb")
load_qword_to("a3", lt)
asm_calls.append("            invoke m3d.vec3_lerp")
expect_vec3("vec3_lerp", v3_lerp(va, vb, 0.25))

# quat_identity
asm_calls.append("            a0 = outp; invoke m3d.quat_identity")
expect_quat("quat_identity", [0.0, 0.0, 0.0, 1.0])

# quat_from_axis_angle (90 deg around Y)
axis_y = [0.0, 1.0, 0.0]
emit_vec3("d_axis_y", axis_y)
lang90 = make_const(f64_bits(math.pi * 0.5))
qy = q_from_aa(axis_y, math.pi * 0.5)
asm_calls.append("            a0 = outp; addr.near @a1, d_axis_y")
load_qword_to("a2", lang90)
asm_calls.append("            invoke m3d.quat_from_axis_angle")
expect_quat("quat_from_axis_angle_y90", qy)

# quat_from_axis_angle (60 deg around (1,1,1))
axis_111 = [1.0, 1.0, 1.0]
emit_vec3("d_axis_111", axis_111)
lang60 = make_const(f64_bits(math.pi / 3.0))
q111 = q_from_aa(axis_111, math.pi / 3.0)
emit_quat("d_qy", qy)
emit_quat("d_q111", q111)
emit_quat("d_q111_neg", [-c for c in q111])

# quat_mul(qy, q111)
asm_calls.append("            a0 = outp; addr.near @a1, d_qy; addr.near @a2, d_q111; invoke m3d.quat_mul")
expect_quat("quat_mul", q_mul(qy, q111))

# quat_normalize
qraw = [1.0, 2.0, 3.0, 4.0]
emit_quat("d_qraw", qraw)
asm_calls.append("            a0 = outp; addr.near @a1, d_qraw; invoke m3d.quat_normalize")
expect_quat("quat_normalize", q_norm(qraw))

# quat_rotate_vec3(qy, (1,0,0)) -> (0,0,-1)
vx = [1.0, 0.0, 0.0]
emit_vec3("d_vx", vx)
asm_calls.append("            a0 = outp; addr.near @a1, d_qy; addr.near @a2, d_vx; invoke m3d.quat_rotate_vec3")
expect_vec3("quat_rotate_vec3_y90", q_rot(qy, vx))

# quat_rotate_vec3(q111, va)
asm_calls.append("            a0 = outp; addr.near @a1, d_q111; addr.near @a2, d_va; invoke m3d.quat_rotate_vec3")
expect_vec3("quat_rotate_vec3_111", q_rot(q111, va))

# quat_slerp(qy, q111, 0.4)
lt4 = make_const(f64_bits(0.4))
asm_calls.append("            a0 = outp; addr.near @a1, d_qy; addr.near @a2, d_q111")
load_qword_to("a3", lt4)
asm_calls.append("            invoke m3d.quat_slerp")
expect_quat("quat_slerp", q_slerp(qy, q111, 0.4))

# quat_slerp shortest-arc (qy, -q111, 0.4) -> must match quat_slerp(qy, q111, 0.4)!
asm_calls.append("            a0 = outp; addr.near @a1, d_qy; addr.near @a2, d_q111_neg")
load_qword_to("a3", lt4)
asm_calls.append("            invoke m3d.quat_slerp")
expect_quat("quat_slerp_shortest", q_slerp(qy, [-c for c in q111], 0.4))

# quat_slerp near-identical fallback (dot > 0.9995)
q_near = q_from_aa(axis_y, math.pi * 0.5 + 0.001)
emit_quat("d_qnear", q_near)
lt5 = make_const(f64_bits(0.5))
asm_calls.append("            a0 = outp; addr.near @a1, d_qy; addr.near @a2, d_qnear")
load_qword_to("a3", lt5)
asm_calls.append("            invoke m3d.quat_slerp")
expect_quat("quat_slerp_near", q_slerp(qy, q_near, 0.5))

# mat4_identity
asm_calls.append("            a0 = outp; invoke m3d.mat4_identity")
expect_mat4("mat4_identity", [1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1])

# mat4_from_trs
pos1 = [10.0, 20.0, 30.0]
sc1 = [2.0, 3.0, 4.0]
emit_vec3("d_pos1", pos1)
emit_vec3("d_sc1", sc1)
trs1 = m4_trs(pos1, qy, sc1)
asm_calls.append("            a0 = outp; addr.near @a1, d_pos1; addr.near @a2, d_qy; addr.near @a3, d_sc1; invoke m3d.mat4_from_trs")
expect_mat4("mat4_from_trs", trs1)

# mat4_mul_vec3_point & mat4_mul_vec3_dir using trs1 stored in bss_m1
pos2 = [-5.0, 2.0, 8.0]
sc2 = [1.5, 0.5, 2.0]
emit_vec3("d_pos2", pos2)
emit_vec3("d_sc2", sc2)
trs2 = m4_trs(pos2, q111, sc2)

asm_calls.append("            addr.near @a0, bss_m1; addr.near @a1, d_pos1; addr.near @a2, d_qy; addr.near @a3, d_sc1; invoke m3d.mat4_from_trs")
asm_calls.append("            addr.near @a0, bss_m2; addr.near @a1, d_pos2; addr.near @a2, d_q111; addr.near @a3, d_sc2; invoke m3d.mat4_from_trs")

asm_calls.append("            a0 = outp; addr.near @a1, bss_m1; addr.near @a2, d_va; invoke m3d.mat4_mul_vec3_point")
expect_vec3("mat4_mul_vec3_point", m4_pt(trs1, va))

asm_calls.append("            a0 = outp; addr.near @a1, bss_m1; addr.near @a2, d_va; invoke m3d.mat4_mul_vec3_dir")
expect_vec3("mat4_mul_vec3_dir", m4_dir(trs1, va))

# mat4_mul(trs1, trs2)
asm_calls.append("            a0 = outp; addr.near @a1, bss_m1; addr.near @a2, bss_m2; invoke m3d.mat4_mul")
expect_mat4("mat4_mul", m4_mul(trs1, trs2))

# mat4_look_at
eye = [3.0, 4.0, 5.0]
target = [0.0, 0.0, 0.0]
up = [0.0, 1.0, 0.0]
emit_vec3("d_eye", eye)
emit_vec3("d_target", target)
emit_vec3("d_up", up)
asm_calls.append("            a0 = outp; addr.near @a1, d_eye; addr.near @a2, d_target; addr.near @a3, d_up; invoke m3d.mat4_look_at")
expect_mat4("mat4_look_at", m4_look_at(eye, target, up))

# mat4_perspective
fovy = math.radians(60.0)
aspect = 16.0 / 9.0
near = 0.1
far = 100.0
lfovy = make_const(f64_bits(fovy))
laspect = make_const(f64_bits(aspect))
lnear = make_const(f64_bits(near))
lfar = make_const(f64_bits(far))
asm_calls.append("            a0 = outp")
load_qword_to("a1", lfovy)
load_qword_to("a2", laspect)
load_qword_to("a3", lnear)
load_qword_to("a4", lfar)
asm_calls.append("            invoke m3d.mat4_perspective")
expect_mat4("mat4_perspective", m4_persp(fovy, aspect, near, far))

# ---- F. Mat3 & DualQuat ----
# Non-trivial column-major 3x3 matrices
m3a = [2.0, 1.0, 0.0,  -1.0, 3.0, 2.0,  4.0, -2.0, 5.0]
m3b = [1.0, 4.0, -1.0,  0.5, -2.0, 3.0,  2.0, 1.0, -0.5]
m3sing = [1.0, 2.0, 3.0,  2.0, 4.0, 6.0,  -1.0, 0.0, 1.0]
emit_mat3("d_m3a", m3a)
emit_mat3("d_m3b", m3b)
emit_mat3("d_m3sing", m3sing)

# mat3_det (invertible + singular)
asm_calls.append("            addr.near @a0, d_m3a; invoke m3d.mat3_det")
emit_store_r0()
out_specs.append({"name": "mat3_det(m3a)", "kind": "f64", "exp": m3_det(m3a), "tol": 1e-12})

asm_calls.append("            addr.near @a0, d_m3sing; invoke m3d.mat3_det")
emit_store_r0()
out_specs.append({"name": "mat3_det(m3sing)", "kind": "f64", "exp": 0.0, "tol": 1e-12})

# mat3_mul(m3a, m3b)
asm_calls.append("            a0 = outp; addr.near @a1, d_m3a; addr.near @a2, d_m3b; invoke m3d.mat3_mul")
expect_mat3("mat3_mul", m3_mul(m3a, m3b))

# mat3_mul alias-safe (out == a): copy d_m3a -> bss_m3_1, then mat3_mul(bss_m3_1, bss_m3_1, d_m3b)
asm_calls.append("            addr.near @a0, bss_m3_1; addr.near @a1, d_m3a; addr.near @a2, d_m3_id; invoke m3d.mat3_mul")
emit_mat3("d_m3_id", [1.0,0.0,0.0, 0.0,1.0,0.0, 0.0,0.0,1.0])
asm_calls.append("            addr.near @a0, bss_m3_1; addr.near @a1, bss_m3_1; addr.near @a2, d_m3b; invoke m3d.mat3_mul")
asm_calls.append("            a0 = outp; addr.near @a1, bss_m3_1; addr.near @a2, d_m3_id; invoke m3d.mat3_mul")
expect_mat3("mat3_mul_alias_a", m3_mul(m3a, m3b))

# mat3_mul_vec3(m3a, va)
asm_calls.append("            a0 = outp; addr.near @a1, d_m3a; addr.near @a2, d_va; invoke m3d.mat3_mul_vec3")
expect_vec3("mat3_mul_vec3", m3_vec3(m3a, va))

# mat3_mul_vec3 alias-safe (out == v)
asm_calls.append("            addr.near @a0, bss_v3; addr.near @a1, d_va; addr.near @a2, d_vzero; invoke m3d.vec3_add")
asm_calls.append("            addr.near @a0, bss_v3; addr.near @a1, d_m3a; addr.near @a2, bss_v3; invoke m3d.mat3_mul_vec3")
asm_calls.append("            a0 = outp; addr.near @a1, bss_v3; addr.near @a2, d_vzero; invoke m3d.vec3_add")
expect_vec3("mat3_mul_vec3_alias", m3_vec3(m3a, va))

# mat3_inv(m3a) -> returns 1, matches reference, and m3a * inv(m3a) == I
asm_calls.append("            addr.near @a0, bss_m3_inv; addr.near @a1, d_m3a; invoke m3d.mat3_inv")
emit_store_r0()
out_specs.append({"name": "mat3_inv(m3a)_ok", "kind": "u64", "exp": 1, "tol": 0})
asm_calls.append("            a0 = outp; addr.near @a1, bss_m3_inv; addr.near @a2, d_m3_id; invoke m3d.mat3_mul")
expect_mat3("mat3_inv(m3a)", m3_inv(m3a))
asm_calls.append("            a0 = outp; addr.near @a1, d_m3a; addr.near @a2, bss_m3_inv; invoke m3d.mat3_mul")
expect_mat3("mat3_inv_identity", [1.0,0.0,0.0, 0.0,1.0,0.0, 0.0,0.0,1.0])

# mat3_inv alias-safe (out == m)
asm_calls.append("            addr.near @a0, bss_m3_1; addr.near @a1, d_m3a; addr.near @a2, d_m3_id; invoke m3d.mat3_mul")
asm_calls.append("            addr.near @a0, bss_m3_1; addr.near @a1, bss_m3_1; invoke m3d.mat3_inv")
emit_store_r0()
out_specs.append({"name": "mat3_inv_alias_ok", "kind": "u64", "exp": 1, "tol": 0})
asm_calls.append("            a0 = outp; addr.near @a1, bss_m3_1; addr.near @a2, d_m3_id; invoke m3d.mat3_mul")
expect_mat3("mat3_inv_alias", m3_inv(m3a))

# mat3_inv singular -> returns 0
asm_calls.append("            addr.near @a0, bss_m3_1; addr.near @a1, d_m3sing; invoke m3d.mat3_inv")
emit_store_r0()
out_specs.append({"name": "mat3_inv(singular)_fail", "kind": "u64", "exp": 0, "tol": 0})

# dualquat_from_rt(qy, pos1)
asm_calls.append("            a0 = outp; addr.near @a1, d_qy; addr.near @a2, d_pos1; invoke m3d.dualquat_from_rt")
expect_dualquat("dualquat_from_rt_y90", dq_from_rt(qy, pos1))

# dualquat_transform_point(dq(qy, pos1), va)
asm_calls.append("            addr.near @a0, bss_dq; addr.near @a1, d_qy; addr.near @a2, d_pos1; invoke m3d.dualquat_from_rt")
asm_calls.append("            a0 = outp; addr.near @a1, bss_dq; addr.near @a2, d_va; invoke m3d.dualquat_transform_point")
expect_vec3("dualquat_xform_y90", dq_xform_pt(qy, pos1, va))

# dualquat_transform_point(dq(q111, pos2), vb)
asm_calls.append("            addr.near @a0, bss_dq; addr.near @a1, d_q111; addr.near @a2, d_pos2; invoke m3d.dualquat_from_rt")
asm_calls.append("            a0 = outp; addr.near @a1, bss_dq; addr.near @a2, d_vb; invoke m3d.dualquat_transform_point")
expect_vec3("dualquat_xform_111", dq_xform_pt(q111, pos2, vb))

# dualquat_transform_point alias-safe (out == p)
asm_calls.append("            addr.near @a0, bss_v3; addr.near @a1, d_vb; addr.near @a2, d_vzero; invoke m3d.vec3_add")
asm_calls.append("            addr.near @a0, bss_v3; addr.near @a1, bss_dq; addr.near @a2, bss_v3; invoke m3d.dualquat_transform_point")
asm_calls.append("            a0 = outp; addr.near @a1, bss_v3; addr.near @a2, d_vzero; invoke m3d.vec3_add")
expect_vec3("dualquat_xform_alias", dq_xform_pt(q111, pos2, vb))

total_bytes = len(out_specs) * 8

asm_src = f"""// Auto-generated dual-arch runtime test for std/math/f64_bits.hydro & std/math/math3d_f64.hydro
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as linux
import "std/math/f64_bits.hydro" as fb
import "std/math/math3d_f64.hydro" as m3d

pin rt @ sysv_x64:r15, aapcs64:x28

if_arch x86
    bits 64
end

org 0x400000

ehdr:
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit fb.text
emit m3d.text

align 16
write_all:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        if_arch aarch64
            mov x8, linux.SYS_WRITE
            svc 0
        elseif_arch x86
            mov eax, linux.SYS_WRITE
            syscall
        end
        ret
    end

align 16
exit_zero:
    do
        let a0 @ abi.arg0
        a0 = 0
        if_arch aarch64
            mov x8, linux.SYS_EXIT_GROUP
            svc 0
        elseif_arch x86
            mov eax, linux.SYS_EXIT_GROUP
            syscall
        end
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let outp @ abi.s0
        frame save abi.lr, abi.s0, align 16
            addr.near @outp, out_buf
{chr(10).join(line for c in asm_calls for line in c.split("; "))}
            a0 = 1
            addr.near @a1, out_buf
            a2 = {total_bytes}
            invoke write_all
        end
        invoke exit_zero
    end

align 16
{chr(10).join(data_entries)}

text_end:
align 0x1000
region bss, nobits
bss_m1:
    reserve u8[128]
bss_m2:
    reserve u8[128]
bss_m3_1:
    reserve u8[72]
bss_m3_inv:
    reserve u8[72]
bss_v3:
    reserve u8[24]
bss_dq:
    reserve u8[64]
out_buf:
    reserve u8[{total_bytes}]
end
emit bss
mem_end:
"""

with open(asm_path, "w") as f:
    f.write(asm_src)
with open(exp_path, "w") as f:
    json.dump(out_specs, f)
print(f"Generated runtime test: {len(out_specs)} checked scalar outputs ({total_bytes} bytes)")
PYEOF

run_and_verify() {
    local tgt="$1"
    local bin="$TMP/rt_${tgt}"
    local raw="$TMP/out_${tgt}.bin"
    "$SAPPHIRE" build --target "$tgt" "$TMP/runtime_test.asm" -o "$bin"
    chmod +x "$bin"
    if [ "$tgt" = "sysv_x64" ]; then
        run_x64 "$bin" > "$raw"
    else
        run_a64 "$bin" > "$raw"
    fi
    python3 - "$tgt" "$TMP/expected.json" "$raw" <<'PYEOF'
import json
import math
import struct
import sys

tgt, exp_path, raw_path = sys.argv[1], sys.argv[2], sys.argv[3]
specs = json.load(open(exp_path))
raw = open(raw_path, "rb").read()
assert len(raw) == len(specs) * 8, f"{tgt}: expected {len(specs)*8} bytes, got {len(raw)}"

fails = 0
max_err = 0.0
for idx, sp in enumerate(specs):
    chunk = raw[idx*8:(idx+1)*8]
    u = struct.unpack("<Q", chunk)[0]
    kind = sp["kind"]
    name = sp["name"]
    exp = sp["exp"]
    tol = sp["tol"]
    if kind == "bits" or kind == "u64":
        if u != exp:
            print(f"FAIL [{tgt}] {name}: got 0x{u:016x} ({u}), expected 0x{exp:016x} ({exp})")
            fails += 1
    elif kind == "i64":
        s = struct.unpack("<q", chunk)[0]
        if s != exp:
            print(f"FAIL [{tgt}] {name}: got {s}, expected {exp}")
            fails += 1
    elif kind == "f64":
        val = struct.unpack("<d", chunk)[0]
        err = abs(val - exp)
        denom = max(1.0, abs(exp))
        rel = err / denom
        if rel > max_err:
            max_err = rel
        if math.isnan(val) or rel > tol:
            print(f"FAIL [{tgt}] {name}: got {val!r}, expected {exp!r} (rel err={rel:.3e} > tol={tol:.3e})")
            fails += 1
if fails:
    sys.exit(1)
print(f"PASS: {tgt} runtime verification: {len(specs)}/{len(specs)} checks passed (max rel err = {max_err:.3e})")
PYEOF
}

if [ "$X64_CAN_RUN" -eq 1 ]; then
    run_and_verify sysv_x64
else
    echo "SKIP: sysv_x64 runtime (X64_CAN_RUN=0)"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
    run_and_verify aapcs64
else
    echo "SKIP: aapcs64 runtime (A64_CAN_RUN=0)"
fi

echo "=== ALL TESTS PASSED ==="
