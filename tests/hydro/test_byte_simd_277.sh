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

export function test_all(): u64
    local z16: u8x16 = u8x16(0)
    local n16: u8x16 = u8x16(0x80)
    if movemask(z16) ~= 0 then return 1 end
    if movemask(n16) ~= 0xffff then return 2 end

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
    if movemask(high32) ~= 0xaa55aa55 then return 8 end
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

"$HYDRO_X64" check "$TMP/byte_simd.hydro"
"$HYDRO_A64" check "$TMP/byte_simd.hydro"
"$HYDRO_X64" compile --reproducible "$TMP/byte_simd.hydro" -o "$TMP/x.asm"
"$HYDRO_A64" compile --reproducible "$TMP/byte_simd.hydro" -o "$TMP/a.asm"
cmp "$TMP/x.asm" "$TMP/a.asm"

grep -q 'pshufb xmm0, xmm1' "$TMP/x.asm"
grep -q 'vpshufb ymm0, ymm0, ymm1' "$TMP/x.asm"
grep -q 'pmovmskb' "$TMP/x.asm"
grep -q 'vpmovmskb' "$TMP/x.asm"
grep -q 'tbl v0.16b' "$TMP/a.asm"
grep -q 'usra v0.2d, v0.2d, 28' "$TMP/a.asm"
"$KY" check --profile strict --target sysv_x64,aapcs64 "$TMP/x.asm"
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
    "$KY" check --contracts --target "$abi" "$TMP/x.asm" >/dev/null
done

for bad in \
    'region text function f(): u8x16 local a: u8x16 = u8x16(0); return a + a end end' \
    'region text function f(a: u8x16, b: u8x16): bool return a == b end end'; do
    printf '%s\n' "$bad" > "$TMP/negative.hydro"
    if "$HYDRO_X64" check "$TMP/negative.hydro" >/dev/null 2>&1; then
        echo 'FAIL: unsupported byte-vector arithmetic/equality accepted' >&2
        exit 1
    fi
done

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
run_x64 "$TMP/run_sysv_x64"
XRC=$?
set -e
[ "$XRC" -eq 42 ] || { echo "FAIL: x64 returned $XRC" >&2; exit 1; }

if [ "$A64_CAN_RUN" -eq 1 ]; then
    set +e
    run_a64 "$TMP/run_aapcs64"
    ARC=$?
    set -e
    [ "$ARC" -eq 42 ] || { echo "FAIL: a64 returned $ARC" >&2; exit 1; }
fi

echo 'PASS: Hydro byte SIMD #277'
