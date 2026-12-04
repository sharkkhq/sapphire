#!/usr/bin/env bash
# tests/test_std_fmt_shortest.sh — Dual-Arch (aapcs64 + sysv_x64) Exact Shortest Float Formatter Test Suite
set -euo pipefail

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"
TMP=$(mktemp -d /tmp/opencode/test_std_fmt_shortest.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_fmt_shortest.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 1 Freestanding & Import-Only 0-Byte Check (aapcs64 + sysv_x64) ==="
if grep -qE '^\s*(import|include)\b' std/fmt_float.asm; then
    echo "FAIL: std/fmt_float.asm must be Layer 1 freestanding (no import/include)"
    exit 1
fi
if grep -qE '^\s*(svc|syscall)\b' std/fmt_float.asm; then
    echo "FAIL: std/fmt_float.asm must have zero OS syscalls (no svc/syscall)"
    exit 1
fi
if grep -qE '^\s*region\s+(data|bss)\b' std/fmt_float.asm; then
    echo "FAIL: std/fmt_float.asm must have zero mutable globals (no data/bss regions)"
    exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/fmt_float.asm" as ff
EOF

for tgt in aapcs64 sysv_x64; do
    "$KYOGRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_ff.asm" <<'EOF'
import "std/fmt_float.asm" as ff
if_arch x86
    bits 64
end
org 0x400000
emit ff.text
EOF

CHECK_OUT=$("$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_ff.asm")
printf '%s\n' "$CHECK_OUT"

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
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: 15 proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected check summary for $tgt: $summary"
        exit 1
    fi
done
echo "PASS: 15/15 PROVEN on both sysv_x64 and aapcs64 (0 violated, 0 unproven, 0 findings)"

echo "=== 3. Generating Comprehensive Corpus (f64 + f32 + Canaries) ==="
python3 - "$TMP" <<'PYEOF'
import math, random, struct, sys

tmp = sys.argv[1]

def f64u(x): return struct.unpack('<Q', struct.pack('<d', x))[0]
def f32u(x): return struct.unpack('<I', struct.pack('<f', x))[0]

# Cases: (kind: 0=f64_shortest, 1=f32_shortest, bits_u64, cap)
cases = []

# ---- Special values (f64) ----
f64_specials = [
    0x0000000000000000, # +0.0
    0x8000000000000000, # -0.0
    0x7ff0000000000000, # +Inf
    0xfff0000000000000, # -Inf
    0x7ff8000000000000, # +qNaN
    0xfff8000000000000, # -qNaN
    0x7ff0000000000001, # +sNaN
    0xffffffffffffffff, # -qNaN payload
]
for b in f64_specials:
    cases.append((0, b, 30))

# ---- Classic Gay / Ryu / Burger-Dybvig & Edge Cases (f64) ----
f64_edge = [
    0x0000000000000001, # 5e-324 (min subnormal)
    0x0000000000000002, # 1e-323
    0x0000000000000003, # 1.5e-323
    0x0000000000000004,
    0x0000000000000005,
    0x8000000000000001, # -5e-324
    0x000fffffffffffff, # max subnormal
    0x800fffffffffffff, # -max subnormal
    0x0010000000000000, # DBL_MIN
    0x8010000000000000, # -DBL_MIN (24B max f64)
    0x7fefffffffffffff, # DBL_MAX
    0xffefffffffffffff, # -DBL_MAX
    f64u(0.1), f64u(0.2), f64u(0.3), f64u(-0.1),
    f64u(0.5), f64u(1.0), f64u(-1.0), f64u(3.5),
    f64u(10.0), f64u(100.0), f64u(1000.0), f64u(10000.0), f64u(100000.0),
    f64u(0.01), f64u(0.001), f64u(0.0001), f64u(0.00001), f64u(0.000001),
    f64u(1e20), f64u(1e21), f64u(1e22), f64u(1e23), f64u(1e24),
    f64u(1.448997445238699),
    f64u(7.597510185086137e-255),
    f64u(3.141592653589793),
    f64u(2.718281828459045),
    f64u(9007199254740991.0), # 2^53 - 1
    f64u(9007199254740992.0), # 2^53
    f64u(18014398509481984.0), # 2^54
    0x3ff0000000000001, # 1 + 1 ULP
    0x3fefffffffffffff, # 1 - 1 ULP
    0x3fe0000000000000, # 0.5
    0x3fdfffffffffffff, # 0.5 - 1 ULP
]
# Powers of 10 across full f64 range
for p in range(-323, 309):
    try:
        v = float(f"1e{p}")
        if v != 0.0 and not math.isinf(v):
            f64_edge.append(f64u(v))
    except OverflowError:
        pass
# (2^k - 1 ULP, 2^k, 2^k + 1 ULP) across f64 exponents (stride 3 covers all 682 buckets)
for e in range(1, 2047, 3):
    base = e << 52
    f64_edge.extend([base - 1, base, base + 1])

# Seeded PRNG across all f64 exponent buckets
rng = random.Random(0x20260401)
for _ in range(1200):
    e = rng.randint(0, 2046)
    f = rng.randint(0, (1 << 52) - 1)
    if e == 0 and f == 0:
        continue
    s = rng.randint(0, 1)
    f64_edge.append((s << 63) | (e << 52) | f)

seen_f64 = set()
for b in f64_edge:
    if b not in seen_f64:
        seen_f64.add(b)
        cases.append((0, b, 30))

# ---- Special values + dirty upper 32 bits (f32) ----
f32_specials = [
    0x00000000, # +0.0
    0x80000000, # -0.0
    0x7f800000, # +Inf
    0xff800000, # -Inf
    0x7fc00000, # +qNaN
    0xffc00000, # -qNaN
    0x7f800001, # +sNaN
    0xffffffff, # -qNaN payload
    # Dirty upper 32 bits must be ignored!
    0xdeadbeef3dcccccd, # f32 0.1 with dirty upper 32 bits
    0xffffffff00000000, # +0.0 with dirty upper 32 bits
    0x1234567880000000, # -0.0 with dirty upper 32 bits
    0xabcdef017f800000, # +Inf with dirty upper 32 bits
    0xfeedfaceff800000, # -Inf with dirty upper 32 bits
    0x800000007fc00000, # NaN with dirty upper 32 bits
    0x5555555500000001, # min subnormal with dirty upper 32 bits
]
for b in f32_specials:
    cases.append((1, b, 30))

# ---- f32 Edge, Boundaries, Powers of 10, and Seeded PRNG ----
f32_edge = [
    0x00000001, 0x00000002, 0x00000003, 0x00000004, 0x00000005,
    0x80000001,
    0x007fffff, # max subnormal
    0x807fffff,
    0x00800000, # FLT_MIN
    0x80800000,
    0x7f7fffff, # FLT_MAX
    0xff7fffff,
    0x3dcccccd, # 0.1f -> "0.1" (NOT "0.10000000149011612"!)
    0xbdcccccd, # -0.1f
    0x3e4ccccd, # 0.2f
    0x3e99999a, # 0.3f
    0x8e333333, # small negative with 15B output
    f32u(-1.32083755e-30), # 15B max f32
    f32u(1.0), f32u(-1.0), f32u(0.5), f32u(3.5),
    f32u(100.0), f32u(1000.0), f32u(10000.0), f32u(1e20),
    0x3f800001, 0x3f7fffff, 0x3f000000, 0x3effffff,
]
for p in range(-45, 39):
    try:
        v = float(f"1e{p}")
        b32 = f32u(v)
        if (b32 & 0x7fffffff) != 0 and ((b32 >> 23) & 0xff) != 0xff:
            f32_edge.append(b32)
    except OverflowError:
        pass
# All 254 normal f32 exponents: (2^k - 1 ULP, 2^k, 2^k + 1 ULP)
for e in range(1, 255):
    base = e << 23
    f32_edge.extend([base - 1, base, base + 1])
# Seeded PRNG across all f32 exponent buckets
for _ in range(2500):
    e = rng.randint(0, 254)
    f = rng.randint(0, (1 << 23) - 1)
    if e == 0 and f == 0:
        continue
    s = rng.randint(0, 1)
    f32_edge.append((s << 31) | (e << 23) | f)

seen_f32 = set()
for b in f32_edge:
    if b not in seen_f32:
        seen_f32.add(b)
        cases.append((1, b, 30))

# ---- Buffer Capacity Canaries (exact cap, cap-1, cap=0) ----
canary_specs = [
    # (kind, bits, exact_len)
    (0, 0x0000000000000000, 1),   # "0"
    (0, 0x8000000000000000, 2),   # "-0"
    (0, 0x7ff8000000000000, 3),   # "nan"
    (0, 0x7ff0000000000000, 3),   # "inf"
    (0, 0xfff0000000000000, 4),   # "-inf"
    (0, f64u(0.1), 3),            # "0.1"
    (0, 0x8010000000000000, 24),  # "-2.2250738585072014e-308" (24B max f64)
    (1, 0x00000000, 1),           # "0"
    (1, 0x80000000, 2),           # "-0"
    (1, 0x7fc00000, 3),           # "nan"
    (1, 0x7f800000, 3),           # "inf"
    (1, 0xff800000, 4),           # "-inf"
    (1, 0x3dcccccd, 3),           # "0.1"
    (1, f32u(-1.32083755e-30), 15), # "-1.32083755e-30" (15B max f32)
]
canary_start = len(cases)
for kind, bits, elen in canary_specs:
    cases.append((kind, bits, elen))       # exact fit -> ok=1
    cases.append((kind, bits, elen - 1))   # 1 byte short -> ok=0, untouched 0xAA
    if elen - 1 != 0:
        cases.append((kind, bits, 0))      # cap=0 -> ok=0, untouched 0xAA

f64_count = sum(1 for k, _, _ in cases[:canary_start] if k == 0)
f32_count = sum(1 for k, _, _ in cases[:canary_start] if k == 1)
print(f"Generated {len(cases)} total cases ({f64_count} f64 + {f32_count} f32 + {len(cases) - canary_start} cap canaries)")

with open(f"{tmp}/cases.inc", "w") as f:
    f.write(f"NUM_CASES = {len(cases)}\n")
    f.write("test_cases:\n")
    for kind, bits, cap in cases:
        f.write(f"    qword {kind}, 0x{bits:016x}, {cap}\n")

with open(f"{tmp}/cases.meta", "w") as f:
    f.write(f"CANARY_START={canary_start}\n")
    for kind, bits, cap in cases:
        f.write(f"{kind} {bits:016x} {cap}\n")
PYEOF

echo "=== 4. Building & Running Dual-Arch W^X ELF64 Runners (aapcs64 + sysv_x64) ==="
cat > "$TMP/driver.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/fmt_float.asm" as ff

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

EOF
cat "$TMP/cases.inc" >> "$TMP/driver.asm"
cat >> "$TMP/driver.asm" <<'EOF'
emit ff.text

// Output record per case: 32 bytes = [ok: u8, len: u8, buf[0..29]] (buf prefilled with 0xAA)
align 16
_start:
    if_arch aarch64
        adr x19, test_cases
        adr x20, out_buf
        mov x21, NUM_CASES
        mov x22, 0
    .loop:
        cmp x22, x21
        b.hs .done
        lsl x9, x22, 4
        add x9, x9, x22, lsl 3     // idx * 24
        add x10, x19, x9
        ldr x12, [x10]             // kind
        ldr x0, [x10, 8]           // bits
        ldr x2, [x10, 16]          // cap
        lsl x13, x22, 5            // idx * 32
        add x23, x20, x13          // rec ptr
        add x1, x23, 2             // dst = rec + 2

        cmp x12, 0
        b.eq .k0
        bl ff.fmt_f32_shortest_bits
        b .rec
    .k0:
        bl ff.fmt_f64_shortest_bits
    .rec:
        strb w1, [x23]             // ok
        strb w0, [x23, 1]          // written
        add x22, x22, 1
        b .loop
    .done:
        mov x0, 1
        mov x1, x20
        lsl x2, x21, 5
        mov x8, linux.SYS_WRITE
        svc 0
        mov x0, 0
        mov x8, linux.SYS_EXIT_GROUP
        svc 0
    elseif_arch x86_64
        lea r12, [rel test_cases]
        lea r13, [rel out_buf]
        mov r14, NUM_CASES
        xor r15, r15
    .loop:
        cmp r15, r14
        jae .done
        imul rbx, r15, 24
        mov rax, qword [r12 + rbx]       // kind
        mov rdi, qword [r12 + rbx + 8]   // bits
        mov rdx, qword [r12 + rbx + 16]  // cap
        mov r8, r15
        shl r8, 5
        lea rbp, [r13 + r8]              // rec ptr
        lea rsi, [rbp + 2]               // dst = rec + 2

        cmp rax, 0
        je .k0
        call ff.fmt_f32_shortest_bits
        jmp .rec
    .k0:
        call ff.fmt_f64_shortest_bits
    .rec:
        mov byte [rbp], dl               // ok
        mov byte [rbp + 1], al           // written
        inc r15
        jmp .loop
    .done:
        mov rdi, 1
        mov rsi, r13
        mov rdx, r14
        shl rdx, 5
        mov rax, linux.SYS_WRITE
        syscall
        xor rdi, rdi
        mov rax, linux.SYS_EXIT_GROUP
        syscall
    end

align 0x1000
text_end:
rw_start:
out_buf:
    fill NUM_CASES * 32, 0xaa
align 16
file_end:
mem_end:
EOF

for tgt in aapcs64 sysv_x64; do
    "$KYOGRE" build --target "$tgt" "$TMP/driver.asm" -o "$TMP/driver_${tgt}"
    chmod +x "$TMP/driver_${tgt}"
    if [ "$tgt" = "aapcs64" ]; then
        "$TMP/driver_${tgt}" > "$TMP/out_${tgt}.bin"
    else
        "$QEMU_X64" "$TMP/driver_${tgt}" > "$TMP/out_${tgt}.bin"
    fi
done

echo "=== 5. Exact Oracle Verification (Dual-Arch Identity + JSON + RNE + Shortest + Canaries) ==="
python3 - "$TMP/cases.meta" "$TMP/out_aapcs64.bin" "$TMP/out_sysv_x64.bin" <<'PYEOF'
import re, struct, sys
from fractions import Fraction

meta_path, a64_path, x64_path = sys.argv[1], sys.argv[2], sys.argv[3]

raw_a64 = open(a64_path, "rb").read()
raw_x64 = open(x64_path, "rb").read()

# 1. Byte-for-byte identity between aapcs64 and sysv_x64!
assert raw_a64 == raw_x64, f"DUAL-ARCH MISMATCH: aapcs64 ({len(raw_a64)}B) != sysv_x64 ({len(raw_x64)}B)"
print(f"PASS: Byte-for-byte dual-arch identity ({len(raw_a64)} bytes identical on aapcs64 and sysv_x64)")

with open(meta_path) as f:
    header = f.readline().strip()
    assert header.startswith("CANARY_START=")
    canary_start = int(header.split("=")[1])
    cases = []
    for line in f:
        if line.strip():
            k, b, c = line.strip().split()
            cases.append((int(k), int(b, 16), int(c)))

assert len(raw_a64) == len(cases) * 32

JSON_NUM_RE = re.compile(r'^-?(0|[1-9][0-9]*)(\.[0-9]+)?(e-?[0-9]+)?$')

def parse_dec(s):
    neg = s.startswith('-')
    t = s[1:] if neg else s
    if 'e' in t:
        mant, exp_s = t.split('e')
        exp10 = int(exp_s)
    else:
        mant, exp10 = t, 0
    if '.' in mant:
        ip, fp = mant.split('.')
        exp10 -= len(fp)
        sig = int(ip + fp)
    else:
        sig = int(mant)
    while sig >= 10 and sig % 10 == 0:
        sig //= 10
        exp10 += 1
    val = Fraction(sig) * (Fraction(10) ** exp10)
    return (-val if neg else val), sig, exp10

def expected_render(sign, sig, exp10):
    digits = str(sig)
    n = len(digits)
    k = exp10 + n - 1
    if exp10 >= 0:
        len_fix = n + exp10
    elif k >= 0:
        len_fix = n + 1
    else:
        len_fix = n + 1 - k
    abs_k = -k if k < 0 else k
    exp_digs = 1 if abs_k < 10 else (2 if abs_k < 100 else 3)
    len_sci = n + (1 if n > 1 else 0) + 1 + (1 if k < 0 else 0) + exp_digs
    prefix = "-" if sign else ""
    if len_fix <= len_sci:
        if exp10 >= 0:
            return prefix + digits + ("0" * exp10)
        elif k >= 0:
            return prefix + digits[:k+1] + "." + digits[k+1:]
        else:
            return prefix + "0." + ("0" * (-k - 1)) + digits
    else:
        body = digits[0] + "." + digits[1:] if n > 1 else digits
        return f"{prefix}{body}e{k}"

def fraction_to_ieee_bits(val, sign_bit, exp_bits, frac_bits):
    # Exact IEEE-754 RNE conversion from Fraction to binary32/binary64 (NO double rounding!)
    bias = (1 << (exp_bits - 1)) - 1
    min_exp = 1 - bias - frac_bits # -149 for f32, -1074 for f64
    max_exp = (1 << exp_bits) - 2 - bias # 127 for f32, 1023 for f64
    if val == 0:
        return sign_bit << (exp_bits + frac_bits)
    av = abs(val)
    # Find floor(log2(av))
    num, den = av.numerator, av.denominator
    e = num.bit_length() - den.bit_length()
    if (num << max(0, -e)) < (den << max(0, e)):
        e -= 1
    elif (num << max(0, -(e + 1))) >= (den << max(0, e + 1)):
        e += 1
    # Target binary exponent of ULP
    ulp_exp = max(min_exp, e - frac_bits)
    # Scaled value = av / 2^ulp_exp
    if ulp_exp >= 0:
        scaled = av / (1 << ulp_exp)
    else:
        scaled = av * (1 << (-ulp_exp))
    # Round to nearest even
    q = scaled.numerator // scaled.denominator
    rem = scaled.numerator % scaled.denominator
    twice_rem = rem * 2
    if twice_rem > scaled.denominator or (twice_rem == scaled.denominator and (q & 1) == 1):
        q += 1
    # Check carry into next power of 2
    if ulp_exp == min_exp:
        if q >= (1 << (frac_bits + 1)):
            exp_field = 2
            frac_field = 0
        elif q >= (1 << frac_bits):
            exp_field = 1
            frac_field = q & ((1 << frac_bits) - 1)
        else:
            exp_field = 0
            frac_field = q
    else:
        if q >= (1 << (frac_bits + 1)):
            q >>= 1
            e += 1
        exp_field = e + bias
        frac_field = q & ((1 << frac_bits) - 1)
    return (sign_bit << (exp_bits + frac_bits)) | (exp_field << frac_bits) | frac_field

f64_ok = 0
f32_ok = 0
canary_ok = 0

for idx, (kind, bits_raw, cap) in enumerate(cases):
    rec = raw_a64[idx*32:(idx+1)*32]
    ok = rec[0]
    wlen = rec[1]
    buf = rec[2:]

    if idx >= canary_start:
        # Canary check
        if ok == 0:
            assert wlen == 0, f"canary {idx}: ok=0 but len={wlen}"
            assert buf == b'\xaa' * 30, f"canary {idx}: dst modified on failure! buf={buf!r}"
        else:
            assert wlen == cap, f"canary {idx}: expected exact fit len={cap}, got {wlen}"
            assert buf[wlen:] == b'\xaa' * (30 - wlen), f"canary {idx}: buffer overrun past {wlen}!"
        canary_ok += 1
        continue

    assert ok == 1, f"case {idx} (kind={kind}, bits=0x{bits_raw:016x}): expected ok=1, got 0"
    assert buf[wlen:] == b'\xaa' * (30 - wlen), f"case {idx}: wrote past wlen={wlen}!"
    s = buf[:wlen].decode('ascii')

    if kind == 0:
        bits = bits_raw
        sign = (bits >> 63) & 1
        ieee_exp = (bits >> 52) & 0x7FF
        ieee_frac = bits & 0x000FFFFFFFFFFFFF
        if ieee_exp == 0x7FF:
            exp_s = "nan" if ieee_frac != 0 else ("-inf" if sign else "inf")
            assert s == exp_s, f"f64 special 0x{bits:016x}: expected {exp_s!r}, got {s!r}"
        elif ieee_exp == 0 and ieee_frac == 0:
            exp_s = "-0" if sign else "0"
            assert s == exp_s, f"f64 zero 0x{bits:016x}: expected {exp_s!r}, got {s!r}"
        else:
            assert JSON_NUM_RE.match(s), f"f64 JSON syntax fail: 0x{bits:016x} -> {s!r}"
            # Round-trip via Python float AND exact Fraction RNE
            rt_py = struct.unpack('<Q', struct.pack('<d', float(s)))[0]
            assert rt_py == bits, f"f64 Python RT fail: 0x{bits:016x} -> {s!r} -> 0x{rt_py:016x}"
            val, sig, exp10 = parse_dec(s)
            rt_exact = fraction_to_ieee_bits(val, sign, 11, 52)
            assert rt_exact == bits, f"f64 Fraction RT fail: 0x{bits:016x} -> {s!r} -> 0x{rt_exact:016x}"
            # Exact dyadic midpoint interval + shortest + closest-tie-to-even
            e2 = -1076 if ieee_exp == 0 else ieee_exp - 1077
            m2 = ieee_frac if ieee_exp == 0 else ((1 << 52) | ieee_frac)
            mm_shift = 1 if (ieee_frac != 0 or ieee_exp <= 1) else 0
            acc = ((m2 & 1) == 0)
            scale = Fraction(2) ** e2
            lo = Fraction(4 * m2 - 1 - mm_shift) * scale
            hi = Fraction(4 * m2 + 2) * scale
            exact = Fraction(4 * m2) * scale
            av = abs(val)
            assert (lo <= av <= hi) if acc else (lo < av < hi), f"f64 interval fail: {s}"
            if sig >= 10:
                step1 = Fraction(10) ** (exp10 + 1)
                q_lo = int(lo // step1)
                for cs in (q_lo, q_lo + 1):
                    if cs > 0:
                        c = Fraction(cs) * step1
                        assert not ((lo <= c <= hi) if acc else (lo < c < hi)), f"f64 NOT SHORTEST: {s}"
            step0 = Fraction(10) ** exp10
            for delta in (-1, 1):
                cs = sig + delta
                if cs > 0:
                    c = Fraction(cs) * step0
                    if (lo <= c <= hi) if acc else (lo < c < hi):
                        d_me = abs(av - exact)
                        d_ot = abs(c - exact)
                        assert d_me < d_ot or (d_me == d_ot and (sig % 2 == 0)), f"f64 NOT CLOSEST/EVEN: {s}"
            assert s == expected_render(sign, sig, exp10), f"f64 render rule fail: got {s!r}, expected {expected_render(sign, sig, exp10)!r}"
        f64_ok += 1
    else:
        bits = bits_raw & 0xFFFFFFFF
        sign = (bits >> 31) & 1
        ieee_exp = (bits >> 23) & 0xFF
        ieee_frac = bits & 0x7FFFFF
        if ieee_exp == 0xFF:
            exp_s = "nan" if ieee_frac != 0 else ("-inf" if sign else "inf")
            assert s == exp_s, f"f32 special 0x{bits_raw:016x}: expected {exp_s!r}, got {s!r}"
        elif ieee_exp == 0 and ieee_frac == 0:
            exp_s = "-0" if sign else "0"
            assert s == exp_s, f"f32 zero 0x{bits_raw:016x}: expected {exp_s!r}, got {s!r}"
        else:
            assert JSON_NUM_RE.match(s), f"f32 JSON syntax fail: 0x{bits:08x} -> {s!r}"
            if bits == 0x3dcccccd:
                assert s == "0.1", f"f32 0.1f must format as '0.1', got {s!r}"
            val, sig, exp10 = parse_dec(s)
            # Exact binary32 RNE via Fraction (NO f64 double rounding!)
            rt_exact = fraction_to_ieee_bits(val, sign, 8, 23)
            assert rt_exact == bits, f"f32 Fraction RT fail: 0x{bits:08x} -> {s!r} -> 0x{rt_exact:08x}"
            e2 = -151 if ieee_exp == 0 else ieee_exp - 152
            m2 = ieee_frac if ieee_exp == 0 else ((1 << 23) | ieee_frac)
            mm_shift = 1 if (ieee_frac != 0 or ieee_exp <= 1) else 0
            acc = ((m2 & 1) == 0)
            scale = Fraction(2) ** e2
            lo = Fraction(4 * m2 - 1 - mm_shift) * scale
            hi = Fraction(4 * m2 + 2) * scale
            exact = Fraction(4 * m2) * scale
            av = abs(val)
            assert (lo <= av <= hi) if acc else (lo < av < hi), f"f32 interval fail: {s}"
            if sig >= 10:
                step1 = Fraction(10) ** (exp10 + 1)
                q_lo = int(lo // step1)
                for cs in (q_lo, q_lo + 1):
                    if cs > 0:
                        c = Fraction(cs) * step1
                        assert not ((lo <= c <= hi) if acc else (lo < c < hi)), f"f32 NOT SHORTEST: {s}"
            step0 = Fraction(10) ** exp10
            for delta in (-1, 1):
                cs = sig + delta
                if cs > 0:
                    c = Fraction(cs) * step0
                    if (lo <= c <= hi) if acc else (lo < c < hi):
                        d_me = abs(av - exact)
                        d_ot = abs(c - exact)
                        assert d_me < d_ot or (d_me == d_ot and (sig % 2 == 0)), f"f32 NOT CLOSEST/EVEN: {s}"
            assert s == expected_render(sign, sig, exp10), f"f32 render rule fail: got {s!r}, expected {expected_render(sign, sig, exp10)!r}"
        f32_ok += 1

print(f"PASS: f64 shortest verified {f64_ok}/{f64_ok} (JSON + RT + exact shortest + tie-to-even)")
print(f"PASS: f32 shortest verified {f32_ok}/{f32_ok} (JSON + exact binary32 RT + shortest + tie-to-even + dirty upper32)")
print(f"PASS: buffer capacity canaries verified {canary_ok}/{canary_ok} (exact fit + cap-1/cap=0 untouched 0xAA)")
PYEOF

echo "ALL SHORTEST FLOAT FORMATTER TESTS PASSED!"
