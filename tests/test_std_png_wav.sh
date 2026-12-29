#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_png_wav.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only Zero-Byte & Layer 1 Freestanding Checks (aapcs64 + sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/image/png.hydro" as png
import "std/audio/wav.hydro" as wav
EOF

for target in aapcs64 sysv_x64; do
    ./sapphire build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

# Verify Layer 1 freestanding:
# - std/audio/wav.hydro: zero imports, zero svc/syscall
# - std/image/png.hydro: imports Layer 0 image/types.asm and deflate.asm ONLY, zero svc/syscall
if grep -qE '^\s*import\b' std/audio/wav.hydro; then
    echo "FAIL: std/audio/wav.hydro must have zero imports"
    exit 1
fi
non_allowed=$(grep -E '^\s*import\b' std/image/png.hydro | grep -v 'image/types\.asm' | grep -v 'compress/deflate\.hydro' || true)
if [ -n "$non_allowed" ]; then
    echo "FAIL: std/image/png.hydro imports something other than types.asm and deflate.hydro: $non_allowed"
    exit 1
fi
for f in std/image/png.hydro std/audio/wav.hydro; do
    if grep -qE '(^|[^a-zA-Z0-9_])(svc|syscall)([^a-zA-Z0-9_]|$)' "$f"; then
        echo "FAIL: $f contains svc/syscall (must be Layer 1 freestanding)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64, and both modules are 100% Layer 1 freestanding!"

echo "=== 2. Dual-Arch Contract & Advise Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_all.asm" <<'EOF'
import "std/compress/deflate.hydro" as deflate
import "std/image/png.hydro" as png
import "std/audio/wav.hydro" as wav

org 0x400000

emit deflate.rodata
emit deflate.text
emit png.text
emit wav.text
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

echo "=== 3. Generating Python Reference Vectors (PNG all 5 color types & filters + WAV) ==="
python3 - "$TMP" <<'PYEOF'
import os, sys, zlib, struct, wave, io

tmp = sys.argv[1]
PNG_SIG = b"\x89PNG\r\n\x1a\n"

def make_chunk(ctype: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(ctype + data) & 0xffffffff
    return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)

def paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c

def filter_scanlines(rows: list[bytes], bpp: int, filters: list[int]) -> bytes:
    out = bytearray()
    prev = bytes(len(rows[0]))
    for y, row in enumerate(rows):
        f = filters[y]
        out.append(f)
        stride = len(row)
        for x in range(stride):
            raw = row[x]
            a = row[x - bpp] if x >= bpp else 0
            b = prev[x] if y > 0 else 0
            c = prev[x - bpp] if (y > 0 and x >= bpp) else 0
            if f == 0:
                val = raw
            elif f == 1:
                val = (raw - a) & 0xff
            elif f == 2:
                val = (raw - b) & 0xff
            elif f == 3:
                val = (raw - ((a + b) >> 1)) & 0xff
            elif f == 4:
                val = (raw - paeth(a, b, c)) & 0xff
            else:
                val = raw
            out.append(val)
        prev = row
    return bytes(out)

def build_png(w, h, color_type, rows, bpp, filters, plte=None, trns=None, split_idat=False, add_text=False):
    ihdr = struct.pack(">IIBBBBB", w, h, 8, color_type, 0, 0, 0)
    raw = filter_scanlines(rows, bpp, filters)
    zdata = zlib.compress(raw, level=6)
    chunks = [PNG_SIG, make_chunk(b"IHDR", ihdr)]
    if add_text:
        chunks.append(make_chunk(b"tEXt", b"Comment\x00SapphirePNG"))
    if plte is not None:
        chunks.append(make_chunk(b"PLTE", plte))
    if trns is not None:
        chunks.append(make_chunk(b"tRNS", trns))
    if split_idat and len(zdata) > 4:
        mid = len(zdata) // 2
        chunks.append(make_chunk(b"IDAT", zdata[:mid]))
        chunks.append(make_chunk(b"IDAT", zdata[mid:]))
    else:
        chunks.append(make_chunk(b"IDAT", zdata))
    chunks.append(make_chunk(b"IEND", b""))
    return b"".join(chunks)

lens = []
def write_vec(name: str, data: bytes):
    with open(os.path.join(tmp, f"{name}.bin"), "wb") as f:
        f.write(data)
    lens.append(f"LEN_{name} = {len(data)}")

# 1) RGBA (color_type=6), 7x5, ALL 5 filter types (0,1,2,3,4), split across 2 IDAT chunks + tEXt chunk
w6, h6 = 7, 5
rows6 = []
exp6 = bytearray()
for y in range(h6):
    row = bytearray()
    for x in range(w6):
        r = (x * 37 + y * 53 + 11) & 0xff
        g = (x * 71 + y * 19 + 43) & 0xff
        b = (x * 13 + y * 97 + 128) & 0xff
        a = (255 - x * 20 - y * 15) & 0xff
        row.extend([r, g, b, a])
        exp6.extend([r, g, b, a])
    rows6.append(bytes(row))
png_rgba = build_png(w6, h6, 6, rows6, 4, [0, 1, 2, 3, 4], split_idat=True, add_text=True)
write_vec("png_rgba", png_rgba)
write_vec("exp_rgba", bytes(exp6))

# 2) RGB (color_type=2), 5x4, filters [1, 4, 2, 3]
w2, h2 = 5, 4
rows2 = []
exp2 = bytearray()
for y in range(h2):
    row = bytearray()
    for x in range(w2):
        r = (x * 50 + y * 10) & 0xff
        g = (200 - x * 30 + y * 25) & 0xff
        b = (x * 17 + y * 61 + 5) & 0xff
        row.extend([r, g, b])
        exp2.extend([r, g, b, 255])
    rows2.append(bytes(row))
png_rgb = build_png(w2, h2, 2, rows2, 3, [1, 4, 2, 3])
write_vec("png_rgb", png_rgb)
write_vec("exp_rgb", bytes(exp2))

# 3) Grayscale (color_type=0), 6x3, filters [0, 3, 4]
w0, h0 = 6, 3
rows0 = []
exp0 = bytearray()
for y in range(h0):
    row = bytearray()
    for x in range(w0):
        g = (x * 41 + y * 73 + 7) & 0xff
        row.append(g)
        exp0.extend([g, g, g, 255])
    rows0.append(bytes(row))
png_gray = build_png(w0, h0, 0, rows0, 1, [0, 3, 4])
write_vec("png_gray", png_gray)
write_vec("exp_gray", bytes(exp0))

# 4) Grayscale+Alpha (color_type=4), 4x4, filters [2, 1, 4, 3]
w4, h4 = 4, 4
rows4 = []
exp4 = bytearray()
for y in range(h4):
    row = bytearray()
    for x in range(w4):
        g = (x * 60 + y * 20 + 15) & 0xff
        a = (x * 33 + y * 44 + 80) & 0xff
        row.extend([g, a])
        exp4.extend([g, g, g, a])
    rows4.append(bytes(row))
png_ga = build_png(w4, h4, 4, rows4, 2, [2, 1, 4, 3])
write_vec("png_ga", png_ga)
write_vec("exp_ga", bytes(exp4))

# 5) Indexed PLTE + tRNS (color_type=3), 5x3, 8 palette entries, 4 tRNS entries (rest default 255)
w3, h3 = 5, 3
palette = [
    (255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 0),
    (255, 0, 255), (0, 255, 255), (128, 64, 32), (240, 240, 240),
]
plte_bytes = b"".join(bytes(rgb) for rgb in palette)
trns_bytes = bytes([0, 64, 128, 192])  # entries 4..7 default to 255
rows3 = []
exp3 = bytearray()
for y in range(h3):
    row = bytearray()
    for x in range(w3):
        idx = (y * w3 + x) % len(palette)
        row.append(idx)
        r, g, b = palette[idx]
        a = trns_bytes[idx] if idx < len(trns_bytes) else 255
        exp3.extend([r, g, b, a])
    rows3.append(bytes(row))
png_idx = build_png(w3, h3, 3, rows3, 1, [0, 1, 4], plte=plte_bytes, trns=trns_bytes)
write_vec("png_idx", png_idx)
write_vec("exp_idx", bytes(exp3))

# Corrupt PNG vectors:
# a) Bad signature
bad_sig = bytearray(png_rgba)
bad_sig[0] = 0x00
write_vec("png_bad_sig", bytes(bad_sig))

# b) Bad CRC (flip a bit in last byte of IHDR CRC at offset 8 + 4 + 4 + 13 + 3 = 32)
bad_crc = bytearray(png_rgba)
bad_crc[32] ^= 0x01
write_vec("png_bad_crc", bytes(bad_crc))

# c) Invalid filter byte = 5
ihdr_1x1 = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0)
bad_filt_z = zlib.compress(bytes([5, 10, 20, 30, 40]))
png_bad_filt = PNG_SIG + make_chunk(b"IHDR", ihdr_1x1) + make_chunk(b"IDAT", bad_filt_z) + make_chunk(b"IEND", b"")
write_vec("png_bad_filt", png_bad_filt)

# d) Truncated PNG
write_vec("png_bad_trunc", png_rgba[:40])

# ---- WAV test vectors ----
# 1) Canonical 16-bit stereo 44100 Hz WAV via Python wave module
buf = io.BytesIO()
pcm1 = struct.pack("<8h", 0, 1000, -1000, 32767, -32768, 12345, -12345, 42)  # 4 stereo frames = 16 bytes
with wave.open(buf, "wb") as wf:
    wf.setnchannels(2)
    wf.setsampwidth(2)
    wf.setframerate(44100)
    wf.writeframes(pcm1)
wav_canon = buf.getvalue()
write_vec("wav_canon", wav_canon)

# 2) WAV with odd-sized JUNK chunk (7 bytes + 1 pad byte) before data!
#    Build from wav_canon by inserting JUNK chunk right before "data"
data_idx = wav_canon.index(b"data")
junk_chunk = b"JUNK" + struct.pack("<I", 7) + b"1234567\x00"
wav_junk_body = wav_canon[8:data_idx] + junk_chunk + wav_canon[data_idx:]
wav_junk = b"RIFF" + struct.pack("<I", len(wav_junk_body)) + wav_junk_body
write_vec("wav_junk", wav_junk)

# 3) IEEE Float 32-bit mono 48000 Hz WAV (3 frames = 12 bytes)
flt_pcm = struct.pack("<3f", 0.0, 0.5, -0.5)
flt_body = (
    b"WAVE"
    + b"fmt " + struct.pack("<IHHIIHH", 16, 3, 1, 48000, 48000 * 4, 4, 32)
    + b"data" + struct.pack("<I", len(flt_pcm)) + flt_pcm
)
wav_float = b"RIFF" + struct.pack("<I", len(flt_body)) + flt_body
write_vec("wav_float", wav_float)

# 4) Corrupt WAVs
bad_wav_sig = b"XXXX" + wav_canon[4:]
write_vec("wav_bad_sig", bad_wav_sig)
write_vec("wav_bad_trunc", wav_canon[:-4])

with open(os.path.join(tmp, "vecs.inc"), "w") as f:
    f.write("\n".join(lens) + "\n")

print(f"Generated PNG vectors (rgba={len(png_rgba)}B, rgb={len(png_rgb)}B, gray={len(png_gray)}B, ga={len(png_ga)}B, idx={len(png_idx)}B) and WAV vectors (canon={len(wav_canon)}B, junk={len(wav_junk)}B, float={len(wav_float)}B)")
PYEOF

echo "=== 4. Building & Running Dual-Arch Freestanding W^X ELF64 Test Binaries ==="
cat > "$TMP/driver.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/compress/deflate.hydro" as deflate
import "std/image/types.asm" as it
import "std/image/png.hydro" as png
import "std/audio/wav.hydro" as wav

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit deflate.rodata
emit deflate.text
emit png.text
emit wav.text
emit linux.text

$(cat "$TMP/vecs.inc")

align 16
vec_png_rgba:      incbin "$TMP/png_rgba.bin"
vec_exp_rgba:      incbin "$TMP/exp_rgba.bin"
vec_png_rgb:       incbin "$TMP/png_rgb.bin"
vec_exp_rgb:       incbin "$TMP/exp_rgb.bin"
vec_png_gray:      incbin "$TMP/png_gray.bin"
vec_exp_gray:      incbin "$TMP/exp_gray.bin"
vec_png_ga:        incbin "$TMP/png_ga.bin"
vec_exp_ga:        incbin "$TMP/exp_ga.bin"
vec_png_idx:       incbin "$TMP/png_idx.bin"
vec_exp_idx:       incbin "$TMP/exp_idx.bin"
vec_png_bad_sig:   incbin "$TMP/png_bad_sig.bin"
vec_png_bad_crc:   incbin "$TMP/png_bad_crc.bin"
vec_png_bad_filt:  incbin "$TMP/png_bad_filt.bin"
vec_png_bad_trunc: incbin "$TMP/png_bad_trunc.bin"

vec_wav_canon:     incbin "$TMP/wav_canon.bin"
vec_wav_junk:      incbin "$TMP/wav_junk.bin"
vec_wav_float:     incbin "$TMP/wav_float.bin"
vec_wav_bad_sig:   incbin "$TMP/wav_bad_sig.bin"
vec_wav_bad_trunc: incbin "$TMP/wav_bad_trunc.bin"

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

// dump_chunk(buf: *const u8, len: usize) -> writes 4-byte LE len + bytes to stdout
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

// check_png_ok(src, slen, exp_ptr, exp_len, meta_packed, err_code)
// meta_packed = (channels << 32) | (height << 16) | width
align 16
check_png_ok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let s_exp @ abi.s0, s_elen @ abi.s1, s_meta @ abi.s2, s_err @ abi.s3, s_out @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_exp = a2
            s_elen = a3
            s_meta = a4
            s_err = a5
            addr.near @s_out, rgba_buf
            addr.near @t1, png_dd
            mem64[t1 + it.DecodeDesc.src] = a0
            mem64[t1 + it.DecodeDesc.src_len] = a1
            mem64[t1 + it.DecodeDesc.dst] = s_out
            movi @t0, 16384
            mem64[t1 + it.DecodeDesc.dst_capacity] = t0
            addr.near @t0, scratch_buf
            mem64[t1 + it.DecodeDesc.scratch_ptr] = t0
            movi @t0, 65536
            mem64[t1 + it.DecodeDesc.scratch_len] = t0
            addr.near @t0, png_info
            mem64[t1 + it.DecodeDesc.info_out] = t0
            t0 = it.FMT_RGBA8
            mem32[t1 + it.DecodeDesc.desired_format] = t0:32
            a0 = t1
            invoke png.decode
            if r0 ~= 0 then
                a0 = s_err
                invoke fail_code
            end

            // Verify ImageInfo fields
            addr.near @a4, png_info
            t0:32 = mem32[a4 + it.ImageInfo.width]
            t1 = s_meta
            t1 &= 0xffff
            if t0 ~= t1 then
                a0 = s_err
                a0 += 100
                invoke fail_code
            end
            t0:32 = mem32[a4 + it.ImageInfo.height]
            t1 = s_meta
            t1 >>= 16
            t1 &= 0xffff
            if t0 ~= t1 then
                a0 = s_err
                a0 += 101
                invoke fail_code
            end
            t0 = mem8[a4 + it.ImageInfo.bit_depth]
            if t0 ~= 8 then
                a0 = s_err
                a0 += 102
                invoke fail_code
            end

            // Verify exact RGBA8 pixels
            a0 = s_out
            a1 = s_exp
            a2 = s_elen
            invoke byte_eq
            if r0 ~= 1 then
                a0 = s_err
                a0 += 104
                invoke fail_code
            end
        end
        ret
    end

align 16
check_png_fail:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let s_err @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_err = a3
            addr.near @t1, png_dd
            mem64[t1 + it.DecodeDesc.src] = a0
            mem64[t1 + it.DecodeDesc.src_len] = a1
            addr.near @t0, rgba_buf
            mem64[t1 + it.DecodeDesc.dst] = t0
            mem64[t1 + it.DecodeDesc.dst_capacity] = a2
            addr.near @t0, scratch_buf
            mem64[t1 + it.DecodeDesc.scratch_ptr] = t0
            movi @t0, 65536
            mem64[t1 + it.DecodeDesc.scratch_len] = t0
            addr.near @t0, png_info
            mem64[t1 + it.DecodeDesc.info_out] = t0
            t0 = it.FMT_RGBA8
            mem32[t1 + it.DecodeDesc.desired_format] = t0:32
            a0 = t1
            invoke png.decode
            if r0 == 0 then
                a0 = s_err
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
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2

        frame save abi.lr, align 16
            // 1. Decode RGBA (color_type=6, 7x5, all 5 filters, 2 IDAT chunks + tEXt)
            addr.near @a0, vec_png_rgba
            a1 = LEN_png_rgba
            addr.near @a2, vec_exp_rgba
            a3 = LEN_exp_rgba
            movi @a4, (6 << 32) | (5 << 16) | 7
            a5 = 1
            invoke check_png_ok

            // 2. Decode RGB (color_type=2, 5x4)
            addr.near @a0, vec_png_rgb
            a1 = LEN_png_rgb
            addr.near @a2, vec_exp_rgb
            a3 = LEN_exp_rgb
            movi @a4, (2 << 32) | (4 << 16) | 5
            a5 = 2
            invoke check_png_ok

            // 3. Decode Grayscale (color_type=0, 6x3)
            addr.near @a0, vec_png_gray
            a1 = LEN_png_gray
            addr.near @a2, vec_exp_gray
            a3 = LEN_exp_gray
            movi @a4, (0 << 32) | (3 << 16) | 6
            a5 = 3
            invoke check_png_ok

            // 4. Decode Grayscale+Alpha (color_type=4, 4x4)
            addr.near @a0, vec_png_ga
            a1 = LEN_png_ga
            addr.near @a2, vec_exp_ga
            a3 = LEN_exp_ga
            movi @a4, (4 << 32) | (4 << 16) | 4
            a5 = 4
            invoke check_png_ok

            // 5. Decode Indexed PLTE+tRNS (color_type=3, 5x3)
            addr.near @a0, vec_png_idx
            a1 = LEN_png_idx
            addr.near @a2, vec_exp_idx
            a3 = LEN_exp_idx
            movi @a4, (3 << 32) | (3 << 16) | 5
            a5 = 5
            invoke check_png_ok

            // 6. Corrupt PNG rejections (must return != 0)
            addr.near @a0, vec_png_bad_sig
            a1 = LEN_png_bad_sig
            movi @a2, 16384
            a3 = 10
            invoke check_png_fail

            addr.near @a0, vec_png_bad_crc
            a1 = LEN_png_bad_crc
            movi @a2, 16384
            a3 = 11
            invoke check_png_fail

            addr.near @a0, vec_png_bad_filt
            a1 = LEN_png_bad_filt
            movi @a2, 16384
            a3 = 12
            invoke check_png_fail

            addr.near @a0, vec_png_bad_trunc
            a1 = LEN_png_bad_trunc
            movi @a2, 16384
            a3 = 13
            invoke check_png_fail

            // Insufficient dst_cap (4 bytes for 7x5 RGBA = 140 bytes)
            addr.near @a0, vec_png_rgba
            a1 = LEN_png_rgba
            a2 = 4
            a3 = 14
            invoke check_png_fail

            // 7. encode(vec_exp_rgba, 7, 5) -> round-trip decode + dump to stdout for Python verification!
            addr.near @p0, png_ed
            addr.near @t0, vec_exp_rgba
            mem64[p0 + it.EncodeDesc.src] = t0
            addr.near @t0, enc_buf
            mem64[p0 + it.EncodeDesc.dst] = t0
            movi @t0, 16384
            mem64[p0 + it.EncodeDesc.dst_capacity] = t0
            addr.near @t0, scratch_buf
            mem64[p0 + it.EncodeDesc.scratch_ptr] = t0
            movi @t0, 65536
            mem64[p0 + it.EncodeDesc.scratch_len] = t0
            addr.near @t0, png_out_len
            mem64[p0 + it.EncodeDesc.out_bytes] = t0
            t0 = 7
            mem32[p0 + it.EncodeDesc.width] = t0:32
            t0 = 5
            mem32[p0 + it.EncodeDesc.height] = t0:32
            t0 = it.FMT_RGBA8
            mem32[p0 + it.EncodeDesc.src_format] = t0:32
            a0 = p0
            invoke png.encode
            if r0 ~= 0 then
                a0 = 20
                invoke fail_code
            end
            addr.near @t0, png_out_len
            p1 = mem64[t0]      // encoded PNG length

            // Round-trip decode our own encoded PNG
            addr.near @a0, enc_buf
            a1 = p1
            addr.near @a2, vec_exp_rgba
            a3 = LEN_exp_rgba
            movi @a4, (6 << 32) | (5 << 16) | 7
            a5 = 21
            invoke check_png_ok

            // Chunk 0 on stdout: encoded PNG bytes
            addr.near @a0, enc_buf
            a1 = p1
            invoke dump_chunk

            // 8. WAV parse tests
            // 8a. Canonical 16-bit stereo 44100 Hz (4 frames, data_off=44, data_len=16)
            addr.near @a0, vec_wav_canon
            a1 = LEN_wav_canon
            addr.near @a2, wav_info
            invoke wav.parse
            if r0 ~= 1 then
                a0 = 30
                invoke fail_code
            end
            addr.near @p0, wav_info
            t0 = mem16[p0 + wav.WavInfo.audio_fmt]
            if t0 ~= wav.WAV_FMT_PCM then
                a0 = 31
                invoke fail_code
            end
            t0 = mem16[p0 + wav.WavInfo.channels]
            if t0 ~= 2 then
                a0 = 32
                invoke fail_code
            end
            t0 = mem16[p0 + wav.WavInfo.bits_per_sample]
            if t0 ~= 16 then
                a0 = 33
                invoke fail_code
            end
            t0 = mem32[p0 + wav.WavInfo.sample_rate]
            movi @t1, 44100
            if t0 ~= t1 then
                a0 = 34
                invoke fail_code
            end
            t0 = mem32[p0 + wav.WavInfo.num_frames]
            if t0 ~= 4 then
                a0 = 35
                invoke fail_code
            end
            t0 = mem64[p0 + wav.WavInfo.data_off]
            if t0 ~= 44 then
                a0 = 36
                invoke fail_code
            end
            t0 = mem64[p0 + wav.WavInfo.data_len]
            if t0 ~= 16 then
                a0 = 37
                invoke fail_code
            end

            // 8b. WAV with odd-sized JUNK chunk (7B + 1 pad = 16B total) before data -> data_off = 44 + 16 = 60
            addr.near @a0, vec_wav_junk
            a1 = LEN_wav_junk
            addr.near @a2, wav_info
            invoke wav.parse
            if r0 ~= 1 then
                a0 = 38
                invoke fail_code
            end
            addr.near @p0, wav_info
            t0 = mem32[p0 + wav.WavInfo.num_frames]
            if t0 ~= 4 then
                a0 = 39
                invoke fail_code
            end
            t0 = mem64[p0 + wav.WavInfo.data_off]
            if t0 ~= 60 then
                a0 = 40
                invoke fail_code
            end
            t0 = mem64[p0 + wav.WavInfo.data_len]
            if t0 ~= 16 then
                a0 = 41
                invoke fail_code
            end

            // 8c. IEEE Float 32-bit mono 48000 Hz (3 frames, data_len=12)
            addr.near @a0, vec_wav_float
            a1 = LEN_wav_float
            addr.near @a2, wav_info
            invoke wav.parse
            if r0 ~= 1 then
                a0 = 42
                invoke fail_code
            end
            addr.near @p0, wav_info
            t0 = mem16[p0 + wav.WavInfo.audio_fmt]
            if t0 ~= wav.WAV_FMT_IEEE_FLOAT then
                a0 = 43
                invoke fail_code
            end
            t0 = mem16[p0 + wav.WavInfo.channels]
            if t0 ~= 1 then
                a0 = 44
                invoke fail_code
            end
            t0 = mem16[p0 + wav.WavInfo.bits_per_sample]
            if t0 ~= 32 then
                a0 = 45
                invoke fail_code
            end
            t0 = mem32[p0 + wav.WavInfo.sample_rate]
            movi @t1, 48000
            if t0 ~= t1 then
                a0 = 46
                invoke fail_code
            end
            t0 = mem32[p0 + wav.WavInfo.num_frames]
            if t0 ~= 3 then
                a0 = 47
                invoke fail_code
            end

            // 8d. Corrupt WAV rejections
            addr.near @a0, vec_wav_bad_sig
            a1 = LEN_wav_bad_sig
            addr.near @a2, wav_info
            invoke wav.parse
            if r0 ~= 0 then
                a0 = 48
                invoke fail_code
            end

            addr.near @a0, vec_wav_bad_trunc
            a1 = LEN_wav_bad_trunc
            addr.near @a2, wav_info
            invoke wav.parse
            if r0 ~= 0 then
                a0 = 49
                invoke fail_code
            end

            // 9. write_header: error cases + canonical 44-byte header + 4 stereo frames dumped to stdout
            addr.near @a0, wav_out_buf
            a1 = 43
            movi @a2, 44100
            a3 = 2
            a4 = 16
            a5 = 4
            invoke wav.write_header
            if r0 ~= 0 then
                a0 = 50
                invoke fail_code
            end
            if r1 ~= 0 then
                a0 = 51
                invoke fail_code
            end

            addr.near @a0, wav_out_buf
            a1 = 256
            movi @a2, 44100
            a3 = 2
            a4 = 16
            a5 = 4
            invoke wav.write_header
            if r0 ~= 44 then
                a0 = 52
                invoke fail_code
            end
            if r1 ~= 1 then
                a0 = 53
                invoke fail_code
            end

            // Append 16 bytes of PCM payload from vec_wav_canon[44..60]
            addr.near @p0, wav_out_buf
            p0 += 44
            addr.near @p1, vec_wav_canon
            p1 += 44
            a0 = 0
            while a0 <u 16 do
                t0 = mem8[p1 + a0]
                mem8[p0 + a0] = t0
                a0 += 1
            end

            // Chunk 1 on stdout: 60-byte generated WAV file for Python wave.open verification
            addr.near @a0, wav_out_buf
            a1 = 60
            invoke dump_chunk

            // 10. mix_pcm_i16 saturation & gain_q15 tests
            // dst = [30000, -30000, 1000, -500]
            // src = [20000, -20000, 2000, 1000]
            // Pass 1: gain_q15 = 32768 (1.0x) ->
            //   30000 + 20000 = 50000 -> clamp 32767
            //   -30000 + -20000 = -50000 -> clamp -32768
            //   1000 + 2000 = 3000
            //   -500 + 1000 = 500
            addr.near @p0, pcm_dst
            addr.near @p1, pcm_src
            t0 = 30000
            mem16[p0] = t0
            t0 = -30000
            mem16[p0 + 2] = t0
            t0 = 1000
            mem16[p0 + 4] = t0
            t0 = -500
            mem16[p0 + 6] = t0

            t0 = 20000
            mem16[p1] = t0
            t0 = -20000
            mem16[p1 + 2] = t0
            t0 = 2000
            mem16[p1 + 4] = t0
            t0 = 1000
            mem16[p1 + 6] = t0

            a0 = p0
            a1 = p1
            a2 = 4
            movi @a3, 32768
            invoke wav.mix_pcm_i16

            t0 = smem16[p0]
            t1 = 32767
            if t0 ~= t1 then
                a0 = 60
                invoke fail_code
            end
            t0 = smem16[p0 + 2]
            t1 = -32768
            if t0 ~= t1 then
                a0 = 61
                invoke fail_code
            end
            t0 = smem16[p0 + 4]
            t1 = 3000
            if t0 ~= t1 then
                a0 = 62
                invoke fail_code
            end
            t0 = smem16[p0 + 6]
            t1 = 500
            if t0 ~= t1 then
                a0 = 63
                invoke fail_code
            end

            // Pass 2: gain_q15 = 16384 (0.5x) on dst[2]=3000, dst[3]=500 with src[2]=2000, src[3]=1000
            //   3000 + (2000 * 16384 >> 15) = 3000 + 1000 = 4000
            //   500 + (1000 * 16384 >> 15) = 500 + 500 = 1000
            a0 = p0
            a0 += 4
            a1 = p1
            a1 += 4
            a2 = 2
            movi @a3, 16384
            invoke wav.mix_pcm_i16

            t0 = smem16[p0 + 4]
            t1 = 4000
            if t0 ~= t1 then
                a0 = 64
                invoke fail_code
            end
            t0 = smem16[p0 + 6]
            t1 = 1000
            if t0 ~= t1 then
                a0 = 65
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
png_info:         fill it.ImageInfo.SIZE, 0
png_ed:           fill it.EncodeDesc.SIZE, 0
png_dd:           fill it.DecodeDesc.SIZE, 0
png_out_len:      fill 8, 0
wav_info:         fill 32, 0
pcm_dst:          fill 16, 0
pcm_src:          fill 16, 0
wav_out_buf:      fill 256, 0
rgba_buf:         fill 16384, 0
enc_buf:          fill 16384, 0
scratch_buf:      fill 65536, 0
file_end:
mem_end:
EOF

for target in aapcs64 sysv_x64; do
    bin="$TMP/driver_${target}"
    out="$TMP/out_${target}.bin"
    ./sapphire build --target "$target" "$TMP/driver.asm" -o "$bin"
    chmod +x "$bin"
    if [ "$target" = "aapcs64" ]; then
        run_a64 "$bin" > "$out"
    else
        run_x64 "$bin" > "$out"
    fi

    # Verify encoded PNG and generated WAV in Python!
    python3 - "$TMP" "$out" "$target" <<'PYEOF'
import os, sys, struct, zlib, wave, io

tmp, out_path, target = sys.argv[1], sys.argv[2], sys.argv[3]
data = open(out_path, "rb").read()
pos = 0
chunks = []
while pos < len(data):
    (clen,) = struct.unpack_from("<I", data, pos)
    pos += 4
    chunks.append(data[pos:pos + clen])
    pos += clen

assert len(chunks) == 2, f"Expected 2 stdout chunks, got {len(chunks)}"
enc_png, gen_wav = chunks

# 1. Verify encoded PNG strictly in Python (signature, IHDR, every chunk CRC, zlib, pixels, IEND)
assert enc_png[:8] == b"\x89PNG\r\n\x1a\n", "Bad PNG signature"
p = 8
ihdr = None
idat = bytearray()
saw_iend = False
while p < len(enc_png):
    (clen,) = struct.unpack_from(">I", enc_png, p)
    ctype = enc_png[p + 4:p + 8]
    cdata = enc_png[p + 8:p + 8 + clen]
    (fcrc,) = struct.unpack_from(">I", enc_png, p + 8 + clen)
    calc_crc = zlib.crc32(ctype + cdata) & 0xffffffff
    assert fcrc == calc_crc, f"CRC mismatch on {ctype}: {fcrc:#x} != {calc_crc:#x}"
    if ctype == b"IHDR":
        ihdr = struct.unpack(">IIBBBBB", cdata)
    elif ctype == b"IDAT":
        idat.extend(cdata)
    elif ctype == b"IEND":
        assert clen == 0
        saw_iend = True
    p += 12 + clen

assert ihdr == (7, 5, 8, 6, 0, 0, 0), f"Unexpected IHDR: {ihdr}"
assert saw_iend, "Missing IEND"
inflated = zlib.decompress(bytes(idat))
exp_rgba = open(os.path.join(tmp, "exp_rgba.bin"), "rb").read()
stride = 7 * 4
assert len(inflated) == 5 * (1 + stride)
def _paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)

pixels = bytearray()
prev = bytearray(stride)
bpp = 4
for y in range(5):
    off = y * (1 + stride)
    ftype = inflated[off]
    raw = inflated[off + 1:off + 1 + stride]
    cur = bytearray(stride)
    for x in range(stride):
        a = cur[x - bpp] if x >= bpp else 0
        b = prev[x]
        c = prev[x - bpp] if x >= bpp else 0
        if ftype == 0:
            cur[x] = raw[x]
        elif ftype == 1:
            cur[x] = (raw[x] + a) & 0xff
        elif ftype == 2:
            cur[x] = (raw[x] + b) & 0xff
        elif ftype == 3:
            cur[x] = (raw[x] + ((a + b) >> 1)) & 0xff
        elif ftype == 4:
            cur[x] = (raw[x] + _paeth(a, b, c)) & 0xff
        else:
            raise AssertionError(f"Unexpected filter {ftype}")
    pixels.extend(cur)
    prev = cur
assert bytes(pixels) == exp_rgba, "Encoded PNG pixel mismatch!"

# 2. Verify generated WAV using Python's wave.open
with wave.open(io.BytesIO(gen_wav), "rb") as wf:
    assert wf.getnchannels() == 2
    assert wf.getsampwidth() == 2
    assert wf.getframerate() == 44100
    assert wf.getnframes() == 4
    frames = wf.readframes(4)
    exp_pcm = open(os.path.join(tmp, "wav_canon.bin"), "rb").read()[44:]
    assert frames == exp_pcm, "Generated WAV PCM mismatch!"

print(f"PASS [{target}]: All 5 PNG color types, all 5 filters, multi-IDAT, corrupt rejections, encode ({len(enc_png)}B), parse (canon+JUNK+float), write_header ({len(gen_wav)}B via wave.open), and mix_pcm_i16 saturation verified!")
PYEOF
done

echo "=== ALL PNG & WAV TESTS PASSED ON BOTH aapcs64 AND sysv_x64! ==="
