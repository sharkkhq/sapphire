#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"
KY="$ROOT/sapphire"
TMP="$(mktemp -d /tmp/opencode/hydro_byte_simd_277.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

HYDRO_X64="$TMP/hydro_x64"
HYDRO_A64="$TMP/hydro_a64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
chmod +x "$HYDRO_X64" "$HYDRO_A64"

cat > "$TMP/byte_simd.hydro" <<'EOF'
const assert(sizeof(u8x16) == 16)
const assert(sizeof(u8x32) == 32)
const assert(alignof(u8x16) == 1)
const assert(alignof(u8x32) == 1)

struct ByteLayout, packed
    tag: u8
    data: u8x32
    tail: u8
end
const assert(offsetof(ByteLayout, data) == 1)
const assert(offsetof(ByteLayout, tail) == 33)

region text
// Sweep every control byte at every position. Inspect the actual bytes, not
// just their sign bits, and use a different table in each 128-bit half.
function check_lanes(): u64
    local values = u8x32(0)
    local indices = u8x32(0)
    local table_bytes = &values as *u8
    local controls = &indices as *u8
    local halves = &values as *u8x16
    local selectors = &indices as *u8x16
    for lane in 0 ..< 32 do
        table_bytes[lane] = (lane * 53 + 7) as u8
    end
    for seed in 0 ..< 256 do
        for lane in 0 ..< 32 do
            controls[lane] = (seed + lane * 29) as u8
        end
        local result = shuffle(values, indices)
        local low = tbl(halves[0], selectors[0])
        local high = tbl(halves[1], selectors[1])
        local bytes = &result as *u8
        local lo = &low as *u8
        local hi = &high as *u8
        local mask: u32 = 0
        for lane in 0 ..< 32 do
            local index = controls[lane] as u64
            local expected: u8 = 0
            if index < 128 then
                expected = table_bytes[(lane & 16) + (index & 15)]
            end
            if bytes[lane] ~= expected then return 21 end
            if lane < 16 then
                if lo[lane] ~= expected then return 22 end
            else
                if hi[lane - 16] ~= expected then return 23 end
            end
            if expected >= 128 then mask = mask | ((1 as u32) << (lane as u32)) end
        end
        if movemask(result) ~= mask then return 24 end
        if movemask(low) ~= (mask & 65535) then return 25 end
        if movemask(high) ~= (mask >> 16) then return 26 end
    end
    return 42
end

noinline function pass_u8x16(v: u8x16): u32
    return movemask(v)
end

noinline function pass_u8x32(prefix: u64, v: u8x32, suffix: u64): u64
    return prefix + (movemask(v) as u64) + suffix
end

export function test_all(): u64
    local z16: u8x16 = u8x16(0)
    local n16: u8x16 = u8x16(0x80)
    local mask16: u32 = movemask(n16)
    if mask16 ~= 0xffff then return 19 end
    if movemask(z16) ~= 0 then return 1 end
    if movemask(n16) ~= 0xffff then return 2 end
    if pass_u8x16(n16) ~= (0xffff as u32) then return 17 end

    local table16: u8x16 = u8x16(
        1, 2, 3, 4, 5, 6, 7, 8,
        9, 10, 11, 12, 13, 14, 15, 16)
    local index16: u8x16 = u8x16(
        0, 1, 15, 16, 0x80, 0x91, 14, 13,
        12, 11, 10, 9, 8, 7, 6, 5)
    local sh16: u8x16 = shuffle(table16, index16)
    if movemask(sh16) ~= 0 then return 3 end
    local high16: u8x16 = shuffle(u8x16(0x80), u8x16(
        0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0x80))
    if movemask(high16) ~= 0x7fff then return 4 end
    local tbl16: u8x16 = tbl(table16, index16)
    if movemask(tbl(table16, u8x16(0x80))) ~= 0 then return 5 end
    if movemask(tbl16) ~= movemask(sh16) then return 6 end
    local sign16: u8x16 = u8x16(
        0x80, 0, 0x80, 0, 0, 0x80, 0, 0x80,
        0x80, 0x80, 0, 0x80, 0, 0, 0x80, 0)
    local reverse16: u8x16 = u8x16(
        0x1f, 0x1e, 0x1d, 0x1c, 0x1b, 0x1a, 0x19, 0x18,
        0x17, 0x16, 0x15, 0x14, 0x13, 0x12, 0x11, 0x10)
    if movemask(shuffle(sign16, reverse16)) ~= 0xa5d2 then return 15 end

    local table32: u8x32 = u8x32(1)
    local index32: u8x32 = u8x32(0)
    local sh32: u8x32 = shuffle(table32, index32)
    if movemask(sh32) ~= 0 then return 7 end
    local high32: u8x32 = u8x32(
        0x80, 0, 0x80, 0, 0x80, 0, 0x80, 0,
        0, 0x80, 0, 0x80, 0, 0x80, 0, 0x80,
        0x80, 0, 0x80, 0, 0x80, 0, 0x80, 0,
        0, 0x80, 0, 0x80, 0, 0x80, 0, 0x80)
    local mask32: u32 = movemask(high32)
    if mask32 ~= 0xaa55aa55 then return 8 end
    if pass_u8x32(10, high32, 20) ~= 0xaa55aa73 then return 18 end
    local zero_high32: u8x32 = shuffle(high32, u8x32(0x80))
    if movemask(zero_high32) ~= 0 then return 9 end
    if movemask(tbl(table32, index32)) ~= 0 then return 10 end
    local sign32: u8x32 = u8x32(
        0x80, 0, 0, 0x80, 0, 0x80, 0, 0x80,
        0, 0, 0x80, 0, 0x80, 0x80, 0, 0,
        0, 0x80, 0x80, 0, 0x80, 0, 0, 0x80,
        0x80, 0, 0, 0x80, 0x80, 0, 0x80, 0)
    local reverse32: u8x32 = u8x32(
        15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0,
        15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0)
    if movemask(shuffle(sign32, reverse32)) ~= 0x699a952c then return 16 end

    // movemask on a scalar RHS must not overwrite a live vector LHS spill.
    local base: u32x4 = u32x4(1, 2, 3, 4)
    local byte_high: u8x16 = u8x16(0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    local nested: u32x4 = base + movemask(byte_high)
    if nested.x ~= 2 or nested.w ~= 5 then return 20 end
    if clear_lowest_bit32(0 as u32) ~= 0 then return 11 end
    if clear_lowest_bit32(0x80000008 as u32) ~= 0x80000000 then return 12 end
    if clear_lowest_bit64(0 as u64) ~= 0 then return 13 end
    if clear_lowest_bit64(0x8000000000000018 as u64) ~= 0x8000000000000010 then return 14 end
    return check_lanes()
end
end
EOF

run_x64 "$HYDRO_X64" check "$TMP/byte_simd.hydro"
run_x64 "$HYDRO_X64" compile --reproducible "$TMP/byte_simd.hydro" -o "$TMP/x.asm"
if [ "$HOST_ARCH" = aarch64 ] || [ -n "$A64_QEMU" ]; then
    run_a64 "$HYDRO_A64" check "$TMP/byte_simd.hydro"
    run_a64 "$HYDRO_A64" compile --reproducible "$TMP/byte_simd.hydro" -o "$TMP/a.asm"
    cmp "$TMP/x.asm" "$TMP/a.asm"
fi

grep -q 'pshufb xmm0, xmm1' "$TMP/x.asm"
grep -q 'vpshufb ymm0, ymm0, ymm1' "$TMP/x.asm"
grep -q 'pmovmskb' "$TMP/x.asm"
grep -q 'vpmovmskb' "$TMP/x.asm"
grep -q 'tbl v0.16b' "$TMP/x.asm"
grep -q 'usra v0.2d, v0.2d, 28' "$TMP/x.asm"
"$KY" check --profile strict --check-unemitted --target sysv_x64,aapcs64 "$TMP/x.asm"
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
    "$KY" check --contracts --check-unemitted --json --target "$abi" "$TMP/x.asm" > "$TMP/contracts-$abi.json"
    python3 - "$TMP/contracts-$abi.json" <<'PY'
import json, sys
result = json.load(open(sys.argv[1]))
summary = result["summary"]
assert summary["proven"] > 0, summary
assert summary["violated"] == 0, summary
PY
done

check_negative() {
    local name="$1" code="$2"
    printf '%s\n' "$code" > "$TMP/negative-$name.hydro"
    if run_x64 "$HYDRO_X64" check "$TMP/negative-$name.hydro" >/dev/null 2>&1; then
        echo "FAIL: unsupported byte-vector form '$name' accepted" >&2
        exit 1
    fi
}

check_negative unary_neg 'region text function f(a: u8x16): u8x16 return -a end end'
check_negative unary_not 'region text function f(a: u8x16): u8x16 return ~a end end'
check_negative binary_add 'region text function f(a: u8x16): u8x16 return a + a end end'
check_negative vector_eq 'region text function f(a: u8x16): bool return a == a end end'
check_negative compound 'region text function f(a: u8x16): u8x16 a += a; return a end end'
check_negative swizzle 'region text function f(a: u8x16): u8 return a.x end end'
check_negative dot 'region text function f(a: u8x16): u8 return dot(a, a) end end'
check_negative min 'region text function f(a: u8x16): u8x16 return min(a, a) end end'
check_negative max 'region text function f(a: u8x16): u8x16 return max(a, a) end end'
check_negative clamp 'region text function f(a: u8x16): u8x16 return clamp(a, 0, 1) end end'
check_negative ret32 'region text function f(): u8x32 return u8x32(0) end end'
check_negative ret2_32 'region text function f(): (u64, u8x32) return 1, u8x32(0) end end'
check_negative fnptr_ret32 'type F = function(): u8x32; region text function f(p: F): u8x32 return p() end end'
check_negative defer_ret32 'region text function f(): u8x32 defer local x: u64 = 1 end; return u8x32(0) end end'
cat > "$TMP/import_ret32.asm" <<'EOF'
// hydro: function bad(): u8x32
contract bad
    inputs none
    outputs abi.ret0, abi.ret1
    clobbers abi.volatile, flags
    stack_net 0
end
region text
bad:
    ret
end
EOF
printf '%s\n' 'import "import_ret32.asm" as m' 'region text function f(): u8x32 return m.bad() end end' > "$TMP/negative-import.hydro"
if run_x64 "$HYDRO_X64" check -I "$TMP" "$TMP/negative-import.hydro" >/dev/null 2>&1; then
    echo 'FAIL: imported u8x32 by-value return accepted' >&2
    exit 1
fi

cat > "$TMP/wrap.asm" <<'EOF'
import "std/host_exe.asm" as host
import "x.asm" as m
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
    do
        tail_invoke m.test_all
    end
emit m.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

for target in sysv_x64 aapcs64; do
    "$KY" build --target "$target" -I "$TMP" "$TMP/wrap.asm" -o "$TMP/run_$target"
    chmod +x "$TMP/run_$target"
done

set +e
if [ "$HOST_ARCH" != "x86_64" ]; then
    qemu-x86_64 -cpu max "$TMP/run_sysv_x64"
else
    if command -v qemu-x86_64 >/dev/null 2>&1 && ! grep -qiE '(^| )avx2( |$)' /proc/cpuinfo; then
        qemu-x86_64 -cpu max "$TMP/run_sysv_x64"
    else
        "$TMP/run_sysv_x64"
    fi
fi
XRC=$?
set -e
[ "$XRC" -eq 42 ] || { echo "FAIL: x64 returned $XRC" >&2; exit 1; }

if [ "$HOST_ARCH" = aarch64 ] || [ -n "$A64_QEMU" ]; then
    set +e
    run_a64 "$TMP/run_aapcs64"
    ARC=$?
    set -e
    [ "$ARC" -eq 42 ] || { echo "FAIL: a64 returned $ARC" >&2; exit 1; }
fi

echo 'PASS: Hydro byte SIMD #277'
