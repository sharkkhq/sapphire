#!/usr/bin/env bash
# tests/hydro/test_opt_m3b.sh — Milestone 3B: Leaf-Function Volatile GP Register Allocation
# Covers:
#   - 1..4 promoted scalar slots: frameless, zero-copy param coalescing
#   - 5..9 promoted scalar slots: volatile abi.arg0..3 + callee-saved abi.s0..4, zero stack-local spills
#   - variable shifts (binary and compound): abi.arg0 / abi.arg3 never allocated (rcx safety)
#   - runtime / %, constant non-pow2 / %, mul_wide, divmod, atomic CAS/fetch_add: abi.arg0..2 blocked, abi.arg3 usable
#   - unsigned pow2 / % (incl. compound /=): volatile regs still allocated, frameless
#   - struct record literal + aggregate copy: abi.arg0/abi.arg1 blocked
#   - defer disables volatile allocation; 2-value return without defer works with volatile regs
#   - sub-64-bit params (u8/i16/u32/i32): in-place normalization correctness
#   - 5/6-param functions: portable max_vol=4 and explicit sysv_x64/aapcs64 max_vol=6
#   - non-leaf function with call: volatile regs never allocated across calls
#   - @hydro-local provenance loc_kind=2 for volatile-promoted locals
#   - hydro_x64 / hydro_a64 byte-identical default portable output
#   - strict contracts (sysv_x64, aapcs64, win64_x64) + dual-arch execution
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

SAP="./sapphire"
HOST_ARCH="$(uname -m)"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_opt_m3b.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

A64_RUNNER=()
A64_MODE=""
if [ "$HOST_ARCH" = "aarch64" ]; then
    A64_MODE="NATIVE"
else
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        A64_RUNNER=("$QEMU_A64")
        A64_MODE="EMULATED"
    fi
fi
X64_RUNNER=()
X64_MODE=""
if [ "$HOST_ARCH" = "x86_64" ]; then
    X64_MODE="NATIVE"
else
    QEMU_X64=""
    if [ -x /usr/local/bin/qemu-x86_64 ]; then
        QEMU_X64="/usr/local/bin/qemu-x86_64"
    else
        QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    fi
    if [ -n "$QEMU_X64" ]; then
        X64_RUNNER=("$QEMU_X64")
        X64_MODE="EMULATED"
    fi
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
if [ -z "$A64_MODE" ] || [ -z "$X64_MODE" ]; then
    echo "FAIL: need both aarch64 and x86_64 runners (host=$HOST_ARCH, a64=$A64_MODE, x64=$X64_MODE)"
    exit 1
fi

echo "=== 1. Build hydro_x64 + hydro_a64 and generate M3B Hydro program ==="
HYDRO_X64="$TMP/hydro_x64"
HYDRO_A64="$TMP/hydro_a64"
"$SAP" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
"$SAP" build --target aapcs64  tools/hydro/hydro.asm -o "$HYDRO_A64"
chmod +x "$HYDRO_X64" "$HYDRO_A64"

cat > "$TMP/m3b.hydro" << 'EOF'
module_version 1, 0, 0

region text

struct Point
    x: u64
    y: u64
end

// 1. Leaf 1..4 slots: frameless + zero-copy param coalescing
function leaf_quad(a: u64, b: u64): u64
    local x: u64 = a + 1
    local y: u64 = b + 2
    return x + y + x + y
end

function leaf_triple(a: u64): u64
    local x: u64 = a + 1
    local y: u64 = x + 2
    return y + y + x
end

function leaf_single(a: u64): u64
    local x: u64 = a * 3
    return x + x + 1
end

// 2. 5..9 promoted locals: volatile abi.arg0..3 + callee-saved abi.s0..4, 0 stack-local spills
function leaf_five(a: u64, b: u64): u64
    local x: u64 = a + 1
    local y: u64 = b + 2
    local z: u64 = x + y
    local w: u64 = z * 2
    local q: u64 = w + 1
    return x + y + z + w + q + q
end

function leaf_nine(a: u64, b: u64, c: u64, d: u64): u64
    local v1: u64 = a + 1
    local v2: u64 = b + 2
    local v3: u64 = c + 3
    local v4: u64 = d + 4
    local v5: u64 = v1 + v2 + v3 + v4
    return v1 + v2 + v3 + v4 + v5 + v5 + a + b + c + d
end

// 3. Variable shifts: rcx clobber safety blocks abi.arg0 + abi.arg3
function leaf_vshift(x: u64, s: u64, a: u64, b: u64): u64
    local l: u64 = x << s
    local r: u64 = b >> s
    return l + r + l + r + a
end

function leaf_cshift(x: u64, s: u64, a: u64): u64
    local y: u64 = x
    y <<= s
    y >>= 1
    return y + y + a
end

// 4. Division / modulo / intrinsics: abi.arg0..2 blocked, abi.arg3 usable
function leaf_div_rt(a: u64, b: u64, c: u64, d: u64): u64
    local q: u64 = a / b
    local r: u64 = c % d
    return q + r + q + r + a + b + c + d
end

function leaf_div_const(a: u64, b: u64, c: u64, d: u64): u64
    local q: u64 = a / 3
    local r: u64 = c % 10
    return q + r + q + r + a + b + c + d
end

function leaf_mul_wide(a: u64, b: u64, c: u64, d: u64): u64
    local lo: u64, hi: u64 = mul_wide_u64(a, b)
    return hi + lo + hi + lo + a + b + c + d
end

function leaf_divmod(a: u64, b: u64, c: u64, d: u64): u64
    local q: u64, r: u64 = divmod_u64(a, b)
    return q + r + q + r + a + b + c + d
end

function leaf_atomic_cas(p: *u32, expected: u32, desired: u32, d: u64): u64
    local old: u32 = atomic_cas_u32(p, expected, desired)
    local z: u64 = d + (old as u64)
    return (old as u64) + z + z + d
end

function leaf_atomic_fetch(p: *u64, a: u64, b: u64, d: u64): u64
    local old: u64 = atomic_fetch_add_u64(p, d)
    local z: u64 = old + a + b
    return old + z + z + d
end

// 5. Unsigned power-of-2 / % and /= still use volatile regs, frameless
function pow2_leaf(a: u64, b: u64): u64
    local x: u64 = a / 8
    local y: u64 = b % 16
    return x + y + x + y
end

function pow2_compound(a: u64, b: u64): u64
    local x: u64 = a
    x /= 8
    local y: u64 = b
    y /= 4
    return x + y + x + y
end

// 6. Struct record literal / aggregate copy: abi.arg0 + abi.arg1 blocked
function agg_leaf(a: u64, b: u64, c: u64, d: u64): u64
    local p: Point = { x = a + 1, y = b + 2 }
    local q: Point = { x = c, y = d }
    q = p
    return p.x + q.y + c + d + q.x
end

// 7. defer disables volatile allocation; 2-value return works with volatile regs
function defer_leaf(a: u64, b: u64): u64
    local x: u64 = a
    defer x += 10
    local y: u64 = b + x
    return y + x
end

function pair_leaf(a: u64, b: u64): (u64, u64)
    local x: u64 = a + 1
    local y: u64 = b + 2
    return x, y
end

// 8. Sub-64-bit params: in-place normalization
function subword_quad(a: u8, b: i16, c: u32, d: i32): i64
    return (a as i64) + (b as i64) + (c as i64) + (d as i64)
end

function subword_locals(a: u8, b: i16, c: u32, d: i32): i64
    local x: i64 = a as i64
    local y: i64 = b as i64
    local z: i64 = c as i64
    local w: i64 = d as i64
    return x + y + z + w + x + w
end

// 9. 5-param and 6-param leaves
function five_params(a: u64, b: u64, c: u64, d: u64, e: u64): u64
    return a + b + c + d + e + a + b + c + d + e
end

function six_params(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64): u64
    return a + b + c + d + e + f + a + b + c + d + e + f
end

// 10. Non-leaf function with a call: volatile GP regs never used
function helper(x: u64): u64
    return x * 2 + 1
end

function calls_helper(a: u64, b: u64): u64
    local x: u64 = a + 1
    local y: u64 = helper(b)
    local z: u64 = x + y
    return z + z + x + y
end

function m3b_main(): u64
    if leaf_quad(10, 20) ~= 66 then return 1 end
    if leaf_triple(5) ~= 22 then return 2 end
    if leaf_single(7) ~= 43 then return 3 end

    if leaf_five(1, 2) ~= 50 then return 4 end
    if leaf_nine(1, 2, 3, 4) ~= 70 then return 5 end

    if leaf_vshift(3, 2, 100, 16) ~= 132 then return 6 end
    if leaf_cshift(5, 2, 7) ~= 27 then return 7 end

    if leaf_div_rt(100, 7, 100, 9) ~= 246 then return 8 end
    if leaf_div_const(100, 7, 100, 9) ~= 282 then return 9 end
    if leaf_mul_wide(10, 20, 3, 4) ~= 437 then return 10 end
    if leaf_divmod(100, 7, 3, 4) ~= 146 then return 11 end

    local a32: u32 = 7 as u32
    if leaf_atomic_cas(&a32, 7 as u32, 9 as u32, 11) ~= 54 then return 12 end
    if a32 ~= (9 as u32) then return 13 end

    local a64: u64 = 100
    if leaf_atomic_fetch(&a64, 2, 3, 5) ~= 315 then return 14 end
    if a64 ~= 105 then return 15 end

    if pow2_leaf(123, 99) ~= 36 then return 16 end
    if pow2_compound(128, 64) ~= 64 then return 17 end

    if agg_leaf(3, 4, 10, 20) ~= 44 then return 18 end

    if defer_leaf(4, 5) ~= 13 then return 19 end
    local p: u64, q: u64 = pair_leaf(5, 6)
    if p ~= 6 or q ~= 8 then return 20 end

    if subword_quad(255, -5, 4294967295 as u32, -7) ~= (4294967538 as i64) then return 21 end
    if subword_locals(200, -300, 4000000000 as u32, -100000) ~= (3999800100 as i64) then return 22 end

    if five_params(1, 2, 3, 4, 5) ~= 30 then return 23 end
    if six_params(1, 2, 3, 4, 5, 6) ~= 42 then return 24 end

    if calls_helper(3, 4) ~= 39 then return 25 end

    return 42
end

end
EOF

echo "=== 2. Compile portable .asm on both hosts, byte-identity + structural checks ==="
run_x64 "$HYDRO_X64" compile "$TMP/m3b.hydro" -o "$TMP/m3b_x64.asm"
run_a64 "$HYDRO_A64" compile "$TMP/m3b.hydro" -o "$TMP/m3b_a64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/m3b_x64.asm") <(grep -v '^// @hydro-tool ' "$TMP/m3b_a64.asm")
echo "  PASS: hydro_x64 ($X64_MODE) and hydro_a64 ($A64_MODE) emitted byte-identical portable .asm"

ASM="$TMP/m3b_a64.asm"
extract_fn() {
    local fn="$1" out="$2"
    awk -v f="$fn" '$0 == f ":" {p=1} p {print} p && $0 == "\tend" {exit}' "$ASM" > "$out"
}
check_frameless() {
    local fn="$1"
    local body="$TMP/$fn.asm"
    if grep -q 'frame ' "$body"; then
        echo "  FAIL: $fn unexpectedly emitted a frame!"
        cat "$body"
        exit 1
    fi
    if grep -q 'mem64\[stack + frame\.l' "$body"; then
        echo "  FAIL: $fn has stack-local frame.l traffic!"
        cat "$body"
        exit 1
    fi
}
check_no_vol_alias() {
    local fn="$1"
    local m="$2"
    local body="$TMP/$fn.asm"
    if grep -Eq "r_s[0-9]+ @ abi\\.arg$m(,|[[:space:]]|$)" "$body"; then
        echo "  FAIL: $fn unexpectedly allocated abi.arg$m!"
        cat "$body"
        exit 1
    fi
}
check_has_vol_alias() {
    local fn="$1"
    local m="$2"
    local body="$TMP/$fn.asm"
    if ! grep -Eq "r_s[0-9]+ @ abi\\.arg$m(,|[[:space:]]|$)" "$body"; then
        echo "  FAIL: $fn did not allocate abi.arg$m!"
        cat "$body"
        exit 1
    fi
}

# (1) 1..4 slots leaf frameless + zero-copy coalescing
for fn in leaf_quad leaf_triple leaf_single; do
    extract_fn "$fn" "$TMP/$fn.asm"
    check_frameless "$fn"
done
grep -q 'r_s5 @ abi\.arg0' "$TMP/leaf_quad.asm"
grep -q 'r_s6 @ abi\.arg1' "$TMP/leaf_quad.asm"
if grep -qE 'r_s5 := a0|r_s6 := a1' "$TMP/leaf_quad.asm"; then
    echo "  FAIL: leaf_quad emitted redundant param copy (expected zero-copy coalescing)!"
    cat "$TMP/leaf_quad.asm"
    exit 1
fi
echo "  PASS: 1..4-slot leaves are frameless with zero-copy param coalescing"

# (2) 5..9 promoted locals: 9 GP regs, zero stack-local spills
extract_fn leaf_five "$TMP/leaf_five.asm"
if grep -q 'mem64\[stack + frame\.l' "$TMP/leaf_five.asm" || grep -q 'locals(' "$TMP/leaf_five.asm"; then
    echo "  FAIL: leaf_five has stack-local spills!"
    cat "$TMP/leaf_five.asm"
    exit 1
fi
extract_fn leaf_nine "$TMP/leaf_nine.asm"
if grep -q 'mem64\[stack + frame\.l' "$TMP/leaf_nine.asm" || grep -q 'locals(' "$TMP/leaf_nine.asm"; then
    echo "  FAIL: leaf_nine has stack-local spills!"
    cat "$TMP/leaf_nine.asm"
    exit 1
fi
grep -q 'r_s0 @ abi\.s0, r_s1 @ abi\.s1, r_s2 @ abi\.s2, r_s3 @ abi\.s3, r_s4 @ abi\.s4' "$TMP/leaf_nine.asm"
for m in 0 1 2 3; do check_has_vol_alias leaf_nine "$m"; done
grep -q 'frame save abi\.s0, abi\.s1, abi\.s2, abi\.s3, abi\.s4, align 16' "$TMP/leaf_nine.asm"
echo "  PASS: 5..9-slot leaves use abi.arg0..3 + abi.s0..4 (9 GP regs) with 0 stack-local spills"

# (3) Variable shifts: abi.arg0 and abi.arg3 never allocated
for fn in leaf_vshift leaf_cshift; do
    extract_fn "$fn" "$TMP/$fn.asm"
    check_no_vol_alias "$fn" 0
    check_no_vol_alias "$fn" 3
done
echo "  PASS: variable-shift leaves never allocate abi.arg0/abi.arg3 (rcx-safe on SysV & Win64)"

# (4) Div/mod/intrinsics: abi.arg0..2 blocked, abi.arg3 usable
for fn in leaf_div_rt leaf_div_const leaf_mul_wide leaf_divmod leaf_atomic_cas leaf_atomic_fetch; do
    extract_fn "$fn" "$TMP/$fn.asm"
    for m in 0 1 2; do check_no_vol_alias "$fn" "$m"; done
    check_has_vol_alias "$fn" 3
done
echo "  PASS: div/mod/mul_wide/divmod/atomic leaves block abi.arg0..2 and can allocate abi.arg3"

# (5) Unsigned pow2 / % and /= remain frameless volatile
for fn in pow2_leaf pow2_compound; do
    extract_fn "$fn" "$TMP/$fn.asm"
    check_frameless "$fn"
    for m in 0 1 2 3; do check_has_vol_alias "$fn" "$m"; done
done
echo "  PASS: unsigned pow2 / % and /= still allocate all volatile regs and stay frameless"

# (6) Struct record literal / aggregate copy blocks abi.arg0/abi.arg1
extract_fn agg_leaf "$TMP/agg_leaf.asm"
check_no_vol_alias agg_leaf 0
check_no_vol_alias agg_leaf 1
echo "  PASS: struct record literal + aggregate copy never allocate abi.arg0/abi.arg1"

# (7) defer disables volatile allocation; 2-value return uses volatile regs
extract_fn defer_leaf "$TMP/defer_leaf.asm"
if grep -Eq 'r_s[0-9]+ @ abi\.arg[0-5]' "$TMP/defer_leaf.asm"; then
    echo "  FAIL: defer_leaf allocated volatile GP aliases despite defer!"
    cat "$TMP/defer_leaf.asm"
    exit 1
fi
extract_fn pair_leaf "$TMP/pair_leaf.asm"
for m in 0 1 2 3; do check_has_vol_alias pair_leaf "$m"; done
echo "  PASS: defer disables volatile allocation; 2-value return without defer uses volatile regs"

# (8) Sub-64-bit params normalized in-place / promoted correctly
extract_fn subword_quad "$TMP/subword_quad.asm"
if grep -qE 'r_s5 := a0|r_s6 := a1|r_s7 := a2|r_s8 := a3' "$TMP/subword_quad.asm"; then
    echo "  FAIL: subword_quad emitted redundant zero-copy param copies!"
    cat "$TMP/subword_quad.asm"
    exit 1
fi
grep -q 'r_s5 = zext8(r_s5)' "$TMP/subword_quad.asm"
grep -q 'r_s6 = sext16(r_s6)' "$TMP/subword_quad.asm"
grep -qE 'r_s7:32 := (a2|r_s7):32' "$TMP/subword_quad.asm"
grep -q 'r_s8 = sext32(r_s8)' "$TMP/subword_quad.asm"
extract_fn subword_locals "$TMP/subword_locals.asm"
if grep -q 'mem64\[stack + frame\.l' "$TMP/subword_locals.asm"; then
    echo "  FAIL: subword_locals had stack-local traffic!"
    cat "$TMP/subword_locals.asm"
    exit 1
fi
echo "  PASS: sub-64-bit params zero-copy normalize in place (u8/i16/u32/i32) with zero stack-local traffic"

# (9) 5/6 param functions in portable mode (max_vol=4)
extract_fn five_params "$TMP/five_params.asm"
extract_fn six_params "$TMP/six_params.asm"
for m in 0 1 2 3; do
    check_has_vol_alias five_params "$m"
    check_has_vol_alias six_params "$m"
done
if grep -Eq 'r_s[0-9]+ @ abi\.arg(4|5)' "$TMP/five_params.asm" || grep -Eq 'r_s[0-9]+ @ abi\.arg(4|5)' "$TMP/six_params.asm"; then
    echo "  FAIL: portable 5/6-param leaf allocated abi.arg4/arg5 (must be max_vol=4)!"
    exit 1
fi
echo "  PASS: portable 5/6-param leaves respect max_vol=4 (no arg4/arg5 aliases)"

# (10) Non-leaf with call never uses volatile GP regs
extract_fn calls_helper "$TMP/calls_helper.asm"
if grep -Eq 'r_s[0-9]+ @ abi\.arg[0-5]' "$TMP/calls_helper.asm"; then
    echo "  FAIL: non-leaf calls_helper allocated volatile GP aliases!"
    cat "$TMP/calls_helper.asm"
    exit 1
fi
echo "  PASS: non-leaf function with call never allocates volatile GP regs"

# (11) @hydro-local provenance loc_kind=2 for volatile-promoted locals
if ! grep -Eq '^// @hydro-local leaf_quad (x|y) u64 [^ ]+ [0-9]+ 2 [0-5] 0 8 [0-9]+$' "$ASM"; then
    echo "  FAIL: missing // @hydro-local loc_kind=2 provenance for leaf_quad!"
    grep '^// @hydro-local leaf_quad' "$ASM" || true
    exit 1
fi
echo "  PASS: @hydro-local provenance emits loc_kind=2 for volatile-promoted locals"

echo "=== 3. Strict Contract Proofs & Dual-Arch W^X ELF64 Execution ==="
cp "$ASM" "$TMP/prog.asm"
cat > "$TMP/harness.asm" << 'EOF'
if_arch aarch64
elseif_arch x86
    bits 64
else
    assert 0
end

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys

org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
if_arch aarch64
    word elf.EM_AARCH64
elseif_arch x86
    word elf.EM_X86_64
end
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word ehdr_end - ehdr
    word phdr_end - phdr
    word 1
    word 0
    word 0
    word 0
ehdr_end:

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword 0x400000
    qword 0x400000
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
phdr_end:

import "prog.asm" as prog

emit prog.text

align 4
_start:
    do
        let code @ abi.arg0, r0 @ abi.ret0
        invoke prog.m3b_main
        code := r0
        if_arch aarch64
            mov x8, lsys.SYS_EXIT
            svc 0
        elseif_arch x86
            mov eax, lsys.SYS_EXIT
            syscall
        end
    end

align 4
file_end:
EOF

CHECK_OUT="$("$SAP" check --target sysv_x64,aapcs64,win64_x64 --contracts -I "$TMP" "$TMP/harness.asm")"
printf '%s\n' "$CHECK_OUT"
printf '%s\n' "$CHECK_OUT" | grep -q '# check summary: .* 0 violated, 0 unproven'
echo "  PASS: strict contracts proven on sysv_x64, aapcs64, and win64_x64"

BIN_A64="$TMP/m3b_a64"
BIN_X64="$TMP/m3b_x64"
"$SAP" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$BIN_A64"
"$SAP" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$BIN_X64"
chmod +x "$BIN_A64" "$BIN_X64"
set +e
run_a64 "$BIN_A64"; rc_a64=$?
run_x64 "$BIN_X64"; rc_x64=$?
set -e
if [ "$rc_a64" -ne 42 ]; then
    echo "  FAIL: m3b_a64 ($A64_MODE) exited with $rc_a64 (expected 42)"
    exit 1
fi
if [ "$rc_x64" -ne 42 ]; then
    echo "  FAIL: m3b_x64 ($X64_MODE) exited with $rc_x64 (expected 42)"
    exit 1
fi
echo "  PASS: m3b_a64 ($A64_MODE) and m3b_x64 ($X64_MODE) exited with 42"

echo "=== 4. Explicit sysv_x64 / aapcs64 targets (max_vol=6): arg4/arg5 allocation + execution ==="
run_x64 "$HYDRO_X64" compile --target sysv_x64 "$TMP/m3b.hydro" -o "$TMP/m3b_t_sysv.asm"
run_a64 "$HYDRO_A64" compile --target aapcs64 "$TMP/m3b.hydro" -o "$TMP/m3b_t_a64.asm"

extract_target_fn() {
    local asmfile="$1" fn="$2" out="$3"
    awk -v f="$fn" '$0 == f ":" {p=1} p {print} p && $0 == "\tend" {exit}' "$asmfile" > "$out"
}
extract_target_fn "$TMP/m3b_t_sysv.asm" six_params "$TMP/six_sysv.asm"
extract_target_fn "$TMP/m3b_t_a64.asm"  six_params "$TMP/six_a64.asm"
for pair in "six_sysv:$TMP/six_sysv.asm" "six_a64:$TMP/six_a64.asm"; do
    body="${pair#*:}"
    if ! grep -Eq 'r_s[0-9]+ @ abi\.arg4' "$body" || ! grep -Eq 'r_s[0-9]+ @ abi\.arg5' "$body"; then
        echo "  FAIL: explicit-target six_params did not allocate abi.arg4/abi.arg5!"
        cat "$body"
        exit 1
    fi
    if grep -q 'frame ' "$body"; then
        echo "  FAIL: explicit-target six_params with max_vol=6 should be frameless!"
        cat "$body"
        exit 1
    fi
done
echo "  PASS: explicit sysv_x64/aapcs64 targets allocate abi.arg4/arg5 (6-param leaf is frameless)"

"$SAP" check --target sysv_x64 --contracts "$TMP/m3b_t_sysv.asm" >/dev/null
"$SAP" check --target aapcs64  --contracts "$TMP/m3b_t_a64.asm" >/dev/null
echo "  PASS: explicit sysv_x64/aapcs64 targets pass strict contract verification"

cp "$TMP/m3b_t_sysv.asm" "$TMP/prog.asm"
"$SAP" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/m3b_t_sysv_bin"
cp "$TMP/m3b_t_a64.asm" "$TMP/prog.asm"
"$SAP" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/m3b_t_a64_bin"
chmod +x "$TMP/m3b_t_sysv_bin" "$TMP/m3b_t_a64_bin"
set +e
run_x64 "$TMP/m3b_t_sysv_bin"; rc_sysv=$?
run_a64 "$TMP/m3b_t_a64_bin"; rc_a64t=$?
set -e
if [ "$rc_sysv" -ne 42 ]; then
    echo "  FAIL: explicit sysv_x64 m3b binary exited with $rc_sysv (expected 42)"
    exit 1
fi
if [ "$rc_a64t" -ne 42 ]; then
    echo "  FAIL: explicit aapcs64 m3b binary exited with $rc_a64t (expected 42)"
    exit 1
fi
echo "  PASS: explicit target binaries executed with exit code 42"

echo "=== ALL HYDRO M3B VOLATILE REGALLOC TESTS PASSED ==="
