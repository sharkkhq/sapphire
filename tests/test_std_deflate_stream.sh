#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_deflate_stream.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only Zero-Byte & Layer 1 Freestanding Checks (aapcs64 + sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/deflate.hydro" as deflate
EOF

for target in aapcs64 sysv_x64; do
    ./sapphire build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

# Verify Layer 1 freestanding: zero imports, zero svc/syscall, zero data/bss regions
if grep -qE '^\s*import\b' std/compress/deflate.hydro; then
    echo "FAIL: std/compress/deflate.hydro has an import statement"
    exit 1
fi
if grep -qE '(^|[^a-zA-Z0-9_])(svc|syscall)([^a-zA-Z0-9_]|$)' std/compress/deflate.hydro; then
    echo "FAIL: std/compress/deflate.hydro contains svc/syscall"
    exit 1
fi
if grep -qE '^\s*region\s+(data|bss)\b' std/compress/deflate.hydro; then
    echo "FAIL: std/compress/deflate.hydro defines a data/bss region"
    exit 1
fi
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64, and deflate.asm is 100% Layer 1 freestanding!"

echo "=== 2. Dual-Arch Contract, Pin-Safety & Advise Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/compress/deflate.hydro" as deflate

org 0x400000

emit deflate.rodata
emit deflate.text
EOF

check_out=$(./sapphire check --target sysv_x64,aapcs64 --contracts "$TMP/check_all.asm")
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

echo "=== 3. Generating Python Reference Vectors (streaming, 64KiB+ window wrap, corrupt, bomb) ==="
python3 - "$TMP" <<'PYEOF'
import os, sys, zlib, struct, random

tmp = sys.argv[1]
SENTINEL = b"\xDE\xAD\xBE\xEF"

class BitWriter:
    def __init__(self):
        self.buf = bytearray()
        self.acc = 0
        self.nbits = 0

    def write(self, val, n):
        for i in range(n):
            bit = (val >> i) & 1
            self.acc |= (bit << self.nbits)
            self.nbits += 1
            if self.nbits == 8:
                self.buf.append(self.acc)
                self.acc = 0
                self.nbits = 0

    def write_rev(self, code, n):
        rev = 0
        for _ in range(n):
            rev = (rev << 1) | (code & 1)
            code >>= 1
        self.write(rev, n)

    def align_byte(self):
        if self.nbits != 0:
            self.buf.append(self.acc)
            self.acc = 0
            self.nbits = 0

    def bytes(self):
        self.align_byte()
        return bytes(self.buf)

def write_fixed_lit(bw, b):
    if b < 144:
        bw.write_rev(0x30 + b, 8)
    else:
        bw.write_rev(0x190 + (b - 144), 9)

def write_fixed_eob(bw):
    bw.write_rev(0, 7)

LEN_BASE = [
    3, 4, 5, 6, 7, 8, 9, 10,
    11, 13, 15, 17, 19, 23, 27, 31,
    35, 43, 51, 59, 67, 83, 99, 115,
    131, 163, 195, 227, 258
]
LEN_EXTRA = [
    0, 0, 0, 0, 0, 0, 0, 0,
    1, 1, 1, 1, 2, 2, 2, 2,
    3, 3, 3, 3, 4, 4, 4, 4,
    5, 5, 5, 5, 0
]
DIST_BASE = [
    1, 2, 3, 4, 5, 7, 9, 13,
    17, 25, 33, 49, 65, 97, 129, 193,
    257, 385, 513, 769, 1025, 1537, 2049, 3073,
    4097, 6145, 8193, 12289, 16385, 24577
]
DIST_EXTRA = [
    0, 0, 0, 0, 1, 1, 2, 2,
    3, 3, 4, 4, 5, 5, 6, 6,
    7, 7, 8, 8, 9, 9, 10, 10,
    11, 11, 12, 12, 13, 13
]

def write_fixed_match(bw, length, dist):
    # Find length code
    lidx = 0
    for i in range(len(LEN_BASE)):
        if i == len(LEN_BASE) - 1 or length < LEN_BASE[i + 1]:
            lidx = i
            break
    if lidx < 23:
        bw.write_rev(1 + lidx, 7)
    else:
        bw.write_rev(0xC0 + (lidx - 23), 8)
    if LEN_EXTRA[lidx]:
        bw.write(length - LEN_BASE[lidx], LEN_EXTRA[lidx])
    # Find dist code
    didx = 0
    for i in range(len(DIST_BASE)):
        if i == len(DIST_BASE) - 1 or dist < DIST_BASE[i + 1]:
            didx = i
            break
    bw.write_rev(didx, 5)
    if DIST_EXTRA[didx]:
        bw.write(dist - DIST_BASE[didx], DIST_EXTRA[didx])

def raw_deflate(data, level=9, strategy=zlib.Z_DEFAULT_STRATEGY):
    co = zlib.compressobj(level=level, wbits=-15, strategy=strategy)
    return co.compress(data) + co.flush()

lens = []
def write_vec(name, data, add_sentinel=False):
    with open(os.path.join(tmp, f"{name}.bin"), "wb") as f:
        f.write(data + (SENTINEL if add_sentinel else b""))
    lens.append(f"LEN_{name} = {len(data)}")

# 1. empty_stored: BFINAL=1, BTYPE=0, LEN=0, NLEN=0xFFFF
empty_stored = bytes([0x01, 0x00, 0x00, 0xFF, 0xFF])
assert zlib.decompress(empty_stored, -15) == b""
write_vec("c_empty_stored", empty_stored, add_sentinel=True)
write_vec("e_empty_stored", b"")

# 2. empty_fixed: BFINAL=1, BTYPE=1, EOB(7 zeros)
empty_fixed = bytes([0x03, 0x00])
assert zlib.decompress(empty_fixed, -15) == b""
write_vec("c_empty_fixed", empty_fixed, add_sentinel=True)
write_vec("e_empty_fixed", b"")

# 3. stored (BTYPE=0)
p_stored = b"Stored block streaming test 0123456789! " * 12
c_stored = raw_deflate(p_stored, level=0)
assert zlib.decompress(c_stored, -15) == p_stored
write_vec("c_stored", c_stored, add_sentinel=True)
write_vec("e_stored", p_stored)

# 4. fixed Huffman (BTYPE=1)
p_fixed = (b"Fixed Huffman streaming check: ABCDEFGH " * 20) + (b"Z" * 100)
c_fixed = raw_deflate(p_fixed, level=6, strategy=zlib.Z_FIXED)
assert zlib.decompress(c_fixed, -15) == p_fixed
write_vec("c_fixed", c_fixed, add_sentinel=True)
write_vec("e_fixed", p_fixed)

# 5. dynamic Huffman (BTYPE=2)
prose = (
    b"Sapphire streaming DEFLATE inflates arbitrarily chunked RFC 1951 & RFC 1950 streams "
    b"using a caller-owned 32 KiB circular sliding window with zero over-read! "
) * 25 + b"Tail-9876543210!"
c_dyn = raw_deflate(prose, level=9)
assert (c_dyn[0] & 0x06) == 0x04, "Expected dynamic block (BTYPE=2)"
assert zlib.decompress(c_dyn, -15) == prose
write_vec("c_dyn", c_dyn, add_sentinel=True)
write_vec("e_dyn", prose)

# 6. mixed multi-block: BTYPE=0 (non-final) + BTYPE=1 (non-final) + BTYPE=2 (final)
p_m0 = b"[Block0:Stored-Hello!]"
p_m1 = b"[Block1:Fixed-AAAAABBBBBCCCCC!]"
p_m2 = (
    b"[Block2:Dynamic] The quick brown fox jumps over the lazy dog! 0123456789 "
    b"ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz !@#$%^&*()_+-=[]{}|;:',.<>?/~` "
) * 8 + prose[:512]
bw = BitWriter()
# Block 0: BFINAL=0, BTYPE=0
bw.write(0, 1)
bw.write(0, 2)
bw.align_byte()
bw.buf.extend(struct.pack("<HH", len(p_m0), len(p_m0) ^ 0xFFFF))
bw.buf.extend(p_m0)
# Block 1: BFINAL=0, BTYPE=1 (ends mid-byte so Block 2 header starts at non-zero bit offset!)
bw.write(0, 1)
bw.write(1, 2)
for b in p_m1:
    write_fixed_lit(bw, b)
write_fixed_eob(bw)
# Block 2: BFINAL=1, BTYPE=2 (embed bits of a single-block dynamic stream!)
c_m2 = raw_deflate(p_m2, level=9)
assert (c_m2[0] & 0x07) == 0x05, "Expected BFINAL=1, BTYPE=2"
# Feed all bits of c_m2 into bw
for byte_val in c_m2:
    bw.write(byte_val, 8)
c_mixed = bw.bytes()
# Strip trailing zero byte if c_m2's final padding byte shifted cleanly; verify exact decode with zlib
# Actually zlib.decompress stops at EOB, let's check exact consumed length via decompressobj!
dobj = zlib.decompressobj(-15)
dec_mixed = dobj.decompress(c_mixed)
assert dec_mixed == p_m0 + p_m1 + p_m2
c_mixed = c_mixed[:len(c_mixed) - len(dobj.unused_data)]
assert zlib.decompress(c_mixed, -15) == p_m0 + p_m1 + p_m2
write_vec("c_mixed", c_mixed, add_sentinel=True)
write_vec("e_mixed", p_m0 + p_m1 + p_m2)

# 7. zlib-wrapped stream
p_zlib = (b"RFC 1950 zlib streaming Adler-32 verification payload! " * 30) + b"END"
c_zlib = zlib.compress(p_zlib, level=9)
assert zlib.decompress(c_zlib) == p_zlib
write_vec("c_zlib", c_zlib, add_sentinel=True)
write_vec("e_zlib", p_zlib)

# 7b. empty zlib-wrapped stream
c_zlib_empty = zlib.compress(b"", level=9)
assert zlib.decompress(c_zlib_empty) == b""
write_vec("c_zlib_empty", c_zlib_empty, add_sentinel=True)

# 8. >64 KiB payload wrapping 32 KiB circular window with explicit dist==1 RLE + dist==32768 back-ref!
#    Build a deterministic fixed-Huffman stream:
#      - 32768 bytes of pseudo-random pattern (via 16-byte seed + matches/literals, or stored 32768B)
#      - Followed by a dist==32768 match of length 258 (reads exact byte from 32768 bytes ago!)
#      - Followed by 35000 more bytes (wrapping the 32 KiB window >2x!) including dist==1 RLE of length 258
#      - Followed by another dist==32768 match of length 258!
rng = random.Random(20261204)
blk_a = bytes(rng.getrandbits(8) for _ in range(32768))
bw64 = BitWriter()
# Block 0 (non-final stored): 32768 random bytes fills the 32 KiB window completely
bw64.write(0, 1)
bw64.write(0, 2)
bw64.align_byte()
bw64.buf.extend(struct.pack("<HH", len(blk_a), len(blk_a) ^ 0xFFFF))
bw64.buf.extend(blk_a)
# Block 1 (final fixed):
#   - dist==32768, len==258 (copies blk_a[0:258])
#   - literal 0x5A + dist==1, len==258 (RLE overlap of 0x5A)
#   - literal 0xA5 + dist==1, len==258 (RLE overlap of 0xA5)
#   - 130 copies of dist==32768, len==258 (= 33540 bytes, wraps entire 32 KiB window again!)
#   - dist==32768, len==258 (reads across wrapped boundary!)
bw64.write(1, 1)
bw64.write(1, 2)
write_fixed_match(bw64, 258, 32768)
write_fixed_lit(bw64, 0x5A)
write_fixed_match(bw64, 258, 1)
write_fixed_lit(bw64, 0xA5)
write_fixed_match(bw64, 258, 1)
for _ in range(130):
    write_fixed_match(bw64, 258, 32768)
write_fixed_match(bw64, 258, 32768)
write_fixed_eob(bw64)
c_win64k = bw64.bytes()
e_win64k = zlib.decompress(c_win64k, -15)
assert len(e_win64k) > 65536, f"Expected >64KiB, got {len(e_win64k)}"
# Verify dist==32768 copy matched blk_a[0:258] and RLE matched 0x5A * 259
assert e_win64k[32768:32768+258] == blk_a[0:258]
assert e_win64k[32768+258:32768+258+259] == bytes([0x5A]) * 259
write_vec("c_win64k", c_win64k, add_sentinel=True)
write_vec("e_win64k", e_win64k)

# 9. Decompression bomb: 64 KiB of 0x42 compressed with level 9 (~100 bytes)
bomb_raw = b"B" * 65536
c_bomb = raw_deflate(bomb_raw, level=9)
assert zlib.decompress(c_bomb, -15) == bomb_raw
write_vec("c_bomb", c_bomb, add_sentinel=True)

# 9b. 100 KiB all-zeros zlib decompression bomb for zlib_decompress_bounded
bomb100k_raw = b"\x00" * 102400
c_zlib_bomb100k = zlib.compress(bomb100k_raw, level=9)
assert zlib.decompress(c_zlib_bomb100k) == bomb100k_raw
write_vec("c_zlib_bomb100k", c_zlib_bomb100k, add_sentinel=True)

# 10. Pending match drain vector: literal 'Q' + dist==1, len==200 + EOB (fixed)
bw_m = BitWriter()
bw_m.write(1, 1)
bw_m.write(1, 2)
write_fixed_lit(bw_m, ord('Q'))
write_fixed_match(bw_m, 200, 1)
write_fixed_eob(bw_m)
c_match = bw_m.bytes()
e_match = zlib.decompress(c_match, -15)
assert e_match == b"Q" * 201
write_vec("c_match", c_match, add_sentinel=True)
write_vec("e_match", e_match)

# 11. Corrupt streams:
# 11a. bad_btype3: BFINAL=1, BTYPE=3 (0b111 = 0x07)
write_vec("bad_btype3", bytes([0x07, 0x00]))
# 11b. bad_nlen: BFINAL=1, BTYPE=0, LEN=4, NLEN=0x0000
write_vec("bad_nlen", bytes([0x01, 0x04, 0x00, 0x00, 0x00, 0x41, 0x42, 0x43, 0x44]))
# 11c. bad_dist: dist > win_filled (fixed block, match len=3 dist=1 with 0 bytes emitted)
bw_bd = BitWriter()
bw_bd.write(1, 1); bw_bd.write(1, 2)
write_fixed_match(bw_bd, 3, 1)
write_fixed_eob(bw_bd)
write_vec("bad_dist", bw_bd.bytes())
# 11d. bad_no_eob: dynamic block where lengths[256] == 0
#      HLIT=257 (0), HDIST=1 (0), HCLEN=4 (0 -> CL syms 16,17,18,0).
#      Set CL lengths: sym 18 -> len 1, sym 0 -> len 1 (complete CL tree: code 0=sym 0, code 1=sym 18).
#      Emit 258 zeros (lengths[0..257] = 0 -> lengths[256] == 0!) using sym 18 (138+120=258).
bw_ne = BitWriter()
bw_ne.write(1, 1); bw_ne.write(2, 2)        # BFINAL=1, BTYPE=2
bw_ne.write(0, 5); bw_ne.write(0, 5); bw_ne.write(0, 4)  # HLIT=257, HDIST=1, HCLEN=4
bw_ne.write(0, 3); bw_ne.write(0, 3); bw_ne.write(1, 3); bw_ne.write(1, 3)  # CL: 16=0, 17=0, 18=1, 0=1
# Canonical codes for CL: sym 0 -> code 0 (1 bit), sym 18 -> code 1 (1 bit)
bw_ne.write(1, 1); bw_ne.write(138 - 11, 7) # 138 zeros
bw_ne.write(1, 1); bw_ne.write(120 - 11, 7) # 120 zeros (total 258)
write_vec("bad_no_eob", bw_ne.bytes())
# 11e. bad_rle16: dynamic block emitting RLE sym 16 at index 0
#      CL lengths: sym 16 -> len 1, sym 0 -> len 1 (complete CL tree: code 0=sym 0, code 1=sym 16)
bw_r16 = BitWriter()
bw_r16.write(1, 1); bw_r16.write(2, 2)
bw_r16.write(0, 5); bw_r16.write(0, 5); bw_r16.write(0, 4)
bw_r16.write(1, 3); bw_r16.write(0, 3); bw_r16.write(0, 3); bw_r16.write(1, 3)  # CL: 16=1, 0=1
bw_r16.write(1, 1); bw_r16.write(0, 2)      # sym 16 at idx 0!
write_vec("bad_rle16", bw_r16.bytes())
# 11f. bad_zhdr: flip FLG so (CMF*256+FLG) % 31 != 0
bad_zhdr = bytearray(c_zlib)
bad_zhdr[1] ^= 0x01
write_vec("bad_zhdr", bytes(bad_zhdr))
# 11g. bad_zadler: flip last byte of Adler-32 trailer
bad_zadler = bytearray(c_zlib)
bad_zadler[-1] ^= 0x01
write_vec("bad_zadler", bytes(bad_zadler))

with open(os.path.join(tmp, "vecs.inc"), "w") as f:
    f.write("\n".join(lens) + "\n")

print(f"Generated all streaming test vectors cleanly (win64k={len(e_win64k)}B from {len(c_win64k)}B, bomb={len(c_bomb)}B -> 65536B).")
PYEOF

echo "=== 4. Building & Running Dual-Arch Streaming Inflate Test (aapcs64 native + sysv_x64 qemu) ==="
cat > "$TMP/stream_rt.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/compress/deflate.hydro" as deflate

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit deflate.rodata
emit deflate.text
emit linux.text

$(cat "$TMP/vecs.inc")

align 16
vec_c_empty_stored: incbin "$TMP/c_empty_stored.bin"
vec_e_empty_stored: incbin "$TMP/e_empty_stored.bin"
vec_c_empty_fixed:  incbin "$TMP/c_empty_fixed.bin"
vec_e_empty_fixed:  incbin "$TMP/e_empty_fixed.bin"
vec_c_stored:       incbin "$TMP/c_stored.bin"
vec_e_stored:       incbin "$TMP/e_stored.bin"
vec_c_fixed:        incbin "$TMP/c_fixed.bin"
vec_e_fixed:        incbin "$TMP/e_fixed.bin"
vec_c_dyn:          incbin "$TMP/c_dyn.bin"
vec_e_dyn:          incbin "$TMP/e_dyn.bin"
vec_c_mixed:        incbin "$TMP/c_mixed.bin"
vec_e_mixed:        incbin "$TMP/e_mixed.bin"
vec_c_zlib:         incbin "$TMP/c_zlib.bin"
vec_e_zlib:         incbin "$TMP/e_zlib.bin"
vec_c_zlib_empty:   incbin "$TMP/c_zlib_empty.bin"
vec_c_win64k:       incbin "$TMP/c_win64k.bin"
vec_e_win64k:       incbin "$TMP/e_win64k.bin"
vec_c_bomb:         incbin "$TMP/c_bomb.bin"
vec_c_zlib_bomb100k: incbin "$TMP/c_zlib_bomb100k.bin"
vec_c_match:        incbin "$TMP/c_match.bin"
vec_e_match:        incbin "$TMP/e_match.bin"

vec_bad_btype3:     incbin "$TMP/bad_btype3.bin"
vec_bad_nlen:       incbin "$TMP/bad_nlen.bin"
vec_bad_dist:       incbin "$TMP/bad_dist.bin"
vec_bad_no_eob:     incbin "$TMP/bad_no_eob.bin"
vec_bad_rle16:      incbin "$TMP/bad_rle16.bin"
vec_bad_zhdr:       incbin "$TMP/bad_zhdr.bin"
vec_bad_zadler:     incbin "$TMP/bad_zadler.bin"

align 16
fail_code:
    do
        tail_invoke linux.exit
    end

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
mem_fill:
    do
        let p @ abi.arg0, val @ abi.arg1, n @ abi.arg2
        while n ~= 0 do
            mem8[p] = val:32
            p += 1
            n -= 1
        end
        ret
    end

align 16
mem_copy:
    do
        let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
        let t0 @ abi.t0
        while n ~= 0 do
            t0 = mem8[src]
            mem8[dst] = t0:32
            src += 1
            dst += 1
            n -= 1
        end
        ret
    end

// run_schedule(src, comp_len, exp_ptr, exp_len, packed_cfg, err_code)
// packed_cfg = (is_zlib << 48) | (out_chunk << 24) | in_chunk
// Note: src has 4 trailing sentinel bytes after comp_len! We feed comp_len + 4 and assert:
//   - status reaches DEFLATE_STREAM_DONE
//   - st.total_in == comp_len (ZERO over-read into sentinel!)
//   - st.total_out == exp_len
//   - accumulated output bytes == exp_ptr[0..exp_len) (using recycled small out_chunk_buf!)
//   - subsequent step call with remaining sentinel returns (0, DONE) with consumed==0 (sticky DONE!)
align 16
run_schedule:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_clen @ abi.s1, s_in_off @ abi.s2, s_out_off @ abi.s3, s_st @ abi.s4, s_err @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(exp_ptr: u64, exp_len: u64, in_chunk: u64, out_chunk: u64, is_zlib: u64, consumed: u64, total_avail: u64, step_out: u64, step_st: u64), align 16
            s_src = a0
            s_clen = a1
            mem64[stack + frame.exp_ptr] = a2
            mem64[stack + frame.exp_len] = a3
            s_err = a5

            t0 = a4
            t0 &= 0xffffff
            mem64[stack + frame.in_chunk] = t0
            t0 = a4
            t0 >>= 24
            t0 &= 0xffffff
            mem64[stack + frame.out_chunk] = t0
            t0 = a4
            t0 >>= 48
            mem64[stack + frame.is_zlib] = t0

            // Dirty stream state before init to prove dirty-storage safety!
            addr.near @s_st, stream_st
            a0 = s_st
            a1 = 0xAA
            movi @a2, deflate.DeflateStream.SIZE
            invoke mem_fill

            a0 = s_st
            addr.near @a1, win_buf
            t0 = mem64[stack + frame.is_zlib]
            if t0 == 0 then
                invoke deflate.stream_init
            else
                invoke deflate.zlib_stream_init
            end
            if r0 ~= 1 then
                a0 = s_err
                invoke fail_code
            end

            s_in_off = 0
            s_out_off = 0
            t0 = s_clen
            t0 += 4                     // include 4 trailing sentinel bytes!
            mem64[stack + frame.total_avail] = t0

        .rs_loop:
            // cur_in_len = min(in_chunk, total_avail - s_in_off)
            t0 = mem64[stack + frame.total_avail]
            t0 -= s_in_off
            t1 = mem64[stack + frame.in_chunk]
            if t0 >u t1 then
                t0 = t1
            end
            a0 = s_st
            a1 = s_src
            a1 += s_in_off
            a2 = t0
            addr.near @a3, small_out_buf
            a4 = mem64[stack + frame.out_chunk]
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            mem64[stack + frame.step_out] = r0
            mem64[stack + frame.step_st] = r1

            // Copy produced bytes from recycled small_out_buf into accum_buf[s_out_off..]
            t0 = mem64[stack + frame.consumed]
            s_in_off += t0
            a2 = mem64[stack + frame.step_out]
            if a2 ~= 0 then
                t1 = s_out_off
                t1 += a2
                t0 = mem64[stack + frame.exp_len]
                if t1 >u t0 then
                    a0 = s_err
                    invoke fail_code
                end
                addr.near @a0, accum_buf
                a0 += s_out_off
                addr.near @a1, small_out_buf
                invoke mem_copy
                a2 = mem64[stack + frame.step_out]
                s_out_off += a2
            end

            t0 = mem64[stack + frame.step_st]
            if t0 == deflate.DEFLATE_STREAM_DONE then
                goto .rs_done
            end
            if t0 == deflate.DEFLATE_STREAM_NEED_IN then
                goto .rs_loop
            end
            if t0 == deflate.DEFLATE_STREAM_NEED_OUT then
                goto .rs_loop
            end
            // Unexpected ERR
            a0 = s_err
            invoke fail_code

        .rs_done:
            // Verify exact zero over-read: s_in_off == s_clen && st.total_in == s_clen
            if s_in_off ~= s_clen then
                a0 = s_err
                a0 += 100
                invoke fail_code
            end
            t0 = mem64[s_st + deflate.DeflateStream.total_in]
            if t0 ~= s_clen then
                a0 = s_err
                a0 += 101
                invoke fail_code
            end
            // Verify exact output length
            t1 = mem64[stack + frame.exp_len]
            if s_out_off ~= t1 then
                a0 = s_err
                a0 += 102
                invoke fail_code
            end
            t0 = mem64[s_st + deflate.DeflateStream.total_out]
            if t0 ~= t1 then
                a0 = s_err
                a0 += 103
                invoke fail_code
            end
            // Verify exact output bytes
            addr.near @a0, accum_buf
            a1 = mem64[stack + frame.exp_ptr]
            a2 = t1
            invoke byte_eq
            if r0 ~= 1 then
                a0 = s_err
                a0 += 104
                invoke fail_code
            end

            // Verify sticky DONE on subsequent call with trailing sentinel bytes
            t0 = 99
            mem64[stack + frame.consumed] = t0
            a0 = s_st
            a1 = s_src
            a1 += s_clen
            a2 = 4
            addr.near @a3, small_out_buf
            a4 = 16
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            if r0 ~= 0 then
                a0 = s_err
                a0 += 105
                invoke fail_code
            end
            if r1 ~= deflate.DEFLATE_STREAM_DONE then
                a0 = s_err
                a0 += 106
                invoke fail_code
            end
            t0 = mem64[stack + frame.consumed]
            if t0 ~= 0 then
                a0 = s_err
                a0 += 107
                invoke fail_code
            end
        end
        ret
    end

// run_all_schedules(src, comp_len, exp_ptr, exp_len, is_zlib, err_base)
// Runs all 5 schedules: (1,1), (1,4096), (4096,1), (7,13), (full,4096)
align 16
run_all_schedules:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let s_src @ abi.s0, s_clen @ abi.s1, s_exp @ abi.s2, s_elen @ abi.s3, s_zlib @ abi.s4, s_err @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_src = a0
            s_clen = a1
            s_exp = a2
            s_elen = a3
            s_zlib = a4
            s_zlib <<= 48
            s_err = a5

            // 1. (1B in, 1B out)
            a0 = s_src
            a1 = s_clen
            a2 = s_exp
            a3 = s_elen
            movi @a4, (1 << 24) | 1
            a4 |= s_zlib
            a5 = s_err
            invoke run_schedule

            // 2. (1B in, 4096B out)
            a0 = s_src
            a1 = s_clen
            a2 = s_exp
            a3 = s_elen
            movi @a4, (4096 << 24) | 1
            a4 |= s_zlib
            a5 = s_err
            a5 += 1
            invoke run_schedule

            // 3. (4096B in, 1B out)
            a0 = s_src
            a1 = s_clen
            a2 = s_exp
            a3 = s_elen
            movi @a4, (1 << 24) | 4096
            a4 |= s_zlib
            a5 = s_err
            a5 += 2
            invoke run_schedule

            // 4. (7B in, 13B out)
            a0 = s_src
            a1 = s_clen
            a2 = s_exp
            a3 = s_elen
            movi @a4, (13 << 24) | 7
            a4 |= s_zlib
            a5 = s_err
            a5 += 3
            invoke run_schedule

            // 5. (full in, 4096B out)
            a0 = s_src
            a1 = s_clen
            a2 = s_exp
            a3 = s_elen
            movi @a4, (4096 << 24) | 100000
            a4 |= s_zlib
            a5 = s_err
            a5 += 4
            invoke run_schedule
        end
        ret
    end

// check_corrupt(src, len, is_zlib, err_code) -> must hit DEFLATE_STREAM_ERR and stay sticky ERR!
align 16
check_corrupt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_len @ abi.s1, s_st @ abi.s2, s_err @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(consumed: u64), align 16
            s_src = a0
            s_len = a1
            s_err = a3
            addr.near @s_st, stream_st
            a0 = s_st
            addr.near @a1, win_buf
            if a2 == 0 then
                invoke deflate.stream_init
            else
                invoke deflate.zlib_stream_init
            end
            if r0 ~= 1 then
                a0 = s_err
                invoke fail_code
            end

            a0 = s_st
            a1 = s_src
            a2 = s_len
            addr.near @a3, small_out_buf
            movi @a4, 4096
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            t0 = deflate.DEFLATE_STREAM_ERR
            if r1 ~= t0 then
                a0 = s_err
                invoke fail_code
            end

            // Sticky ERR on subsequent call!
            t0 = 77
            mem64[stack + frame.consumed] = t0
            a0 = s_st
            a1 = s_src
            a2 = s_len
            addr.near @a3, small_out_buf
            movi @a4, 4096
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            if r0 ~= 0 then
                a0 = s_err
                a0 += 50
                invoke fail_code
            end
            t0 = deflate.DEFLATE_STREAM_ERR
            if r1 ~= t0 then
                a0 = s_err
                a0 += 51
                invoke fail_code
            end
            t0 = mem64[stack + frame.consumed]
            if t0 ~= 0 then
                a0 = s_err
                a0 += 52
                invoke fail_code
            end
        end
        ret
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_st @ abi.s0, s_off @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, locals(consumed: u64), align 16
            addr.near @s_st, stream_st

            // ---- 1. All 5 chunking schedules on all core vectors (with trailing sentinel + zero over-read + sticky DONE) ----
            addr.near @a0, vec_c_empty_stored
            a1 = LEN_c_empty_stored
            addr.near @a2, vec_e_empty_stored
            a3 = LEN_e_empty_stored
            a4 = 0
            a5 = 1
            invoke run_all_schedules

            addr.near @a0, vec_c_empty_fixed
            a1 = LEN_c_empty_fixed
            addr.near @a2, vec_e_empty_fixed
            a3 = LEN_e_empty_fixed
            a4 = 0
            a5 = 6
            invoke run_all_schedules

            addr.near @a0, vec_c_stored
            a1 = LEN_c_stored
            addr.near @a2, vec_e_stored
            a3 = LEN_e_stored
            a4 = 0
            a5 = 11
            invoke run_all_schedules

            addr.near @a0, vec_c_fixed
            a1 = LEN_c_fixed
            addr.near @a2, vec_e_fixed
            a3 = LEN_e_fixed
            a4 = 0
            a5 = 16
            invoke run_all_schedules

            addr.near @a0, vec_c_dyn
            a1 = LEN_c_dyn
            addr.near @a2, vec_e_dyn
            a3 = LEN_e_dyn
            a4 = 0
            a5 = 21
            invoke run_all_schedules

            addr.near @a0, vec_c_mixed
            a1 = LEN_c_mixed
            addr.near @a2, vec_e_mixed
            a3 = LEN_e_mixed
            a4 = 0
            a5 = 26
            invoke run_all_schedules

            addr.near @a0, vec_c_zlib
            a1 = LEN_c_zlib
            addr.near @a2, vec_e_zlib
            a3 = LEN_e_zlib
            a4 = 1
            a5 = 31
            invoke run_all_schedules

            // ---- 2. >64 KiB circular 32 KiB window wrap (dist==1 RLE + dist==32768 back-ref) across all 5 schedules! ----
            addr.near @a0, vec_c_win64k
            movi @a1, LEN_c_win64k
            addr.near @a2, vec_e_win64k
            movi @a3, LEN_e_win64k
            a4 = 0
            a5 = 36
            invoke run_all_schedules

            // ---- 3. Edge cases ----
            // 3a. init rejects NULL st or NULL win32k
            a0 = 0
            addr.near @a1, win_buf
            invoke deflate.stream_init
            if r0 ~= 0 then
                a0 = 50
                invoke fail_code
            end
            a0 = s_st
            a1 = 0
            invoke deflate.zlib_stream_init
            if r0 ~= 0 then
                a0 = 51
                invoke fail_code
            end

            // 3b. step with NULL st -> (0, ERR) and *out_consumed = 0
            t0 = 42
            mem64[stack + frame.consumed] = t0
            a0 = 0
            a1 = 0
            a2 = 0
            a3 = 0
            a4 = 0
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            t0 = deflate.DEFLATE_STREAM_ERR
            if r1 ~= t0 then
                a0 = 52
                invoke fail_code
            end
            t0 = mem64[stack + frame.consumed]
            if t0 ~= 0 then
                a0 = 53
                invoke fail_code
            end

            // 3c. dst == NULL, dst_cap == 0 with empty streams (stored, fixed, zlib) + NULL out_consumed
            a0 = s_st
            addr.near @a1, win_buf
            invoke deflate.stream_init
            a0 = s_st
            addr.near @a1, vec_c_empty_stored
            a2 = LEN_c_empty_stored
            a3 = 0
            a4 = 0
            a5 = 0                      // NULL out_consumed
            invoke deflate.stream_step
            if r0 ~= 0 then
                a0 = 54
                invoke fail_code
            end
            if r1 ~= deflate.DEFLATE_STREAM_DONE then
                a0 = 55
                invoke fail_code
            end

            a0 = s_st
            addr.near @a1, win_buf
            invoke deflate.stream_init
            a0 = s_st
            addr.near @a1, vec_c_empty_fixed
            a2 = LEN_c_empty_fixed
            a3 = 0
            a4 = 0
            a5 = 0
            invoke deflate.stream_step
            if r1 ~= deflate.DEFLATE_STREAM_DONE then
                a0 = 56
                invoke fail_code
            end

            a0 = s_st
            addr.near @a1, win_buf
            invoke deflate.zlib_stream_init
            a0 = s_st
            addr.near @a1, vec_c_zlib_empty
            a2 = LEN_c_zlib_empty
            a3 = 0
            a4 = 0
            a5 = 0
            invoke deflate.stream_step
            if r1 ~= deflate.DEFLATE_STREAM_DONE then
                a0 = 57
                invoke fail_code
            end

            // 3d. src == NULL, src_len == 0 draining pending match!
            a0 = s_st
            addr.near @a1, win_buf
            invoke deflate.stream_init
            // First step: feed full c_match with dst_cap = 10 -> emits 10 bytes, pauses in MATCH_COPY with NEED_OUT
            a0 = s_st
            addr.near @a1, vec_c_match
            a2 = LEN_c_match
            addr.near @a3, accum_buf
            a4 = 10
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            if r0 ~= 10 then
                a0 = 58
                invoke fail_code
            end
            if r1 ~= deflate.DEFLATE_STREAM_NEED_OUT then
                a0 = 59
                invoke fail_code
            end
            s_off = 10
            // Second step: src == NULL, src_len == 0, dst_cap = 50 -> drains 50 more bytes of pending match!
            a0 = s_st
            a1 = 0
            a2 = 0
            addr.near @a3, accum_buf
            a3 += s_off
            a4 = 50
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            if r0 ~= 50 then
                a0 = 60
                invoke fail_code
            end
            if r1 ~= deflate.DEFLATE_STREAM_NEED_OUT then
                a0 = 61
                invoke fail_code
            end
            s_off += 50
            // Third step: src == NULL, src_len == 0, dst_cap = 200 -> drains remaining 141 bytes of match!
            // (Depending on whether EOB fits in bitbuf, status is DONE or NEED_IN; feed rest if NEED_IN)
            a0 = s_st
            a1 = 0
            a2 = 0
            addr.near @a3, accum_buf
            a3 += s_off
            a4 = 200
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            if r0 ~= 141 then
                a0 = 62
                invoke fail_code
            end
            s_off += 141
            if r1 == deflate.DEFLATE_STREAM_NEED_IN then
                t0 = mem64[s_st + deflate.DeflateStream.total_in]
                a0 = s_st
                addr.near @a1, vec_c_match
                a1 += t0
                a2 = LEN_c_match
                a2 -= t0
                addr.near @a3, accum_buf
                a3 += s_off
                a4 = 64
                a5 = 0
                invoke deflate.stream_step
            end
            if r1 ~= deflate.DEFLATE_STREAM_DONE then
                a0 = 63
                invoke fail_code
            end
            addr.near @a0, accum_buf
            addr.near @a1, vec_e_match
            a2 = LEN_e_match
            invoke byte_eq
            if r0 ~= 1 then
                a0 = 64
                invoke fail_code
            end

            // ---- 4. Corrupt streams -> sticky DEFLATE_STREAM_ERR ----
            addr.near @a0, vec_bad_btype3
            a1 = LEN_bad_btype3
            a2 = 0
            a3 = 70
            invoke check_corrupt

            addr.near @a0, vec_bad_nlen
            a1 = LEN_bad_nlen
            a2 = 0
            a3 = 71
            invoke check_corrupt

            addr.near @a0, vec_bad_dist
            a1 = LEN_bad_dist
            a2 = 0
            a3 = 72
            invoke check_corrupt

            addr.near @a0, vec_bad_no_eob
            a1 = LEN_bad_no_eob
            a2 = 0
            a3 = 73
            invoke check_corrupt

            addr.near @a0, vec_bad_rle16
            a1 = LEN_bad_rle16
            a2 = 0
            a3 = 74
            invoke check_corrupt

            addr.near @a0, vec_bad_zhdr
            a1 = LEN_bad_zhdr
            a2 = 1
            a3 = 75
            invoke check_corrupt

            addr.near @a0, vec_bad_zadler
            a1 = LEN_bad_zadler
            a2 = 1
            a3 = 76
            invoke check_corrupt

            // ---- 5. Decompression bomb early abort at 256B budget + clean reinit ----
            a0 = s_st
            addr.near @a1, win_buf
            invoke deflate.stream_init
            a0 = s_st
            addr.near @a1, vec_c_bomb
            a2 = LEN_c_bomb
            addr.near @a3, small_out_buf
            a4 = 256
            addr_stack @a5, frame.consumed
            invoke deflate.stream_step
            if r0 ~= 256 then
                a0 = 80
                invoke fail_code
            end
            if r1 ~= deflate.DEFLATE_STREAM_NEED_OUT then
                a0 = 81
                invoke fail_code
            end
            t0 = mem64[s_st + deflate.DeflateStream.total_out]
            if t0 ~= 256 then
                a0 = 82
                invoke fail_code
            end
            // Abort bomb cleanly and reinit same DeflateStream for a valid zlib stream!
            addr.near @a0, vec_c_zlib
            a1 = LEN_c_zlib
            addr.near @a2, vec_e_zlib
            a3 = LEN_e_zlib
            movi @a4, (1 << 48) | (64 << 24) | 17
            a5 = 83
            invoke run_schedule

            // ---- 6. zlib_decompress_bounded (#81): valid, overflow, 100 KiB zero-bomb, corrupt ----
            // 6a. Valid zlib stream with max_ratio=20 -> exact length & bytes
            addr.near @a0, vec_c_zlib
            a1 = LEN_c_zlib
            addr.near @a2, accum_buf
            movi @a3, LEN_e_zlib
            a4 = 20
            addr.near @a5, bounded_scratch
            invoke deflate.zlib_decompress_bounded
            movi @t0, LEN_e_zlib
            if r0 ~= t0 then
                a0 = 90
                invoke fail_code
            end
            addr.near @a0, accum_buf
            addr.near @a1, vec_e_zlib
            movi @a2, LEN_e_zlib
            invoke byte_eq
            if r0 ~= 1 then
                a0 = 91
                invoke fail_code
            end

            // 6b. Output capacity too small (LEN_e_zlib - 1) -> ERR_OVERFLOW (-2)
            addr.near @a0, vec_c_zlib
            a1 = LEN_c_zlib
            addr.near @a2, accum_buf
            movi @a3, LEN_e_zlib - 1
            a4 = 20
            addr.near @a5, bounded_scratch
            invoke deflate.zlib_decompress_bounded
            t0 = deflate.ERR_OVERFLOW
            if r0 ~= t0 then
                a0 = 92
                invoke fail_code
            end

            // 6c. 100 KiB all-zeros decompression bomb under max_ratio=20 -> ERR_BOMB (-3)
            addr.near @a0, vec_c_zlib_bomb100k
            a1 = LEN_c_zlib_bomb100k
            addr.near @a2, accum_buf
            movi @a3, 102400
            a4 = 20
            addr.near @a5, bounded_scratch
            invoke deflate.zlib_decompress_bounded
            t0 = deflate.ERR_BOMB
            if r0 ~= t0 then
                a0 = 93
                invoke fail_code
            end

            // 6d. Same 100 KiB stream with max_ratio=0 (disabled) -> succeeds with 102400 bytes
            addr.near @a0, vec_c_zlib_bomb100k
            a1 = LEN_c_zlib_bomb100k
            addr.near @a2, accum_buf
            movi @a3, 102400
            a4 = 0
            addr.near @a5, bounded_scratch
            invoke deflate.zlib_decompress_bounded
            movi @t0, 102400
            if r0 ~= t0 then
                a0 = 94
                invoke fail_code
            end

            // 6e. Corrupt Adler-32 trailer -> ERR_INVALID (-1)
            addr.near @a0, vec_bad_zadler
            a1 = LEN_bad_zadler
            addr.near @a2, accum_buf
            movi @a3, 4096
            a4 = 20
            addr.near @a5, bounded_scratch
            invoke deflate.zlib_decompress_bounded
            t0 = deflate.ERR_INVALID
            if r0 ~= t0 then
                a0 = 95
                invoke fail_code
            end

            a0 = 0
            invoke linux.exit
        end
        ret
    end

align 0x1000
text_end:
rw_start:
align 16
stream_st:     fill deflate.DeflateStream.SIZE, 0
align 16
win_buf:       fill deflate.DEFLATE_WINDOW_BYTES, 0
align 16
bounded_scratch: fill deflate.BOUNDED_SCRATCH_BYTES, 0
align 16
small_out_buf: fill 4096, 0
align 16
accum_buf:     fill 106496, 0
file_end:
mem_end:
EOF

for target in aapcs64 sysv_x64; do
    bin="$TMP/stream_rt_${target}"
    ./sapphire build --target "$target" "$TMP/stream_rt.asm" -o "$bin"
    chmod +x "$bin"
    if [ "$target" = "aapcs64" ]; then
        run_a64 "$bin"
    else
        run_x64 "$bin"
    fi
    echo "PASS: Streaming DEFLATE/zlib runtime suite passed on $target!"
done

echo "=== ALL STREAMING DEFLATE/zlib TESTS PASSED ON BOTH aapcs64 AND sysv_x64! ==="
