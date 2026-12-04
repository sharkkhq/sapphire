#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_deflate_gemm.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only Zero-Byte & Layer 1 Freestanding Checks (aapcs64 + sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/deflate.asm" as deflate
import "std/simd/gemm.asm" as gemm
EOF

for target in aapcs64 sysv_x64; do
    ./kyogre build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

# Verify Layer 1 freestanding: zero OS imports and zero svc/syscall instructions
for f in std/compress/deflate.asm std/simd/gemm.asm; do
    if grep -qE '^\s*import\b' "$f"; then
        echo "FAIL: $f has an import statement (must be Layer 1 freestanding)"
        exit 1
    fi
    if grep -qE '(^|[^a-zA-Z0-9_])(svc|syscall)([^a-zA-Z0-9_]|$)' "$f"; then
        echo "FAIL: $f contains svc/syscall (must be Layer 1 freestanding)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64, and both modules are 100% Layer 1 freestanding!"

echo "=== 2. Dual-Arch Contract & Advise Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_all.asm" <<'EOF'
import "std/compress/deflate.asm" as deflate
import "std/simd/gemm.asm" as gemm

if_arch x86
    bits 64
end
org 0x400000

emit deflate.rodata
emit deflate.text
emit gemm.text
EOF

check_out=$(./kyogre check --target sysv_x64,aapcs64 --contracts "$TMP/check_all.asm")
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

echo "=== 3. Generating Python Reference Vectors (DEFLATE/zlib + GEMM/GEMV/Q8-GEMV) ==="
python3 - "$TMP" <<'PYEOF'
import os, sys, zlib, struct, random

tmp = sys.argv[1]

# ---- DEFLATE / zlib test vectors ----
prose_para = (
    b"The quick brown fox jumps over the lazy dog. "
    b"Kyogre is a self-hosted dual-architecture portable assembler supporting AArch64 and x86-64. "
    b"RFC 1951 DEFLATE combines LZ77 sliding-window back-references with canonical Huffman coding, "
    b"while RFC 1950 zlib wraps the stream with a 2-byte header and a big-endian Adler-32 checksum.\n"
)
prose = (prose_para * 13 + b"Unique tail 0123456789!@#$%^&*()")[:4096]

rle = (
    b"A" * 400 +
    b"AB" * 200 +
    b"XYZ" * 150 +
    b"1234567" * 100 +
    b"Z" * 100
)

rng = random.Random(20261203)
rand_bytes = bytes(rng.getrandbits(8) for _ in range(1024))

empty = b""

# Write raw payloads
def_lens = []
def write_vec(fname, data):
    with open(os.path.join(tmp, f"{fname}.bin"), "wb") as f:
        f.write(data)
    def_lens.append(f"LEN_{fname} = {len(data)}")

for name, data in [("prose", prose), ("rle", rle), ("rand", rand_bytes), ("empty", empty)]:
    write_vec(f"raw_{name}", data)
    for lvl in (0, 1, 9):
        write_vec(f"z{lvl}_{name}", zlib.compress(data, level=lvl))

# Raw DEFLATE (wbits=-15) level 9 for prose
co = zlib.compressobj(level=9, wbits=-15)
raw_def_prose = co.compress(prose) + co.flush()
write_vec("def9_prose", raw_def_prose)

# Corrupt vectors:
# 1. Corrupt zlib checksum (flip last byte of z9_prose)
bad_cksum = bytearray(zlib.compress(prose, level=9))
bad_cksum[-1] ^= 0x01
write_vec("bad_cksum", bad_cksum)

# 2. Corrupt zlib header (CMF=0x78, FLG=0x00 -> % 31 != 0)
bad_hdr = bytearray(zlib.compress(prose, level=1))
bad_hdr[1] ^= 0x01
write_vec("bad_hdr", bad_hdr)

# 3. Preset dictionary flag FDICT=1 (0x78, 0xBB -> (0x78*256+0xBB)%31==0 and bit5 set)
fdict_hdr = bytes([0x78, 0xBB, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01])
write_vec("bad_fdict", fdict_hdr)

# 4. Invalid BTYPE=3 (BFINAL=1, BTYPE=11 -> 0b111 = 0x07)
write_vec("bad_btype3", bytes([0x07, 0x00]))

# 5. Invalid BTYPE=0 (LEN=4, NLEN=0x0000 != ~4)
write_vec("bad_nlen", bytes([0x01, 0x04, 0x00, 0x00, 0x00, 0x41, 0x42, 0x43, 0x44]))

# 6. Out-of-bounds LZ77 distance in fixed-Huffman block:
#    BFINAL=1, BTYPE=1 (0b011), sym 257 (mlen=3: 7 bits 0000001 -> rev 1000000), dist sym 0 (dist=1, 0 written!)
bits = [1, 1, 0] + [0, 0, 0, 0, 0, 0, 1] + [0, 0, 0, 0, 0] + [0, 0, 0, 0, 0, 0, 0]
oob_bytes = bytearray()
for i in range(0, len(bits), 8):
    b = 0
    for j, bit in enumerate(bits[i:i+8]):
        b |= (bit << j)
    oob_bytes.append(b)
write_vec("bad_oob_dist", oob_bytes)

# 7. Truncated stream (prefix of def9_prose)
write_vec("bad_trunc", raw_def_prose[:20])

with open(os.path.join(tmp, "deflate_lens.inc"), "w") as f:
    f.write("\n".join(def_lens) + "\n")

# ---- GEMM / GEMV / Q8-GEMV test vectors ----
shapes = [(1, 1, 1), (5, 7, 9), (16, 16, 16), (13, 19, 17)]
gemm_in = bytearray()
gemm_meta = []

def rand_f32_list(n):
    return [struct.unpack("<f", struct.pack("<f", rng.uniform(-3.0, 3.0)))[0] for _ in range(n)]

def rand_i8_list(n):
    return [rng.randint(-128, 127) for _ in range(n)]

asm_consts = []
off = 0
for idx, (m, n, k) in enumerate(shapes):
    A = rand_f32_list(m * k)
    B = rand_f32_list(k * n)
    C0 = rand_f32_list(m * n)
    X = rand_f32_list(k)
    A_i8 = rand_i8_list(m * k)
    scales = [struct.unpack("<f", struct.pack("<f", rng.uniform(-0.05, 0.05)))[0] for _ in range(m)]

    # Pack each array 16-byte aligned in gemm_in
    def append_f32(arr):
        global off
        while off % 16 != 0:
            gemm_in.append(0)
            off += 1
        start = off
        for v in arr:
            gemm_in.extend(struct.pack("<f", v))
            off += 4
        return start

    def append_i8(arr):
        global off
        while off % 16 != 0:
            gemm_in.append(0)
            off += 1
        start = off
        for v in arr:
            gemm_in.extend(struct.pack("<b", v))
            off += 1
        return start

    off_A = append_f32(A)
    off_B = append_f32(B)
    off_C0 = append_f32(C0)
    off_X = append_f32(X)
    off_Ai8 = append_i8(A_i8)
    off_sc = append_f32(scales)

    asm_consts.append(f"SH{idx}_M = {m}\nSH{idx}_N = {n}\nSH{idx}_K = {k}")
    asm_consts.append(f"SH{idx}_A = {off_A}\nSH{idx}_B = {off_B}\nSH{idx}_C0 = {off_C0}\nSH{idx}_X = {off_X}\nSH{idx}_AI8 = {off_Ai8}\nSH{idx}_SC = {off_sc}")

    # Exact FP32 reference (using Python float64 -> cast to f32; max error < 1e-4 easily holds)
    C_nn = [0.0] * (m * n)
    for i in range(m):
        for p in range(k):
            aip = A[i * k + p]
            for j in range(n):
                C_nn[i * n + j] += aip * B[p * n + j]
    C_acc = [C0[t] + C_nn[t] for t in range(m * n)]
    Y_mv = [sum(A[i * k + j] * X[j] for j in range(k)) for i in range(m)]
    Y_q8 = [scales[i] * sum(float(A_i8[i * k + j]) * X[j] for j in range(k)) for i in range(m)]

    gemm_meta.append((m, n, k, C_nn, C_acc, Y_mv, Y_q8))

with open(os.path.join(tmp, "gemm_in.bin"), "wb") as f:
    f.write(gemm_in)

with open(os.path.join(tmp, "gemm_consts.inc"), "w") as f:
    f.write("\n".join(asm_consts) + "\n")

# Save reference outputs as raw float64 binary for verification
ref_out = bytearray()
for m, n, k, C_nn, C_acc, Y_mv, Y_q8 in gemm_meta:
    for arr in (C_nn, C_acc, Y_mv, Y_q8):
        for v in arr:
            ref_out.extend(struct.pack("<d", v))
with open(os.path.join(tmp, "gemm_ref.bin"), "wb") as f:
    f.write(ref_out)

print("Generated all reference vectors cleanly.")
PYEOF

echo "=== 4. Building & Running DEFLATE/zlib Runtime Test (aapcs64 native + sysv_x64 qemu) ==="
cat > "$TMP/deflate_rt.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/compress/deflate.asm" as deflate

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit deflate.rodata
emit deflate.text
emit linux.text

$(cat "$TMP/deflate_lens.inc")

align 16
s_digits: byte "123456789"
s_wiki:   byte "Wikipedia"

// Embedded test vectors
raw_prose: incbin "$TMP/raw_prose.bin"
raw_rle: incbin "$TMP/raw_rle.bin"
raw_rand: incbin "$TMP/raw_rand.bin"
raw_empty: incbin "$TMP/raw_empty.bin"

z0_prose: incbin "$TMP/z0_prose.bin"
z1_prose: incbin "$TMP/z1_prose.bin"
z9_prose: incbin "$TMP/z9_prose.bin"

z0_rle: incbin "$TMP/z0_rle.bin"
z1_rle: incbin "$TMP/z1_rle.bin"
z9_rle: incbin "$TMP/z9_rle.bin"

z0_rand: incbin "$TMP/z0_rand.bin"
z1_rand: incbin "$TMP/z1_rand.bin"
z9_rand: incbin "$TMP/z9_rand.bin"

z0_empty: incbin "$TMP/z0_empty.bin"
z9_empty: incbin "$TMP/z9_empty.bin"

def9_prose: incbin "$TMP/def9_prose.bin"

bad_cksum: incbin "$TMP/bad_cksum.bin"
bad_hdr: incbin "$TMP/bad_hdr.bin"
bad_fdict: incbin "$TMP/bad_fdict.bin"
bad_btype3: incbin "$TMP/bad_btype3.bin"
bad_nlen: incbin "$TMP/bad_nlen.bin"
bad_oob_dist: incbin "$TMP/bad_oob_dist.bin"
bad_trunc: incbin "$TMP/bad_trunc.bin"

align 16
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

// Helper: dump_chunk(buf: *const u8, len: usize) -> writes 4-byte LE len + bytes to stdout
align 16
dump_chunk:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let s_buf @ abi.s0, s_len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(hdr: u64), align 16
            s_buf = a0
            s_len = a1
            mem32[stack + frame.hdr] = s_len:32
            a0 = 1
            addr_stack @a1, frame.hdr
            a2 = 4
            invoke linux.write_all
            a0 = 1
            a1 = s_buf
            a2 = s_len
            invoke linux.write_all
        end
        ret
    end

// Helper: check_zlib_dec(src, slen, exp_ptr, exp_len, err_code)
align 16
check_zlib_dec:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_exp @ abi.s0, s_elen @ abi.s1, s_err @ abi.s2, s_out @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_exp = a2
            s_elen = a3
            s_err = a4
            addr.near @s_out, out_buf
            a2 = s_out
            a3 = 8192
            addr.near @a4, scratch_buf
            invoke deflate.zlib_decompress
            if r1 ~= 1 then
                a0 = s_err
                invoke fail_code
            end
            if r0 ~= s_elen then
                a0 = s_err
                invoke fail_code
            end
            a0 = s_out
            a1 = s_exp
            a2 = s_elen
            invoke byte_eq
            if r0 ~= 1 then
                a0 = s_err
                invoke fail_code
            end
        end
        ret
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
        let s_exp @ abi.s0, s_out @ abi.s1, s_scr @ abi.s2

        frame save abi.lr, align 16
            addr.near @s_out, out_buf
            addr.near @s_scr, scratch_buf

            // 1. CRC32 IEEE ("123456789") == 0xCBF43926
            s_exp = 0xcbf4
            s_exp:32 <<= 16
            t0 = 0x3926
            s_exp:32 |= t0:32
            a0 = 0
            addr.near @a1, s_digits
            a2 = 9
            invoke deflate.crc32_ieee_update
            if r0:32 ~= s_exp:32 then
                a0 = 1
                invoke fail_code
            end
            // Incremental CRC32 ("1234" + "56789")
            a0 = 0
            addr.near @a1, s_digits
            a2 = 4
            invoke deflate.crc32_ieee_update
            a0:32 = r0:32
            addr.near @a1, s_digits
            a1 += 4
            a2 = 5
            invoke deflate.crc32_ieee_update
            if r0:32 ~= s_exp:32 then
                a0 = 2
                invoke fail_code
            end

            // 2. Adler-32 ("Wikipedia") == 0x11E60398
            s_exp = 0x11e6
            s_exp:32 <<= 16
            t0 = 0x0398
            s_exp:32 |= t0:32
            a0 = 1
            addr.near @a1, s_wiki
            a2 = 9
            invoke deflate.adler32_update
            if r0:32 ~= s_exp:32 then
                a0 = 3
                invoke fail_code
            end
            // Incremental Adler-32 ("Wiki" + "pedia")
            a0 = 1
            addr.near @a1, s_wiki
            a2 = 4
            invoke deflate.adler32_update
            a0:32 = r0:32
            addr.near @a1, s_wiki
            a1 += 4
            a2 = 5
            invoke deflate.adler32_update
            if r0:32 ~= s_exp:32 then
                a0 = 4
                invoke fail_code
            end

            // 3. Decompress Python zlib (level 0, 1, 9) for prose, rle, rand, empty
            addr.near @a0, z0_prose
            a1 = LEN_z0_prose
            addr.near @a2, raw_prose
            a3 = LEN_raw_prose
            a4 = 10
            invoke check_zlib_dec

            addr.near @a0, z1_prose
            a1 = LEN_z1_prose
            addr.near @a2, raw_prose
            a3 = LEN_raw_prose
            a4 = 11
            invoke check_zlib_dec

            addr.near @a0, z9_prose
            a1 = LEN_z9_prose
            addr.near @a2, raw_prose
            a3 = LEN_raw_prose
            a4 = 12
            invoke check_zlib_dec

            addr.near @a0, z0_rle
            a1 = LEN_z0_rle
            addr.near @a2, raw_rle
            a3 = LEN_raw_rle
            a4 = 13
            invoke check_zlib_dec

            addr.near @a0, z1_rle
            a1 = LEN_z1_rle
            addr.near @a2, raw_rle
            a3 = LEN_raw_rle
            a4 = 14
            invoke check_zlib_dec

            addr.near @a0, z9_rle
            a1 = LEN_z9_rle
            addr.near @a2, raw_rle
            a3 = LEN_raw_rle
            a4 = 15
            invoke check_zlib_dec

            addr.near @a0, z0_rand
            a1 = LEN_z0_rand
            addr.near @a2, raw_rand
            a3 = LEN_raw_rand
            a4 = 16
            invoke check_zlib_dec

            addr.near @a0, z1_rand
            a1 = LEN_z1_rand
            addr.near @a2, raw_rand
            a3 = LEN_raw_rand
            a4 = 17
            invoke check_zlib_dec

            addr.near @a0, z9_rand
            a1 = LEN_z9_rand
            addr.near @a2, raw_rand
            a3 = LEN_raw_rand
            a4 = 18
            invoke check_zlib_dec

            addr.near @a0, z0_empty
            a1 = LEN_z0_empty
            addr.near @a2, raw_empty
            a3 = 0
            a4 = 19
            invoke check_zlib_dec

            addr.near @a0, z9_empty
            a1 = LEN_z9_empty
            addr.near @a2, raw_empty
            a3 = 0
            a4 = 20
            invoke check_zlib_dec

            // 4. Raw DEFLATE decompress (level 9 prose)
            addr.near @a0, def9_prose
            a1 = LEN_def9_prose
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.deflate_decompress
            if r1 ~= 1 then
                a0 = 21
                invoke fail_code
            end
            t0 = LEN_raw_prose
            if r0 ~= t0 then
                a0 = 22
                invoke fail_code
            end
            a0 = s_out
            addr.near @a1, raw_prose
            a2 = LEN_raw_prose
            invoke byte_eq
            if r0 ~= 1 then
                a0 = 23
                invoke fail_code
            end

            // 5. Reject corrupt streams -> must return (0, 0)
            addr.near @a0, bad_cksum
            a1 = LEN_bad_cksum
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.zlib_decompress
            if r0 ~= 0 then
                a0 = 30
                invoke fail_code
            end
            if r1 ~= 0 then
                a0 = 31
                invoke fail_code
            end

            addr.near @a0, bad_hdr
            a1 = LEN_bad_hdr
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.zlib_decompress
            if r0 ~= 0 then
                a0 = 32
                invoke fail_code
            end
            if r1 ~= 0 then
                a0 = 33
                invoke fail_code
            end

            addr.near @a0, bad_fdict
            a1 = LEN_bad_fdict
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.zlib_decompress
            if r0 ~= 0 then
                a0 = 34
                invoke fail_code
            end
            if r1 ~= 0 then
                a0 = 35
                invoke fail_code
            end

            addr.near @a0, bad_btype3
            a1 = LEN_bad_btype3
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.deflate_decompress
            if r0 ~= 0 then
                a0 = 36
                invoke fail_code
            end
            if r1 ~= 0 then
                a0 = 37
                invoke fail_code
            end

            addr.near @a0, bad_nlen
            a1 = LEN_bad_nlen
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.deflate_decompress
            if r0 ~= 0 then
                a0 = 38
                invoke fail_code
            end
            if r1 ~= 0 then
                a0 = 39
                invoke fail_code
            end

            addr.near @a0, bad_oob_dist
            a1 = LEN_bad_oob_dist
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.deflate_decompress
            if r0 ~= 0 then
                a0 = 40
                invoke fail_code
            end
            if r1 ~= 0 then
                a0 = 41
                invoke fail_code
            end

            addr.near @a0, bad_trunc
            a1 = LEN_bad_trunc
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.deflate_decompress
            if r0 ~= 0 then
                a0 = 42
                invoke fail_code
            end
            if r1 ~= 0 then
                a0 = 43
                invoke fail_code
            end

            // 6. Compress in Kyogre (zlib_compress + deflate_compress) and dump to stdout for Python verification!
            // Chunk 0: zlib_compress(prose)
            addr.near @a0, raw_prose
            a1 = LEN_raw_prose
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.zlib_compress
            if r1 ~= 1 then
                a0 = 50
                invoke fail_code
            end
            a1 = r0
            a0 = s_out
            invoke dump_chunk

            // Chunk 1: zlib_compress(rle)
            addr.near @a0, raw_rle
            a1 = LEN_raw_rle
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.zlib_compress
            if r1 ~= 1 then
                a0 = 51
                invoke fail_code
            end
            a1 = r0
            a0 = s_out
            invoke dump_chunk

            // Chunk 2: zlib_compress(rand)
            addr.near @a0, raw_rand
            a1 = LEN_raw_rand
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.zlib_compress
            if r1 ~= 1 then
                a0 = 52
                invoke fail_code
            end
            a1 = r0
            a0 = s_out
            invoke dump_chunk

            // Chunk 3: zlib_compress(empty)
            addr.near @a0, raw_empty
            a1 = 0
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.zlib_compress
            if r1 ~= 1 then
                a0 = 53
                invoke fail_code
            end
            a1 = r0
            a0 = s_out
            invoke dump_chunk

            // Chunk 4: deflate_compress(prose)
            addr.near @a0, raw_prose
            a1 = LEN_raw_prose
            a2 = s_out
            a3 = 8192
            a4 = s_scr
            invoke deflate.deflate_compress
            if r1 ~= 1 then
                a0 = 54
                invoke fail_code
            end
            a1 = r0
            a0 = s_out
            invoke dump_chunk

            a0 = 0
            invoke linux.exit
        end
    end

align 0x1000
text_end:
rw_start:
scratch_buf: fill deflate.DEFLATE_SCRATCH_BYTES, 0
out_buf:     fill 8192, 0
file_end:
mem_end:
EOF

for target in aapcs64 sysv_x64; do
    ./kyogre build --target "$target" "$TMP/deflate_rt.asm" -o "$TMP/deflate_rt_${target}"
    chmod +x "$TMP/deflate_rt_${target}"
    if [ "$target" = "aapcs64" ]; then
        "$TMP/deflate_rt_${target}" > "$TMP/deflate_out_${target}.bin"
    else
        /usr/local/bin/qemu-x86_64 "$TMP/deflate_rt_${target}" > "$TMP/deflate_out_${target}.bin"
    fi
    python3 - "$TMP" "$target" <<'PYEOF'
import os, sys, zlib, struct

tmp, target = sys.argv[1], sys.argv[2]
data = open(os.path.join(tmp, f"deflate_out_{target}.bin"), "rb").read()
pos = 0
chunks = []
while pos < len(data):
    ln = struct.unpack_from("<I", data, pos)[0]
    pos += 4
    chunks.append(data[pos:pos+ln])
    pos += ln

assert len(chunks) == 5, f"expected 5 chunks, got {len(chunks)}"

names = ["prose", "rle", "rand", "empty"]
for i, name in enumerate(names):
    orig = open(os.path.join(tmp, f"raw_{name}.bin"), "rb").read()
    dec = zlib.decompress(chunks[i])
    assert dec == orig, f"[{target}] zlib_compress({name}) mismatch!"
    if name in ("prose", "rle"):
        ratio = len(chunks[i]) / len(orig)
        assert ratio < 0.60, f"[{target}] poor compression ratio for {name}: {len(chunks[i])}/{len(orig)} = {ratio:.2f}"
        print(f"  [{target}] zlib_compress({name}): {len(orig)} -> {len(chunks[i])} bytes (ratio {ratio:.3f}) OK")
    else:
        print(f"  [{target}] zlib_compress({name}): {len(orig)} -> {len(chunks[i])} bytes OK")

# Chunk 4: raw deflate_compress(prose)
orig_prose = open(os.path.join(tmp, "raw_prose.bin"), "rb").read()
dec_raw = zlib.decompress(chunks[4], -15)
assert dec_raw == orig_prose, f"[{target}] deflate_compress(prose) mismatch!"
print(f"  [{target}] deflate_compress(prose): {len(orig_prose)} -> {len(chunks[4])} bytes OK")
PYEOF
    echo "PASS: DEFLATE/zlib runtime + bidirectional Python zlib interop passed on $target!"
done

echo "=== 5. Building & Running SIMD GEMM/GEMV/Q8-GEMV Runtime Test (aapcs64 native + sysv_x64 qemu) ==="
cat > "$TMP/gemm_rt.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/simd/gemm.asm" as gemm

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit gemm.text
emit linux.text

$(cat "$TMP/gemm_consts.inc")

align 16
gemm_in:
    incbin "$TMP/gemm_in.bin"

// Helper: copy_f32(dst, src, count)
align 16
copy_f32:
    do
        let dst @ abi.arg0, src @ abi.arg1, cnt @ abi.arg2
        let t0 @ abi.t0
        while cnt ~= 0 do
            t0 = mem32[src]
            mem32[dst] = t0:32
            src += 4
            dst += 4
            cnt -= 1
        end
        ret
    end

// Helper: run_shape(m, n, k, off_a, off_b, off_c0) -> uses stack or global offsets;
// even simpler: inline all 4 shapes cleanly in _start!
align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let s_in @ abi.s0, s_out @ abi.s1, s_tmp @ abi.s2

        frame save abi.lr, align 16
            addr.near @s_in, gemm_in
            addr.near @s_out, out_f32

            // ---- Shape 0: 1x1x1 ----
            a0 = SH0_M
            a1 = SH0_N
            a2 = SH0_K
            a3 = s_in
            a3 += SH0_A
            a4 = s_in
            a4 += SH0_B
            a5 = s_out
            invoke gemm.sgemm_nn
            a0 = 1
            a1 = s_out
            a2 = SH0_M * SH0_N * 4
            invoke linux.write_all

            a0 = s_out
            a1 = s_in
            a1 += SH0_C0
            a2 = SH0_M * SH0_N
            invoke copy_f32
            a0 = SH0_M
            a1 = SH0_N
            a2 = SH0_K
            a3 = s_in
            a3 += SH0_A
            a4 = s_in
            a4 += SH0_B
            a5 = s_out
            invoke gemm.sgemm_acc
            a0 = 1
            a1 = s_out
            a2 = SH0_M * SH0_N * 4
            invoke linux.write_all

            a0 = SH0_M
            a1 = SH0_K
            a2 = s_in
            a2 += SH0_A
            a3 = s_in
            a3 += SH0_X
            a4 = s_out
            invoke gemm.sgemv
            a0 = 1
            a1 = s_out
            a2 = SH0_M * 4
            invoke linux.write_all

            a0 = SH0_M
            a1 = SH0_K
            a2 = s_in
            a2 += SH0_AI8
            a3 = s_in
            a3 += SH0_SC
            a4 = s_in
            a4 += SH0_X
            a5 = s_out
            invoke gemm.q8_gemv
            a0 = 1
            a1 = s_out
            a2 = SH0_M * 4
            invoke linux.write_all

            // ---- Shape 1: 5x7x9 ----
            a0 = SH1_M
            a1 = SH1_N
            a2 = SH1_K
            a3 = s_in
            a3 += SH1_A
            a4 = s_in
            a4 += SH1_B
            a5 = s_out
            invoke gemm.sgemm_nn
            a0 = 1
            a1 = s_out
            a2 = SH1_M * SH1_N * 4
            invoke linux.write_all

            a0 = s_out
            a1 = s_in
            a1 += SH1_C0
            a2 = SH1_M * SH1_N
            invoke copy_f32
            a0 = SH1_M
            a1 = SH1_N
            a2 = SH1_K
            a3 = s_in
            a3 += SH1_A
            a4 = s_in
            a4 += SH1_B
            a5 = s_out
            invoke gemm.sgemm_acc
            a0 = 1
            a1 = s_out
            a2 = SH1_M * SH1_N * 4
            invoke linux.write_all

            a0 = SH1_M
            a1 = SH1_K
            a2 = s_in
            a2 += SH1_A
            a3 = s_in
            a3 += SH1_X
            a4 = s_out
            invoke gemm.sgemv
            a0 = 1
            a1 = s_out
            a2 = SH1_M * 4
            invoke linux.write_all

            a0 = SH1_M
            a1 = SH1_K
            a2 = s_in
            a2 += SH1_AI8
            a3 = s_in
            a3 += SH1_SC
            a4 = s_in
            a4 += SH1_X
            a5 = s_out
            invoke gemm.q8_gemv
            a0 = 1
            a1 = s_out
            a2 = SH1_M * 4
            invoke linux.write_all

            // ---- Shape 2: 16x16x16 ----
            a0 = SH2_M
            a1 = SH2_N
            a2 = SH2_K
            a3 = SH2_A
            a3 += s_in
            a4 = SH2_B
            a4 += s_in
            a5 = s_out
            invoke gemm.sgemm_nn
            a0 = 1
            a1 = s_out
            a2 = SH2_M * SH2_N * 4
            invoke linux.write_all

            a0 = s_out
            a1 = SH2_C0
            a1 += s_in
            a2 = SH2_M * SH2_N
            invoke copy_f32
            a0 = SH2_M
            a1 = SH2_N
            a2 = SH2_K
            a3 = SH2_A
            a3 += s_in
            a4 = SH2_B
            a4 += s_in
            a5 = s_out
            invoke gemm.sgemm_acc
            a0 = 1
            a1 = s_out
            a2 = SH2_M * SH2_N * 4
            invoke linux.write_all

            a0 = SH2_M
            a1 = SH2_K
            a2 = SH2_A
            a2 += s_in
            a3 = SH2_X
            a3 += s_in
            a4 = s_out
            invoke gemm.sgemv
            a0 = 1
            a1 = s_out
            a2 = SH2_M * 4
            invoke linux.write_all

            a0 = SH2_M
            a1 = SH2_K
            a2 = SH2_AI8
            a2 += s_in
            a3 = SH2_SC
            a3 += s_in
            a4 = SH2_X
            a4 += s_in
            a5 = s_out
            invoke gemm.q8_gemv
            a0 = 1
            a1 = s_out
            a2 = SH2_M * 4
            invoke linux.write_all

            // ---- Shape 3: 13x19x17 ----
            a0 = SH3_M
            a1 = SH3_N
            a2 = SH3_K
            a3 = SH3_A
            a3 += s_in
            a4 = SH3_B
            a4 += s_in
            a5 = s_out
            invoke gemm.sgemm_nn
            a0 = 1
            a1 = s_out
            a2 = SH3_M * SH3_N * 4
            invoke linux.write_all

            a0 = s_out
            a1 = SH3_C0
            a1 += s_in
            a2 = SH3_M * SH3_N
            invoke copy_f32
            a0 = SH3_M
            a1 = SH3_N
            a2 = SH3_K
            a3 = SH3_A
            a3 += s_in
            a4 = SH3_B
            a4 += s_in
            a5 = s_out
            invoke gemm.sgemm_acc
            a0 = 1
            a1 = s_out
            a2 = SH3_M * SH3_N * 4
            invoke linux.write_all

            a0 = SH3_M
            a1 = SH3_K
            a2 = SH3_A
            a2 += s_in
            a3 = SH3_X
            a3 += s_in
            a4 = s_out
            invoke gemm.sgemv
            a0 = 1
            a1 = s_out
            a2 = SH3_M * 4
            invoke linux.write_all

            a0 = SH3_M
            a1 = SH3_K
            a2 = SH3_AI8
            a2 += s_in
            a3 = SH3_SC
            a3 += s_in
            a4 = SH3_X
            a4 += s_in
            a5 = s_out
            invoke gemm.q8_gemv
            a0 = 1
            a1 = s_out
            a2 = SH3_M * 4
            invoke linux.write_all

            a0 = 0
            invoke linux.exit
        end
    end

align 0x1000
text_end:
rw_start:
out_f32: fill 4096, 0
file_end:
mem_end:
EOF

for target in aapcs64 sysv_x64; do
    ./kyogre build --target "$target" "$TMP/gemm_rt.asm" -o "$TMP/gemm_rt_${target}"
    chmod +x "$TMP/gemm_rt_${target}"
    if [ "$target" = "aapcs64" ]; then
        "$TMP/gemm_rt_${target}" > "$TMP/gemm_out_${target}.bin"
    else
        /usr/local/bin/qemu-x86_64 "$TMP/gemm_rt_${target}" > "$TMP/gemm_out_${target}.bin"
    fi
    python3 - "$TMP" "$target" <<'PYEOF'
import os, sys, struct

tmp, target = sys.argv[1], sys.argv[2]
got_raw = open(os.path.join(tmp, f"gemm_out_{target}.bin"), "rb").read()
ref_raw = open(os.path.join(tmp, "gemm_ref.bin"), "rb").read()

n_got = len(got_raw) // 4
n_ref = len(ref_raw) // 8
assert n_got == n_ref, f"[{target}] float count mismatch: got {n_got}, expected {n_ref}"

got = struct.unpack(f"<{n_got}f", got_raw)
ref = struct.unpack(f"<{n_ref}d", ref_raw)

max_err = 0.0
for i, (g, r) in enumerate(zip(got, ref)):
    err = abs(g - r)
    if err > max_err:
        max_err = err
    assert err < 1e-4, f"[{target}] mismatch at index {i}: got={g}, ref={r}, err={err}"

print(f"  [{target}] Checked {n_got} FP32 outputs across 4 shapes (1x1x1, 5x7x9, 16x16x16, 13x19x17) x 4 ops (sgemm_nn, sgemm_acc, sgemv, q8_gemv): max_err={max_err:.2e} (< 1e-4) OK")
PYEOF
    echo "PASS: SIMD GEMM/GEMV/Q8-GEMV runtime test passed on $target!"
done

echo "=== ALL DEFLATE/zlib & SIMD GEMM TESTS PASSED ON BOTH aapcs64 AND sysv_x64! ==="
