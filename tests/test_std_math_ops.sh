#!/usr/bin/env bash
# tests/test_std_math_ops.sh — Dual-Arch (aapcs64 + sysv_x64) Safe Math Ops Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_math_ops.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_math_ops.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte & Layer 1 Freestanding Check (aapcs64 + sysv_x64) ==="
if grep -qE '^\s*(import|include)\b' std/math/ops.hydro; then
    echo "FAIL: std/math/ops.hydro must be Layer 1 freestanding (no import/include)"
    exit 1
fi
if grep -qE '^\s*region\s+(data|bss)\b' std/math/ops.hydro; then
    echo "FAIL: std/math/ops.hydro must have zero mutable globals (no data/bss regions)"
    exit 1
fi

"${HYDRO:-./hydro}" compile --reproducible std/math/ops.hydro -o "$TMP/ops.asm"
CONTRACT_CNT=$(grep -c '^[[:space:]]*contract ' "$TMP/ops.asm")
HYDRO_CNT=$(grep -c '^[[:space:]]*// hydro: function ' "$TMP/ops.asm")
if [ "$CONTRACT_CNT" -lt 31 ] || [ "$HYDRO_CNT" -ne 31 ]; then
    echo "FAIL: expected >=31 arch contracts and 31 hydro signatures (got $CONTRACT_CNT contracts, $HYDRO_CNT hydro comments)"
    exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/math/ops.hydro" as m
import "std/math/float64.hydro" as mf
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
echo "PASS: Layer 1 freestanding check passed ($CONTRACT_CNT arch contracts, 31 hydro signatures, 0 OS deps, 0 globals)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_math_ops.asm" <<'EOF'
import "std/math/ops.hydro" as m
org 0x400000
emit m.text
EOF

CHECK_OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_math_ops.asm")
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
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: 31 proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected check summary for $tgt: $summary"
        exit 1
    fi
done

NONZERO_STACK=$(printf '%s\n' "$CHECK_OUT" | grep '^\[PROVEN' | grep -vc 'net=0' || true)
if [ "$NONZERO_STACK" -ne 0 ]; then
    echo "FAIL: found $NONZERO_STACK routines with non-zero stack peak/net"
    exit 1
fi
echo "PASS: 31/31 PROVEN on both sysv_x64 and aapcs64 (0 violated, 0 unproven, 0 findings, all stack peak=0)"

echo "=== 3. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/math/ops.hydro" as m
import "std/math/float64.hydro" as mf

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit m.text
emit mf.rodata
emit mf.text
emit mf.text_gp

contract exit_code
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end

align 16
exit_code:
    do
        let code @ abi.arg0
        if_arch aarch64
            mov x8, linux.SYS_EXIT_GROUP
            svc 0
        elseif_arch x86
            mov eax, linux.SYS_EXIT_GROUP
            syscall
        end
    end

// ---- Test tables (read-only in RX segment) ----
align 16
// (n, exp_shl, exp_shr, exp_sar) for x = 0xf123456789abcdef
tbl_shift64:
    qword 0,   0xf123456789abcdef, 0xf123456789abcdef, 0xf123456789abcdef
    qword 1,   0xe2468acf13579bde, 0x7891a2b3c4d5e6f7, 0xf891a2b3c4d5e6f7
    qword 7,   0x91a2b3c4d5e6f780, 0x01e2468acf13579b, 0xffe2468acf13579b
    qword 31,  0xc4d5e6f780000000, 0x00000001e2468acf, 0xffffffffe2468acf
    qword 32,  0x89abcdef00000000, 0x00000000f1234567, 0xfffffffff1234567
    qword 33,  0x13579bde00000000, 0x000000007891a2b3, 0xfffffffff891a2b3
    qword 63,  0x8000000000000000, 0x0000000000000001, 0xffffffffffffffff
    qword 64,  0xf123456789abcdef, 0xf123456789abcdef, 0xf123456789abcdef
    qword 65,  0xe2468acf13579bde, 0x7891a2b3c4d5e6f7, 0xf891a2b3c4d5e6f7
    qword 127, 0x8000000000000000, 0x0000000000000001, 0xffffffffffffffff
SHIFT64_COUNT = 10

// (n, exp_shl, exp_shr, exp_sar) for x = 0xdeadbeef81234567 (low 32 = 0x81234567)
tbl_shift32:
    qword 0,   0x0000000081234567, 0x0000000081234567, 0x0000000081234567
    qword 1,   0x0000000002468ace, 0x000000004091a2b3, 0x00000000c091a2b3
    qword 7,   0x0000000091a2b380, 0x000000000102468a, 0x00000000ff02468a
    qword 31,  0x0000000080000000, 0x0000000000000001, 0x00000000ffffffff
    qword 32,  0x0000000081234567, 0x0000000081234567, 0x0000000081234567
    qword 33,  0x0000000002468ace, 0x000000004091a2b3, 0x00000000c091a2b3
    qword 63,  0x0000000080000000, 0x0000000000000001, 0x00000000ffffffff
    qword 64,  0x0000000081234567, 0x0000000081234567, 0x0000000081234567
    qword 65,  0x0000000002468ace, 0x000000004091a2b3, 0x00000000c091a2b3
    qword 127, 0x0000000080000000, 0x0000000000000001, 0x00000000ffffffff
SHIFT32_COUNT = 10

// (n, exp_rotl, exp_rotr) for x = 0xf123456789abcdef
tbl_rot64:
    qword 0,  0xf123456789abcdef, 0xf123456789abcdef
    qword 1,  0xe2468acf13579bdf, 0xf891a2b3c4d5e6f7
    qword 13, 0x68acf13579bdfe24, 0x6f7f891a2b3c4d5e
    qword 32, 0x89abcdeff1234567, 0x89abcdeff1234567
    qword 63, 0xf891a2b3c4d5e6f7, 0xe2468acf13579bdf
    qword 64, 0xf123456789abcdef, 0xf123456789abcdef
ROT64_COUNT = 6

// (n, exp_rotl, exp_rotr) for x = 0xdeadbeef81234567 (low 32 = 0x81234567)
tbl_rot32:
    qword 0,  0x0000000081234567, 0x0000000081234567
    qword 1,  0x0000000002468acf, 0x00000000c091a2b3
    qword 13, 0x0000000068acf024, 0x000000002b3c091a
    qword 32, 0x0000000081234567, 0x0000000081234567
    qword 63, 0x00000000c091a2b3, 0x0000000002468acf
    qword 64, 0x0000000081234567, 0x0000000081234567
ROT32_COUNT = 6

// (a, b, exp_q, exp_q_ok, exp_r, exp_r_ok) for floor_div_s64 & floor_mod_s64
tbl_floor_s64:
    qword 7,                  3,                  2,                  1, 1,                  1
    qword -7,                 3,                  -3,                 1, 2,                  1
    qword 7,                  -3,                 -3,                 1, -2,                 1
    qword -7,                 -3,                 2,                  1, -1,                 1
    qword 6,                  3,                  2,                  1, 0,                  1
    qword -6,                 3,                  -2,                 1, 0,                  1
    qword 6,                  -3,                 -2,                 1, 0,                  1
    qword -6,                 -3,                 2,                  1, 0,                  1
    qword 0,                  7,                  0,                  1, 0,                  1
    qword 0,                  -7,                 0,                  1, 0,                  1
    qword 100,                0,                  0,                  0, 0,                  0
    qword -100,               0,                  0,                  0, 0,                  0
    qword 0,                  0,                  0,                  0, 0,                  0
    qword 0x8000000000000000, -1,                 0x8000000000000000, 0, 0,                  1
    qword 0x8000000000000000, 1,                  0x8000000000000000, 1, 0,                  1
    qword 0x8000000000000000, 2,                  0xc000000000000000, 1, 0,                  1
    qword 0x8000000000000000, -2,                 0x4000000000000000, 1, 0,                  1
    qword 0x8000000000000000, 3,                  0xd555555555555555, 1, 1,                  1
    qword 0x8000000000000000, -3,                 0x2aaaaaaaaaaaaaaa, 1, -2,                 1
    qword 0x8000000000000000, 0x7fffffffffffffff, -2,                 1, 0x7ffffffffffffffe, 1
    qword 0x7fffffffffffffff, 0x8000000000000000, -1,                 1, -1,                 1
    qword 0x7fffffffffffffff, 0x7fffffffffffffff, 1,                  1, 0,                  1
    qword 0x7fffffffffffffff, -1,                 0x8000000000000001, 1, 0,                  1
    qword 1,                  0x8000000000000000, -1,                 1, 0x8000000000000001, 1
    qword -1,                 0x7fffffffffffffff, -1,                 1, 0x7ffffffffffffffe, 1
    qword -1,                 2,                  -1,                 1, 1,                  1
    qword 1,                  -2,                 -1,                 1, -1,                 1
    qword 0x8000000000000000, 0x8000000000000000, 1,                  1, 0,                  1
FLOOR_S64_COUNT = 28

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let p @ abi.s0, i @ abi.s1, xval @ abi.s2, exp @ abi.s3, exp2 @ abi.s4

        frame save abi.lr, align 16
            // ================================================================
            // 1. divrem_u64 / div_u64_checked / mod_u64_checked
            // ================================================================

            // 100 / 7 == (14, 2)
            a0 = 100
            a1 = 7
            invoke m.divrem_u64
            if r0 ~= 14 then
                a0 = 1
                invoke exit_code
            end
            if r1 ~= 2 then
                a0 = 2
                invoke exit_code
            end

            a0 = 100
            a1 = 7
            invoke m.div_u64_checked
            if r0 ~= 14 then
                a0 = 3
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 4
                invoke exit_code
            end

            a0 = 100
            a1 = 7
            invoke m.mod_u64_checked
            if r0 ~= 2 then
                a0 = 5
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 6
                invoke exit_code
            end

            // b == 0 (must not trap, must return (0, 0))
            a0 = 12345
            a1 = 0
            invoke m.divrem_u64
            if r0 ~= 0 then
                a0 = 7
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 8
                invoke exit_code
            end

            a0 = 12345
            a1 = 0
            invoke m.div_u64_checked
            if r0 ~= 0 then
                a0 = 9
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 10
                invoke exit_code
            end

            a0 = 12345
            a1 = 0
            invoke m.mod_u64_checked
            if r0 ~= 0 then
                a0 = 11
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 12
                invoke exit_code
            end

            // UINT64_MAX / 1 == (UINT64_MAX, 0)
            a0 = -1
            a1 = 1
            invoke m.divrem_u64
            exp = -1
            if r0 ~= exp then
                a0 = 13
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 14
                invoke exit_code
            end

            a0 = -1
            a1 = 1
            invoke m.div_u64_checked
            exp = -1
            if r0 ~= exp then
                a0 = 15
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 16
                invoke exit_code
            end

            a0 = -1
            a1 = 1
            invoke m.mod_u64_checked
            if r0 ~= 0 then
                a0 = 17
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 18
                invoke exit_code
            end

            // UINT64_MAX / 3 == (0x5555555555555555, 0)
            a0 = -1
            a1 = 3
            invoke m.divrem_u64
            movi @exp, 0x5555555555555555
            if r0 ~= exp then
                a0 = 19
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 20
                invoke exit_code
            end

            // UINT64_MAX / 10 == (0x1999999999999999, 5)
            a0 = -1
            a1 = 10
            invoke m.divrem_u64
            movi @exp, 0x1999999999999999
            if r0 ~= exp then
                a0 = 21
                invoke exit_code
            end
            if r1 ~= 5 then
                a0 = 22
                invoke exit_code
            end

            a0 = -1
            a1 = 10
            invoke m.mod_u64_checked
            if r0 ~= 5 then
                a0 = 23
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 24
                invoke exit_code
            end

            // ================================================================
            // 2. div_s64_checked / mod_s64_checked
            // ================================================================

            // +100 / +7 -> q=14, r=2
            a0 = 100
            a1 = 7
            invoke m.div_s64_checked
            if r0 ~= 14 then
                a0 = 30
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 31
                invoke exit_code
            end
            a0 = 100
            a1 = 7
            invoke m.mod_s64_checked
            if r0 ~= 2 then
                a0 = 32
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 33
                invoke exit_code
            end

            // -100 / +7 -> q=-14, r=-2
            a0 = -100
            a1 = 7
            invoke m.div_s64_checked
            exp = -14
            if r0 ~= exp then
                a0 = 34
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 35
                invoke exit_code
            end
            a0 = -100
            a1 = 7
            invoke m.mod_s64_checked
            exp = -2
            if r0 ~= exp then
                a0 = 36
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 37
                invoke exit_code
            end

            // +100 / -7 -> q=-14, r=+2
            a0 = 100
            a1 = -7
            invoke m.div_s64_checked
            exp = -14
            if r0 ~= exp then
                a0 = 38
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 39
                invoke exit_code
            end
            a0 = 100
            a1 = -7
            invoke m.mod_s64_checked
            if r0 ~= 2 then
                a0 = 40
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 41
                invoke exit_code
            end

            // -100 / -7 -> q=+14, r=-2
            a0 = -100
            a1 = -7
            invoke m.div_s64_checked
            if r0 ~= 14 then
                a0 = 42
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 43
                invoke exit_code
            end
            a0 = -100
            a1 = -7
            invoke m.mod_s64_checked
            exp = -2
            if r0 ~= exp then
                a0 = 44
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 45
                invoke exit_code
            end

            // b == 0 -> (0, 0)
            a0 = -100
            a1 = 0
            invoke m.div_s64_checked
            if r0 ~= 0 then
                a0 = 46
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 47
                invoke exit_code
            end
            a0 = -100
            a1 = 0
            invoke m.mod_s64_checked
            if r0 ~= 0 then
                a0 = 48
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 49
                invoke exit_code
            end

            // INT64_MIN / -1 -> (0, 0) (MUST NOT TRAP #DE!)
            movi @a0, 0x8000000000000000
            a1 = -1
            invoke m.div_s64_checked
            if r0 ~= 0 then
                a0 = 50
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 51
                invoke exit_code
            end

            movi @a0, 0x8000000000000000
            a1 = -1
            invoke m.mod_s64_checked
            if r0 ~= 0 then
                a0 = 52
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 53
                invoke exit_code
            end

            // INT64_MIN / 1 -> (INT64_MIN, 1), mod -> (0, 1)
            movi @a0, 0x8000000000000000
            a1 = 1
            invoke m.div_s64_checked
            movi @exp, 0x8000000000000000
            if r0 ~= exp then
                a0 = 54
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 55
                invoke exit_code
            end

            // (INT64_MIN + 1) / -1 -> (0x7fffffffffffffff, 1), mod -> (0, 1)
            movi @a0, 0x8000000000000001
            a1 = -1
            invoke m.div_s64_checked
            movi @exp, 0x7fffffffffffffff
            if r0 ~= exp then
                a0 = 56
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 57
                invoke exit_code
            end

            movi @a0, 0x8000000000000001
            a1 = -1
            invoke m.mod_s64_checked
            if r0 ~= 0 then
                a0 = 58
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 59
                invoke exit_code
            end

            // ================================================================
            // 3. Width-masked 64-bit variable shifts (n = 0,1,7,31,32,33,63,64,65,127)
            // ================================================================
            addr.near @p, tbl_shift64
            movi @xval, 0xf123456789abcdef
            i = 0
            while i <u SHIFT64_COUNT do
                a0 = xval
                a1 = mem64[p]
                invoke m.shl_mask64
                exp = mem64[p + 8]
                if r0 ~= exp then
                    a0 = 60
                    invoke exit_code
                end

                a0 = xval
                a1 = mem64[p]
                invoke m.shr_mask64
                exp = mem64[p + 16]
                if r0 ~= exp then
                    a0 = 61
                    invoke exit_code
                end

                a0 = xval
                a1 = mem64[p]
                invoke m.sar_mask64
                exp = mem64[p + 24]
                if r0 ~= exp then
                    a0 = 62
                    invoke exit_code
                end

                p += 32
                i += 1
            end

            // ================================================================
            // 4. Width-masked 32-bit variable shifts (with dirty upper 32 bits!)
            // ================================================================
            addr.near @p, tbl_shift32
            movi @xval, 0xdeadbeef81234567
            i = 0
            while i <u SHIFT32_COUNT do
                a0 = xval
                a1 = mem64[p]
                invoke m.shl_mask32
                exp = mem64[p + 8]
                if r0 ~= exp then
                    a0 = 63
                    invoke exit_code
                end

                a0 = xval
                a1 = mem64[p]
                invoke m.shr_mask32
                exp = mem64[p + 16]
                if r0 ~= exp then
                    a0 = 64
                    invoke exit_code
                end

                a0 = xval
                a1 = mem64[p]
                invoke m.sar_mask32
                exp = mem64[p + 24]
                if r0 ~= exp then
                    a0 = 65
                    invoke exit_code
                end

                p += 32
                i += 1
            end

            // ================================================================
            // 5. Rotates (rotl64, rotr64, rotl32, rotr32; n = 0,1,13,32,63,64)
            // ================================================================
            addr.near @p, tbl_rot64
            movi @xval, 0xf123456789abcdef
            i = 0
            while i <u ROT64_COUNT do
                a0 = xval
                a1 = mem64[p]
                invoke m.rotl64
                exp = mem64[p + 8]
                if r0 ~= exp then
                    a0 = 70
                    invoke exit_code
                end

                a0 = xval
                a1 = mem64[p]
                invoke m.rotr64
                exp = mem64[p + 16]
                if r0 ~= exp then
                    a0 = 71
                    invoke exit_code
                end

                p += 24
                i += 1
            end

            addr.near @p, tbl_rot32
            movi @xval, 0xdeadbeef81234567
            i = 0
            while i <u ROT32_COUNT do
                a0 = xval
                a1 = mem64[p]
                invoke m.rotl32
                exp = mem64[p + 8]
                if r0 ~= exp then
                    a0 = 72
                    invoke exit_code
                end

                a0 = xval
                a1 = mem64[p]
                invoke m.rotr32
                exp = mem64[p + 16]
                if r0 ~= exp then
                    a0 = 73
                    invoke exit_code
                end

                p += 24
                i += 1
            end

            // ================================================================
            // 6. bswap32 & bswap64
            // ================================================================
            movi @a0, 0xdeadbeef12345678
            invoke m.bswap32
            movi @exp, 0x0000000078563412
            if r0 ~= exp then
                a0 = 80
                invoke exit_code
            end

            a0 = 0
            invoke m.bswap32
            if r0 ~= 0 then
                a0 = 81
                invoke exit_code
            end

            movi @a0, 0x0123456789abcdef
            invoke m.bswap64
            movi @exp, 0xefcdab8967452301
            if r0 ~= exp then
                a0 = 82
                invoke exit_code
            end

            movi @a0, 0x8000000000000000
            invoke m.bswap64
            if r0 ~= 0x80 then
                a0 = 83
                invoke exit_code
            end

            // ================================================================
            // 7. popcnt64 (0, 1, 0x8000...0000, 0xAAAA..., 0x5555..., UINT64_MAX)
            // ================================================================
            a0 = 0
            invoke m.popcnt64
            if r0 ~= 0 then
                a0 = 90
                invoke exit_code
            end

            a0 = 1
            invoke m.popcnt64
            if r0 ~= 1 then
                a0 = 91
                invoke exit_code
            end

            movi @a0, 0x8000000000000000
            invoke m.popcnt64
            if r0 ~= 1 then
                a0 = 92
                invoke exit_code
            end

            movi @a0, 0xaaaaaaaaaaaaaaaa
            invoke m.popcnt64
            if r0 ~= 32 then
                a0 = 93
                invoke exit_code
            end

            movi @a0, 0x5555555555555555
            invoke m.popcnt64
            if r0 ~= 32 then
                a0 = 94
                invoke exit_code
            end

            a0 = -1
            invoke m.popcnt64
            if r0 ~= 64 then
                a0 = 95
                invoke exit_code
            end

            // ================================================================
            // 8. mul128_u64
            // ================================================================
            // 0xFFFFFFFFFFFFFFFF * 0xFFFFFFFFFFFFFFFF == (1, 0xFFFFFFFFFFFFFFFE)
            a0 = -1
            a1 = -1
            invoke m.mul128_u64
            movi @exp2, 0xfffffffffffffffe
            if r0 ~= 1 then
                a0 = 100
                invoke exit_code
            end
            if r1 ~= exp2 then
                a0 = 101
                invoke exit_code
            end

            // 0 * UINT64_MAX == (0, 0)
            a0 = 0
            a1 = -1
            invoke m.mul128_u64
            if r0 ~= 0 then
                a0 = 102
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 103
                invoke exit_code
            end

            // 0x8000000000000000 * 2 == (0, 1)
            movi @a0, 0x8000000000000000
            a1 = 2
            invoke m.mul128_u64
            if r0 ~= 0 then
                a0 = 104
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 105
                invoke exit_code
            end

            // 0x123456789ABCDEF0 * 0xFEDCBA9876543210 == (0x236d88fe5618cf00, 0x121fa00ad77d7422)
            movi @a0, 0x123456789abcdef0
            movi @a1, 0xfedcba9876543210
            invoke m.mul128_u64
            movi @exp,  0x236d88fe5618cf00
            movi @exp2, 0x121fa00ad77d7422
            if r0 ~= exp then
                a0 = 106
                invoke exit_code
            end
            if r1 ~= exp2 then
                a0 = 107
                invoke exit_code
            end

            // ================================================================
            // 9. mul_i64_checked
            // ================================================================
            // INT64_MIN * -1 -> (0, 0) overflow
            movi @a0, 0x8000000000000000
            a1 = -1
            invoke m.mul_i64_checked
            if r0 ~= 0 then
                a0 = 110
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 111
                invoke exit_code
            end

            // INT64_MAX * 2 -> (0, 0) overflow
            movi @a0, 0x7fffffffffffffff
            a1 = 2
            invoke m.mul_i64_checked
            if r0 ~= 0 then
                a0 = 112
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 113
                invoke exit_code
            end

            // INT64_MIN * 1 -> (INT64_MIN, 1)
            movi @a0, 0x8000000000000000
            a1 = 1
            invoke m.mul_i64_checked
            movi @exp, 0x8000000000000000
            if r0 ~= exp then
                a0 = 114
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 115
                invoke exit_code
            end

            // INT64_MAX * -1 -> (0x8000000000000001, 1)
            movi @a0, 0x7fffffffffffffff
            a1 = -1
            invoke m.mul_i64_checked
            movi @exp, 0x8000000000000001
            if r0 ~= exp then
                a0 = 116
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 117
                invoke exit_code
            end

            // 0 * INT64_MIN -> (0, 1)
            a0 = 0
            movi @a1, 0x8000000000000000
            invoke m.mul_i64_checked
            if r0 ~= 0 then
                a0 = 118
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 119
                invoke exit_code
            end

            // -7 * 6 == (-42, 1)
            a0 = -7
            a1 = 6
            invoke m.mul_i64_checked
            exp = -42
            if r0 ~= exp then
                a0 = 120
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 121
                invoke exit_code
            end

            // -7 * -6 == (42, 1)
            a0 = -7
            a1 = -6
            invoke m.mul_i64_checked
            if r0 ~= 42 then
                a0 = 122
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 123
                invoke exit_code
            end

            // (1 << 32) * (1 << 31) == +2^63 -> overflow (0, 0)
            movi @a0, 0x0000000100000000
            movi @a1, 0x0000000080000000
            invoke m.mul_i64_checked
            if r0 ~= 0 then
                a0 = 124
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 125
                invoke exit_code
            end

            // -(1 << 32) * (1 << 31) == -2^63 == INT64_MIN -> (INT64_MIN, 1)
            movi @a0, 0xffffffff00000000
            movi @a1, 0x0000000080000000
            invoke m.mul_i64_checked
            movi @exp, 0x8000000000000000
            if r0 ~= exp then
                a0 = 126
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 127
                invoke exit_code
            end

            // ================================================================
            // 10. mul_i48_checked
            // ================================================================
            // (1 << 46) * 2 == +(1 << 47) -> overflow (0, 0)
            movi @a0, 0x0000400000000000
            a1 = 2
            invoke m.mul_i48_checked
            if r0 ~= 0 then
                a0 = 130
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 131
                invoke exit_code
            end

            // -(1 << 47) * -1 == +(1 << 47) -> overflow (0, 0)
            movi @a0, 0xffff800000000000
            a1 = -1
            invoke m.mul_i48_checked
            if r0 ~= 0 then
                a0 = 132
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 133
                invoke exit_code
            end

            // -(1 << 47) * 1 == (-(1 << 47), 1)
            movi @a0, 0xffff800000000000
            a1 = 1
            invoke m.mul_i48_checked
            movi @exp, 0xffff800000000000
            if r0 ~= exp then
                a0 = 134
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 135
                invoke exit_code
            end

            // ((1 << 47) - 1) * 1 == ((1 << 47) - 1, 1)
            movi @a0, 0x00007fffffffffff
            a1 = 1
            invoke m.mul_i48_checked
            movi @exp, 0x00007fffffffffff
            if r0 ~= exp then
                a0 = 136
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 137
                invoke exit_code
            end

            // ((1 << 47) - 1) * ((1 << 47) - 1) -> 94-bit wraparound -> overflow (0, 0)
            movi @a0, 0x00007fffffffffff
            movi @a1, 0x00007fffffffffff
            invoke m.mul_i48_checked
            if r0 ~= 0 then
                a0 = 138
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 139
                invoke exit_code
            end

            // (1 << 32) * (1 << 32) == 2^64 (lo == 0, hi == 1) -> overflow (0, 0)
            movi @a0, 0x0000000100000000
            movi @a1, 0x0000000100000000
            invoke m.mul_i48_checked
            if r0 ~= 0 then
                a0 = 140
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 141
                invoke exit_code
            end

            // -1000000 * 1000000 == (-1000000000000, 1)
            movi @a0, 0xfffffffffff0bdc0
            movi @a1, 1000000
            invoke m.mul_i48_checked
            movi @exp, 0xffffff172b5af000
            if r0 ~= exp then
                a0 = 142
                invoke exit_code
            end
            if r1 ~= 1 then
                a0 = 143
                invoke exit_code
            end

            // ================================================================
            // 11. float64.asm region text_gp (gp_sin_f64, gp_exp_f64, gp_pow_f64, gp_atan2_f64)
            // ================================================================
            // gp_sin_f64(0.0) == 0.0
            a0 = 0
            invoke mf.gp_sin_f64
            if r0 ~= 0 then
                a0 = 150
                invoke exit_code
            end

            // gp_sin_f64(pi/2) ~= 1.0 (within <= 4 ULP of 0x3ff0000000000000)
            movi @a0, 0x3ff921fb54442d18
            invoke mf.gp_sin_f64
            movi @exp, 0x3ff0000000000000
            if r0 >u exp then
                r0 -= exp
            else
                exp -= r0
                r0 = exp
            end
            if r0 >u 4 then
                a0 = 151
                invoke exit_code
            end

            // gp_exp_f64(0.0) == 1.0
            a0 = 0
            invoke mf.gp_exp_f64
            movi @exp, 0x3ff0000000000000
            if r0 ~= exp then
                a0 = 152
                invoke exit_code
            end

            // gp_exp_f64(1.0) ~= e (within <= 4 ULP of 0x4005bf0a8b145769)
            movi @a0, 0x3ff0000000000000
            invoke mf.gp_exp_f64
            movi @exp, 0x4005bf0a8b145769
            if r0 >u exp then
                r0 -= exp
            else
                exp -= r0
                r0 = exp
            end
            if r0 >u 4 then
                a0 = 153
                invoke exit_code
            end

            // gp_pow_f64(2.0, 10.0) ~= 1024.0 (within <= 4 ULP of 0x4090000000000000)
            movi @a0, 0x4000000000000000
            movi @a1, 0x4024000000000000
            invoke mf.gp_pow_f64
            movi @exp, 0x4090000000000000
            if r0 >u exp then
                r0 -= exp
            else
                exp -= r0
                r0 = exp
            end
            if r0 >u 4 then
                a0 = 154
                invoke exit_code
            end

            // gp_atan2_f64(1.0, 1.0) ~= pi/4 (within <= 4 ULP of 0x3fe921fb54442d18)
            movi @a0, 0x3ff0000000000000
            movi @a1, 0x3ff0000000000000
            invoke mf.gp_atan2_f64
            movi @exp, 0x3fe921fb54442d18
            if r0 >u exp then
                r0 -= exp
            else
                exp -= r0
                r0 = exp
            end
            if r0 >u 4 then
                a0 = 155
                invoke exit_code
            end

            // ================================================================
            // 12. floor_div_s64 & floor_mod_s64 (Lua 5.5 / Python floor semantics)
            // ================================================================
            addr.near @p, tbl_floor_s64
            i = 0
            while i <u FLOOR_S64_COUNT do
                a0 = mem64[p]
                a1 = mem64[p + 8]
                invoke m.floor_div_s64
                exp = mem64[p + 16]
                exp2 = mem64[p + 24]
                if r0 ~= exp then
                    a0 = 160
                    invoke exit_code
                end
                if r1 ~= exp2 then
                    a0 = 161
                    invoke exit_code
                end
                xval = r0

                a0 = mem64[p]
                a1 = mem64[p + 8]
                invoke m.floor_mod_s64
                exp = mem64[p + 32]
                exp2 = mem64[p + 40]
                if r0 ~= exp then
                    a0 = 162
                    invoke exit_code
                end
                if r1 ~= exp2 then
                    a0 = 163
                    invoke exit_code
                end

                // Verify algebraic invariant a == q * b + r and range/sign of r when q_ok == 1
                exp = mem64[p + 24]
                if exp == 1 then
                    exp = mem64[p + 8]
                    xval *= exp
                    xval += r0
                    exp2 = mem64[p]
                    if xval ~= exp2 then
                        a0 = 164
                        invoke exit_code
                    end
                    if exp >s 0 then
                        if r0 <s 0 then
                            a0 = 165
                            invoke exit_code
                        end
                        if r0 >=s exp then
                            a0 = 166
                            invoke exit_code
                        end
                    else
                        if r0 >s 0 then
                            a0 = 167
                            invoke exit_code
                        end
                        if r0 <=s exp then
                            a0 = 168
                            invoke exit_code
                        end
                    end
                end

                p += 48
                i += 1
            end

            // All tests passed!
            a0 = 0
            invoke exit_code
        end
    end

align 4096
text_end:
rw_start:
    qword 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 freestanding W^X ELF64 runtime tests passed (exit 0)!"

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 freestanding W^X ELF64 runtime tests passed via qemu-x86_64 (exit 0)!"

echo "ALL std/math/ops.hydro TESTS PASSED!"
