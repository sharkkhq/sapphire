#!/usr/bin/env bash
# tests/test_std_f16.sh — Dual-Arch (aapcs64 + sysv_x64) IEEE-754 binary16 (f16) Test Suite
# Verifies std/math_f16.asm (Layer 1 GP) and std/simd/f16.asm (Layer 1 SIMD: NEON / SSE2)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"
TMP=$(mktemp -d /tmp/opencode/test_std_f16.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_f16.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte & Layer 1 Freestanding Purity Checks (aapcs64 + sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/math_f16.asm" as f16
import "std/simd/f16.asm" as sf16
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

for mod in std/math_f16.asm std/simd/f16.asm; do
    if grep -qE '^\s*(import|include)\b' "$mod"; then
        echo "FAIL: $mod must be Layer 1 freestanding (zero import/include)"
        exit 1
    fi
    if grep -qE '^\s*region\s+(data|bss)\b' "$mod"; then
        echo "FAIL: $mod must have zero mutable globals (no data/bss regions)"
        exit 1
    fi
    if grep -qE '(^|[^a-zA-Z0-9_])(svc|syscall|sys_trap)([^a-zA-Z0-9_]|$)' "$mod"; then
        echo "FAIL: $mod must have zero OS syscalls (no svc/syscall/sys_trap)"
        exit 1
    fi
done

# Verify std/math_f16.asm touches zero FP/SIMD registers or instructions
if sed 's|//.*||' std/math_f16.asm | grep -qE '\b(xmm[0-9]+|ymm[0-9]+|zmm[0-9]+|v[0-9]+|q[0-9]+|d[0-9]+|s[0-9]+|h[0-9]+|fcvt[a-z0-9]*|fmov|movd|movq|movdqu|movdqa)\b'; then
    echo "FAIL: std/math_f16.asm must touch zero FP/SIMD registers"
    exit 1
fi
echo "PASS: Layer 1 freestanding purity verified (0 imports, 0 data/bss, 0 syscalls, math_f16 touches 0 FP/SIMD regs)"

echo "=== 2. Dual-Target Contract & Feature Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_f16.asm" <<'EOF'
import "std/math_f16.asm" as f16
import "std/simd/f16.asm" as sf16

if_arch x86
    bits 64
end
org 0x400000

emit f16.text
emit sf16.text
EOF

CHECK_OUT=$("$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_f16.asm")
printf '%s\n' "$CHECK_OUT"

if printf '%s\n' "$CHECK_OUT" | grep -q 'cpu-feature-mismatch'; then
    echo "FAIL: unexpected cpu-feature-mismatch finding"
    exit 1
fi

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
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: 8 proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected check summary for $tgt: $summary"
        exit 1
    fi
done
echo "PASS: 8/8 PROVEN on sysv_x64 and 8/8 PROVEN on aapcs64 (16 total, 0 violated, 0 unproven, 0 findings, 0 cpu-feature-mismatch)"

echo "=== 3. Generating Binary Oracle Reference Tables (Python struct + exact NaN rules) ==="
python3 - "$TMP" <<'PYEOF'
import os, random, struct, sys

tmp = sys.argv[1]

def ref_f16_to_f32_bits(h: int) -> int:
    sign = (h & 0x8000) << 16
    exp = (h >> 10) & 0x1F
    mant = h & 0x3FF
    if exp == 31:
        if mant == 0:
            return sign | 0x7F800000
        # Quiet NaN preserving sign and shifted payload
        return sign | 0x7FC00000 | (mant << 13)
    # Finite (zero, subnormal, normal): Python struct binary16 -> float64 -> binary32 is exact
    val = struct.unpack("<e", struct.pack("<H", h))[0]
    u = struct.unpack("<I", struct.pack("<f", val))[0]
    return u

def ref_f32_to_f16_bits(f_u32: int) -> int:
    sign16 = (f_u32 >> 16) & 0x8000
    abs_u = f_u32 & 0x7FFFFFFF
    exp = abs_u >> 23
    mant = abs_u & 0x7FFFFF
    if exp == 255:
        if mant == 0:
            return sign16 | 0x7C00
        # Quiet NaN preserving sign and top 10 payload bits
        return sign16 | 0x7E00 | (mant >> 13)
    val = struct.unpack("<f", struct.pack("<I", f_u32))[0]
    try:
        h = struct.unpack("<H", struct.pack("<e", val))[0]
    except OverflowError:
        h = sign16 | 0x7C00
    return h

# 1. All 65,536 f16 -> f32 reference u32 words (256 KiB)
ref_f16 = bytearray(65536 * 4)
for h in range(65536):
    struct.pack_into("<I", ref_f16, h * 4, ref_f16_to_f32_bits(h))
ref_f16_path = os.path.join(tmp, "ref_f16_to_f32.bin")
with open(ref_f16_path, "wb") as f:
    f.write(ref_f16)
assert os.path.getsize(ref_f16_path) == 262144

# 2. Exhaustive f32 -> f16 boundary + pseudo-random vectors
boundary_pos = set()

def add_around(u: int, radius: int = 1):
    u &= 0x7FFFFFFF
    for d in range(-radius, radius + 1):
        v = u + d
        if 0 <= v <= 0x7FFFFFFF:
            boundary_pos.add(v)

# Critical transition points (both signs added below)
for pt in [
    0x00000000,  # +0.0
    0x00000001,  # min f32 subnormal
    0x007FFFFF,  # max f32 subnormal
    0x00800000,  # min f32 normal
    0x32FFFFFF,  # just below 2^-25
    0x33000000,  # 2^-25 exact tie -> 0
    0x33000001,  # 2^-25 + 1 ULP -> 0x0001
    0x33800000,  # 2^-24 = min f16 subnormal (0x0001)
    0x33C00000,  # 1.5 * 2^-24 tie -> 0x0002 (even)
    0x387FDFFF,  # subnormal -> normal boundary - 1 ULP -> 0x03FF
    0x387FE000,  # subnormal -> normal boundary tie -> 0x0400
    0x387FFFFF,  # max f32 < 2^-14 -> 0x0400
    0x38800000,  # 2^-14 = min f16 normal (0x0400)
    0x3F7FFFFF,  # normal carry -> 1.0 (0x3C00)
    0x3F800000,  # 1.0 (0x3C00)
    0x3F801000,  # 1.0 + 0.5 ULP tie -> even (0x3C00)
    0x3F803000,  # 1.0 + 1.5 ULP tie -> even (0x3C02)
    0x477FE000,  # 65504.0 = max finite f16 (0x7BFF)
    0x477FEFFF,  # 65519.996 -> max finite f16 (0x7BFF)
    0x477FF000,  # 65520.0 overflow tie -> +Inf (0x7C00)
    0x47800000,  # 65536.0 -> +Inf
    0x7F7FFFFF,  # FLT_MAX -> +Inf
    0x7F800000,  # +Inf
    0x7F800001,  # sNaN (payload bit 0 only -> 0x7E00)
    0x7F801FFF,  # sNaN (low bits only -> 0x7E00)
    0x7F802000,  # sNaN (payload bit 13 -> 0x7E01)
    0x7FA00000,  # sNaN (mid payload)
    0x7FC00000,  # canonical qNaN -> 0x7E00
    0x7FC02000,  # qNaN with payload
    0x7FC12345,  # qNaN with arbitrary payload
    0x7F9ABCDE,  # sNaN with arbitrary payload
    0x7FFFFFFF,  # max qNaN -> 0x7FFF
]:
    add_around(pt, 1)

# Subnormal ties across exp = 102..112 (both even and odd LSB ties, ±1 ULP)
for exp in range(102, 113):
    shift = 126 - exp  # 14..24
    half = 1 << (shift - 1)
    step = 1 << shift
    base = exp << 23
    # Lowest tie (even LSB = 0)
    if half < (1 << 23):
        add_around(base | half, 1)
    # Odd LSB tie
    if (step | half) < (1 << 23):
        add_around(base | step | half, 1)
    # Near top of exponent bin
    top = base | 0x7FFFFF
    add_around(top, 1)
    if shift <= 23:
        top_tie = (base | 0x7FFFFF) & ~(step - 1)
        if (top_tie | half) <= top:
            add_around(top_tie | half, 1)

cases = []
for u in sorted(boundary_pos):
    cases.append(u)
    cases.append(u | 0x80000000)

# 512 deterministic pseudo-random f32 values spanning all classes
rng = random.Random(20261204)
for i in range(512):
    sign = rng.choice((0, 0x80000000))
    cls = i % 8
    if cls == 0:
        # f32 zero / subnormal / deep underflow
        exp = rng.choice((0, rng.randint(1, 101)))
        mant = rng.getrandbits(23)
    elif cls in (1, 2):
        # f16 subnormal range (exp 102..112)
        exp = rng.randint(102, 112)
        mant = rng.getrandbits(23)
    elif cls in (3, 4, 5):
        # f16 normal range (exp 113..142)
        exp = rng.randint(113, 142)
        mant = rng.getrandbits(23)
    elif cls == 6:
        # f16 overflow range (exp 143..254)
        exp = rng.randint(143, 254)
        mant = rng.getrandbits(23)
    else:
        # Inf / sNaN / qNaN
        exp = 255
        mant = rng.choice((0, rng.getrandbits(23) | 1, rng.getrandbits(23) | 0x400000))
    cases.append(sign | (exp << 23) | mant)

f32_in = bytearray(len(cases) * 4)
f32_ref = bytearray(len(cases) * 2)
for i, u in enumerate(cases):
    struct.pack_into("<I", f32_in, i * 4, u)
    struct.pack_into("<H", f32_ref, i * 2, ref_f32_to_f16_bits(u))

with open(os.path.join(tmp, "f32_to_f16_in.bin"), "wb") as f:
    f.write(f32_in)
with open(os.path.join(tmp, "f32_to_f16_ref.bin"), "wb") as f:
    f.write(f32_ref)
with open(os.path.join(tmp, "f16_consts.inc"), "w") as f:
    f.write(f"NUM_F32_CASES = {len(cases)}\n")

print(f"Generated ref_f16_to_f32.bin (65536 entries, 256 KiB) and {len(cases)} f32->f16 boundary+random vectors.")
PYEOF

echo "=== 4. Building & Running Freestanding W^X ELF64 Test Binary (aapcs64 + sysv_x64) ==="
cat > "$TMP/test_f16_rt.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/math_f16.asm" as f16
import "std/simd/f16.asm" as sf16

if_arch x86
    bits 64
end
org 0x400000

$(cat "$TMP/f16_consts.inc")
GUARD_PAGE = 65536

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit f16.text
emit sf16.text
emit linux.text

align 16
fail_code:
    do
        tail_invoke linux.exit
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_base: u64, dst_base: u64, src_guard: u64, dst_guard: u64, off: u64, cur_len: u64), align 16
            // ----------------------------------------------------------------
            // Populate all_f16[0..65535] = 0..65535
            // ----------------------------------------------------------------
            addr.near @sv0, all_f16
            sv1 = 0
            sv3 = 1
            sv3 <<= 16
            while sv1 <u sv3 do
                mem16[sv0] = sv1:32
                sv0 += 2
                sv1 += 1
            end

            // ----------------------------------------------------------------
            // Test 1a: All 65,536 f16 -> f32 via math_f16.f16_to_f32_bits
            // ----------------------------------------------------------------
            addr.near @sv0, ref_f16_to_f32
            sv1 = 0
            while sv1 <u sv3 do
                a0 = sv1
                invoke f16.f16_to_f32_bits
                t0 = mem32[sv0]
                if r0:32 ~= t0:32 then
                    a0 = 1
                    invoke fail_code
                end
                sv0 += 4
                sv1 += 1
            end

            // ----------------------------------------------------------------
            // Test 1b: All 65,536 f16 -> f32 via math_f16.f16_to_f32_slice
            // ----------------------------------------------------------------
            addr.near @a0, buf_f32
            addr.near @a1, all_f16
            a2 = sv3
            invoke f16.f16_to_f32_slice

            addr.near @sv0, buf_f32
            addr.near @sv1, ref_f16_to_f32
            sv2 = 0
            while sv2 <u sv3 do
                t0 = mem32[sv0]
                t1 = mem32[sv1]
                if t0:32 ~= t1:32 then
                    a0 = 2
                    invoke fail_code
                end
                sv0 += 4
                sv1 += 4
                sv2 += 1
            end

            // Zero buf_f32 before SIMD run
            addr.near @sv0, buf_f32
            sv1 = 0
            while sv1 <u sv3 do
                t0:32 = 0
                mem32[sv0] = t0:32
                sv0 += 4
                sv1 += 1
            end

            // ----------------------------------------------------------------
            // Test 1c: All 65,536 f16 -> f32 via simd_f16.f16_to_f32
            // ----------------------------------------------------------------
            addr.near @a0, buf_f32
            addr.near @a1, all_f16
            a2 = sv3
            invoke sf16.f16_to_f32

            addr.near @sv0, buf_f32
            addr.near @sv1, ref_f16_to_f32
            sv2 = 0
            while sv2 <u sv3 do
                t0 = mem32[sv0]
                t1 = mem32[sv1]
                if t0:32 ~= t1:32 then
                    a0 = 3
                    invoke fail_code
                end
                sv0 += 4
                sv1 += 4
                sv2 += 1
            end

            // ----------------------------------------------------------------
            // Test 2a: All 65,536 widened f32 -> f16 via math_f16.f32_to_f16_bits
            // Expected: h for non-NaN, (h | 0x0200) for NaN ((h & 0x7FFF) > 0x7C00)
            // ----------------------------------------------------------------
            addr.near @sv0, ref_f16_to_f32
            sv4 = 0x7C00
            sv1 = 0
            while sv1 <u sv3 do
                a0 = mem32[sv0]
                invoke f16.f32_to_f16_bits
                t0:32 = sv1:32
                t1:32 = sv1:32
                t1:32 &= 0x7FFF
                if t1:32 >u sv4:32 then
                    t0:32 |= 0x0200
                end
                if r0:32 ~= t0:32 then
                    a0 = 4
                    invoke fail_code
                end
                sv0 += 4
                sv1 += 1
            end

            // ----------------------------------------------------------------
            // Test 2b: All 65,536 widened f32 -> f16 via math_f16.f32_to_f16_slice
            // ----------------------------------------------------------------
            addr.near @a0, buf_f16
            addr.near @a1, ref_f16_to_f32
            a2 = sv3
            invoke f16.f32_to_f16_slice

            addr.near @sv0, buf_f16
            sv1 = 0
            while sv1 <u sv3 do
                t0:32 = sv1:32
                t1:32 = sv1:32
                t1:32 &= 0x7FFF
                if t1:32 >u sv4:32 then
                    t0:32 |= 0x0200
                end
                t1 = mem16[sv0]
                if t1:32 ~= t0:32 then
                    a0 = 5
                    invoke fail_code
                end
                sv0 += 2
                sv1 += 1
            end

            // Zero buf_f16 before SIMD run
            addr.near @sv0, buf_f16
            sv1 = 0
            while sv1 <u sv3 do
                t0:32 = 0
                mem16[sv0] = t0:32
                sv0 += 2
                sv1 += 1
            end

            // ----------------------------------------------------------------
            // Test 2c: All 65,536 widened f32 -> f16 via simd_f16.f32_to_f16
            // ----------------------------------------------------------------
            addr.near @a0, buf_f16
            addr.near @a1, ref_f16_to_f32
            a2 = sv3
            invoke sf16.f32_to_f16

            addr.near @sv0, buf_f16
            sv1 = 0
            while sv1 <u sv3 do
                t0:32 = sv1:32
                t1:32 = sv1:32
                t1:32 &= 0x7FFF
                if t1:32 >u sv4:32 then
                    t0:32 |= 0x0200
                end
                t1 = mem16[sv0]
                if t1:32 ~= t0:32 then
                    a0 = 6
                    invoke fail_code
                end
                sv0 += 2
                sv1 += 1
            end

            // ----------------------------------------------------------------
            // Test 3a: Boundary & random f32 -> f16 via math_f16.f32_to_f16_bits
            // ----------------------------------------------------------------
            addr.near @sv0, f32_to_f16_in
            addr.near @sv1, f32_to_f16_ref
            sv2 = 0
            while sv2 <u NUM_F32_CASES do
                a0 = mem32[sv0]
                invoke f16.f32_to_f16_bits
                t0 = mem16[sv1]
                if r0:32 ~= t0:32 then
                    a0 = 7
                    invoke fail_code
                end
                sv0 += 4
                sv1 += 2
                sv2 += 1
            end

            // ----------------------------------------------------------------
            // Test 3b: Boundary & random f32 -> f16 via math_f16.f32_to_f16_slice
            // ----------------------------------------------------------------
            addr.near @a0, buf_f16
            addr.near @a1, f32_to_f16_in
            a2 = NUM_F32_CASES
            invoke f16.f32_to_f16_slice

            addr.near @sv0, buf_f16
            addr.near @sv1, f32_to_f16_ref
            sv2 = 0
            while sv2 <u NUM_F32_CASES do
                t0 = mem16[sv0]
                t1 = mem16[sv1]
                if t0:32 ~= t1:32 then
                    a0 = 8
                    invoke fail_code
                end
                sv0 += 2
                sv1 += 2
                sv2 += 1
            end

            // Zero buf_f16 before SIMD run
            addr.near @sv0, buf_f16
            sv2 = 0
            while sv2 <u NUM_F32_CASES do
                t0:32 = 0
                mem16[sv0] = t0:32
                sv0 += 2
                sv2 += 1
            end

            // ----------------------------------------------------------------
            // Test 3c: Boundary & random f32 -> f16 via simd_f16.f32_to_f16
            // ----------------------------------------------------------------
            addr.near @a0, buf_f16
            addr.near @a1, f32_to_f16_in
            a2 = NUM_F32_CASES
            invoke sf16.f32_to_f16

            addr.near @sv0, buf_f16
            addr.near @sv1, f32_to_f16_ref
            sv2 = 0
            while sv2 <u NUM_F32_CASES do
                t0 = mem16[sv0]
                t1 = mem16[sv1]
                if t0:32 ~= t1:32 then
                    a0 = 9
                    invoke fail_code
                end
                sv0 += 2
                sv1 += 2
                sv2 += 1
            end

            // ----------------------------------------------------------------
            // Test 4a: f16_pack2 exact checks over boundary & random pairs
            // ----------------------------------------------------------------
            addr.near @sv0, f32_to_f16_in
            addr.near @sv1, f32_to_f16_ref
            sv2 = 0
            sv3 = NUM_F32_CASES
            sv3 -= 1
            while sv2 <u sv3 do
                a0 = mem32[sv0]
                a1 = mem32[sv0 + 4]
                invoke f16.f16_pack2
                t0 = mem16[sv1]
                t1 = mem16[sv1 + 2]
                t1:32 <<= 16
                t1:32 |= t0:32
                if r0:32 ~= t1:32 then
                    a0 = 10
                    invoke fail_code
                end
                sv0 += 8
                sv1 += 4
                sv2 += 2
            end

            // ----------------------------------------------------------------
            // Test 4b: f16_unpack2 exact checks over all 32,768 pairs covering 0..65535
            // ----------------------------------------------------------------
            addr.near @sv0, ref_f16_to_f32
            sv3 = 1
            sv3 <<= 16
            sv1 = 0
            while sv1 <u sv3 do
                sv2 = sv1
                sv2 += 1
                t0:32 = sv2:32
                t0:32 <<= 16
                t0:32 |= sv1:32
                a0 = t0
                invoke f16.f16_unpack2
                t0 = mem32[sv0]
                t1 = mem32[sv0 + 4]
                if r0:32 ~= t0:32 then
                    a0 = 11
                    invoke fail_code
                end
                if r1:32 ~= t1:32 then
                    a0 = 11
                    invoke fail_code
                end
                sv0 += 8
                sv1 += 2
            end

            // ----------------------------------------------------------------
            // Test 5a: count == 0 with NULL pointers (zero memory accesses)
            // ----------------------------------------------------------------
            a0 = 0
            a1 = 0
            a2 = 0
            invoke f16.f16_to_f32_slice

            a0 = 0
            a1 = 0
            a2 = 0
            invoke f16.f32_to_f16_slice

            a0 = 0
            a1 = 0
            a2 = 0
            invoke sf16.f16_to_f32

            a0 = 0
            a1 = 0
            a2 = 0
            invoke sf16.f32_to_f16

            // ----------------------------------------------------------------
            // Test 5b: Guard-page & unaligned bounds safety (lengths 0..35)
            // Allocate 2 * GUARD_PAGE each for src and dst; second page PROT_NONE
            // ----------------------------------------------------------------
            sv0 = 1
            sv0 <<= 16
            sv1 = sv0
            sv1 <<= 1

            a0 = sv1
            a1 = sys.PROT_READ | sys.PROT_WRITE
            invoke linux.mmap_anon
            if r0 <s 0 then
                a0 = 20
                invoke fail_code
            end
            mem64[stack + frame.src_base] = r0
            t0 = r0
            t0 += sv0
            mem64[stack + frame.src_guard] = t0
            a0 = t0
            a1 = sv0
            a2 = sys.PROT_NONE
            invoke linux.mprotect
            if r0 ~= 0 then
                a0 = 21
                invoke fail_code
            end

            a0 = sv1
            a1 = sys.PROT_READ | sys.PROT_WRITE
            invoke linux.mmap_anon
            if r0 <s 0 then
                a0 = 22
                invoke fail_code
            end
            mem64[stack + frame.dst_base] = r0
            t0 = r0
            t0 += sv0
            mem64[stack + frame.dst_guard] = t0
            a0 = t0
            a1 = sv0
            a2 = sys.PROT_NONE
            invoke linux.mprotect
            if r0 ~= 0 then
                a0 = 23
                invoke fail_code
            end

            // Test off = 0 (flush against trailing PROT_NONE guard page)
            // and off = 1 (unaligned odd address, 1 byte before guard page)
            t0 = 0
            mem64[stack + frame.off] = t0
            sv4 = 0
            while sv4 <u 2 do
                t0 = 0
                mem64[stack + frame.cur_len] = t0
                sv3 = 0
                while sv3 <u 36 do
                    sv4 = mem64[stack + frame.off]

                    // ---- f16 -> f32 guard-page test ----
                    // src_ptr = src_guard - len*2 - off
                    sv0 = mem64[stack + frame.src_guard]
                    t0 = sv3
                    t0 <<= 1
                    sv0 -= t0
                    sv0 -= sv4

                    // dst_ptr = dst_guard - len*4 - off
                    sv1 = mem64[stack + frame.dst_guard]
                    t0 = sv3
                    t0 <<= 2
                    sv1 -= t0
                    sv1 -= sv4

                    // Fill src_ptr with diverse f16 values: h = (i * 1973 + 0x03FD) & 0xFFFF
                    sv2 = 0
                    while sv2 <u sv3 do
                        t0 = sv2
                        t0 <<= 11
                        t0 -= sv2
                        t0 += 0x03FD
                        t0 &= 0xFFFF
                        t1 = sv2
                        t1 <<= 1
                        t1 += sv0
                        mem16[t1] = t0:32
                        sv2 += 1
                    end

                    // 1) math_f16.f16_to_f32_slice
                    a0 = sv1
                    a1 = sv0
                    a2 = sv3
                    invoke f16.f16_to_f32_slice

                    addr.near @sv4, ref_f16_to_f32
                    sv2 = 0
                    while sv2 <u sv3 do
                        t0 = sv2
                        t0 <<= 11
                        t0 -= sv2
                        t0 += 0x03FD
                        t0 &= 0xFFFF
                        t0 <<= 2
                        t0 += sv4
                        t0 = mem32[t0]
                        t1 = sv2
                        t1 <<= 2
                        t1 += sv1
                        t1 = mem32[t1]
                        if t1:32 ~= t0:32 then
                            a0 = 12
                            invoke fail_code
                        end
                        sv2 += 1
                    end

                    // 2) simd_f16.f16_to_f32
                    // Clear dst_ptr first
                    sv2 = 0
                    while sv2 <u sv3 do
                        t1 = sv2
                        t1 <<= 2
                        t1 += sv1
                        t0:32 = 0
                        mem32[t1] = t0:32
                        sv2 += 1
                    end

                    a0 = sv1
                    a1 = sv0
                    a2 = sv3
                    invoke sf16.f16_to_f32

                    addr.near @sv4, ref_f16_to_f32
                    sv2 = 0
                    while sv2 <u sv3 do
                        t0 = sv2
                        t0 <<= 11
                        t0 -= sv2
                        t0 += 0x03FD
                        t0 &= 0xFFFF
                        t0 <<= 2
                        t0 += sv4
                        t0 = mem32[t0]
                        t1 = sv2
                        t1 <<= 2
                        t1 += sv1
                        t1 = mem32[t1]
                        if t1:32 ~= t0:32 then
                            a0 = 13
                            invoke fail_code
                        end
                        sv2 += 1
                    end

                    // ---- f32 -> f16 guard-page test ----
                    sv4 = mem64[stack + frame.off]
                    // src_ptr = src_guard - len*4 - off
                    sv0 = mem64[stack + frame.src_guard]
                    t0 = sv3
                    t0 <<= 2
                    sv0 -= t0
                    sv0 -= sv4

                    // dst_ptr = dst_guard - len*2 - off
                    sv1 = mem64[stack + frame.dst_guard]
                    t0 = sv3
                    t0 <<= 1
                    sv1 -= t0
                    sv1 -= sv4

                    // Copy first len entries from f32_to_f16_in into src_ptr
                    addr.near @sv4, f32_to_f16_in
                    sv2 = 0
                    while sv2 <u sv3 do
                        t0 = sv2
                        t0 <<= 2
                        t1 = t0
                        t0 += sv4
                        t0 = mem32[t0]
                        t1 += sv0
                        mem32[t1] = t0:32
                        sv2 += 1
                    end

                    // 1) math_f16.f32_to_f16_slice
                    a0 = sv1
                    a1 = sv0
                    a2 = sv3
                    invoke f16.f32_to_f16_slice

                    addr.near @sv4, f32_to_f16_ref
                    sv2 = 0
                    while sv2 <u sv3 do
                        t0 = sv2
                        t0 <<= 1
                        t1 = t0
                        t0 += sv4
                        t0 = mem16[t0]
                        t1 += sv1
                        t1 = mem16[t1]
                        if t1:32 ~= t0:32 then
                            a0 = 14
                            invoke fail_code
                        end
                        sv2 += 1
                    end

                    // 2) simd_f16.f32_to_f16
                    sv2 = 0
                    while sv2 <u sv3 do
                        t1 = sv2
                        t1 <<= 1
                        t1 += sv1
                        t0:32 = 0
                        mem16[t1] = t0:32
                        sv2 += 1
                    end

                    a0 = sv1
                    a1 = sv0
                    a2 = sv3
                    invoke sf16.f32_to_f16

                    addr.near @sv4, f32_to_f16_ref
                    sv2 = 0
                    while sv2 <u sv3 do
                        t0 = sv2
                        t0 <<= 1
                        t1 = t0
                        t0 += sv4
                        t0 = mem16[t0]
                        t1 += sv1
                        t1 = mem16[t1]
                        if t1:32 ~= t0:32 then
                            a0 = 15
                            invoke fail_code
                        end
                        sv2 += 1
                    end

                    sv3 = mem64[stack + frame.cur_len]
                    sv3 += 1
                    mem64[stack + frame.cur_len] = sv3
                end

                sv4 = mem64[stack + frame.off]
                sv4 += 1
                mem64[stack + frame.off] = sv4
            end

            // Cleanup guard-page mappings
            sv1 = 1
            sv1 <<= 17
            a0 = mem64[stack + frame.src_base]
            a1 = sv1
            invoke linux.munmap
            a0 = mem64[stack + frame.dst_base]
            a1 = sv1
            invoke linux.munmap

            a0 = 0
            invoke linux.exit
        end
    end

align 16
f32_to_f16_in:  incbin "$TMP/f32_to_f16_in.bin"
align 16
f32_to_f16_ref: incbin "$TMP/f32_to_f16_ref.bin"
align 16
ref_f16_to_f32: incbin "$TMP/ref_f16_to_f32.bin"

align 0x1000
text_end:
rw_start:
    qword 0
file_end:
region bss, nobits, align=16
all_f16: reserve u8[65536 * 2]
buf_f32: reserve u8[65536 * 4]
buf_f16: reserve u8[65536 * 2]
end
emit bss
mem_end:
EOF

for tgt in aapcs64 sysv_x64; do
    BIN="$TMP/test_f16_${tgt}"
    "$KYOGRE" build --target "$tgt" "$TMP/test_f16_rt.asm" -o "$BIN"
    chmod +x "$BIN"
    if [ "$tgt" = "aapcs64" ]; then
        run_a64 "$BIN"
        echo "PASS: aapcs64 freestanding W^X ELF64 runtime test (all 65,536 f16, round-trips, boundaries, pack2/unpack2, guard pages)"
    else
        if [ "$HOST_ARCH" = "x86_64" ]; then
            "$BIN"
        elif [ -x "$QEMU_X64" ]; then
            "$QEMU_X64" -cpu qemu64 "$BIN"
        elif command -v qemu-x86_64 >/dev/null 2>&1; then
            qemu-x86_64 -cpu qemu64 "$BIN"
        else
            echo "FAIL: qemu-x86_64 not found to run sysv_x64 binary"
            exit 1
        fi
        echo "PASS: sysv_x64 freestanding W^X ELF64 runtime test (all 65,536 f16, round-trips, boundaries, pack2/unpack2, guard pages)"
    fi
done

echo "ALL std/math_f16.asm + std/simd/f16.asm TESTS PASSED!"
