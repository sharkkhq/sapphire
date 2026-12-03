#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_storage_prims.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only Zero-Byte Guarantee (aapcs64 + sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hash/crc32c.asm" as crc32c
import "std/compress/lz4.asm" as lz4
EOF

for target in aapcs64 sysv_x64; do
    ./kyogre build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Importing std/hash/crc32c.asm and std/compress/lz4.asm emits 0 bytes on aapcs64 and sysv_x64!"

echo "=== 2. Dual-Arch Contract & Advise Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_prims.asm" <<'EOF'
import "std/hash/crc32c.asm" as crc32c
import "std/compress/lz4.asm" as lz4

if_arch x86
    bits 64
end
org 0x400000

emit crc32c.rodata
emit crc32c.text
emit lz4.text
EOF

check_out=$(./kyogre check --target sysv_x64,aapcs64 --contracts "$TMP/check_prims.asm")
printf '%s\n' "$check_out"

for target in sysv_x64 aapcs64; do
    summary=$(printf '%s\n' "$check_out" | awk -v t="# target: $target" '
        $0 == t { in_t = 1; next }
        /^# target: / { in_t = 0 }
        in_t && /^# check summary:/ { print }
    ')
    if [ -z "$summary" ]; then
        echo "FAIL: missing check summary for $target"
        exit 1
    fi
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected check summary for $target: $summary"
        exit 1
    fi
done
echo "PASS: All contracts PROVEN with 0 violated, 0 unproven, 0 findings on both sysv_x64 and aapcs64!"

echo "=== 3. Freestanding W^X ELF64 Runtime Verification (aapcs64 native + sysv_x64 qemu) ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/hash/crc32c.asm" as crc32c
import "std/compress/lz4.asm" as lz4

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit crc32c.rodata
emit crc32c.text
emit lz4.text
emit linux.text

align 16
s_digits:      byte "123456789"
s_unaligned:   byte "XYZ123456789"
s_short:       byte "Hello!"
s_phrase:      byte "The quick brown fox jumps over the lazy dog. Kyogre LZ4 block codec test! "
PHRASE_LEN     = 74

// Corrupt LZ4 inputs:
// 1. Truncated literal: token 0x50 (5 literals), only 2 bytes follow
c_trunc_lit:   byte 0x50, 'A', 'B'
// 2. Truncated literal extension: token 0xf0, no extension byte
c_trunc_lext:  byte 0xf0
// 3. Zero offset: token 0x40, 4 literals "ABCD", offset 0x0000
c_zero_off:    byte 0x40, 'A', 'B', 'C', 'D', 0x00, 0x00
// 4. Out-of-bounds offset: token 0x40, 4 literals "ABCD", offset 5 (> 4 written)
c_oob_off:     byte 0x40, 'A', 'B', 'C', 'D', 0x05, 0x00
// 5. Truncated match length extension: token 0x4f, 4 literals "ABCD", offset 1, missing ext byte
c_trunc_mext:  byte 0x4f, 'A', 'B', 'C', 'D', 0x01, 0x00
// 6. Simple 4-literal block for dst overflow check
c_four_lits:   byte 0x40, 'W', 'X', 'Y', 'Z'

align 16
// Helper: byte_eq(a: *const u8, b: *const u8, len: usize) -> u64 (1 if equal, 0 if not)
byte_eq:
    do
        let p0 @ abi.arg0, p1 @ abi.arg1, n @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        while n ~= 0 do
            t0 = mem8[p0]
            t1 = mem8[p1]
            if t0 ~= t1 then
                r0 = 0
                ret
            end
            p0 += 1
            p1 += 1
            n -= 1
        end
        r0 = 1
        ret
    end

align 16
fail_code:
    do
        tail_invoke linux.exit
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let p_buf @ abi.s0, p_str @ abi.s1, comp_len @ abi.s2, idx @ abi.s3, aux @ abi.s4, exp_crc @ abi.s5

        frame save abi.lr, align 16
            // Construct expected CRC32C("123456789") = 0xE3069283 in exp_crc
            exp_crc = 0xe306
            exp_crc:32 <<= 16
            t0 = 0x9283
            exp_crc:32 |= t0:32

            // ---- Test 1: crc32c_hash("123456789", 9) == 0xE3069283 ----
            addr.near @a0, s_digits
            a1 = 9
            invoke crc32c.crc32c_hash
            if r0:32 ~= exp_crc:32 then
                a0 = 1
                invoke fail_code
            end

            // ---- Test 2: crc32c_hash("", 0) == 0 ----
            addr.near @a0, s_digits
            a1 = 0
            invoke crc32c.crc32c_hash
            if r0 ~= 0 then
                a0 = 2
                invoke fail_code
            end

            // ---- Test 3: crc32c_update(0xE3069283, "", 0) == 0xE3069283 ----
            a0 = exp_crc
            addr.near @a1, s_digits
            a2 = 0
            invoke crc32c.crc32c_update
            if r0:32 ~= exp_crc:32 then
                a0 = 3
                invoke fail_code
            end

            // ---- Test 4: Split-chunk streaming ("1234" then "56789") == 0xE3069283 ----
            a0 = 0
            addr.near @a1, s_digits
            a2 = 4
            invoke crc32c.crc32c_update
            a0 = r0
            addr.near @a1, s_digits
            a1 += 4
            a2 = 5
            invoke crc32c.crc32c_update
            if r0:32 ~= exp_crc:32 then
                a0 = 4
                invoke fail_code
            end

            // ---- Test 5: Unaligned pointer spans (+1, +2, +3) ----
            // s_unaligned = "XYZ123456789", so +3 is "123456789" (align % 4 == 3)
            addr.near @a0, s_unaligned
            a0 += 3
            a1 = 9
            invoke crc32c.crc32c_hash
            if r0:32 ~= exp_crc:32 then
                a0 = 5
                invoke fail_code
            end
            // Copy "123456789" to buf_orig+1 and buf_orig+2 and hash both
            addr.near @p_buf, buf_orig
            p_buf += 1
            addr.near @p_str, s_digits
            t1 = 0
            while t1 <u 9 do
                t0 = mem8[p_str + t1]
                mem8[p_buf + t1] = t0:32
                t1 += 1
            end
            a0 = p_buf
            a1 = 9
            invoke crc32c.crc32c_hash
            if r0:32 ~= exp_crc:32 then
                a0 = 6
                invoke fail_code
            end
            addr.near @p_buf, buf_orig
            p_buf += 2
            t1 = 0
            while t1 <u 9 do
                t0 = mem8[p_str + t1]
                mem8[p_buf + t1] = t0:32
                t1 += 1
            end
            a0 = p_buf
            a1 = 9
            invoke crc32c.crc32c_hash
            if r0:32 ~= exp_crc:32 then
                a0 = 7
                invoke fail_code
            end

            // ---- Test 6: lz4_compress_bound formula ----
            a0 = 0
            invoke lz4.lz4_compress_bound
            if r0 ~= 16 then
                a0 = 8
                invoke fail_code
            end
            a0 = 4096
            invoke lz4.lz4_compress_bound
            // 4096 + (4096 >> 8) + 16 = 4096 + 16 + 16 = 4128
            t0 = 4128
            if r0 ~= t0 then
                a0 = 9
                invoke fail_code
            end

            // ---- Test 7: LZ4 empty (0B) round-trip ----
            addr.near @a0, buf_orig
            a1 = 0
            addr.near @a2, buf_comp
            a3 = 64
            addr.near @a4, lz4_scratch
            invoke lz4.lz4_compress
            if r1 ~= 1 then
                a0 = 10
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 11
                invoke fail_code
            end
            addr.near @a0, buf_comp
            a1 = 0
            addr.near @a2, buf_decomp
            a3 = 64
            invoke lz4.lz4_decompress
            if r1 ~= 1 then
                a0 = 12
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 13
                invoke fail_code
            end

            // ---- Test 8: LZ4 null scratch rejection ----
            addr.near @a0, s_short
            a1 = 6
            addr.near @a2, buf_comp
            a3 = 64
            a4 = 0
            invoke lz4.lz4_compress
            if r1 ~= 0 then
                a0 = 14
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 15
                invoke fail_code
            end

            // ---- Test 9: LZ4 short (<12B) round-trip ----
            addr.near @a0, s_short
            a1 = 6
            addr.near @a2, buf_comp
            a3 = 64
            addr.near @a4, lz4_scratch
            invoke lz4.lz4_compress
            if r1 ~= 1 then
                a0 = 16
                invoke fail_code
            end
            comp_len = r0
            addr.near @a0, buf_comp
            a1 = comp_len
            addr.near @a2, buf_decomp
            a3 = 64
            invoke lz4.lz4_decompress
            if r1 ~= 1 then
                a0 = 17
                invoke fail_code
            end
            if r0 ~= 6 then
                a0 = 18
                invoke fail_code
            end
            addr.near @a0, s_short
            addr.near @a1, buf_decomp
            a2 = 6
            invoke byte_eq
            if r0 ~= 1 then
                a0 = 19
                invoke fail_code
            end

            // ---- Test 10: LZ4 highly repetitive RLE ('A' * 2048) ----
            addr.near @p_buf, buf_orig
            t1 = 0
            t0 = 'A'
            while t1 <u 2048 do
                mem8[p_buf + t1] = t0:32
                t1 += 1
            end
            a0 = p_buf
            a1 = 2048
            addr.near @a2, buf_comp
            a3 = 4096
            addr.near @a4, lz4_scratch
            invoke lz4.lz4_compress
            if r1 ~= 1 then
                a0 = 20
                invoke fail_code
            end
            comp_len = r0
            // Verify real compression: out_len < 64B
            if comp_len >=u 64 then
                a0 = 21
                invoke fail_code
            end
            // Decompress back
            addr.near @a0, buf_comp
            a1 = comp_len
            addr.near @a2, buf_decomp
            a3 = 2048
            invoke lz4.lz4_decompress
            if r1 ~= 1 then
                a0 = 22
                invoke fail_code
            end
            if r0 ~= 2048 then
                a0 = 23
                invoke fail_code
            end
            addr.near @a0, buf_orig
            addr.near @a1, buf_decomp
            a2 = 2048
            invoke byte_eq
            if r0 ~= 1 then
                a0 = 24
                invoke fail_code
            end

            // ---- Test 11: Exact dst_cap & too-small dst_cap on RLE ----
            addr.near @a0, buf_orig
            a1 = 2048
            addr.near @a2, buf_comp
            a3 = comp_len
            addr.near @a4, lz4_scratch
            invoke lz4.lz4_compress
            if r1 ~= 1 then
                a0 = 25
                invoke fail_code
            end
            if r0 ~= comp_len then
                a0 = 26
                invoke fail_code
            end
            addr.near @a0, buf_orig
            a1 = 2048
            addr.near @a2, buf_comp
            a3 = comp_len
            a3 -= 1
            addr.near @a4, lz4_scratch
            invoke lz4.lz4_compress
            if r1 ~= 0 then
                a0 = 27
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 28
                invoke fail_code
            end

            // Re-compress RLE into buf_comp for destination overflow decompress check
            addr.near @a0, buf_orig
            a1 = 2048
            addr.near @a2, buf_comp
            a3 = 4096
            addr.near @a4, lz4_scratch
            invoke lz4.lz4_compress
            comp_len = r0
            // Decompress into dst_cap = 2047 (1 byte too small) -> must fail (0, 0)
            addr.near @a0, buf_comp
            a1 = comp_len
            addr.near @a2, buf_decomp
            a3 = 2047
            invoke lz4.lz4_decompress
            if r1 ~= 0 then
                a0 = 29
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 30
                invoke fail_code
            end

            // ---- Test 12: Mixed prose/pattern (4 KiB) round-trip ----
            addr.near @p_buf, buf_orig
            addr.near @p_str, s_phrase
            idx = 0
            aux = 0
            a3 = 4096
            while idx <u a3 do
                t0 = mem8[p_str + aux]
                t1 = idx
                t1 &= 63
                if t1 == 0 then
                    t1 = idx
                    t1 >>= 6
                    t0 ~= t1
                end
                mem8[p_buf + idx] = t0:32
                idx += 1
                aux += 1
                if aux == PHRASE_LEN then
                    aux = 0
                end
            end
            // Hash original 4 KiB
            a0 = p_buf
            a1 = 4096
            invoke crc32c.crc32c_hash
            aux = r0                            // orig_crc
            // Compress 4 KiB
            a0 = p_buf
            a1 = 4096
            addr.near @a2, buf_comp
            a3 = 8192
            addr.near @a4, lz4_scratch
            invoke lz4.lz4_compress
            if r1 ~= 1 then
                a0 = 31
                invoke fail_code
            end
            comp_len = r0
            t0 = 4096
            if comp_len >=u t0 then
                a0 = 32
                invoke fail_code
            end
            // Decompress 4 KiB
            addr.near @a0, buf_comp
            a1 = comp_len
            addr.near @a2, buf_decomp
            a3 = 4096
            invoke lz4.lz4_decompress
            if r1 ~= 1 then
                a0 = 33
                invoke fail_code
            end
            t0 = 4096
            if r0 ~= t0 then
                a0 = 34
                invoke fail_code
            end
            // Verify CRC32C and byte-by-byte equality
            addr.near @a0, buf_decomp
            a1 = 4096
            invoke crc32c.crc32c_hash
            if r0:32 ~= aux:32 then
                a0 = 35
                invoke fail_code
            end
            addr.near @a0, buf_orig
            addr.near @a1, buf_decomp
            a2 = 4096
            invoke byte_eq
            if r0 ~= 1 then
                a0 = 36
                invoke fail_code
            end

            // ---- Test 13: Incompressible pseudo-random data (1024B) ----
            addr.near @p_buf, buf_orig
            idx = 0x1234
            idx:32 <<= 16
            t0 = 0x5678
            idx:32 |= t0:32
            aux = 0
            while aux <u 1024 do
                t0:32 = idx:32
                t0:32 <<= 13
                idx:32 ~= t0:32
                t0:32 = idx:32
                t0:32 >>= 17
                idx:32 ~= t0:32
                t0:32 = idx:32
                t0:32 <<= 5
                idx:32 ~= t0:32
                mem8[p_buf + aux] = idx:32
                aux += 1
            end
            a0 = 1024
            invoke lz4.lz4_compress_bound
            idx = r0                            // bound
            addr.near @a0, buf_orig
            a1 = 1024
            addr.near @a2, buf_comp
            a3 = idx
            addr.near @a4, lz4_scratch
            invoke lz4.lz4_compress
            if r1 ~= 1 then
                a0 = 37
                invoke fail_code
            end
            comp_len = r0
            addr.near @a0, buf_comp
            a1 = comp_len
            addr.near @a2, buf_decomp
            a3 = 1024
            invoke lz4.lz4_decompress
            if r1 ~= 1 then
                a0 = 38
                invoke fail_code
            end
            if r0 ~= 1024 then
                a0 = 39
                invoke fail_code
            end
            addr.near @a0, buf_orig
            addr.near @a1, buf_decomp
            a2 = 1024
            invoke byte_eq
            if r0 ~= 1 then
                a0 = 40
                invoke fail_code
            end

            // ---- Test 14: Corrupt LZ4 decompression inputs ----
            // 14a: Truncated literal bytes
            addr.near @a0, c_trunc_lit
            a1 = 3
            addr.near @a2, buf_decomp
            a3 = 64
            invoke lz4.lz4_decompress
            if r1 ~= 0 then
                a0 = 41
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 42
                invoke fail_code
            end

            // 14b: Truncated literal length extension
            addr.near @a0, c_trunc_lext
            a1 = 1
            addr.near @a2, buf_decomp
            a3 = 64
            invoke lz4.lz4_decompress
            if r1 ~= 0 then
                a0 = 43
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 44
                invoke fail_code
            end

            // 14c: Zero offset
            addr.near @a0, c_zero_off
            a1 = 7
            addr.near @a2, buf_decomp
            a3 = 64
            invoke lz4.lz4_decompress
            if r1 ~= 0 then
                a0 = 45
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 46
                invoke fail_code
            end

            // 14d: Out-of-bounds offset
            addr.near @a0, c_oob_off
            a1 = 7
            addr.near @a2, buf_decomp
            a3 = 64
            invoke lz4.lz4_decompress
            if r1 ~= 0 then
                a0 = 47
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 48
                invoke fail_code
            end

            // 14e: Truncated match length extension
            addr.near @a0, c_trunc_mext
            a1 = 7
            addr.near @a2, buf_decomp
            a3 = 64
            invoke lz4.lz4_decompress
            if r1 ~= 0 then
                a0 = 49
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 50
                invoke fail_code
            end

            // 14f: Literal destination overflow (4 literals into dst_cap = 3)
            addr.near @a0, c_four_lits
            a1 = 5
            addr.near @a2, buf_decomp
            a3 = 3
            invoke lz4.lz4_decompress
            if r1 ~= 0 then
                a0 = 51
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 52
                invoke fail_code
            end

            // All checks passed -> exit(0)
            a0 = 0
            invoke linux.exit
        end
        ret
    end

align 0x1000
text_end:

rw_start:
    qword 0
file_end:
region bss, nobits, align=16
lz4_scratch: reserve u8[lz4.LZ4_SCRATCH_BYTES]
buf_orig:    reserve u8[8192]
buf_comp:    reserve u8[8192]
buf_decomp:  reserve u8[8192]
end
emit bss
mem_end:
EOF

./kyogre build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_aapcs64"
chmod +x "$TMP/test_aapcs64"
run_a64 "$TMP/test_aapcs64"
echo "PASS: aapcs64 freestanding W^X ELF64 runtime tests (CRC32C + LZ4 round-trips + corrupt inputs)!"

./kyogre build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_sysv_x64"
chmod +x "$TMP/test_sysv_x64"
if [ "$HOST_ARCH" = "x86_64" ]; then
    "$TMP/test_sysv_x64"
elif [ -x /usr/local/bin/qemu-x86_64 ]; then
    /usr/local/bin/qemu-x86_64 "$TMP/test_sysv_x64"
else
    qemu-x86_64 "$TMP/test_sysv_x64"
fi
echo "PASS: sysv_x64 freestanding W^X ELF64 runtime tests (CRC32C + LZ4 round-trips + corrupt inputs)!"

echo "ALL STORAGE PRIMITIVE TESTS PASSED!"
