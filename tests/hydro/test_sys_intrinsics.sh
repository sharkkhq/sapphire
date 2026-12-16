#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_sys_intr.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

A64_RUNNER=()
if [ "$HOST_ARCH" != "aarch64" ]; then
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -z "$QEMU_A64" ]; then
        echo "FAIL: need qemu-aarch64 for dual-arch verification" >&2
        exit 1
    fi
    A64_RUNNER=("$QEMU_A64")
fi

X64_RUNNER=()
if [ "$HOST_ARCH" != "x86_64" ]; then
    QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    if [ -z "$QEMU_X64" ]; then
        echo "FAIL: need qemu-x86_64 for dual-arch verification" >&2
        exit 1
    fi
    X64_RUNNER=("$QEMU_X64")
fi

run_a64() {
    if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
        "${A64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

run_x64() {
    if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
        "${X64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

echo "=== 1. Build hydro_a64 & hydro_x64 ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

cat > "$TMP/sys_intr.hydro" << 'EOF'
// Comprehensive test for GitHub Issue #104:
// - CPU bit/byte intrinsics (bswap16/32/64, clz32/64, ctz32/64, popcnt32/64)
// - MMIO read/write intrinsics (8/16/32/64) + fences (r/w/rw/io)
// - Atomic intrinsics (load_acq, store_rel, cas, fetch_add for u32 & u64)
// - Deterministic signed & unsigned integer / and % (div-by-0 -> 0, INT_MIN/-1 safe)
// - Packed structs (struct Name, packed)
// - Typed inline asm portable blocks

const C_DIV: u64 = 100 / 7
const C_MOD: u64 = 100 % 7
const C_DIV0: u64 = 42 / 0
const C_MOD0: u64 = 42 % 0
const assert(C_DIV == 14)
const assert(C_MOD == 2)
const assert(C_DIV0 == 0)
const assert(C_MOD0 == 0)

struct PktHdr, packed
    tag: u8
    addr: u32
    port: u16
end

const assert(sizeof(PktHdr) == 7)
const assert(alignof(PktHdr) == 1)
const assert(offsetof(PktHdr, tag) == 0)
const assert(offsetof(PktHdr, addr) == 1)
const assert(offsetof(PktHdr, port) == 5)

struct AlignedHdr
    tag: u8
    addr: u32
    port: u16
end

const assert(sizeof(AlignedHdr) == 12)
const assert(alignof(AlignedHdr) == 4)

function test_bitops(): u64
    // bswap16 / bswap32 / bswap64
    if bswap16(0x1234 as u16) ~= (0x3412 as u16) then return 1 end
    if bswap16(0 as u16) ~= (0 as u16) then return 2 end
    if bswap32(0x12345678 as u32) ~= (0x78563412 as u32) then return 3 end
    if bswap64(0x0123456789abcdef as u64) ~= (0xefcdab8967452301 as u64) then return 4 end

    // clz32 / clz64
    if clz32(0 as u32) ~= (32 as u32) then return 5 end
    if clz32(1 as u32) ~= (31 as u32) then return 6 end
    if clz32(0x80000000 as u32) ~= (0 as u32) then return 7 end
    if clz64(0 as u64) ~= (64 as u64) then return 8 end
    if clz64(1 as u64) ~= (63 as u64) then return 9 end
    if clz64(0x0010000000000000 as u64) ~= (11 as u64) then return 10 end

    // ctz32 / ctz64
    if ctz32(0 as u32) ~= (32 as u32) then return 11 end
    if ctz32(1 as u32) ~= (0 as u32) then return 12 end
    if ctz32(0x00010000 as u32) ~= (16 as u32) then return 13 end
    if ctz64(0 as u64) ~= (64 as u64) then return 14 end
    if ctz64(0x0000000100000000 as u64) ~= (32 as u64) then return 15 end

    // popcnt32 / popcnt64
    if popcnt32(0 as u32) ~= (0 as u32) then return 16 end
    if popcnt32(0xffffffff as u32) ~= (32 as u32) then return 17 end
    if popcnt32(0x55555555 as u32) ~= (16 as u32) then return 18 end
    if popcnt64(0 as u64) ~= (0 as u64) then return 19 end
    if popcnt64(0xffffffffffffffff as u64) ~= (64 as u64) then return 20 end
    if popcnt64(0x0123456789abcdef as u64) ~= (32 as u64) then return 21 end

    // rol32 / ror32 / rol64 / ror64 (const counts, incl. 0, 1, 13, 31, 63)
    if rol32(0x12345678 as u32, 0) ~= (0x12345678 as u32) then return 22 end
    if rol32(0x12345678 as u32, 8) ~= (0x34567812 as u32) then return 23 end
    if rol32(0x80000001 as u32, 1) ~= (0x00000003 as u32) then return 24 end
    if ror32(0x12345678 as u32, 0) ~= (0x12345678 as u32) then return 25 end
    if ror32(0x12345678 as u32, 8) ~= (0x78123456 as u32) then return 26 end
    if ror32(0x00000003 as u32, 1) ~= (0x80000001 as u32) then return 27 end
    if rol64(0x0123456789abcdef as u64, 0) ~= (0x0123456789abcdef as u64) then return 28 end
    if rol64(0x0123456789abcdef as u64, 16) ~= (0x456789abcdef0123 as u64) then return 29 end
    if rol64(0x0123456789abcdef as u64, 13) ~= (((0x0123456789abcdef as u64) << 13) | ((0x0123456789abcdef as u64) >> 51)) then return 90 end
    if ror64(0x0123456789abcdef as u64, 0) ~= (0x0123456789abcdef as u64) then return 91 end
    if ror64(0x0123456789abcdef as u64, 16) ~= (0xcdef0123456789ab as u64) then return 92 end
    if ror64(0x0123456789abcdef as u64, 63) ~= rol64(0x0123456789abcdef as u64, 1) then return 93 end

    // mul_wide_u64 / mul_wide_i64 / divmod_u64 / divmod_i64 (2-return intrinsics)
    local lo1, hi1 = mul_wide_u64(0xffffffffffffffff as u64, 0xffffffffffffffff as u64)
    if lo1 ~= 1 or hi1 ~= (0xfffffffffffffffe as u64) then return 94 end
    local lo2, hi2 = mul_wide_u64(0x100000000 as u64, 0x100000000 as u64)
    if lo2 ~= 0 or hi2 ~= 1 then return 95 end
    local slo1, shi1 = mul_wide_i64(-2 as i64, 3 as i64)
    if slo1 ~= -6 or shi1 ~= -1 then return 96 end
    local slo2, shi2 = mul_wide_i64((-9223372036854775807 - 1) as i64, -1 as i64)
    if slo2 ~= ((-9223372036854775807 - 1) as i64) or shi2 ~= 0 then return 97 end
    local uq1, ur1 = divmod_u64(1000000007 as u64, 97 as u64)
    if uq1 ~= 10309278 or ur1 ~= 41 then return 98 end
    local uq0, ur0 = divmod_u64(42 as u64, 0 as u64)
    if uq0 ~= 0 or ur0 ~= 0 then return 99 end
    local sq1, sr1 = divmod_i64(-100 as i64, 7 as i64)
    if sq1 ~= -14 or sr1 ~= -2 then return 100 end
    local imin: i64 = (-9223372036854775807 - 1) as i64
    local sq2, sr2 = divmod_i64(imin, -1 as i64)
    if sq2 ~= imin or sr2 ~= 0 then return 101 end
    local sq0, sr0 = divmod_i64(-99 as i64, 0 as i64)
    if sq0 ~= 0 or sr0 ~= 0 then return 102 end
    // Complex-arg spill path + discard `_` binding
    local _, hi3 = mul_wide_u64((lo1 + 0xfffffffffffffffe) as u64, (hi1 + 1) as u64)
    if hi3 ~= (0xfffffffffffffffe as u64) then return 103 end
    local q3, _ = divmod_u64((uq1 + 100) as u64, (ur1 + 56) as u64)
    if q3 ~= 106282 then return 104 end
    return 0
end

function test_mmio_and_fences(): u64
    local b8: u8 = 0
    local b16: u16 = 0
    local b32: u32 = 0
    local b64: u64 = 0

    // Typed pointer MMIO
    mmio_write8(&b8, 0xab as u8)
    fence_w()
    if mmio_read8(&b8) ~= (0xab as u8) then return 30 end

    mmio_write16(&b16, 0xbeef as u16)
    fence_r()
    if mmio_read16(&b16) ~= (0xbeef as u16) then return 31 end

    mmio_write32(&b32, 0xdeadcafe as u32)
    fence_rw()
    if mmio_read32(&b32) ~= (0xdeadcafe as u32) then return 32 end

    mmio_write64(&b64, 0x1122334455667788 as u64)
    fence_io()
    if mmio_read64(&b64) ~= (0x1122334455667788 as u64) then return 33 end

    // usize address MMIO
    local addr32: usize = (&b32) as usize
    mmio_write32(addr32, 0x13572468 as u32)
    if mmio_read32(addr32) ~= (0x13572468 as u32) then return 34 end

    local addr64: usize = (&b64) as usize
    mmio_write64(addr64, 0xfedcba9876543210 as u64)
    if mmio_read64(addr64) ~= (0xfedcba9876543210 as u64) then return 35 end
    return 0
end

function test_atomics(): u64
    local a32: u32 = 10
    if atomic_load_acq_u32(&a32) ~= (10 as u32) then return 40 end
    atomic_store_rel_u32(&a32, 25 as u32)
    if atomic_load_acq_u32(&a32) ~= (25 as u32) then return 41 end

    // CAS u32 success
    local prev32: u32 = atomic_cas_u32(&a32, 25 as u32, 99 as u32)
    if prev32 ~= (25 as u32) then return 42 end
    if atomic_load_acq_u32(&a32) ~= (99 as u32) then return 43 end

    // CAS u32 failure (expected mismatch)
    prev32 = atomic_cas_u32(&a32, 25 as u32, 777 as u32)
    if prev32 ~= (99 as u32) then return 44 end
    if atomic_load_acq_u32(&a32) ~= (99 as u32) then return 45 end

    // fetch_add u32
    prev32 = atomic_fetch_add_u32(&a32, 11 as u32)
    if prev32 ~= (99 as u32) then return 46 end
    if atomic_load_acq_u32(&a32) ~= (110 as u32) then return 47 end

    // 64-bit atomics
    local a64: u64 = 0x100000000
    if atomic_load_acq_u64(&a64) ~= 0x100000000 then return 48 end
    atomic_store_rel_u64(&a64, 0x200000000)
    if atomic_load_acq_u64(&a64) ~= 0x200000000 then return 49 end

    local prev64: u64 = atomic_cas_u64(&a64, 0x200000000, 0x300000005)
    if prev64 ~= 0x200000000 then return 50 end
    if atomic_load_acq_u64(&a64) ~= 0x300000005 then return 51 end

    prev64 = atomic_cas_u64(&a64, 0x999, 0x400000000)
    if prev64 ~= 0x300000005 then return 52 end
    if atomic_load_acq_u64(&a64) ~= 0x300000005 then return 53 end

    prev64 = atomic_fetch_add_u64(&a64, 0x100000007)
    if prev64 ~= 0x300000005 then return 54 end
    if atomic_load_acq_u64(&a64) ~= 0x40000000c then return 55 end
    return 0
end

function test_divmod(): u64
    // Unsigned u64 / u32 / u8
    local ua: u64 = 1000
    local ub: u64 = 7
    local uz: u64 = 0
    if (ua / ub) ~= 142 then return 60 end
    if (ua % ub) ~= 6 then return 61 end
    if (ua / uz) ~= 0 then return 62 end
    if (ua % uz) ~= 0 then return 63 end
    ua /= 10
    if ua ~= 100 then return 64 end

    local u8a: u8 = 200
    local u8b: u8 = 13
    if (u8a / u8b) ~= (15 as u8) then return 65 end
    if (u8a % u8b) ~= (5 as u8) then return 66 end

    // Signed i64 normal + negative + zero
    local sa: i64 = -100
    local sb: i64 = 7
    local sz: i64 = 0
    if (sa / sb) ~= (-14 as i64) then return 67 end
    if (sa % sb) ~= (-2 as i64) then return 68 end
    if (sa / (-7 as i64)) ~= (14 as i64) then return 69 end
    if (sa % (-7 as i64)) ~= (-2 as i64) then return 70 end
    if (sa / sz) ~= (0 as i64) then return 71 end
    if (sa % sz) ~= (0 as i64) then return 72 end

    // Signed INT64_MIN / -1 and INT64_MIN % -1 (must NOT trap #DE!)
    local imin: i64 = (1 as u64 << 63) as i64
    local m1: i64 = -1
    if (imin / m1) ~= imin then return 73 end
    if (imin % m1) ~= (0 as i64) then return 74 end

    // Signed i8 -128 / -1 wraps to -128
    local i8min: i8 = -128
    local i8m1: i8 = -1
    if (i8min / i8m1) ~= (-128 as i8) then return 75 end
    if (i8min % i8m1) ~= (0 as i8) then return 76 end
    return 0
end

function test_packed_struct(): u64
    local p: PktHdr = { tag = 0x5a, addr = 0x11223344, port = 0x8090 }
    if p.tag ~= (0x5a as u8) then return 80 end
    if p.addr ~= (0x11223344 as u32) then return 81 end
    if p.port ~= (0x8090 as u16) then return 82 end

    // Verify exact packed bytes in memory (little-endian: 5a, 44, 33, 22, 11, 90, 80)
    local raw: *u8 = (&p) as *u8
    if raw[0] ~= (0x5a as u8) then return 83 end
    if raw[1] ~= (0x44 as u8) then return 84 end
    if raw[2] ~= (0x33 as u8) then return 85 end
    if raw[3] ~= (0x22 as u8) then return 86 end
    if raw[4] ~= (0x11 as u8) then return 87 end
    if raw[5] ~= (0x90 as u8) then return 88 end
    if raw[6] ~= (0x80 as u8) then return 89 end

    p.addr = 0xaabbccdd
    p.port = 0x1234
    if p.addr ~= (0xaabbccdd as u32) then return 90 end
    if p.port ~= (0x1234 as u16) then return 91 end
    if raw[1] ~= (0xdd as u8) then return 92 end
    if raw[6] ~= (0x12 as u8) then return 93 end
    return 0
end

function asm_bswap32(x: u32): u32
    local out: u32
    asm portable (in(v = x @ abi.arg0), out(r = out @ abi.ret0), clobber()) [=[
            r = bswap32(v)
    ]=]
    return out
end

function asm_add2(x: u64, y: u64): u64
    local out: u64
    asm portable (in(vx = x @ abi.arg0, vy = y @ abi.arg1), out(r = out @ abi.ret0), clobber(flags)) [=[
            r := vx
            r += vy
    ]=]
    return out
end

function asm_multi_out_t0(x: u64, y: u64): u64
    local a: u64
    local b: u64
    asm portable (in(vx = x @ abi.arg0, vy = y @ abi.arg1), out(o1 = a @ abi.ret0, o2 = b @ abi.t0), clobber(flags)) [=[
            o1 := vx
            o1 += 5
            o2 := vy
            o2 += 5
    ]=]
    if a ~= 15 then return 102 end
    if b ~= 25 then return 103 end
    return 0
end

function test_asm_portable(): u64
    if asm_bswap32(0x12345678 as u32) ~= (0x78563412 as u32) then return 100 end
    if asm_add2(19, 23) ~= 42 then return 101 end
    local rc: u64 = asm_multi_out_t0(10, 20)
    if rc ~= 0 then return rc end
    return 0
end

function hydro_main(): u64
    local rc: u64 = test_bitops()
    if rc ~= 0 then return rc end
    rc = test_mmio_and_fences()
    if rc ~= 0 then return rc end
    rc = test_atomics()
    if rc ~= 0 then return rc end
    rc = test_divmod()
    if rc ~= 0 then return rc end
    rc = test_packed_struct()
    if rc ~= 0 then return rc end
    rc = test_asm_portable()
    if rc ~= 0 then return rc end
    return 42
end
EOF

echo "=== 2. Dual-Host Byte-Identical Emission Check ==="
run_a64 "$HYDRO_A64" compile "$TMP/sys_intr.hydro" -o "$TMP/from_a64.asm"
run_x64 "$HYDRO_X64" compile "$TMP/sys_intr.hydro" -o "$TMP/from_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/from_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/from_x64.asm")
echo "  PASS: hydro_a64 and hydro_x64 emitted byte-identical .asm"

echo "=== 3. Strict Contract Proofs on sysv_x64, aapcs64, darwin_a64 ==="
cp "$TMP/from_a64.asm" "$TMP/prog.asm"
cp "$SCRIPT_DIR/fixtures/harness.asm" "$TMP/harness.asm"
"$KY" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/prog.asm"
"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm"
echo "  PASS: emitted .asm passed strict contracts on sysv_x64, aapcs64, darwin_a64 (0 violated, 0 unproven, 0 findings)"

echo "=== 4. Dual-Arch Execution (sysv_x64 + aapcs64) ==="
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_x64" "$TMP/run_a64"

set +e
run_x64 "$TMP/run_x64"
rc_x64=$?
run_a64 "$TMP/run_a64"
rc_a64=$?
set -e

if [ "$rc_x64" -ne 42 ]; then
    echo "FAIL: sysv_x64 exited with $rc_x64 (expected 42)" >&2
    exit 1
fi
if [ "$rc_a64" -ne 42 ]; then
    echo "FAIL: aapcs64 exited with $rc_a64 (expected 42)" >&2
    exit 1
fi
echo "  PASS: sysv_x64 and aapcs64 both exited with 42"

echo "=== 5. Negative Type/Syntax Checks ==="
expect_neg() {
    local name="$1"
    local code="$2"
    printf '%s\n' "$code" > "$TMP/neg.hydro"
    set +e
    local out
    out="$("$HYDRO_HOST" check "$TMP/neg.hydro" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "FAIL: negative test '$name' unexpectedly succeeded" >&2
        exit 1
    fi
    if ! printf '%s\n' "$out" | grep -q "error:"; then
        echo "FAIL: negative test '$name' missing 'error:' diagnostic: $out" >&2
        exit 1
    fi
    echo "  PASS (neg): $name -> $(printf '%s\n' "$out" | head -n 1)"
}

expect_neg "bswap32 wrong type" 'function f(x: u64): u32 return bswap32(x) end'
expect_neg "fence_r wrong arity" 'function f() fence_r(1) end'
expect_neg "float modulo rejected" 'function f(a: f64, b: f64): f64 return a % b end'
expect_neg "atomic_store_rel on *const u32" 'function f(p: *const u32) atomic_store_rel_u32(p, 1) end'
expect_neg "struct bad attribute" 'struct Bad, bogus x: u8 end'
expect_neg "rol32 count out of range" 'function f(x: u32): u32 return rol32(x, 32) end'
expect_neg "ror64 count out of range" 'function f(x: u64): u64 return ror64(x, 64) end'
expect_neg "rol64 non-const count" 'function f(x: u64, k: u64): u64 return rol64(x, k) end'
expect_neg "rol32 wrong type" 'function f(x: u64): u32 return rol32(x, 4) end'
expect_neg "mul_wide_u64 wrong type" 'function f(x: i64, y: i64): u64 local lo, hi = mul_wide_u64(x, y); return lo + hi end'
expect_neg "divmod_i64 wrong arity" 'function f(x: i64): i64 local q, r = divmod_i64(x); return q + r end'

echo "=== ALL ISSUE #104 SYS INTRINSICS TESTS PASSED ==="
