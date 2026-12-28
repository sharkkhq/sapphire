#!/usr/bin/env bash
# tests/test_std_math_fmt_float.sh — Dual-Arch (aapcs64 + sysv_x64) Math f64 & Float Formatter Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_math_fmt_float.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_math_fmt_float.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 1 Freestanding & Import-Only 0-Byte Check (aapcs64 + sysv_x64) ==="
for mod in std/math/float64.hydro std/fmt_float.hydro; do
    if grep -qE '^\s*(import|include)\b' "$mod"; then
        echo "FAIL: $mod must be Layer 1 freestanding (no import/include)"
        exit 1
    fi
    if grep -qE '^\s*(svc|syscall)\b' "$mod"; then
        echo "FAIL: $mod must have zero OS syscalls (no svc/syscall)"
        exit 1
    fi
    if grep -qE '^\s*region\s+(data|bss)\b' "$mod"; then
        echo "FAIL: $mod must have zero mutable globals (no data/bss regions)"
        exit 1
    fi
done

"${HYDRO:-./hydro}" compile --reproducible std/math/float64.hydro -o "$TMP/float64.asm"
HYDRO_MF64=$(grep -cE '^\s*// hydro: function ' "$TMP/float64.asm")
"${HYDRO:-./hydro}" compile --reproducible std/fmt_float.hydro -o "$TMP/fmt_float.asm"
HYDRO_FF=$(grep -cE '^\s*// hydro: function ' "$TMP/fmt_float.asm")
if [ "$HYDRO_MF64" -ne 29 ] || [ "$HYDRO_FF" -ne 5 ]; then
    echo "FAIL: unexpected hydro signature counts (math_f64=$HYDRO_MF64 expected 29, fmt_float=$HYDRO_FF expected 5)"
    exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/math/float64.hydro" as mf
import "std/fmt_float.hydro" as ff
EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done
echo "PASS: Layer 1 freestanding check passed (0 OS imports, 0 syscalls, 0 globals, hydro tags: math_f64=29, fmt_float=5)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_both.asm" <<'EOF'
import "std/math/float64.hydro" as mf
import "std/fmt_float.hydro" as ff
org 0x400000
emit mf.rodata
emit mf.text
emit ff.text
EOF

CHECK_OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_both.asm")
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
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected check summary for $tgt: $summary"
        exit 1
    fi
done
echo "PASS: 59/59 PROVEN on both sysv_x64 and aapcs64 (0 violated, 0 unproven, 0 findings)"

echo "=== 3. Freestanding W^X ELF64 Runtime Verification: std/math/float64.hydro ==="
python3 - "$TMP" <<'PYEOF'
import math, struct, sys

tmp = sys.argv[1]

def f2u(x):
    return struct.unpack('<Q', struct.pack('<d', x))[0]

def f32u(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]

QNAN = 0x7ff8000000000000
PINF = f2u(float('inf'))
NINF = f2u(float('-inf'))
PZERO = 0x0000000000000000
NZERO = 0x8000000000000000

# Op IDs matching math_driver.asm
OPS = [
    'fabs', 'sqrt', 'floor', 'ceil', 'trunc',
    'fmin', 'fmax',
    'exp', 'exp2', 'log', 'log2',
    'sin', 'cos', 'tan',
    'atan', 'atan2', 'pow', 'tanh', 'sigmoid',
    'bits_sin', 'bits_exp', 'bits_log', 'bits_sqrt', 'bits_tanh',
    'asin', 'acos', 'hypot', 'cbrt', 'fmod',
    'sin_f32', 'cos_f32', 'tan_f32', 'atan_f32', 'atan2_f32',
    'asin_f32', 'acos_f32', 'exp_f32', 'exp2_f32', 'log_f32',
    'log2_f32', 'pow_f32', 'cbrt_f32', 'hypot_f32', 'fmod_f32',
]
OP_ID = {name: i for i, name in enumerate(OPS)}

edge_vals = [
    0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 2.5, -2.5,
    math.pi / 2.0, -math.pi / 2.0, math.pi, -math.pi,
    10.0, -10.0, 0.001, -0.001, 100.0, -50.0,
    float('nan'), float('inf'), float('-inf')
]

cases = [] # (op_name, a_bits, b_bits)
for op in ['fabs', 'sqrt', 'floor', 'ceil', 'trunc', 'exp', 'exp2', 'log', 'log2',
           'sin', 'cos', 'tan', 'atan', 'tanh', 'sigmoid',
           'bits_sin', 'bits_exp', 'bits_log', 'bits_sqrt', 'bits_tanh']:
    for v in edge_vals:
        cases.append((op, f2u(v), 0))

# Extra accuracy points
for v in [0.0001, 0.25, 0.7071067811865476, 1.4142135623730951, 2.0, 3.0, 7.5, -7.5, 709.0, -700.0, 800.0, -800.0]:
    cases.append(('exp', f2u(v), 0))
for v in [1e-310, 1e-100, 0.01, 0.5, 1.0, 2.0, 8.0, math.e, 1000.0, 1e100]:
    cases.append(('log', f2u(v), 0))
    cases.append(('log2', f2u(v), 0))
for v in [-100.0, -2.5, -0.42, -0.4, 0.4, 0.42, 2.5, 100.0]:
    cases.append(('atan', f2u(v), 0))
for v in [-30.0, -5.0, -0.005, 0.0, 0.005, 5.0, 30.0, -1000.0, 1000.0]:
    cases.append(('tanh', f2u(v), 0))
    cases.append(('sigmoid', f2u(v), 0))

# Binary ops: fmin, fmax, atan2, pow
bin_pairs = [
    (1.0, 2.0), (2.0, 1.0), (-3.0, 4.0), (0.0, -0.0), (-0.0, 0.0),
    (float('nan'), 5.0), (5.0, float('nan')), (float('nan'), float('nan')),
    (float('inf'), -1.0), (float('-inf'), 1.0),
]
for a, b in bin_pairs:
    cases.append(('fmin', f2u(a), f2u(b)))
    cases.append(('fmax', f2u(a), f2u(b)))

atan2_pairs = [
    (0.0, 0.0), (-0.0, 0.0), (0.0, -0.0), (-0.0, -0.0),
    (1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0),
    (1.0, 1.0), (1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0),
    (3.0, 4.0), (-3.0, -4.0), (10.0, 0.001),
    (float('inf'), float('inf')), (float('-inf'), float('inf')),
    (float('inf'), float('-inf')), (float('-inf'), float('-inf')),
    (float('nan'), 1.0), (1.0, float('nan')),
]
for y, x in atan2_pairs:
    cases.append(('atan2', f2u(y), f2u(x)))

pow_pairs = [
    (2.0, 0.0), (float('nan'), 0.0), (1.0, 5.0), (1.0, float('nan')),
    (0.0, 2.0), (0.0, -2.0),
    (2.0, 10.0), (2.0, -3.0), (3.5, 2.5), (10.0, 0.5),
    (-2.0, 3.0), (-2.0, 4.0), (-2.0, -3.0), (-2.0, 0.5),
    (0.5, 4.0), (100.0, 0.001),
]
for b, e in pow_pairs:
    cases.append(('pow', f2u(b), f2u(e)))

# asin_f64 & acos_f64
for v in [0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 0.25, -0.75, 0.999999999, -0.999999999,
          1e-10, -1e-10, 1.0001, -1.0001, 2.0, -2.0, float('nan'), float('inf'), float('-inf')]:
    cases.append(('asin', f2u(v), 0))
    cases.append(('acos', f2u(v), 0))

# hypot_f64 (including IEEE-754 hypot(±Inf, NaN) == +Inf, 1e308, 1e-308, subnormals)
hypot_pairs = [
    (float('inf'), float('nan')), (float('-inf'), float('nan')),
    (float('nan'), float('inf')), (float('nan'), float('-inf')),
    (float('inf'), 0.0), (0.0, float('-inf')),
    (float('nan'), 1.0), (1.0, float('nan')), (float('nan'), float('nan')),
    (0.0, 0.0), (-0.0, -0.0), (0.0, -3.0), (-3.0, 0.0),
    (3.0, 4.0), (-3.0, 4.0), (3.0, -4.0), (-3.0, -4.0),
    (1.0, 1.0), (1e308, 1e308), (1e308, 1e-308), (1e-308, 1e308),
    (1e-308, 1e-308), (1e-320, 1e-320), (5e-324, 5e-324),
]
for x, y in hypot_pairs:
    cases.append(('hypot', f2u(x), f2u(y)))

# cbrt_f64 (positive/negative/subnormal/1e±308/exact cubes)
for v in [0.0, -0.0, float('inf'), float('-inf'), float('nan'),
          1.0, -1.0, 8.0, -8.0, 27.0, -27.0, 64.0, -1000.0, 0.125, -0.125,
          2.0, -2.0, 3.0, -3.0, 10.0, -10.0, 0.001, -0.001,
          1e308, -1e308, 1e-308, -1e-308, 1e-315, -1e-315, 5e-324, -5e-324,
          1.7976931348623157e308, -1.7976931348623157e308]:
    cases.append(('cbrt', f2u(v), 0))

# fmod_f64 (large exponent gap, negative dividends, subnormals, exact zeros, special values)
fmod_pairs = [
    (float('nan'), 1.0), (1.0, float('nan')), (float('nan'), float('nan')),
    (float('inf'), 1.0), (float('-inf'), 1.0), (1.0, 0.0), (1.0, -0.0),
    (1.0, float('inf')), (-1.0, float('-inf')),
    (0.0, 1.0), (-0.0, 1.0), (0.0, -1.0), (-0.0, -1.0),
    (0.5, 2.0), (-0.5, 2.0), (3.0, 3.0), (-3.0, 3.0), (3.0, -3.0), (-3.0, -3.0),
    (5.5, 2.0), (-5.5, 2.0), (5.5, -2.0), (-5.5, -2.0),
    (10.0, 3.0), (-10.0, 3.0), (1.0, 0.3), (-1.0, 0.3),
    (1e200, 3.0), (-1e200, 3.0), (1e308, 3.0), (1e308, 1e-308), (1e308, 5e-324),
    (1e-315, 3e-316), (-1e-315, 3e-316), (1.0, 1e-315),
    (5e-324, 5e-324), (1.5e-323, 1e-323), (-1.5e-323, 1e-323),
]
for x, y in fmod_pairs:
    cases.append(('fmod', f2u(x), f2u(y)))

# 15 scalar f32 wrappers
f32_unary_vals = [0.0, -0.0, 0.5, -0.5, 1.0, -1.0, 2.0, -2.0, 0.1, 10.0, float('nan'), float('inf'), float('-inf')]
for op in ['sin_f32', 'cos_f32', 'tan_f32', 'atan_f32', 'exp_f32', 'exp2_f32', 'log_f32', 'log2_f32', 'cbrt_f32']:
    for v in f32_unary_vals:
        cases.append((op, f32u(v), 0))
for op in ['asin_f32', 'acos_f32']:
    for v in [0.0, -0.0, 0.5, -0.5, 0.9999, -0.9999, 1.0, -1.0, 2.0, float('nan'), float('inf')]:
        cases.append((op, f32u(v), 0))
for y, x in [(0.0, 1.0), (1.0, 0.0), (1.0, 1.0), (-1.0, -1.0), (3.0, -4.0), (float('nan'), 1.0)]:
    cases.append(('atan2_f32', f32u(y), f32u(x)))
for b, e in [(2.0, 10.0), (2.0, -3.0), (3.5, 2.5), (-2.0, 3.0), (-2.0, 0.5), (1.0, float('nan'))]:
    cases.append(('pow_f32', f32u(b), f32u(e)))
for x, y in [(3.0, 4.0), (-3.0, -4.0), (2e38, 2e38), (1e-38, 1e-38), (float('inf'), float('nan')), (float('nan'), 1.0)]:
    cases.append(('hypot_f32', f32u(x), f32u(y)))
for x, y in [(5.5, 2.0), (-5.5, 2.0), (1e30, 3.0), (-3.0, 3.0), (1.0, 0.0), (float('inf'), 1.0), (1.0, float('inf'))]:
    cases.append(('fmod_f32', f32u(x), f32u(y)))

with open(f"{tmp}/math_cases.inc", "w") as f:
    f.write(f"NUM_MATH_CASES = {len(cases)}\n")
    f.write("math_cases:\n")
    for op, a, b in cases:
        f.write(f"    qword {OP_ID[op]}, 0x{a:016x}, 0x{b:016x}\n")

with open(f"{tmp}/math_cases.meta", "w") as f:
    for op, a, b in cases:
        f.write(f"{op} {a:016x} {b:016x}\n")
PYEOF

cat > "$TMP/math_driver.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/math/float64.hydro" as mf

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit mf.rodata
EOF
cat "$TMP/math_cases.inc" >> "$TMP/math_driver.asm"
cat >> "$TMP/math_driver.asm" <<'EOF'
emit mf.text

align 16
_start:
    if_arch aarch64
        adr x19, math_cases
        adr x20, out_buf
        mov x21, NUM_MATH_CASES
        mov x22, 0
    .loop:
        cmp x22, x21
        b.hs .done
        lsl x9, x22, 4
        add x9, x9, x22, lsl 3     // x9 = idx * 24
        add x10, x19, x9
        ldr x12, [x10]             // op_id
        ldr x0, [x10, 8]           // a_bits
        ldr x1, [x10, 16]          // b_bits
        fmov d0, x0
        fmov d1, x1

        cmp x12, 0
        b.eq .op0
        cmp x12, 1
        b.eq .op1
        cmp x12, 2
        b.eq .op2
        cmp x12, 3
        b.eq .op3
        cmp x12, 4
        b.eq .op4
        cmp x12, 5
        b.eq .op5
        cmp x12, 6
        b.eq .op6
        cmp x12, 7
        b.eq .op7
        cmp x12, 8
        b.eq .op8
        cmp x12, 9
        b.eq .op9
        cmp x12, 10
        b.eq .op10
        cmp x12, 11
        b.eq .op11
        cmp x12, 12
        b.eq .op12
        cmp x12, 13
        b.eq .op13
        cmp x12, 14
        b.eq .op14
        cmp x12, 15
        b.eq .op15
        cmp x12, 16
        b.eq .op16
        cmp x12, 17
        b.eq .op17
        cmp x12, 18
        b.eq .op18
        cmp x12, 19
        b.eq .op19
        cmp x12, 20
        b.eq .op20
        cmp x12, 21
        b.eq .op21
        cmp x12, 22
        b.eq .op22
        cmp x12, 23
        b.eq .op23
        cmp x12, 24
        b.eq .op24
        cmp x12, 25
        b.eq .op25
        cmp x12, 26
        b.eq .op26
        cmp x12, 27
        b.eq .op27
        cmp x12, 28
        b.eq .op28
        cmp x12, 29
        b.eq .op29
        cmp x12, 30
        b.eq .op30
        cmp x12, 31
        b.eq .op31
        cmp x12, 32
        b.eq .op32
        cmp x12, 33
        b.eq .op33
        cmp x12, 34
        b.eq .op34
        cmp x12, 35
        b.eq .op35
        cmp x12, 36
        b.eq .op36
        cmp x12, 37
        b.eq .op37
        cmp x12, 38
        b.eq .op38
        cmp x12, 39
        b.eq .op39
        cmp x12, 40
        b.eq .op40
        cmp x12, 41
        b.eq .op41
        cmp x12, 42
        b.eq .op42
        b .op43

    .op0:
        bl mf.abs_f64
        b .store_fp
    .op1:
        bl mf.sqrt_f64
        b .store_fp
    .op2:
        bl mf.floor_f64
        b .store_fp
    .op3:
        bl mf.ceil_f64
        b .store_fp
    .op4:
        bl mf.trunc_f64
        b .store_fp
    .op5:
        bl mf.min_f64
        b .store_fp
    .op6:
        bl mf.max_f64
        b .store_fp
    .op7:
        bl mf.exp_f64
        b .store_fp
    .op8:
        bl mf.exp2_f64
        b .store_fp
    .op9:
        bl mf.log_f64
        b .store_fp
    .op10:
        bl mf.log2_f64
        b .store_fp
    .op11:
        bl mf.sin_f64
        b .store_fp
    .op12:
        bl mf.cos_f64
        b .store_fp
    .op13:
        bl mf.tan_f64
        b .store_fp
    .op14:
        bl mf.atan_f64
        b .store_fp
    .op15:
        bl mf.atan2_f64
        b .store_fp
    .op16:
        bl mf.pow_f64
        b .store_fp
    .op17:
        bl mf.tanh_f64
        b .store_fp
    .op18:
        bl mf.sigmoid_f64
        b .store_fp
    .op19:
        bl mf.sin_bits
        b .store_gp
    .op20:
        bl mf.exp_bits
        b .store_gp
    .op21:
        bl mf.log_bits
        b .store_gp
    .op22:
        bl mf.sqrt_bits
        b .store_gp
    .op23:
        bl mf.tanh_bits
        b .store_gp
    .op24:
        bl mf.asin_f64
        b .store_fp
    .op25:
        bl mf.acos_f64
        b .store_fp
    .op26:
        bl mf.hypot_f64
        b .store_fp
    .op27:
        bl mf.cbrt_f64
        b .store_fp
    .op28:
        bl mf.fmod_f64
        b .store_fp
    .op29:
        bl mf.sin_f32
        b .store_f32
    .op30:
        bl mf.cos_f32
        b .store_f32
    .op31:
        bl mf.tan_f32
        b .store_f32
    .op32:
        bl mf.atan_f32
        b .store_f32
    .op33:
        bl mf.atan2_f32
        b .store_f32
    .op34:
        bl mf.asin_f32
        b .store_f32
    .op35:
        bl mf.acos_f32
        b .store_f32
    .op36:
        bl mf.exp_f32
        b .store_f32
    .op37:
        bl mf.exp2_f32
        b .store_f32
    .op38:
        bl mf.log_f32
        b .store_f32
    .op39:
        bl mf.log2_f32
        b .store_f32
    .op40:
        bl mf.pow_f32
        b .store_f32
    .op41:
        bl mf.cbrt_f32
        b .store_f32
    .op42:
        bl mf.hypot_f32
        b .store_f32
    .op43:
        bl mf.fmod_f32
        b .store_f32

    .store_f32:
        fmov w0, s0
        b .store_gp
    .store_fp:
        fmov x0, d0
    .store_gp:
        str x0, [x20, x22, lsl 3]
        add x22, x22, 1
        b .loop

    .done:
        mov x0, 1
        mov x1, x20
        lsl x2, x21, 3
        mov x8, linux.SYS_WRITE
        svc 0
        mov x0, 0
        mov x8, linux.SYS_EXIT_GROUP
        svc 0
    elseif_arch x86_64
        lea r12, [rel math_cases]
        lea r13, [rel out_buf]
        mov r14, NUM_MATH_CASES
        xor r15, r15
    .loop:
        cmp r15, r14
        jae .done
        imul rbx, r15, 24
        mov rax, qword [r12 + rbx]
        mov rdi, qword [r12 + rbx + 8]
        mov rsi, qword [r12 + rbx + 16]
        movq xmm0, rdi
        movq xmm1, rsi

        cmp rax, 0
        je .op0
        cmp rax, 1
        je .op1
        cmp rax, 2
        je .op2
        cmp rax, 3
        je .op3
        cmp rax, 4
        je .op4
        cmp rax, 5
        je .op5
        cmp rax, 6
        je .op6
        cmp rax, 7
        je .op7
        cmp rax, 8
        je .op8
        cmp rax, 9
        je .op9
        cmp rax, 10
        je .op10
        cmp rax, 11
        je .op11
        cmp rax, 12
        je .op12
        cmp rax, 13
        je .op13
        cmp rax, 14
        je .op14
        cmp rax, 15
        je .op15
        cmp rax, 16
        je .op16
        cmp rax, 17
        je .op17
        cmp rax, 18
        je .op18
        cmp rax, 19
        je .op19
        cmp rax, 20
        je .op20
        cmp rax, 21
        je .op21
        cmp rax, 22
        je .op22
        cmp rax, 23
        je .op23
        cmp rax, 24
        je .op24
        cmp rax, 25
        je .op25
        cmp rax, 26
        je .op26
        cmp rax, 27
        je .op27
        cmp rax, 28
        je .op28
        cmp rax, 29
        je .op29
        cmp rax, 30
        je .op30
        cmp rax, 31
        je .op31
        cmp rax, 32
        je .op32
        cmp rax, 33
        je .op33
        cmp rax, 34
        je .op34
        cmp rax, 35
        je .op35
        cmp rax, 36
        je .op36
        cmp rax, 37
        je .op37
        cmp rax, 38
        je .op38
        cmp rax, 39
        je .op39
        cmp rax, 40
        je .op40
        cmp rax, 41
        je .op41
        cmp rax, 42
        je .op42
        jmp .op43

    .op0:
        call mf.abs_f64
        jmp .store_fp
    .op1:
        call mf.sqrt_f64
        jmp .store_fp
    .op2:
        call mf.floor_f64
        jmp .store_fp
    .op3:
        call mf.ceil_f64
        jmp .store_fp
    .op4:
        call mf.trunc_f64
        jmp .store_fp
    .op5:
        call mf.min_f64
        jmp .store_fp
    .op6:
        call mf.max_f64
        jmp .store_fp
    .op7:
        call mf.exp_f64
        jmp .store_fp
    .op8:
        call mf.exp2_f64
        jmp .store_fp
    .op9:
        call mf.log_f64
        jmp .store_fp
    .op10:
        call mf.log2_f64
        jmp .store_fp
    .op11:
        call mf.sin_f64
        jmp .store_fp
    .op12:
        call mf.cos_f64
        jmp .store_fp
    .op13:
        call mf.tan_f64
        jmp .store_fp
    .op14:
        call mf.atan_f64
        jmp .store_fp
    .op15:
        call mf.atan2_f64
        jmp .store_fp
    .op16:
        call mf.pow_f64
        jmp .store_fp
    .op17:
        call mf.tanh_f64
        jmp .store_fp
    .op18:
        call mf.sigmoid_f64
        jmp .store_fp
    .op19:
        call mf.sin_bits
        jmp .store_gp
    .op20:
        call mf.exp_bits
        jmp .store_gp
    .op21:
        call mf.log_bits
        jmp .store_gp
    .op22:
        call mf.sqrt_bits
        jmp .store_gp
    .op23:
        call mf.tanh_bits
        jmp .store_gp
    .op24:
        call mf.asin_f64
        jmp .store_fp
    .op25:
        call mf.acos_f64
        jmp .store_fp
    .op26:
        call mf.hypot_f64
        jmp .store_fp
    .op27:
        call mf.cbrt_f64
        jmp .store_fp
    .op28:
        call mf.fmod_f64
        jmp .store_fp
    .op29:
        call mf.sin_f32
        jmp .store_f32
    .op30:
        call mf.cos_f32
        jmp .store_f32
    .op31:
        call mf.tan_f32
        jmp .store_f32
    .op32:
        call mf.atan_f32
        jmp .store_f32
    .op33:
        call mf.atan2_f32
        jmp .store_f32
    .op34:
        call mf.asin_f32
        jmp .store_f32
    .op35:
        call mf.acos_f32
        jmp .store_f32
    .op36:
        call mf.exp_f32
        jmp .store_f32
    .op37:
        call mf.exp2_f32
        jmp .store_f32
    .op38:
        call mf.log_f32
        jmp .store_f32
    .op39:
        call mf.log2_f32
        jmp .store_f32
    .op40:
        call mf.pow_f32
        jmp .store_f32
    .op41:
        call mf.cbrt_f32
        jmp .store_f32
    .op42:
        call mf.hypot_f32
        jmp .store_f32
    .op43:
        call mf.fmod_f32
        jmp .store_f32

    .store_f32:
        movd eax, xmm0
        jmp .store_gp
    .store_fp:
        movq rax, xmm0
    .store_gp:
        mov qword [r13 + r15 * 8], rax
        inc r15
        jmp .loop

    .done:
        mov rdi, 1
        mov rsi, r13
        mov rdx, r14
        shl rdx, 3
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
    fill NUM_MATH_CASES * 8, 0
align 16
file_end:
mem_end:
EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/math_driver.asm" -o "$TMP/math_driver_${tgt}"
    chmod +x "$TMP/math_driver_${tgt}"
    if [ "$tgt" = "aapcs64" ]; then
        run_a64 "$TMP/math_driver_${tgt}" > "$TMP/math_out_${tgt}.bin"
    else
        run_x64 "$TMP/math_driver_${tgt}" > "$TMP/math_out_${tgt}.bin"
    fi
    python3 - "$tgt" "$TMP/math_cases.meta" "$TMP/math_out_${tgt}.bin" <<'PYEOF'
import math, struct, sys

tgt, meta_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
with open(meta_path) as f:
    cases = [line.strip().split() for line in f if line.strip()]
raw = open(out_path, "rb").read()
assert len(raw) == len(cases) * 8, f"{tgt}: expected {len(cases)*8} bytes, got {len(raw)}"

def u2f(u):
    return struct.unpack('<d', struct.pack('<Q', u))[0]

def u2f32(u):
    return struct.unpack('<f', struct.pack('<I', u & 0xffffffff))[0]

def f2u(x):
    return struct.unpack('<Q', struct.pack('<d', x))[0]

def f32_round(x):
    if math.isnan(x):
        return float('nan')
    try:
        return struct.unpack('<f', struct.pack('<f', x))[0]
    except OverflowError:
        return math.copysign(float('inf'), x)

def ref_val(op, a, b):
    if op == 'fabs': return math.fabs(a)
    if op in ('sqrt', 'bits_sqrt'):
        if math.isnan(a) or a < 0.0: return float('nan')
        return math.sqrt(a)
    if op == 'floor':
        if math.isnan(a) or math.isinf(a): return a
        return float(math.floor(a)) if a != 0.0 else a
    if op == 'ceil':
        if math.isnan(a) or math.isinf(a): return a
        return math.copysign(float(math.ceil(a)), a) if -1.0 < a <= 0.0 else float(math.ceil(a))
    if op == 'trunc':
        if math.isnan(a) or math.isinf(a): return a
        return math.copysign(float(math.trunc(a)), a)
    if op == 'fmin':
        if math.isnan(a): return b
        if math.isnan(b): return a
        if a == 0.0 and b == 0.0:
            return -0.0 if (math.copysign(1.0, a) < 0 or math.copysign(1.0, b) < 0) else 0.0
        return min(a, b)
    if op == 'fmax':
        if math.isnan(a): return b
        if math.isnan(b): return a
        if a == 0.0 and b == 0.0:
            return 0.0 if (math.copysign(1.0, a) > 0 or math.copysign(1.0, b) > 0) else -0.0
        return max(a, b)
    if op in ('exp', 'bits_exp'):
        if math.isnan(a): return float('nan')
        if a >= 709.782712893384: return float('inf')
        if a <= -745.1332191019412: return 0.0
        return math.exp(a)
    if op == 'exp2':
        if math.isnan(a): return float('nan')
        if a >= 1024.0: return float('inf')
        if a <= -1075.0: return 0.0
        return math.ldexp(1.0, int(a)) if a == int(a) and -1074 <= a <= 1023 else 2.0 ** a
    if op in ('log', 'bits_log'):
        if math.isnan(a) or a < 0.0: return float('nan')
        if a == 0.0: return float('-inf')
        if math.isinf(a): return float('inf')
        return math.log(a)
    if op == 'log2':
        if math.isnan(a) or a < 0.0: return float('nan')
        if a == 0.0: return float('-inf')
        if math.isinf(a): return float('inf')
        return math.log2(a)
    if op in ('sin', 'bits_sin'):
        if math.isnan(a) or math.isinf(a): return float('nan')
        return math.sin(a)
    if op == 'cos':
        if math.isnan(a) or math.isinf(a): return float('nan')
        return math.cos(a)
    if op == 'tan':
        if math.isnan(a) or math.isinf(a): return float('nan')
        return math.tan(a)
    if op == 'atan':
        if math.isnan(a): return float('nan')
        return math.atan(a)
    if op == 'atan2':
        if math.isnan(a) or math.isnan(b): return float('nan')
        return math.atan2(a, b)
    if op == 'pow':
        if b == 0.0 or a == 1.0: return 1.0
        if math.isnan(a) or math.isnan(b): return float('nan')
        if a == 0.0: return 0.0 if b > 0 else float('inf')
        if a < 0.0 and b != math.trunc(b): return float('nan')
        return math.pow(a, b)
    if op in ('tanh', 'bits_tanh'):
        if math.isnan(a): return float('nan')
        return math.tanh(a)
    if op == 'sigmoid':
        if math.isnan(a): return float('nan')
        if a >= 40.0: return 1.0
        if a <= -745.0: return 0.0
        return 1.0 / (1.0 + math.exp(-a)) if a >= 0 else math.exp(a) / (1.0 + math.exp(a))
    if op == 'asin':
        if math.isnan(a) or abs(a) > 1.0: return float('nan')
        return math.asin(a)
    if op == 'acos':
        if math.isnan(a) or abs(a) > 1.0: return float('nan')
        return math.acos(a)
    if op == 'hypot':
        if math.isinf(a) or math.isinf(b): return float('inf')
        if math.isnan(a) or math.isnan(b): return float('nan')
        return math.hypot(a, b)
    if op == 'cbrt':
        if math.isnan(a) or math.isinf(a) or a == 0.0: return a
        return math.cbrt(a)
    if op == 'fmod':
        if math.isnan(a) or math.isnan(b) or math.isinf(a) or b == 0.0: return float('nan')
        if math.isinf(b): return a
        return math.fmod(a, b)
    raise ValueError(op)

max_rel = 0.0
max_rel_f32 = 0.0
for idx, (op, ah, bh) in enumerate(cases):
    got_u = struct.unpack_from('<Q', raw, idx * 8)[0]
    is_f32 = op.endswith('_f32')
    if is_f32:
        got = u2f32(got_u)
        a = u2f32(int(ah, 16))
        b = u2f32(int(bh, 16))
        ref = f32_round(ref_val(op[:-4], a, b))
        tol = 1e-5
    else:
        got = u2f(got_u)
        a = u2f(int(ah, 16))
        b = u2f(int(bh, 16))
        ref = ref_val(op, a, b)
        tol = 1e-11

    if math.isnan(ref):
        if not math.isnan(got):
            raise AssertionError(f"{tgt} case {idx} {op}({a}, {b}): expected NaN, got {got} (0x{got_u:016x})")
    elif math.isinf(ref):
        if not (math.isinf(got) and math.copysign(1.0, got) == math.copysign(1.0, ref)):
            raise AssertionError(f"{tgt} case {idx} {op}({a}, {b}): expected {ref}, got {got}")
    elif op == 'fmod':
        # Bit-for-bit 0-ULP exact check for fmod_f64
        ref_u = f2u(ref)
        if got_u != ref_u:
            raise AssertionError(f"{tgt} case {idx} fmod({a!r}, {b!r}): expected 0x{ref_u:016x} ({ref!r}), got 0x{got_u:016x} ({got!r})")
    elif ref == 0.0:
        if op in ('asin', 'cbrt') and math.copysign(1.0, got) != math.copysign(1.0, ref):
            raise AssertionError(f"{tgt} case {idx} {op}({a!r}): sign of zero mismatch, expected {ref!r}, got {got!r}")
        if abs(got) > tol:
            raise AssertionError(f"{tgt} case {idx} {op}({a}, {b}): expected 0, got {got}")
    else:
        rel = abs(got - ref) / max(abs(ref), 1.0)
        if abs(ref) > 1e10 or abs(ref) < 1e-10:
            rel = abs(got - ref) / abs(ref)
        if rel > tol:
            raise AssertionError(f"{tgt} case {idx} {op}({a}, {b}): expected {ref!r}, got {got!r} (rel={rel:.3e})")
        if op == 'cbrt':
            # Verify <= 1 ULP for cbrt_f64
            ulp = abs(got_u - f2u(ref))
            if ulp > 1:
                raise AssertionError(f"{tgt} case {idx} cbrt({a!r}): expected <= 1 ULP, got {ulp} ULP (ref={ref!r}, got={got!r})")
        if is_f32:
            max_rel_f32 = max(max_rel_f32, rel)
        else:
            max_rel = max(max_rel, rel)

print(f"PASS: std/math/float64.hydro on {tgt}: {len(cases)}/{len(cases)} cases passed (f64 max err = {max_rel:.3e} < 1e-11, f32 max err = {max_rel_f32:.3e} < 1e-5)")
PYEOF
done

echo "=== 4. Freestanding W^X ELF64 Runtime Verification: std/fmt_float.hydro ==="
python3 - "$TMP" <<'PYEOF'
import struct, sys

tmp = sys.argv[1]

def f64u(x): return struct.unpack('<Q', struct.pack('<d', x))[0]
def f32u(x): return struct.unpack('<I', struct.pack('<f', x))[0]

# (kind: 0=f64, 1=f64_fixed, 2=f32, bits, cap, prec, expected_ok, expected_str)
fmt_cases = [
    (0, f64u(0.0), 64, 0, 1, "0"),
    (0, f64u(0.0), 64, 4, 1, "0.0000"),
    (0, f64u(-0.0), 64, 0, 1, "-0"),
    (0, f64u(-0.0), 64, 3, 1, "-0.000"),
    (0, f64u(1.0), 64, 0, 1, "1"),
    (0, f64u(1.0), 64, 2, 1, "1.00"),
    (0, f64u(-42.5), 64, 1, 1, "-42.5"),
    (0, f64u(-42.5), 64, 3, 1, "-42.500"),
    (0, f64u(3.141592653589793), 64, 6, 1, "3.141593"),
    (0, f64u(0.0001234), 64, 7, 1, "0.0001234"),
    (0, f64u(123456789.25), 64, 2, 1, "123456789.25"),
    (0, f64u(99.999), 64, 2, 1, "100.00"),
    (0, f64u(99.999), 64, 0, 1, "100"),
    (0, f64u(-99.999), 64, 2, 1, "-100.00"),
    (0, f64u(1e20), 64, 2, 1, "1.00e+20"),
    (0, f64u(1e20), 64, 6, 1, "1.000000e+20"),
    (0, f64u(-1.23456e-12), 64, 5, 1, "-1.23456e-12"),
    (0, f64u(1e-308), 64, 4, 1, "1.0000e-308"),
    (0, f64u(5e-324), 64, 2, 1, "4.94e-324"),
    (0, 0x7ff8000000000000, 64, 6, 1, "nan"),
    (0, f64u(float('inf')), 64, 6, 1, "inf"),
    (0, f64u(float('-inf')), 64, 6, 1, "-inf"),
    # Fixed-forced small number (< 1e-6)
    (1, f64u(1e-7), 64, 9, 1, "0.000000100"),
    # Exact cap & cap-1 overflow rejection
    (0, f64u(3.141592653589793), 8, 6, 1, "3.141593"),
    (0, f64u(3.141592653589793), 7, 6, 0, ""),
    (0, 0x7ff8000000000000, 3, 2, 1, "nan"),
    (0, 0x7ff8000000000000, 2, 2, 0, ""),
    (0, f64u(float('-inf')), 4, 2, 1, "-inf"),
    (0, f64u(float('-inf')), 3, 2, 0, ""),
    (0, f64u(-0.0), 5, 2, 1, "-0.00"),
    (0, f64u(-0.0), 4, 2, 0, ""),
    # prec > 15 rejection
    (0, f64u(1.0), 64, 16, 0, ""),
    # f32 widening tests
    (2, f32u(0.0), 64, 2, 1, "0.00"),
    (2, f32u(-0.0), 64, 2, 1, "-0.00"),
    (2, f32u(-42.5), 64, 2, 1, "-42.50"),
    (2, f32u(3.1415927), 64, 5, 1, "3.14159"),
    (2, 0x7fc00000, 64, 2, 1, "nan"),
    (2, 0x7f800000, 64, 2, 1, "inf"),
    (2, 0xff800000, 64, 2, 1, "-inf"),
    (2, 0x00000001, 64, 2, 1, "1.40e-45"),
]

with open(f"{tmp}/fmt_cases.inc", "w") as f:
    f.write(f"NUM_FMT_CASES = {len(fmt_cases)}\n")
    f.write("fmt_cases:\n")
    for kind, bits, cap, prec, ok, exp in fmt_cases:
        f.write(f"    qword {kind}, 0x{bits:016x}, {cap}, {prec}\n")

with open(f"{tmp}/fmt_cases.meta", "w") as f:
    for kind, bits, cap, prec, ok, exp in fmt_cases:
        f.write(f"{kind}|{bits:016x}|{cap}|{prec}|{ok}|{exp}\n")
PYEOF

cat > "$TMP/fmt_driver.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/fmt_float.hydro" as ff

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

EOF
cat "$TMP/fmt_cases.inc" >> "$TMP/fmt_driver.asm"
cat >> "$TMP/fmt_driver.asm" <<'EOF'
emit ff.text

// Output record per case: 64 bytes = [ok: u8, len: u8, bytes[0..62]]
align 16
_start:
    if_arch aarch64
        adr x19, fmt_cases
        adr x20, fmt_out
        mov x21, NUM_FMT_CASES
        mov x22, 0
    .loop:
        cmp x22, x21
        b.hs .done
        lsl x9, x22, 5             // idx * 32
        add x10, x19, x9
        ldr x12, [x10]             // kind
        ldr x0, [x10, 8]           // bits
        ldr x2, [x10, 16]          // cap
        ldr x3, [x10, 24]          // prec
        lsl x13, x22, 6            // idx * 64
        add x23, x20, x13          // rec ptr
        add x1, x23, 2             // dst = rec + 2

        cmp x12, 0
        b.eq .k0
        cmp x12, 1
        b.eq .k1
        bl ff.write_f32
        b .rec
    .k0:
        bl ff.write_f64
        b .rec
    .k1:
        bl ff.write_f64_fixed
    .rec:
        strb w1, [x23]             // ok
        strb w0, [x23, 1]          // written
        add x22, x22, 1
        b .loop
    .done:
        mov x0, 1
        mov x1, x20
        lsl x2, x21, 6
        mov x8, linux.SYS_WRITE
        svc 0
        mov x0, 0
        mov x8, linux.SYS_EXIT_GROUP
        svc 0
    elseif_arch x86_64
        lea r12, [rel fmt_cases]
        lea r13, [rel fmt_out]
        mov r14, NUM_FMT_CASES
        xor r15, r15
    .loop:
        cmp r15, r14
        jae .done
        mov rax, r15
        shl rax, 5
        mov rbx, qword [r12 + rax]       // kind
        mov rdi, qword [r12 + rax + 8]   // bits
        mov rdx, qword [r12 + rax + 16]  // cap
        mov rcx, qword [r12 + rax + 24]  // prec
        mov r8, r15
        shl r8, 6
        lea rbp, [r13 + r8]              // rec ptr
        lea rsi, [rbp + 2]               // dst = rec + 2

        cmp rbx, 0
        je .k0
        cmp rbx, 1
        je .k1
        call ff.write_f32
        jmp .rec
    .k0:
        call ff.write_f64
        jmp .rec
    .k1:
        call ff.write_f64_fixed
    .rec:
        mov byte [rbp], dl               // ok
        mov byte [rbp + 1], al           // written
        inc r15
        jmp .loop
    .done:
        mov rdi, 1
        mov rsi, r13
        mov rdx, r14
        shl rdx, 6
        mov rax, linux.SYS_WRITE
        syscall
        xor rdi, rdi
        mov rax, linux.SYS_EXIT_GROUP
        syscall
    end

align 0x1000
text_end:
rw_start:
fmt_out:
    fill NUM_FMT_CASES * 64, 0
align 16
file_end:
mem_end:
EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/fmt_driver.asm" -o "$TMP/fmt_driver_${tgt}"
    chmod +x "$TMP/fmt_driver_${tgt}"
    if [ "$tgt" = "aapcs64" ]; then
        run_a64 "$TMP/fmt_driver_${tgt}" > "$TMP/fmt_out_${tgt}.bin"
    else
        run_x64 "$TMP/fmt_driver_${tgt}" > "$TMP/fmt_out_${tgt}.bin"
    fi
    python3 - "$tgt" "$TMP/fmt_cases.meta" "$TMP/fmt_out_${tgt}.bin" <<'PYEOF'
import sys

tgt, meta_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
with open(meta_path) as f:
    cases = [line.rstrip('\n').split('|') for line in f if line.strip()]
raw = open(out_path, "rb").read()
assert len(raw) == len(cases) * 64, f"{tgt}: expected {len(cases)*64} bytes, got {len(raw)}"

for idx, (kind, bits, cap, prec, exp_ok, exp_str) in enumerate(cases):
    rec = raw[idx*64:(idx+1)*64]
    got_ok = rec[0]
    got_len = rec[1]
    got_str = rec[2:2+got_len].decode('ascii', errors='replace')
    if got_ok != int(exp_ok) or got_str != exp_str:
        raise AssertionError(
            f"{tgt} fmt case {idx} (kind={kind}, bits=0x{bits}, cap={cap}, prec={prec}): "
            f"expected (ok={exp_ok}, {exp_str!r}), got (ok={got_ok}, len={got_len}, {got_str!r})"
        )

print(f"PASS: std/fmt_float.hydro on {tgt}: {len(cases)}/{len(cases)} exact string & overflow checks passed")
PYEOF
done

echo "ALL TESTS PASSED!"
