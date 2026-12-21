#!/usr/bin/env bash
# tests/hydro/test_opt_m3a.sh — Milestone 3A Optimization Verification Suite
# Covers:
#   1. Constant-divisor Granlund-Montgomery `/` and `%` (u8/u16/u32/u64/i8/i16/i32/i64)
#      - differential runtime vs runtime-divisor on x86-64 native and aarch64 QEMU
#      - edge semantics: /0, %0, /1, %1, /-1, %-1, INT_MIN/-1, INT_MIN%-1, INT_MIN divisor
#      - side-effect order for LHS evaluation (f()/0, f()/1)
#      - zero div/idiv/udiv/sdiv instructions in every constant-divisor routine
#   2. Simple-LHS zero-spill binary operands (literal/cast-literal and non-commutative sub)
#   3. Redundant `:32` zero-extension elimination + conservative t0:32 dedup pass
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_opt_m3a.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Build hydro_x64 + hydro_a64 from tools/hydro ==="
HYDRO_X64="$TMP/hydro_x64"
HYDRO_A64="$TMP/hydro_a64"
"$SAP" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
"$SAP" build --target aapcs64  tools/hydro/hydro.asm -o "$HYDRO_A64"
chmod +x "$HYDRO_X64" "$HYDRO_A64"

echo "=== 2. Generate M3A differential + edge test program ==="
python3 - "$TMP/m3a.hydro" <<'PY'
import sys
out = sys.argv[1]
L = []
def w(s=""):
    L.append(s)

w("module_version 1, 0, 0")
w("")

uns = {
    "u8":  [0, 1, 2, 3, 7, 10, 16, 255],
    "u16": [0, 1, 2, 3, 7, 10, 16, 255, 65535],
    "u32": [0, 1, 2, 3, 7, 10, 16, 255, 65535, 4294967295],
    "u64": [0, 1, 2, 3, 7, 10, 16, 255, 65535, 4294967295,
            9223372036854775807, 9223372036854775808,
            9223372036854775809, 18446744073709551615],
}
sgn = {
    "i8":  [0, 1, -1, 2, -2, 3, -3, 7, -7, 10, -10, 127, -128],
    "i16": [0, 1, -1, 2, -2, 3, -3, 7, -7, 10, -10, 255, -255, 32767, -32768],
    "i32": [0, 1, -1, 2, -3, 3, -7, 7, -10, 10, -16, 255, -255, 65535,
            -65535, 2147483647, -2147483647, -2147483648],
    "i64": [0, 1, -1, 2, -3, 3, -7, 7, -10, 10, -16, 255, -255, 65535,
            -65535, 4294967295, -4294967295, 9223372036854775807,
            -9223372036854775807, -9223372036854775808],
}
vals = {
    "u8":  [0, 1, 2, 3, 7, 10, 127, 128, 200, 254, 255],
    "u16": [0, 1, 2, 3, 7, 10, 255, 256, 32768, 65534, 65535],
    "u32": [0, 1, 2, 3, 10, 255, 65535, 65536, 2147483647, 2147483648,
            4294967294, 4294967295],
    "u64": [0, 1, 2, 3, 10, 255, 65535, 4294967295, 4294967296,
            9223372036854775807, 9223372036854775808, 9223372036854775809,
            18446744073709551614, 18446744073709551615, 12345678901234567890],
    "i8":  [0, 1, -1, 2, -2, 3, -3, 7, -7, 10, -10, 126, 127, -127, -128],
    "i16": [0, 1, -1, 2, -3, 7, -10, 100, -100, 255, -256, 32766, 32767,
            -32767, -32768],
    "i32": [0, 1, -1, 2, -3, 7, -10, 100, -100, 255, -256, 65535, -65536,
            2147483647, -2147483647, -2147483648],
    "i64": [0, 1, -1, 2, -3, 7, -10, 100, -100, 255, -256, 65535, -65536,
            4294967295, -4294967296, 9223372036854775807,
            -9223372036854775807, -9223372036854775808],
}

all_types = ["u8", "u16", "u32", "u64", "i8", "i16", "i32", "i64"]
divs = dict(uns); divs.update(sgn)

for t in all_types:
    w(f"export function r_{t}_div(x: {t}, d: {t}): {t}")
    w("\treturn x / d")
    w("end")
    w(f"export function r_{t}_mod(x: {t}, d: {t}): {t}")
    w("\treturn x % d")
    w("end")
    w("")

for ti, t in enumerate(all_types):
    for j, d in enumerate(divs[t]):
        w(f"export function c_{t}_{j}_div(x: {t}): {t}")
        w(f"\treturn x / {d}")
        w("end")
        w(f"export function c_{t}_{j}_mod(x: {t}): {t}")
        w(f"\treturn x % {d}")
        w("end")
    w("")

for ti, t in enumerate(all_types):
    w(f"export function chk_{t}(): u64")
    xs = vals[t]
    ds = divs[t]
    w(f"\tlocal xs: [{len(xs)}]{t}")
    for k, v in enumerate(xs):
        w(f"\txs[{k}] = {v}")
    w(f"\tlocal ds: [{len(ds)}]{t}")
    for k, d in enumerate(ds):
        w(f"\tds[{k}] = {d}")
    w("\tlocal i: u64 = 0")
    w(f"\twhile i < {len(xs)} do")
    w(f"\t\tlocal x: {t} = xs[i]")
    for j in range(len(ds)):
        code = 100 + ti * 1000 + j * 2
        w(f"\t\tif c_{t}_{j}_div(x) ~= r_{t}_div(x, ds[{j}]) then return {code} end")
        w(f"\t\tif c_{t}_{j}_mod(x) ~= r_{t}_mod(x, ds[{j}]) then return {code + 1} end")
    w("\t\ti += 1")
    w("\tend")
    w("\treturn 0")
    w("end")
    w("")

w("""export function bump_u64(p: *u64): u64
\tp.* += 1
\treturn p.*
end

export function bump_i64(p: *i64): i64
\tp.* += 1
\treturn p.*
end

export function lit_lhs_shl(bits: u64): u64
\treturn (1 as u64) << (bits as u64)
end

export function lit_sub100(a: u64, b: u64): u64
\treturn 100 - (a + b)
end

const F_CAST_CONST: f64 = 1.5

export function lit_float_cast_lhs(a: i64, b: i64): i64
\treturn (1.5 as i64) - (a + b)
end

export function const_float_cast_lhs(a: i64, b: i64): i64
\treturn (F_CAST_CONST as i64) - (a + b)
end

export function cast_i32_to_u32(x: i32): u32
\treturn x as u32
end

export function cast_u32_to_i32(x: u32): i32
\treturn x as i32
end

export function widen_u8_to_u32(x: u8): u32
\treturn x as u32
end

export function widen_u16_to_u32(x: u16): u32
\treturn x as u32
end

export function widen_i8_to_i32(x: i8): i32
\treturn x as i32
end

export function widen_u8_to_i32(x: u8): i32
\treturn x as i32
end

export function wrap_add32(x: u32): u32
\treturn x + 1
end

export function shl_u32_v(x: u32, s: u32): u32
\treturn x << s
end

export function swz_u32_lane(v: u32x4): u32
\treturn v.y
end

export function idx_u32_cast(p: *u32, i: u64): u32
\treturn p[i] as u64 as u32
end

export function ld64_to_u32_cast(p: *u64): u32
\treturn p.* as u32
end

export function misc_checks(): u64
\tlocal c: u64 = 0
\tlocal a: u64 = bump_u64(&c) / 0
\tif c ~= 1 or a ~= 0 then return 501 end
\ta = bump_u64(&c) / 1
\tif c ~= 2 or a ~= 2 then return 502 end
\ta = bump_u64(&c) % 0
\tif c ~= 3 or a ~= 0 then return 503 end
\ta = bump_u64(&c) % 1
\tif c ~= 4 or a ~= 0 then return 504 end
\tlocal sc: i64 = 0
\tlocal sa: i64 = bump_i64(&sc) / 0
\tif sc ~= 1 or sa ~= 0 then return 505 end
\tsa = bump_i64(&sc) / -1
\tif sc ~= 2 or sa ~= -2 then return 506 end
\tsa = bump_i64(&sc) % -1
\tif sc ~= 3 or sa ~= 0 then return 507 end
\tif lit_lhs_shl(0) ~= 1 then return 510 end
\tif lit_lhs_shl(1) ~= 2 then return 511 end
\tif lit_lhs_shl(5) ~= 32 then return 512 end
\tif lit_lhs_shl(63) ~= 0x8000000000000000 then return 513 end
\tif lit_sub100(30, 20) ~= 50 then return 514 end
\tif lit_sub100(0, 37) ~= 63 then return 515 end
\tif lit_sub100(60, 20) ~= 20 then return 516 end
\tif cast_i32_to_u32(-1) ~= 0xffffffff then return 520 end
\tif cast_u32_to_i32(0xffffffff) ~= -1 then return 521 end
\tif widen_u8_to_u32(200) ~= 200 then return 522 end
\tif widen_u16_to_u32(65000) ~= 65000 then return 523 end
\tif widen_i8_to_i32(-100) ~= -100 then return 524 end
\tif widen_u8_to_i32(200) ~= 200 then return 525 end
\tif wrap_add32(0xffffffff) ~= 0 then return 526 end
\tif shl_u32_v(1, 31) ~= 0x80000000 then return 527 end
\tlocal vv: u32x4 = u32x4(11, 22, 33, 44)
\tif swz_u32_lane(vv) ~= 22 then return 528 end
\tlocal arr: [4]u32
\tarr[0] = 7
\tarr[2] = 9
\tif idx_u32_cast(&arr[0], 2) ~= 9 then return 529 end
\tlocal q64: u64 = 0x100000001
\tif ld64_to_u32_cast(&q64) ~= 1 then return 530 end
\tif lit_float_cast_lhs(0, 0) ~= 1 then return 531 end
\tif lit_float_cast_lhs(3, 4) ~= -6 then return 532 end
\tif const_float_cast_lhs(0, 0) ~= 1 then return 533 end
\tif const_float_cast_lhs(2, 5) ~= -6 then return 534 end
\treturn 0
end

export function hydro_main(): u64
\tlocal r: u64 = 0
\tr = chk_u8()
\tif r ~= 0 then return r end
\tr = chk_u16()
\tif r ~= 0 then return r end
\tr = chk_u32()
\tif r ~= 0 then return r end
\tr = chk_u64()
\tif r ~= 0 then return r end
\tr = chk_i8()
\tif r ~= 0 then return r end
\tr = chk_i16()
\tif r ~= 0 then return r end
\tr = chk_i32()
\tif r ~= 0 then return r end
\tr = chk_i64()
\tif r ~= 0 then return r end
\tr = misc_checks()
\tif r ~= 0 then return r end
\treturn 42
end
""")

open(out, "w").write("\n".join(L) + "\n")
PY

"$HYDRO_X64" compile --reproducible "$TMP/m3a.hydro" -o "$TMP/m3a_x64.asm"
run_a64 "$HYDRO_A64" compile --reproducible "$TMP/m3a.hydro" -o "$TMP/m3a_a64.asm"
cmp "$TMP/m3a_x64.asm" "$TMP/m3a_a64.asm"
echo "  PASS: hydro_x64 and hydro_a64 emit 100% byte-identical m3a.asm"

cp "$TMP/m3a_x64.asm" "$TMP/m3a.asm"

echo "=== 3. Strict Contracts (sysv_x64, aapcs64, darwin_a64) ==="
"$SAP" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/m3a.asm" >/dev/null
echo "  PASS: m3a.asm proven on sysv_x64, aapcs64, darwin_a64 (0 violated/unproven/findings)"

echo "=== 4. Codegen Assertions (zero div in const paths, zero spills, cast/wrap, dedup) ==="
python3 - "$TMP/m3a.asm" <<'PY'
import re, sys
asm = open(sys.argv[1]).read()

def get_fn(name):
    m = re.search(rf"^{re.escape(name)}:\n(.*?)(?=\n[a-zA-Z_][a-zA-Z0-9_]*:\n|\n// @hydro-provenance)", asm, re.S | re.M)
    assert m, f"missing function {name}"
    return m.group(1)

# 4a. Every constant-divisor routine has ZERO div/idiv/udiv/sdiv instructions.
const_names = re.findall(r"^(c_[a-z0-9_]+):$", asm, re.M)
assert len(const_names) >= 150, f"expected >=150 constant-divisor functions, got {len(const_names)}"
div_ins = re.compile(r"^\s*(idiv|udiv|sdiv|div)\b", re.M)
for name in const_names:
    body = get_fn(name)
    m = div_ins.search(body)
    assert not m, f"FAIL: {name} still emits division instruction {m.group(0)!r}:\n{body}"

# Runtime-divisor helpers must retain real div instructions (differential is genuine).
for t in ("u8", "u16", "u32", "u64", "i8", "i16", "i32", "i64"):
    signed = t.startswith("i")
    for op in ("div", "mod"):
        body = get_fn(f"r_{t}_{op}")
        if signed:
            assert "idiv" in body and "sdiv" in body, f"FAIL: r_{t}_{op} missing idiv/sdiv:\n{body}"
        else:
            assert re.search(r"^\s*div\b", body, re.M) and "udiv" in body, f"FAIL: r_{t}_{op} missing div/udiv:\n{body}"
print(f"  PASS: {len(const_names)} constant-divisor routines have zero div/idiv/udiv/sdiv; runtime helpers retain real div")

# 4b. Simple-LHS zero-spill optimization
for fn in ("lit_lhs_shl", "lit_sub100"):
    body = get_fn(fn)
    assert "frame.e" not in body, f"FAIL: {fn} still spills to frame.e:\n{body}"
body = get_fn("lit_sub100")
assert "t0 = 100" in body and "t0 -= t1" in body, f"FAIL: lit_sub100 codegen unexpected:\n{body}"
print("  PASS: (1 as u64) << (bits as u64) and 100 - (a + b) emit zero frame.e spills")

# 4c. Subword cast/wrap normalization rules
b_i2u = get_fn("cast_i32_to_u32")
assert "t0:32 :=" in b_i2u, f"FAIL: i32->u32 must keep 32-bit zero-ext normalization:\n{b_i2u}"
b_u2i = get_fn("cast_u32_to_i32")
assert "sext32" in b_u2i, f"FAIL: u32->i32 must keep sext32 normalization:\n{b_u2i}"
for fn in ("widen_u8_to_u32", "widen_u16_to_u32", "widen_i8_to_i32", "widen_u8_to_i32"):
    body = get_fn(fn)
    assert "t0:32 := t0:32" not in body, f"FAIL: {fn} still emits redundant t0:32 normalization:\n{body}"
b_wrap = get_fn("wrap_add32")
assert "t0:32 += 1" in b_wrap or "t0:32 := t0:32" in b_wrap, f"FAIL: u32 wrap add must zero-extend to 32 bits:\n{b_wrap}"
b_shl = get_fn("shl_u32_v")
assert "lslv @t0:32" in b_shl and "shl @t0:32" in b_shl, f"FAIL: shl_u32_v missing 32-bit shift:\n{b_shl}"
assert "t0:32 := t0:32" not in b_shl, f"FAIL: shl_u32_v has redundant trailing t0:32 normalize:\n{b_shl}"
b_swz = get_fn("swz_u32_lane")
assert "t0:32 := t0:32" not in b_swz, f"FAIL: swz_u32_lane has redundant trailing t0:32 normalize:\n{b_swz}"

# 4d. Conservative t0:32 dedup pass assertions
b_idx = get_fn("idx_u32_cast")
assert "t0 = mem32[" in b_idx, f"FAIL: idx_u32_cast missing mem32 load:\n{b_idx}"
assert "t0:32 := t0:32" not in b_idx, f"FAIL: idx_u32_cast still has redundant t0:32 after mem32 load:\n{b_idx}"
b_ld64 = get_fn("ld64_to_u32_cast")
assert "t0:32 := t0:32" in b_ld64, f"FAIL: ld64_to_u32_cast must KEEP t0:32 after mem64:\n{b_ld64}"

# Global fail-closed dedup check: no surviving t0:32 line may be immediately preceded
# (ignoring blank/comment lines) by a qualifying t0 32-bit zero-extending line.
qual_prev = False
for lineno, raw in enumerate(asm.splitlines(), 1):
    s = raw.strip()
    if not s or s.startswith("//"):
        continue
    if s == "t0:32 := t0:32":
        assert not qual_prev, f"FAIL: redundant t0:32 at line {lineno} after qualifying predecessor"
        qual_prev = True
    elif s.startswith("t0:32 ") or s in ("t0 = zext8(t0)", "t0 = zext16(t0)"):
        qual_prev = True
    elif (s.startswith("t0 = mem8[") or s.startswith("t0 = mem16[") or s.startswith("t0 = mem32[")) and s.endswith("]"):
        qual_prev = True
    else:
        qual_prev = False
print("  PASS: cast/wrap normalization preserved where needed; redundant t0:32 loads/casts eliminated; dedup whitelist verified")
PY

echo "=== 5. Dual-Arch Runtime Differential (sysv_x64 native + aapcs64 QEMU) ==="
cp "$TMP/m3a.asm" "$TMP/prog.asm"
"$SAP" build --target sysv_x64 -I "$TMP" "$ROOT/tests/hydro/fixtures/harness.asm" -o "$TMP/m3a_x64_bin"
"$SAP" build --target aapcs64  -I "$TMP" "$ROOT/tests/hydro/fixtures/harness.asm" -o "$TMP/m3a_a64_bin"
chmod +x "$TMP/m3a_x64_bin" "$TMP/m3a_a64_bin"

set +e
run_x64 "$TMP/m3a_x64_bin"; RC_X64=$?
run_a64 "$TMP/m3a_a64_bin"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: m3a_x64 exited $RC_X64 (expected 42; 100+ code identifies failing type/divisor/op)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: m3a_a64 exited $RC_A64 (expected 42; 100+ code identifies failing type/divisor/op)" >&2; exit 1; }
echo "  PASS: differential const-divisor vs runtime-divisor + edge/cast/wrap checks pass on x64 (exit=$RC_X64) and a64 QEMU (exit=$RC_A64)"

echo "=== ALL M3A OPTIMIZATION TESTS PASSED ==="
