#!/usr/bin/env bash
# tests/test_std_bigint.sh — Dual-Arch (aapcs64 + sysv_x64) Freestanding BigInt Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_bigint.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_bigint.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte & Layer 1 Freestanding Check (aapcs64 + sysv_x64) ==="
if grep -qE '^\s*(import|include)\b' std/math/bigint.hydro; then
    echo "FAIL: std/math/bigint.hydro must be Layer 1 freestanding (no import/include)"
    exit 1
fi
if grep -qE '^\s*region\s+(data|bss)\b' std/math/bigint.hydro; then
    echo "FAIL: std/math/bigint.hydro must have zero mutable globals (no data/bss regions)"
    exit 1
fi
if ! grep -qE '^module_version 1, 0, 0$' std/math/bigint.hydro; then
    echo "FAIL: std/math/bigint.hydro must declare module_version 1, 0, 0"
    exit 1
fi

"${HYDRO:-./hydro}" compile --reproducible std/math/bigint.hydro -o "$TMP/bigint.asm"
HYDRO_CNT=$(grep -c '^[[:space:]]*// hydro: function ' "$TMP/bigint.asm")
if [ "$HYDRO_CNT" -ne 17 ]; then
    echo "FAIL: expected 17 public hydro signatures (got $HYDRO_CNT)"
    exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/math/bigint.hydro" as bi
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
echo "PASS: Layer 1 freestanding check passed (17 hydro signatures, 0 OS deps, 0 globals)"

echo "=== 2. 6-ABI Pin-Safe Static Contract, Lint & Format Verification ==="
CHECK_OUT=$("$SAPPHIRE" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --check-unemitted --std-pin --pin-safe --lint --fmt std/math/bigint.hydro)
printf '%s\n' "$CHECK_OUT"

for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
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
echo "PASS: 24/24 PROVEN on all 6 ABIs (0 violated, 0 unproven, 0 findings)"

echo "=== 3. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/math/bigint.hydro" as bi

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit bi.text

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

// ---- Test vectors (read-only) ----
align 16
vec_a:
    qword 0xdeadbeefcafebabe, 0x0123456789abcdef, 0xfedcba9876543210, 0x123456789abcdef0
vec_b:
    qword 0xbb44aa5599668877, 0xff00ee11dd22cc33, 0x778899aabbccddee, 0x0000112233445566
vec_ab_exp:
    qword 0x271e717ea551be52, 0x425b8f22202cf57c, 0x04851d2744c4e4e2, 0x3af444328d015546
    qword 0x5087930182ba094a, 0x5c38f10ee9070321, 0xc0d0e1df858fb9bf, 0x00000137e856c77e

// Normalized divisor (MSB set, s == 0)
vec_b_norm:
    qword 0x1111222233334444, 0x5555666677778888, 0x9999aaaabbbbcccc, 0x8000000000000001

// Knuth D refinement/addback torture: a = 4 limbs, b = 2 limbs with top limb 0x8000...0000 and low limb 0xFFFF...FFFF
vec_torture_a:
    qword 0x0000000000000000, 0x0000000000000000, 0x7fffffffffffffff, 0x8000000000000000
vec_torture_b:
    qword 0xffffffffffffffff, 0x8000000000000000

// 2^256 - 1 in decimal (78 digits)
str_dec_max256:
    byte "115792089237316195423570985008687907853269984665640564039457584007913129639935"
STR_DEC_MAX256_LEN = 78

str_dec_50:
    byte "12345678901234567890123456789012345678901234567890"
STR_DEC_50_LEN = 50

str_hex_50_exp:
    byte "8727f6369aaf83ca15026747af8c7f196ce3f0ad2"
STR_HEX_50_LEN = 41

str_dec_zero:
    byte "0000"
str_dec_bad:
    byte "123a4"

// 35 big-endian bytes (2 leading zeros + 33 payload bytes = 264 bits -> 5 limbs)
be_input:
    byte 0x00, 0x00, 0xab
    byte 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08
    byte 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18
    byte 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28
    byte 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38
BE_INPUT_LEN = 35

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sa: bi.BigSlice, sb: bi.BigSlice, sc: bi.BigSlice, sd: bi.BigSlice), align 16
            // ----------------------------------------------------------------
            // Test 1: div2by1_u64 (unnormalized d=10, normalized d>=2^63, d==0)
            // ----------------------------------------------------------------
            // (1 * 2^64 + 0) / 10 = (0x1999999999999999, 6)
            a0 = 1
            a1 = 0
            a2 = 10
            invoke bi.div2by1_u64
            movi @t0, 0x1999999999999999
            if r0 ~= t0 then
                a0 = 10
                invoke exit_code
            end
            if r1 ~= 6 then
                a0 = 11
                invoke exit_code
            end

            // Normalized: (0x7fffffffffffffff * 2^64 + 0xffffffffffffffff) / 0x8000000000000000
            // = (0xffffffffffffffff, 0x7fffffffffffffff)
            movi @a0, 0x7fffffffffffffff
            movi @a1, 0xffffffffffffffff
            movi @a2, 0x8000000000000000
            invoke bi.div2by1_u64
            movi @t0, 0xffffffffffffffff
            if r0 ~= t0 then
                a0 = 12
                invoke exit_code
            end
            movi @t0, 0x7fffffffffffffff
            if r1 ~= t0 then
                a0 = 13
                invoke exit_code
            end

            // d == 0 guard -> (0, 0)
            a0 = 1
            a1 = 2
            a2 = 0
            invoke bi.div2by1_u64
            if r0 ~= 0 then
                a0 = 14
                invoke exit_code
            end
            if r1 ~= 0 then
                a0 = 15
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 2: mul_add_u64 & submul_u64 direct check
            // ----------------------------------------------------------------
            addr @p0, buf_a
            addr @p1, buf_b
            movi @t0, 0xffffffffffffffff
            mem64[p0 + 0] = t0
            mem64[p0 + 8] = t0
            mem64[p1 + 0] = t0
            mem64[p1 + 8] = t0
            // buf_a += buf_b * 2 -> each limb wraps, carry-out = 2
            a0 := p0
            a1 := p1
            a2 = 2
            a3 = 2
            invoke bi.mul_add_u64
            if r0 ~= 2 then
                a0 = 20
                invoke exit_code
            end
            // Now submul_u64(buf_a, buf_b, 2, 2) should restore 0xffff... and borrow-out = 2
            a0 := p0
            a1 := p1
            a2 = 2
            a3 = 2
            invoke bi.submul_u64
            if r0 ~= 2 then
                a0 = 21
                invoke exit_code
            end
            t0 = mem64[p0 + 0]
            movi @t1, 0xffffffffffffffff
            if t0 ~= t1 then
                a0 = 22
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 3: add_mag & sub_mag (carry propagation, aliasing, a - a == 0)
            // ----------------------------------------------------------------
            addr @p0, buf_a
            addr @p1, buf_b
            addr @p2, buf_c
            movi @t0, 0xffffffffffffffff
            mem64[p0 + 0] = t0
            mem64[p0 + 8] = t0
            mem64[p0 + 16] = t0
            mem64[p0 + 24] = t0
            t0 = 1
            mem64[p1 + 0] = t0

            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p0
            t0 = 4
            mem64[a1 + bi.BigSlice.len] = t0
            addr_stack @a2, frame.sb
            mem64[a2 + bi.BigSlice.ptr] = p1
            t0 = 1
            mem64[a2 + bi.BigSlice.len] = t0

            // (2^256 - 1) + 1 = 2^256 (5 limbs: [0,0,0,0,1]), testing aliasing dst == a.ptr!
            a0 := p0
            invoke bi.add_mag
            if r0 ~= 5 then
                a0 = 30
                invoke exit_code
            end
            t0 = mem64[p0 + 32]
            if t0 ~= 1 then
                a0 = 31
                invoke exit_code
            end
            t0 = mem64[p0 + 0]
            if t0 ~= 0 then
                a0 = 32
                invoke exit_code
            end

            // 2^256 - 1 == 2^256 - 1 (4 limbs of 0xffff...), aliasing dst == a.ptr
            addr_stack @a1, frame.sa
            t0 = 5
            mem64[a1 + bi.BigSlice.len] = t0
            addr_stack @a2, frame.sb
            a0 := p0
            invoke bi.sub_mag
            if r0 ~= 4 then
                a0 = 33
                invoke exit_code
            end
            t0 = mem64[p0 + 0]
            movi @t1, 0xffffffffffffffff
            if t0 ~= t1 then
                a0 = 34
                invoke exit_code
            end

            // a - a == 0
            addr_stack @a1, frame.sa
            t0 = 4
            mem64[a1 + bi.BigSlice.len] = t0
            addr_stack @a2, frame.sa
            a0 := p2
            invoke bi.sub_mag
            if r0 ~= 0 then
                a0 = 35
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 4: mul_mag (256-bit x 256-bit -> 512-bit exact vector!)
            // ----------------------------------------------------------------
            addr @p0, vec_a
            addr @p1, vec_b
            addr @p2, buf_prod
            addr @p3, vec_ab_exp

            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p0
            t0 = 4
            mem64[a1 + bi.BigSlice.len] = t0
            addr_stack @a2, frame.sb
            mem64[a2 + bi.BigSlice.ptr] = p1
            mem64[a2 + bi.BigSlice.len] = t0
            a0 := p2
            invoke bi.mul_mag
            if r0 ~= 8 then
                a0 = 40
                invoke exit_code
            end

            a0 := p2
            a1 = 8
            a2 := p3
            a3 = 8
            invoke bi.cmp_mag
            if r0 ~= 0 then
                a0 = 41
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 5: divmod_u64 (256-bit / 10^19, verify q * d + r == a)
            // ----------------------------------------------------------------
            addr @p0, vec_a
            addr @p1, buf_q
            addr @p2, buf_c
            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p0
            t0 = 4
            mem64[a1 + bi.BigSlice.len] = t0
            a0 := p1
            movi @a2, 10000000000000000000
            invoke bi.divmod_u64
            // p3 = q_len, p4 = rem
            p3 := r0
            p4 := r1
            movi @t0, 10000000000000000000
            if p4 >=u t0 then
                a0 = 50
                invoke exit_code
            end
            // Reconstruct: buf_c = q * d + rem
            addr @t0, buf_d
            movi @t1, 10000000000000000000
            mem64[t0] = t1
            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p1
            mem64[a1 + bi.BigSlice.len] = p3
            addr_stack @a2, frame.sb
            mem64[a2 + bi.BigSlice.ptr] = t0
            t1 = 1
            mem64[a2 + bi.BigSlice.len] = t1
            a0 := p2
            invoke bi.mul_mag
            p3 := r0

            addr @t0, buf_d
            mem64[t0] = p4
            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p2
            mem64[a1 + bi.BigSlice.len] = p3
            addr_stack @a2, frame.sb
            mem64[a2 + bi.BigSlice.ptr] = t0
            t1 = 1
            mem64[a2 + bi.BigSlice.len] = t1
            a0 := p2
            invoke bi.add_mag

            a1 := r0
            a0 := p2
            a2 := p0
            a3 = 4
            invoke bi.cmp_mag
            if r0 ~= 0 then
                a0 = 51
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 6: divmod_mag (Knuth D) — Case C: 512-bit / 256-bit unnormalized (s > 0)
            // Use a = buf_prod + 0x123456789, b = vec_b (s = 16 > 0), expect q == vec_a, r == 0x123456789!
            // ----------------------------------------------------------------
            addr @p0, buf_prod
            addr @p1, buf_a
            addr @t0, buf_d
            movi @t1, 0x123456789
            mem64[t0] = t1
            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p0
            t1 = 8
            mem64[a1 + bi.BigSlice.len] = t1
            addr_stack @a2, frame.sb
            mem64[a2 + bi.BigSlice.ptr] = t0
            t1 = 1
            mem64[a2 + bi.BigSlice.len] = t1
            a0 := p1
            invoke bi.add_mag
            p3 := r0            // alen of (vec_a * vec_b + 0x123456789)

            addr @p0, buf_q
            addr @p2, buf_r
            addr @t0, vec_b
            addr_stack @a2, frame.sa
            mem64[a2 + bi.BigSlice.ptr] = p1
            mem64[a2 + bi.BigSlice.len] = p3
            addr_stack @a3, frame.sb
            mem64[a3 + bi.BigSlice.ptr] = t0
            t1 = 4
            mem64[a3 + bi.BigSlice.len] = t1
            a0 := p0
            a1 := p2
            invoke bi.divmod_mag
            p3 := r0            // q_len
            p4 := r1            // r_len

            // Verify q == vec_a
            a0 := p0
            a1 := p3
            addr @a2, vec_a
            a3 = 4
            invoke bi.cmp_mag
            if r0 ~= 0 then
                a0 = 60
                invoke exit_code
            end
            // Verify r == 0x123456789
            if p4 ~= 1 then
                a0 = 61
                invoke exit_code
            end
            t0 = mem64[p2]
            movi @t1, 0x123456789
            if t0 ~= t1 then
                a0 = 62
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 7: divmod_mag — Case D: 512-bit / 256-bit normalized (s == 0)
            // Verify q * b + r == a AND r < b
            // ----------------------------------------------------------------
            addr @p0, buf_q
            addr @p1, buf_r
            addr @t0, buf_prod
            addr @t1, vec_b_norm
            addr_stack @a2, frame.sa
            mem64[a2 + bi.BigSlice.ptr] = t0
            a0 = 8
            mem64[a2 + bi.BigSlice.len] = a0
            addr_stack @a3, frame.sb
            mem64[a3 + bi.BigSlice.ptr] = t1
            a0 = 4
            mem64[a3 + bi.BigSlice.len] = a0
            a0 := p0
            a1 := p1
            invoke bi.divmod_mag
            p3 := r0            // q_len
            p4 := r1            // r_len

            // Check r < vec_b_norm
            a0 := p1
            a1 := p4
            addr @a2, vec_b_norm
            a3 = 4
            invoke bi.cmp_mag
            if r0 >=s 0 then
                a0 = 70
                invoke exit_code
            end

            // Check q * vec_b_norm + r == buf_prod
            addr @p2, buf_c
            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p0
            mem64[a1 + bi.BigSlice.len] = p3
            addr_stack @a2, frame.sb
            addr @t0, vec_b_norm
            mem64[a2 + bi.BigSlice.ptr] = t0
            t0 = 4
            mem64[a2 + bi.BigSlice.len] = t0
            a0 := p2
            invoke bi.mul_mag
            p3 := r0

            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p2
            mem64[a1 + bi.BigSlice.len] = p3
            addr_stack @a2, frame.sb
            mem64[a2 + bi.BigSlice.ptr] = p1
            mem64[a2 + bi.BigSlice.len] = p4
            a0 := p2
            invoke bi.add_mag

            a1 := r0
            a0 := p2
            addr @a2, buf_prod
            a3 = 8
            invoke bi.cmp_mag
            if r0 ~= 0 then
                a0 = 71
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 8: divmod_mag — Case E: Knuth D qhat refinement / add-back torture
            // ----------------------------------------------------------------
            addr @p0, buf_q
            addr @p1, buf_r
            addr @t0, vec_torture_a
            addr @t1, vec_torture_b
            addr_stack @a2, frame.sa
            mem64[a2 + bi.BigSlice.ptr] = t0
            a0 = 4
            mem64[a2 + bi.BigSlice.len] = a0
            addr_stack @a3, frame.sb
            mem64[a3 + bi.BigSlice.ptr] = t1
            a0 = 2
            mem64[a3 + bi.BigSlice.len] = a0
            a0 := p0
            a1 := p1
            invoke bi.divmod_mag
            p3 := r0
            p4 := r1

            // Check r < vec_torture_b
            a0 := p1
            a1 := p4
            addr @a2, vec_torture_b
            a3 = 2
            invoke bi.cmp_mag
            if r0 >=s 0 then
                a0 = 80
                invoke exit_code
            end

            // Check q * vec_torture_b + r == vec_torture_a
            addr @p2, buf_c
            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p0
            mem64[a1 + bi.BigSlice.len] = p3
            addr_stack @a2, frame.sb
            addr @t0, vec_torture_b
            mem64[a2 + bi.BigSlice.ptr] = t0
            t0 = 2
            mem64[a2 + bi.BigSlice.len] = t0
            a0 := p2
            invoke bi.mul_mag
            p3 := r0

            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p2
            mem64[a1 + bi.BigSlice.len] = p3
            addr_stack @a2, frame.sb
            mem64[a2 + bi.BigSlice.ptr] = p1
            mem64[a2 + bi.BigSlice.len] = p4
            a0 := p2
            invoke bi.add_mag

            a1 := r0
            a0 := p2
            addr @a2, vec_torture_a
            a3 = 4
            invoke bi.cmp_mag
            if r0 ~= 0 then
                a0 = 81
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 9: shl_bits, shr_bits (in-place roundtrip), and bit_length
            // ----------------------------------------------------------------
            addr @p0, vec_a
            addr @p1, buf_a
            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p0
            t0 = 4
            mem64[a1 + bi.BigSlice.len] = t0
            a0 := p1
            a2 = 131
            invoke bi.shl_bits
            p3 := r0

            // bit_length(vec_a << 131) == bit_length(vec_a) + 131
            a0 := p0
            a1 = 4
            invoke bi.bit_length
            p4 := r0            // top limb 0x1234... has 3 leading zeros -> 256 - 3 = 253
            if p4 ~= 253 then
                a0 = 90
                invoke exit_code
            end

            a0 := p1
            a1 := p3
            invoke bi.bit_length
            t0 := p4
            t0 += 131
            if r0 ~= t0 then
                a0 = 91
                invoke exit_code
            end

            // In-place shr_bits(buf_a, buf_a, 131) restores vec_a!
            addr_stack @a1, frame.sa
            mem64[a1 + bi.BigSlice.ptr] = p1
            mem64[a1 + bi.BigSlice.len] = p3
            a0 := p1
            a2 = 131
            invoke bi.shr_bits
            a1 := r0
            a0 := p1
            a2 := p0
            a3 = 4
            invoke bi.cmp_mag
            if r0 ~= 0 then
                a0 = 92
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 10: from_be_bytes & to_be_bytes (roundtrip + overflow checks)
            // ----------------------------------------------------------------
            addr @p0, buf_a
            addr @p1, be_input
            // Too small cap (4 limbs for 33 bytes) -> (0, false)
            a0 := p0
            a1 = 4
            a2 := p1
            a3 = BE_INPUT_LEN
            invoke bi.from_be_bytes
            if r1 ~= 0 then
                a0 = 100
                invoke exit_code
            end

            // Valid cap (8 limbs) -> (5, true)
            a0 := p0
            a1 = 8
            a2 := p1
            a3 = BE_INPUT_LEN
            invoke bi.from_be_bytes
            if r1 ~= 1 then
                a0 = 101
                invoke exit_code
            end
            if r0 ~= 5 then
                a0 = 102
                invoke exit_code
            end
            p3 := r0

            // to_be_bytes overflow check: 32 bytes is too small for 33-byte magnitude -> false
            addr @p2, buf_bytes
            a0 := p2
            a1 = 32
            a2 := p0
            a3 := p3
            invoke bi.to_be_bytes
            if r0 ~= 0 then
                a0 = 103
                invoke exit_code
            end

            // to_be_bytes exact width 35 bytes -> true, matches be_input byte-for-byte!
            a0 := p2
            a1 = BE_INPUT_LEN
            a2 := p0
            a3 := p3
            invoke bi.to_be_bytes
            if r0 ~= 1 then
                a0 = 104
                invoke exit_code
            end
            t0 = 0
            while t0 <u BE_INPUT_LEN do
                a0 = mem8[p1 + t0]
                a1 = mem8[p2 + t0]
                if a0 ~= a1 then
                    a0 = 105
                    invoke exit_code
                end
                t0 += 1
            end

            // ----------------------------------------------------------------
            // Test 11: parse_dec + fmt_hex roundtrip & negative tests
            // ----------------------------------------------------------------
            // 11a: "0000" -> len 0, ok 1 -> fmt_hex -> "0"
            addr @p0, buf_a
            addr @p1, buf_bytes
            a0 := p0
            a1 = 8
            addr @a2, str_dec_zero
            a3 = 4
            invoke bi.parse_dec
            if r1 ~= 1 then
                a0 = 110
                invoke exit_code
            end
            if r0 ~= 0 then
                a0 = 111
                invoke exit_code
            end
            a0 := p1
            a1 = 16
            a2 := p0
            a3 = 0
            invoke bi.fmt_hex
            if r1 ~= 1 then
                a0 = 112
                invoke exit_code
            end
            if r0 ~= 1 then
                a0 = 113
                invoke exit_code
            end
            t0 = mem8[p1]
            if t0 ~= 48 then
                a0 = 114
                invoke exit_code
            end

            // 11b: Invalid decimal "123a4" -> ok 0; empty "" -> ok 0
            a0 := p0
            a1 = 8
            addr @a2, str_dec_bad
            a3 = 5
            invoke bi.parse_dec
            if r1 ~= 0 then
                a0 = 115
                invoke exit_code
            end
            a0 := p0
            a1 = 8
            addr @a2, str_dec_zero
            a3 = 0
            invoke bi.parse_dec
            if r1 ~= 0 then
                a0 = 116
                invoke exit_code
            end

            // 11c: 2^256 - 1 (78 decimal digits) -> 4 limbs of 0xffffffffffffffff -> 64 'f's
            a0 := p0
            a1 = 8
            addr @a2, str_dec_max256
            a3 = STR_DEC_MAX256_LEN
            invoke bi.parse_dec
            if r1 ~= 1 then
                a0 = 117
                invoke exit_code
            end
            if r0 ~= 4 then
                a0 = 118
                invoke exit_code
            end
            a0 := p1
            a1 = 128
            a2 := p0
            a3 = 4
            invoke bi.fmt_hex
            if r1 ~= 1 then
                a0 = 119
                invoke exit_code
            end
            if r0 ~= 64 then
                a0 = 120
                invoke exit_code
            end
            t0 = 0
            while t0 <u 64 do
                a0 = mem8[p1 + t0]
                if a0 ~= 102 then       // 'f'
                    a0 = 121
                    invoke exit_code
                end
                t0 += 1
            end

            // 11d: 50-digit decimal -> exact 41-char hex string
            a0 := p0
            a1 = 8
            addr @a2, str_dec_50
            a3 = STR_DEC_50_LEN
            invoke bi.parse_dec
            if r1 ~= 1 then
                a0 = 122
                invoke exit_code
            end
            p3 := r0
            a0 := p1
            a1 = 128
            a2 := p0
            a3 := p3
            invoke bi.fmt_hex
            if r1 ~= 1 then
                a0 = 123
                invoke exit_code
            end
            if r0 ~= STR_HEX_50_LEN then
                a0 = 124
                invoke exit_code
            end
            addr @p2, str_hex_50_exp
            t0 = 0
            while t0 <u STR_HEX_50_LEN do
                a0 = mem8[p1 + t0]
                a1 = mem8[p2 + t0]
                if a0 ~= a1 then
                    a0 = 125
                    invoke exit_code
                end
                t0 += 1
            end

            // All tests passed!
            a0 = 0
            invoke exit_code
        end
    end

align 4096
text_end:
rw_start:
buf_a:     qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
buf_b:     qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
buf_c:     qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
buf_d:     qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
buf_prod:  qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
buf_q:     qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
buf_r:     qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
buf_bytes: qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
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
echo "PASS: sysv_x64 freestanding W^X ELF64 runtime tests passed (exit 0)!"

echo "ALL std/math/bigint.hydro TESTS PASSED!"
