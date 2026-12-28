#!/usr/bin/env bash
# tests/test_std_qoi.sh — Dual-arch verification of std/image/qoi.hydro
# Verifies:
#   1. 0-byte import guarantee & Layer 1 freestanding purity (no syscalls, pin-safe)
#   2. Strict dual-arch contract & pin-safety verification (sysv_x64,aapcs64 + pin rt @ r15/x28)
#   3. Dual-arch runtime verification (native sysv_x64 + qemu-aarch64) against a Python QOI
#      reference encoder/decoder across all 6 QOI opcodes, 3-ch RGB + 4-ch RGBA, bit-for-bit
#      encoder output verification, round-trip checks, and comprehensive negative/bounds tests.
set -euo pipefail
ulimit -c 0 2>/dev/null || true
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_qoi.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only Zero-Byte & Layer 1 Freestanding Checks (aapcs64 + sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/image/qoi.hydro" as qoi
EOF

for target in aapcs64 sysv_x64; do
    ./sapphire build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

non_types=$(grep -E '^\s*import\b' std/image/qoi.hydro | grep -v 'image/types\.asm' || true)
if [ -n "$non_types" ]; then
    echo "FAIL: std/image/qoi.hydro may only import Layer 0 std/image/types.asm: $non_types"
    exit 1
fi
if grep -qE '(^|[^a-zA-Z0-9_])(svc|syscall|sys_trap)([^a-zA-Z0-9_]|$)' std/image/qoi.hydro; then
    echo "FAIL: std/image/qoi.hydro contains svc/syscall/sys_trap (must be Layer 1 freestanding)"
    exit 1
fi
if sed 's://.*::' std/image/qoi.hydro | grep -qE '\b(abi\.s5|r15|x28)\b'; then
    echo "FAIL: std/image/qoi.hydro must not touch abi.s5 / r15 / x28 (must be pin-safe)"
    exit 1
fi
echo "PASS: std/image/qoi.hydro emits 0 bytes on import, has 0 imports outside Layer 0 types, 0 syscalls, and is pin-safe!"

echo "=== 2. Dual-Arch Contract & Pin-Safety Verification (sysv_x64,aapcs64 + pin rt) ==="
cat > "$TMP/check_qoi.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/image/qoi.hydro" as qoi

org 0x400000
emit qoi.text
EOF

check_out=$(./sapphire check --target sysv_x64,aapcs64 --contracts "$TMP/check_qoi.asm")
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
echo "PASS: All contracts PROVEN with 0 violated, 0 unproven, 0 findings (with pin rt) on both sysv_x64 and aapcs64!"

echo "=== 3. Generating Python QOI Reference Vectors (All 6 Opcodes, RGB+RGBA, Negatives) ==="
python3 - "$TMP" <<'PYEOF'
import os, sys, struct

tmp = sys.argv[1]

def qoi_hash(r, g, b, a):
    return (r * 3 + g * 5 + b * 7 + a * 11) & 63

def qoi_encode_ref(rgba_bytes, w, h, channels=4, colorspace=0):
    """Exact reference QOI encoder per https://qoiformat.org/qoi-specification.pdf"""
    out = bytearray(struct.pack(">4sIIBB", b"qoif", w, h, channels, colorspace))
    index = [(0, 0, 0, 0)] * 64
    pr, pg, pb, pa = 0, 0, 0, 255
    run = 0
    total = w * h
    ops_seen = set()

    for i in range(total):
        if channels == 4:
            r, g, b, a = rgba_bytes[i*4 : i*4 + 4]
        else:
            r, g, b = rgba_bytes[i*3 : i*3 + 3]
            a = 255

        if (r, g, b, a) == (pr, pg, pb, pa):
            run += 1
            if run == 62 or i == total - 1:
                out.append(0xc0 | (run - 1))
                ops_seen.add("RUN")
                run = 0
        else:
            if run > 0:
                out.append(0xc0 | (run - 1))
                ops_seen.add("RUN")
                run = 0
            hidx = qoi_hash(r, g, b, a)
            if index[hidx] == (r, g, b, a):
                out.append(hidx)
                ops_seen.add("INDEX")
            else:
                index[hidx] = (r, g, b, a)
                if a == pa:
                    vr = ((r - pr + 128) & 255) - 128
                    vg = ((g - pg + 128) & 255) - 128
                    vb = ((b - pb + 128) & 255) - 128
                    vg_r = ((vr - vg + 128) & 255) - 128
                    vg_b = ((vb - vg + 128) & 255) - 128
                    if -2 <= vr <= 1 and -2 <= vg <= 1 and -2 <= vb <= 1:
                        out.append(0x40 | ((vr + 2) << 4) | ((vg + 2) << 2) | (vb + 2))
                        ops_seen.add("DIFF")
                    elif -32 <= vg <= 31 and -8 <= vg_r <= 7 and -8 <= vg_b <= 7:
                        out.append(0x80 | (vg + 32))
                        out.append(((vg_r + 8) << 4) | (vg_b + 8))
                        ops_seen.add("LUMA")
                    else:
                        out.extend((0xfe, r, g, b))
                        ops_seen.add("RGB")
                else:
                    out.extend((0xff, r, g, b, a))
                    ops_seen.add("RGBA")
            pr, pg, pb, pa = r, g, b, a

    out.extend(b"\x00\x00\x00\x00\x00\x00\x00\x01")
    return bytes(out), ops_seen

lens = []
def write_vec(name, data):
    with open(os.path.join(tmp, f"{name}.bin"), "wb") as f:
        f.write(data)
    lens.append(f"LEN_{name} = {len(data)}")

# 1) Composite 16x16 (256 px) RGBA image exercising ALL 6 opcodes + >62 run + wraparound DIFF/LUMA + alpha
px1 = []
# 70 pixels of (0,0,0,255) -> RUN(62) + RUN(8)
px1.extend([(0, 0, 0, 255)] * 70)
# DIFF with wraparound: (0,0,0) -> (255,1,254) [dr=-1,dg=+1,db=-2] -> (0,0,255) [dr=+1,dg=-1,db=+1]
px1.append((255, 1, 254, 255))
px1.append((0, 0, 255, 255))
# LUMA: dg=+20, dr=+15 (dr-dg=-5), db=+25 (db-dg=+5)
px1.append((15, 20, 24, 255))
# LUMA negative wraparound: dg=-30, dr=-35 (dr-dg=-5), db=-24 (db-dg=+6)
px1.append((236, 246, 0, 255))
# RGB large jump (same alpha=255)
px1.append((120, 40, 210, 255))
px1.append((10, 200, 30, 255))
# RGBA alpha transitions
px1.append((10, 200, 30, 128))
px1.append((99, 88, 77, 0))
px1.append((250, 10, 180, 200))
# INDEX hits (repeat earlier seen colors)
px1.append((120, 40, 210, 255))
px1.append((99, 88, 77, 0))
px1.append((255, 1, 254, 255))
# Smooth gradient + checkerboard + alpha mix up to 240 pixels
for i in range(len(px1), 240):
    if i % 3 == 0:
        px1.append((120, 40, 210, 255))  # INDEX
    elif i % 3 == 1:
        px1.append(((i * 3) & 255, (i * 5) & 255, (i * 7) & 255, 255))
    else:
        px1.append(((i * 3 + 1) & 255, (i * 5 - 1) & 255, (i * 7 + 1) & 255, 255))
# Trailing run of 16 pixels ending on very last pixel
px1.extend([(42, 84, 126, 168)] * (256 - len(px1)))
assert len(px1) == 256
rgba1 = bytes(c for p in px1 for c in p)
qoi1, ops1 = qoi_encode_ref(rgba1, 16, 16, channels=4, colorspace=0)
assert ops1 == {"RUN", "INDEX", "DIFF", "LUMA", "RGB", "RGBA"}, f"Missing opcodes: {ops1}"
write_vec("rgba_comp", rgba1)
write_vec("qoi_comp_ref", qoi1)

# 2) 23x19 (437 px) mixed gradient + checkerboard + deterministic PRNG noise
px2 = bytearray()
state = 0x12345678
for y in range(19):
    for x in range(23):
        if y < 6:
            # Smooth gradient (DIFF / LUMA)
            r = (x * 4 + y * 3) & 255
            g = (x * 5 + y * 2) & 255
            b = (x * 3 + y * 4) & 255
            a = 255
        elif y < 12:
            # Checkerboard (INDEX)
            if (x + y) & 1:
                r, g, b, a = 240, 200, 160, 255
            else:
                r, g, b, a = 30, 60, 90, 200
        else:
            # High-entropy LCG noise (RGB / RGBA)
            state = (state * 1664525 + 1013904223) & 0xffffffff
            r = (state >> 24) & 255
            g = (state >> 16) & 255
            b = (state >> 8) & 255
            a = 255 if (state & 1) else (state & 255)
        px2.extend((r, g, b, a))
qoi2, ops2 = qoi_encode_ref(bytes(px2), 23, 19, channels=4, colorspace=0)
write_vec("rgba_mix", bytes(px2))
write_vec("qoi_mix_ref", qoi2)

# 3) Python-encoded 3-channel RGB QOI (11x7, channels=3, colorspace=0)
rgb3 = bytearray()
exp_rgba3 = bytearray()
for y in range(7):
    for x in range(11):
        if y == 0:
            r, g, b = 10, 20, 30
        elif y == 1:
            r, g, b = (10 + x) & 255, (20 + x) & 255, (30 - x) & 255
        elif y == 2:
            r, g, b = (x * 13) & 255, (x * 15) & 255, (x * 17) & 255
        elif y == 3:
            r, g, b = (10, 20, 30) if (x & 1) else (0, 0, 0)
        else:
            r, g, b = (x * 53 + y * 97) & 255, (x * 29 + y * 41) & 255, (x * 71 + y * 13) & 255
        rgb3.extend((r, g, b))
        exp_rgba3.extend((r, g, b, 255))
qoi3, ops3 = qoi_encode_ref(bytes(rgb3), 11, 7, channels=3, colorspace=0)
assert {"RUN", "INDEX", "DIFF", "LUMA", "RGB"}.issubset(ops3), f"RGB ops: {ops3}"
write_vec("qoi_rgb3", qoi3)
write_vec("exp_rgb3", bytes(exp_rgba3))

# 4) Python-encoded 4-channel RGBA linear-colorspace QOI (9x5, channels=4, colorspace=1)
rgba4 = bytearray()
for y in range(5):
    for x in range(9):
        r = (x * 27 + y * 11) & 255
        g = (x * 19 + y * 37) & 255
        b = (x * 43 + y * 7) & 255
        a = (255 - x * 25 + y * 13) & 255
        rgba4.extend((r, g, b, a))
qoi4, _ = qoi_encode_ref(bytes(rgba4), 9, 5, channels=4, colorspace=1)
write_vec("qoi_lin4", qoi4)
write_vec("exp_lin4", bytes(rgba4))

# 5) 1x1 edge cases: (0,0,0,255) and (10,20,30,40)
px_1x1_z = bytes([0, 0, 0, 255])
qoi_1x1_z, _ = qoi_encode_ref(px_1x1_z, 1, 1, channels=4, colorspace=0)
write_vec("rgba_1x1_z", px_1x1_z)
write_vec("qoi_1x1_z_ref", qoi_1x1_z)

px_1x1_c = bytes([10, 20, 30, 40])
qoi_1x1_c, _ = qoi_encode_ref(px_1x1_c, 1, 1, channels=4, colorspace=0)
write_vec("rgba_1x1_c", px_1x1_c)
write_vec("qoi_1x1_c_ref", qoi_1x1_c)

# ---- Negative / Malformed QOI Streams ----
# a) Bad magic
write_vec("bad_magic", b"qoiX" + qoi_1x1_z[4:])
# b) Truncated header (21 bytes < 22)
write_vec("bad_short", qoi_1x1_z[:21])
# c) Zero width
write_vec("bad_w0", struct.pack(">4sIIBB", b"qoif", 0, 1, 4, 0) + b"\x00"*7 + b"\x01")
# d) Zero height
write_vec("bad_h0", struct.pack(">4sIIBB", b"qoif", 1, 0, 4, 0) + b"\x00"*7 + b"\x01")
# e) Bad channels (2 and 5)
write_vec("bad_ch2", struct.pack(">4sIIBB", b"qoif", 1, 1, 2, 0) + b"\xc0" + b"\x00"*7 + b"\x01")
write_vec("bad_ch5", struct.pack(">4sIIBB", b"qoif", 1, 1, 5, 0) + b"\xc0" + b"\x00"*7 + b"\x01")
# f) Bad colorspace (2)
write_vec("bad_cs2", struct.pack(">4sIIBB", b"qoif", 1, 1, 4, 2) + b"\xc0" + b"\x00"*7 + b"\x01")
# g) Overflow dimensions (0xFFFFFFFF x 0xFFFFFFFF)
write_vec("bad_ovf", struct.pack(">4sIIBB", b"qoif", 0xffffffff, 0xffffffff, 4, 0) + b"\x00"*7 + b"\x01")
# h) Missing/corrupt end marker (last byte 0x00 instead of 0x01)
write_vec("bad_end", qoi1[:-1] + b"\x00")
# i) Truncated chunk: QOI_OP_RGB with only 2 payload bytes before end marker
write_vec("bad_trunc_rgb", struct.pack(">4sIIBB", b"qoif", 1, 1, 4, 0) + b"\xfe\x01\x02" + b"\x00"*7 + b"\x01")
# j) Truncated chunk: QOI_OP_RGBA with only 3 payload bytes before end marker
write_vec("bad_trunc_rgba", struct.pack(">4sIIBB", b"qoif", 1, 1, 4, 0) + b"\xff\x01\x02\x03" + b"\x00"*7 + b"\x01")
# k) Truncated chunk: QOI_OP_LUMA missing 2nd byte before end marker
write_vec("bad_trunc_luma", struct.pack(">4sIIBB", b"qoif", 1, 1, 4, 0) + b"\x80" + b"\x00"*7 + b"\x01")
# l) Trailing garbage byte between last chunk and end marker
write_vec("bad_trail", qoi_1x1_z[:-8] + b"\x00" + b"\x00"*7 + b"\x01")
# m) Overflowing RUN (1x1 image but RUN of 2 pixels = 0xc1)
write_vec("bad_run_ovf", struct.pack(">4sIIBB", b"qoif", 1, 1, 4, 0) + b"\xc1" + b"\x00"*7 + b"\x01")

with open(os.path.join(tmp, "vecs.inc"), "w") as f:
    f.write("\n".join(lens) + "\n")

print(f"Generated QOI vectors: comp={len(qoi1)}B (ops={sorted(ops1)}), mix={len(qoi2)}B, rgb3={len(qoi3)}B, lin4={len(qoi4)}B")
PYEOF

echo "=== 4. Building & Running Dual-Arch Freestanding W^X ELF64 Test Binaries ==="
cat > "$TMP/driver.asm" <<EOF
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/elf64_exe.asm" as elf_exe
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/image/types.asm" as it
import "std/image/qoi.hydro" as qoi

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit mem.text
emit qoi.text
emit linux.text

$(cat "$TMP/vecs.inc")

align 16
vec_rgba_comp:      incbin "$TMP/rgba_comp.bin"
vec_qoi_comp_ref:   incbin "$TMP/qoi_comp_ref.bin"
vec_rgba_mix:       incbin "$TMP/rgba_mix.bin"
vec_qoi_mix_ref:    incbin "$TMP/qoi_mix_ref.bin"
vec_qoi_rgb3:       incbin "$TMP/qoi_rgb3.bin"
vec_exp_rgb3:       incbin "$TMP/exp_rgb3.bin"
vec_qoi_lin4:       incbin "$TMP/qoi_lin4.bin"
vec_exp_lin4:       incbin "$TMP/exp_lin4.bin"
vec_rgba_1x1_z:     incbin "$TMP/rgba_1x1_z.bin"
vec_qoi_1x1_z_ref:  incbin "$TMP/qoi_1x1_z_ref.bin"
vec_rgba_1x1_c:     incbin "$TMP/rgba_1x1_c.bin"
vec_qoi_1x1_c_ref:  incbin "$TMP/qoi_1x1_c_ref.bin"

vec_bad_magic:      incbin "$TMP/bad_magic.bin"
vec_bad_short:      incbin "$TMP/bad_short.bin"
vec_bad_w0:         incbin "$TMP/bad_w0.bin"
vec_bad_h0:         incbin "$TMP/bad_h0.bin"
vec_bad_ch2:        incbin "$TMP/bad_ch2.bin"
vec_bad_ch5:        incbin "$TMP/bad_ch5.bin"
vec_bad_cs2:        incbin "$TMP/bad_cs2.bin"
vec_bad_ovf:        incbin "$TMP/bad_ovf.bin"
vec_bad_end:        incbin "$TMP/bad_end.bin"
vec_bad_trunc_rgb:  incbin "$TMP/bad_trunc_rgb.bin"
vec_bad_trunc_rgba: incbin "$TMP/bad_trunc_rgba.bin"
vec_bad_trunc_luma: incbin "$TMP/bad_trunc_luma.bin"
vec_bad_trail:      incbin "$TMP/bad_trail.bin"
vec_bad_run_ovf:    incbin "$TMP/bad_run_ovf.bin"

align 16
byte_eq:
    do
        let p0 @ abi.arg0, p1 @ abi.arg1, n @ abi.arg2, ok @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        ok = 1
        while n ~= 0 do
            t0 = mem8[p0]
            t1 = mem8[p1]
            if t0 ~= t1 then
                ok = 0
                break
            end
            p0 += 1
            p1 += 1
            n -= 1
        end
        r0 = ok
        ret
    end

align 16
fail_code:
    do
        invoke linux.exit
    end

// Thin helpers adapting (src, w, h, dst, cap) -> std/image/qoi.hydro EncodeDesc/DecodeDesc
align 16
help_enc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            sv4 = a4
            addr.near @a0, qoi_ed
            a1 = it.EncodeDesc.SIZE
            invoke mem.zero
            addr.near @t0, qoi_out_len
            a1 = 0
            mem64[t0] = a1
            addr.near @a0, qoi_ed
            mem64[a0 + it.EncodeDesc.src] = sv0
            mem64[a0 + it.EncodeDesc.dst] = sv3
            mem64[a0 + it.EncodeDesc.dst_capacity] = sv4
            mem64[a0 + it.EncodeDesc.out_bytes] = t0
            mem32[a0 + it.EncodeDesc.width] = sv1:32
            mem32[a0 + it.EncodeDesc.height] = sv2:32
            t0 = it.FMT_RGBA8
            mem32[a0 + it.EncodeDesc.src_format] = t0:32
            invoke qoi.encode
            if r0 == 0 then
                addr.near @t0, qoi_out_len
                r0 = mem64[t0]
                r1 = 1
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end

align 16
help_dec:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            sv4 = a4
            addr.near @a0, qoi_dd
            a1 = it.DecodeDesc.SIZE
            invoke mem.zero
            addr.near @a0, qoi_dd
            mem64[a0 + it.DecodeDesc.src] = sv0
            mem64[a0 + it.DecodeDesc.src_len] = sv1
            mem64[a0 + it.DecodeDesc.dst] = sv2
            mem64[a0 + it.DecodeDesc.dst_capacity] = sv3
            mem64[a0 + it.DecodeDesc.info_out] = sv4
            t0 = it.FMT_RGBA8
            mem32[a0 + it.DecodeDesc.desired_format] = t0:32
            invoke qoi.decode
            if r0 == 0 then
                r0 = 1
            else
                r0 = 0
            end
        end
        ret
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1

        // ---- A. encode_bound positive & negative tests ----
        a0 = 16
        a1 = 16
        a2 = 0
        invoke qoi.encode_bound
        movi @t0, 1302
        if r0 ~= t0 then
            a0 = 1
            invoke fail_code
        end

        a0 = 0
        a1 = 10
        a2 = 0
        invoke qoi.encode_bound
        if r0 ~= 0 then
            a0 = 3
            invoke fail_code
        end

        a0 = 10
        a1 = 0
        a2 = 0
        invoke qoi.encode_bound
        if r0 ~= 0 then
            a0 = 4
            invoke fail_code
        end

        movi @a0, 0xffffffff
        movi @a1, 0xffffffff
        a2 = 0
        invoke qoi.encode_bound
        if r0 ~= 0 then
            a0 = 7
            invoke fail_code
        end

        // ---- B. Encode + bit-exact compare + decode round-trip: comp 16x16 (all 6 opcodes) ----
        addr.near @a0, vec_rgba_comp
        a1 = 16
        a2 = 16
        addr.near @a3, buf_enc
        movi @a4, 8192
        invoke help_enc
        if r1 ~= 1 then
            a0 = 10
            invoke fail_code
        end
        movi @t0, LEN_qoi_comp_ref
        if r0 ~= t0 then
            a0 = 11
            invoke fail_code
        end
        sv0 = r0

        addr.near @a0, buf_enc
        addr.near @a1, vec_qoi_comp_ref
        a2 = sv0
        invoke byte_eq
        if r0 ~= 1 then
            a0 = 12
            invoke fail_code
        end

        // Write encoded comp stream to stdout prefixed with u32 LE length for Python verification
        addr.near @a1, buf_len
        mem32[a1] = sv0:32
        a0 = 1
        a2 = 4
        invoke linux.write_all
        a0 = 1
        addr.near @a1, buf_enc
        a2 = sv0
        invoke linux.write_all

        // Decode Sapphire-encoded comp stream back to RGBA and verify pixel-exact
        addr.near @a0, buf_enc
        a1 = sv0
        addr.near @a2, buf_dec
        movi @a3, 8192
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 1 then
            a0 = 13
            invoke fail_code
        end

        addr.near @a0, info_out
        t0:32 = mem32[a0 + it.ImageInfo.width]
        if t0 ~= 16 then
            a0 = 14
            invoke fail_code
        end
        t0:32 = mem32[a0 + it.ImageInfo.height]
        if t0 ~= 16 then
            a0 = 15
            invoke fail_code
        end
        t0 = mem8[a0 + it.ImageInfo.channels]
        if t0 ~= 4 then
            a0 = 16
            invoke fail_code
        end
        t0 = mem16[a0 + it.ImageInfo.color_space]
        if t0 ~= 0 then
            a0 = 17
            invoke fail_code
        end

        addr.near @a0, buf_dec
        addr.near @a1, vec_rgba_comp
        movi @a2, LEN_rgba_comp
        invoke byte_eq
        if r0 ~= 1 then
            a0 = 18
            invoke fail_code
        end

        // ---- C. Encode + bit-exact compare + decode round-trip: mix 23x19 ----
        addr.near @a0, vec_rgba_mix
        a1 = 23
        a2 = 19
        addr.near @a3, buf_enc
        movi @a4, 8192
        invoke help_enc
        if r1 ~= 1 then
            a0 = 20
            invoke fail_code
        end
        movi @t0, LEN_qoi_mix_ref
        if r0 ~= t0 then
            a0 = 21
            invoke fail_code
        end
        sv0 = r0

        addr.near @a0, buf_enc
        addr.near @a1, vec_qoi_mix_ref
        a2 = sv0
        invoke byte_eq
        if r0 ~= 1 then
            a0 = 22
            invoke fail_code
        end

        // Write encoded mix stream to stdout for Python verification
        addr.near @a1, buf_len
        mem32[a1] = sv0:32
        a0 = 1
        a2 = 4
        invoke linux.write_all
        a0 = 1
        addr.near @a1, buf_enc
        a2 = sv0
        invoke linux.write_all

        addr.near @a0, buf_enc
        a1 = sv0
        addr.near @a2, buf_dec
        movi @a3, 8192
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 1 then
            a0 = 23
            invoke fail_code
        end

        addr.near @a0, buf_dec
        addr.near @a1, vec_rgba_mix
        movi @a2, LEN_rgba_mix
        invoke byte_eq
        if r0 ~= 1 then
            a0 = 24
            invoke fail_code
        end

        // ---- D. Decode Python-encoded 3-channel RGB QOI (11x7 -> RGBA8 with a=255) ----
        addr.near @a0, vec_qoi_rgb3
        movi @a1, LEN_qoi_rgb3
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 ~= 0 then
            a0 = 29
            invoke fail_code
        end
        addr.near @a0, info_out
        t0 = mem8[a0 + it.ImageInfo.channels]
        if t0 ~= 3 then
            a0 = 33
            invoke fail_code
        end

        addr.near @a0, vec_qoi_rgb3
        movi @a1, LEN_qoi_rgb3
        addr.near @a2, buf_dec
        movi @a3, 8192
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 1 then
            a0 = 30
            invoke fail_code
        end

        addr.near @a0, info_out
        t0:32 = mem32[a0 + it.ImageInfo.width]
        if t0 ~= 11 then
            a0 = 31
            invoke fail_code
        end
        t0:32 = mem32[a0 + it.ImageInfo.height]
        if t0 ~= 7 then
            a0 = 32
            invoke fail_code
        end
        t0 = mem8[a0 + it.ImageInfo.channels]
        if t0 ~= 4 then
            a0 = 33
            invoke fail_code
        end
        t0 = mem16[a0 + it.ImageInfo.color_space]
        if t0 ~= 0 then
            a0 = 34
            invoke fail_code
        end

        addr.near @a0, buf_dec
        addr.near @a1, vec_exp_rgb3
        movi @a2, LEN_exp_rgb3
        invoke byte_eq
        if r0 ~= 1 then
            a0 = 35
            invoke fail_code
        end

        // ---- E. Decode Python-encoded 4-channel linear QOI (9x5, colorspace=1) ----
        addr.near @a0, vec_qoi_lin4
        movi @a1, LEN_qoi_lin4
        addr.near @a2, buf_dec
        movi @a3, 8192
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 1 then
            a0 = 40
            invoke fail_code
        end

        addr.near @a0, info_out
        t0:32 = mem32[a0 + it.ImageInfo.width]
        if t0 ~= 9 then
            a0 = 41
            invoke fail_code
        end
        t0:32 = mem32[a0 + it.ImageInfo.height]
        if t0 ~= 5 then
            a0 = 42
            invoke fail_code
        end
        t0 = mem8[a0 + it.ImageInfo.channels]
        if t0 ~= 4 then
            a0 = 43
            invoke fail_code
        end
        t0 = mem16[a0 + it.ImageInfo.color_space]
        if t0 ~= 1 then
            a0 = 44
            invoke fail_code
        end

        addr.near @a0, buf_dec
        addr.near @a1, vec_exp_lin4
        movi @a2, LEN_exp_lin4
        invoke byte_eq
        if r0 ~= 1 then
            a0 = 45
            invoke fail_code
        end

        // ---- F. 1x1 edge cases (both (0,0,0,255) RUN and (10,20,30,40) RGBA) ----
        addr.near @a0, vec_rgba_1x1_z
        a1 = 1
        a2 = 1
        addr.near @a3, buf_enc
        a4 = 64
        invoke help_enc
        if r1 ~= 1 then
            a0 = 50
            invoke fail_code
        end
        movi @t0, LEN_qoi_1x1_z_ref
        if r0 ~= t0 then
            a0 = 51
            invoke fail_code
        end
        addr.near @a0, buf_enc
        addr.near @a1, vec_qoi_1x1_z_ref
        movi @a2, LEN_qoi_1x1_z_ref
        invoke byte_eq
        if r0 ~= 1 then
            a0 = 52
            invoke fail_code
        end

        addr.near @a0, vec_rgba_1x1_c
        a1 = 1
        a2 = 1
        addr.near @a3, buf_enc
        a4 = 64
        invoke help_enc
        if r1 ~= 1 then
            a0 = 53
            invoke fail_code
        end
        movi @t0, LEN_qoi_1x1_c_ref
        if r0 ~= t0 then
            a0 = 54
            invoke fail_code
        end
        addr.near @a0, buf_enc
        addr.near @a1, vec_qoi_1x1_c_ref
        movi @a2, LEN_qoi_1x1_c_ref
        invoke byte_eq
        if r0 ~= 1 then
            a0 = 55
            invoke fail_code
        end

        // ---- G. Negative tests: decode_header (returns i32: 0=OK, <0=error) ----
        // Null src / null out_info
        a0 = 0
        a1 = 64
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 60
            invoke fail_code
        end

        addr.near @a0, vec_qoi_comp_ref
        movi @a1, LEN_qoi_comp_ref
        a2 = 0
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 61
            invoke fail_code
        end

        addr.near @a0, vec_bad_magic
        movi @a1, LEN_bad_magic
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 62
            invoke fail_code
        end

        addr.near @a0, vec_bad_short
        a1 = 13
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 63
            invoke fail_code
        end

        addr.near @a0, vec_bad_short
        movi @a1, LEN_bad_short
        addr.near @a2, buf_dec
        a3 = 64
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 63
            invoke fail_code
        end

        addr.near @a0, vec_bad_w0
        movi @a1, LEN_bad_w0
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 64
            invoke fail_code
        end

        addr.near @a0, vec_bad_h0
        movi @a1, LEN_bad_h0
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 65
            invoke fail_code
        end

        addr.near @a0, vec_bad_ch2
        movi @a1, LEN_bad_ch2
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 66
            invoke fail_code
        end

        addr.near @a0, vec_bad_ch5
        movi @a1, LEN_bad_ch5
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 67
            invoke fail_code
        end

        addr.near @a0, vec_bad_cs2
        movi @a1, LEN_bad_cs2
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 68
            invoke fail_code
        end

        addr.near @a0, vec_bad_ovf
        movi @a1, LEN_bad_ovf
        addr.near @a2, info_out
        invoke qoi.decode_header
        if r0 == 0 then
            a0 = 69
            invoke fail_code
        end

        // ---- H. Negative tests: encode_rgba8 bounds & invalid args ----
        a0 = 0
        a1 = 1
        a2 = 1
        addr.near @a3, buf_enc
        a4 = 64
        invoke help_enc
        if r1 ~= 0 then
            a0 = 70
            invoke fail_code
        end

        addr.near @a0, vec_rgba_1x1_z
        a1 = 1
        a2 = 1
        a3 = 0
        a4 = 64
        invoke help_enc
        if r1 ~= 0 then
            a0 = 71
            invoke fail_code
        end

        addr.near @a0, vec_rgba_1x1_z
        a1 = 0
        a2 = 1
        addr.near @a3, buf_enc
        a4 = 64
        invoke help_enc
        if r1 ~= 0 then
            a0 = 72
            invoke fail_code
        end

        // Too small dst_cap (exact size - 1)
        addr.near @a0, vec_rgba_comp
        a1 = 16
        a2 = 16
        addr.near @a3, buf_enc
        movi @a4, LEN_qoi_comp_ref
        a4 -= 1
        invoke help_enc
        if r1 ~= 0 then
            a0 = 73
            invoke fail_code
        end
        if r0 ~= 0 then
            a0 = 74
            invoke fail_code
        end

        // Too small dst_cap (< 22)
        addr.near @a0, vec_rgba_1x1_z
        a1 = 1
        a2 = 1
        addr.near @a3, buf_enc
        a4 = 21
        invoke help_enc
        if r1 ~= 0 then
            a0 = 75
            invoke fail_code
        end

        // ---- I. Negative tests: decode_rgba8 malformed streams & bounds ----
        // Null dst
        addr.near @a0, vec_qoi_1x1_z_ref
        movi @a1, LEN_qoi_1x1_z_ref
        a2 = 0
        a3 = 64
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 80
            invoke fail_code
        end

        // Too-small dst_cap (1023 < 16*16*4=1024)
        addr.near @a0, vec_qoi_comp_ref
        movi @a1, LEN_qoi_comp_ref
        addr.near @a2, buf_dec
        movi @a3, 1023
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 81
            invoke fail_code
        end

        // Corrupt end marker
        addr.near @a0, vec_bad_end
        movi @a1, LEN_bad_end
        addr.near @a2, buf_dec
        movi @a3, 8192
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 82
            invoke fail_code
        end

        // Truncated RGB chunk
        addr.near @a0, vec_bad_trunc_rgb
        movi @a1, LEN_bad_trunc_rgb
        addr.near @a2, buf_dec
        a3 = 64
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 83
            invoke fail_code
        end

        // Truncated RGBA chunk
        addr.near @a0, vec_bad_trunc_rgba
        movi @a1, LEN_bad_trunc_rgba
        addr.near @a2, buf_dec
        a3 = 64
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 84
            invoke fail_code
        end

        // Truncated LUMA chunk
        addr.near @a0, vec_bad_trunc_luma
        movi @a1, LEN_bad_trunc_luma
        addr.near @a2, buf_dec
        a3 = 64
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 85
            invoke fail_code
        end

        // Trailing garbage byte
        addr.near @a0, vec_bad_trail
        movi @a1, LEN_bad_trail
        addr.near @a2, buf_dec
        a3 = 64
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 86
            invoke fail_code
        end

        // Overflowing RUN past last pixel
        addr.near @a0, vec_bad_run_ovf
        movi @a1, LEN_bad_run_ovf
        addr.near @a2, buf_dec
        a3 = 64
        addr.near @a4, info_out
        invoke help_dec
        if r0 ~= 0 then
            a0 = 87
            invoke fail_code
        end

        // Decode with out_info = NULL (optional) must still succeed
        addr.near @a0, vec_qoi_1x1_c_ref
        movi @a1, LEN_qoi_1x1_c_ref
        addr.near @a2, buf_dec
        a3 = 64
        a4 = 0
        invoke help_dec
        if r0 ~= 1 then
            a0 = 88
            invoke fail_code
        end

        a0 = 0
        invoke linux.exit
    end

text_end:
align 0x1000
region bss, nobits, align=16
bss_start:
info_out:   reserve it.ImageInfo
qoi_ed:     reserve it.EncodeDesc
qoi_dd:     reserve it.DecodeDesc
qoi_out_len: reserve u64
buf_len:    reserve u8[16]
buf_enc:    reserve u8[8192]
buf_dec:    reserve u8[8192]
end
emit bss
mem_end:
EOF

for target in sysv_x64 aapcs64; do
    ./sapphire build --target "$target" "$TMP/driver.asm" -o "$TMP/driver_${target}"
    chmod +x "$TMP/driver_${target}"
    if [ "$target" = "sysv_x64" ]; then
        run_x64 "$TMP/driver_${target}" > "$TMP/out_${target}.bin"
    else
        run_a64 "$TMP/driver_${target}" > "$TMP/out_${target}.bin"
    fi
    echo "PASS: $target freestanding W^X ELF64 QOI runtime tests exited 0!"
done

echo "=== 5. Independent Python QOI Decode & Bit-Exact Verification of Both Arch Outputs ==="
python3 - "$TMP" <<'PYEOF'
import os, sys, struct

tmp = sys.argv[1]

def qoi_hash(r, g, b, a):
    return (r * 3 + g * 5 + b * 7 + a * 11) & 63

def qoi_decode_ref(data):
    assert len(data) >= 22
    magic, w, h, ch, cs = struct.unpack(">4sIIBB", data[:14])
    assert magic == b"qoif" and w > 0 and h > 0 and ch in (3, 4) and cs in (0, 1)
    assert data[-8:] == b"\x00\x00\x00\x00\x00\x00\x00\x01"
    index = [(0, 0, 0, 0)] * 64
    r, g, b, a = 0, 0, 0, 255
    run = 0
    pos = 14
    cend = len(data) - 8
    out = bytearray()
    for _ in range(w * h):
        if run > 0:
            run -= 1
        else:
            b1 = data[pos]; pos += 1
            if b1 == 0xfe:
                r, g, b = data[pos], data[pos+1], data[pos+2]; pos += 3
            elif b1 == 0xff:
                r, g, b, a = data[pos], data[pos+1], data[pos+2], data[pos+3]; pos += 4
            elif (b1 & 0xc0) == 0x00:
                r, g, b, a = index[b1]
            elif (b1 & 0xc0) == 0x40:
                r = (r + ((b1 >> 4) & 3) - 2) & 255
                g = (g + ((b1 >> 2) & 3) - 2) & 255
                b = (b + (b1 & 3) - 2) & 255
            elif (b1 & 0xc0) == 0x80:
                b2 = data[pos]; pos += 1
                vg = (b1 & 0x3f) - 32
                r = (r + vg - 8 + ((b2 >> 4) & 0x0f)) & 255
                g = (g + vg) & 255
                b = (b + vg - 8 + (b2 & 0x0f)) & 255
            else:
                run = b1 & 0x3f
            index[qoi_hash(r, g, b, a)] = (r, g, b, a)
        out.extend((r, g, b, a if ch == 4 else 255))
    assert run == 0 and pos == cend
    return w, h, ch, cs, bytes(out)

exp_comp_rgba = open(os.path.join(tmp, "rgba_comp.bin"), "rb").read()
exp_comp_qoi  = open(os.path.join(tmp, "qoi_comp_ref.bin"), "rb").read()
exp_mix_rgba  = open(os.path.join(tmp, "rgba_mix.bin"), "rb").read()
exp_mix_qoi   = open(os.path.join(tmp, "qoi_mix_ref.bin"), "rb").read()

for target in ("sysv_x64", "aapcs64"):
    blob = open(os.path.join(tmp, f"out_{target}.bin"), "rb").read()
    off = 0
    l1, = struct.unpack_from("<I", blob, off); off += 4
    q1 = blob[off:off+l1]; off += l1
    l2, = struct.unpack_from("<I", blob, off); off += 4
    q2 = blob[off:off+l2]; off += l2
    assert off == len(blob), f"{target}: trailing bytes"
    assert q1 == exp_comp_qoi, f"{target}: comp QOI mismatch"
    assert q2 == exp_mix_qoi, f"{target}: mix QOI mismatch"
    w1, h1, c1, s1, d1 = qoi_decode_ref(q1)
    assert (w1, h1, c1, s1) == (16, 16, 4, 0) and d1 == exp_comp_rgba
    w2, h2, c2, s2, d2 = qoi_decode_ref(q2)
    assert (w2, h2, c2, s2) == (23, 19, 4, 0) and d2 == exp_mix_rgba
    print(f"PASS: {target} Sapphire-encoded QOI streams (comp={l1}B, mix={l2}B) are bit-identical to spec & decode pixel-exact in Python!")
PYEOF

echo "ALL QOI TESTS PASSED!"
