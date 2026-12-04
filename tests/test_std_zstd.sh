#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_zstd.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/zstd.asm" as zstd
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

if grep -qE '^\s*import\b' "$ROOT/std/compress/zstd.asm"; then
    echo "FAIL: std/compress/zstd.asm must have 0 imports (Layer 1 freestanding)"
    exit 1
fi
if grep -qE '\b(svc|syscall|sys_trap)\b' "$ROOT/std/compress/zstd.asm"; then
    echo "FAIL: std/compress/zstd.asm must have 0 syscall instructions"
    exit 1
fi
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64; std/compress/zstd.asm is Layer 1 freestanding."

echo "=== 2. Multi-Target Contract Verification ==="
cat > "$TMP/check_zstd.asm" <<'EOF'
import "std/compress/zstd.asm" as zstd
if_arch x86
    bits 64
end
org 0x400000
emit zstd.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_zstd.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: kyogre check had VIOLATED or UNPROVEN"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '21 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 21 proven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check (sysv_x64+aapcs64) -> 21/21 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 3. Build Dual-Arch Freestanding W^X ELF64 Zstd Codec CLI Harness ==="
# Tiny CLI:
#   zstd_cli d <in_file> <out_file> [dst_cap_override]   -> exit 0 on ZSTD_OK, else (100 - err)
#   zstd_cli e <in_file> <out_file>                      -> exit 0 on ZSTD_OK, else (100 - err)
#   zstd_cli f <in_file>                                 -> prints "<status> <size>\n" (via raw bytes: 16B binary to out_file)
# Pre-fills scratch with 0xA5 before every call to prove dirty-scratch safety!
cat > "$TMP/zstd_cli.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/compress/zstd.asm" as zstd

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit zstd.text

contract sys_exit_group
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 1024
    noreturn
end

align 4
sys_exit_group:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4, sv5 @ abi.s5

        if_arch x86
            mov @sv0, rsp
        elseif_arch aarch64
            mov @sv0, sp
        end

        frame locals(mode_b: u64, in_p: u64, out_p: u64, cap_ov: u64, fcs_res: u64[2]), align 16
            t0 = mem64[sv0]                 // argc
            if t0 <u 4 then
                a0 = 99
                invoke sys_exit_group
            end
            t1 = mem64[sv0 + 16]            // argv[1]
            t1 = mem8[t1]
            mem64[stack + frame.mode_b] = t1
            t1 = mem64[sv0 + 24]            // argv[2] (in_file)
            mem64[stack + frame.in_p] = t1
            t1 = mem64[sv0 + 32]            // argv[3] (out_file)
            mem64[stack + frame.out_p] = t1

            // Optional argv[4]: decimal dst_cap override (for testing ZSTD_ERR_DST_TOO_SMALL)
            movi @sv5, 262144               // default 256 KiB dst buffer
            if t0 >=u 5 then
                a0 = mem64[sv0 + 40]
                sv5 = 0
                movi @a1, 1048576
                while sv5 <u a1 do
                    t1 = mem8[a0]
                    if t1 == 0 then
                        break
                    end
                    t1 -= '0'
                    t0 = sv5
                    sv5 <<= 3
                    t0 <<= 1
                    sv5 += t0
                    sv5 += t1
                    a0 += 1
                end
            end
            mem64[stack + frame.cap_ov] = sv5

            // Open & read in_file into rw_in (max 512 KiB)
            movi @a0, sys.AT_FDCWD
            a1 = mem64[stack + frame.in_p]
            a2 = sys.O_RDONLY
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if r0 <s 0 then
                a0 = 98
                invoke sys_exit_group
            end
            sv1 = r0                        // in_fd
            sv2 = 0                         // in_len
            addr.near @sv3, rw_in
            movi @sv4, 262144
            while sv2 <u sv4 do
                a0 = sv1
                a1 = sv3
                a1 += sv2
                movi @a2, 262144
                a2 -= sv2
                if_arch x86
                    sys_trap sys.SYS_READ
                elseif_arch aarch64
                    sys_trap sys.SYS_READ
                end
                if r0 <=s 0 then
                    break
                end
                sv2 += r0
            end
            a0 = sv1
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // Dirty-fill scratch with 0xA5 before every codec call!
            addr.near @sv4, rw_scratch
            t0 = 0
            movi @t1, 0xA5A5A5A5A5A5A5A5
            movi @a2, zstd.ZSTD_COMPRESS_SCRATCH_SZ
            while t0 <u a2 do
                mem64[sv4 + t0] = t1
                t0 += 8
            end

            t0 = mem64[stack + frame.mode_b]
            if t0 == 'd' then
                a0 = sv3
                a1 = sv2
                addr.near @a2, rw_out
                a3 = mem64[stack + frame.cap_ov]
                a4 = sv4
                invoke zstd.zstd_decompress
                if r1 ~= zstd.ZSTD_OK then
                    a0 = 100
                    a0 -= r1                // e.g. -7 -> exit 107
                    invoke sys_exit_group
                end
                sv2 = r0
                addr.near @sv3, rw_out
            elseif t0 == 'e' then
                a0 = sv3
                a1 = sv2
                addr.near @a2, rw_out
                a3 = mem64[stack + frame.cap_ov]
                a4 = sv4
                invoke zstd.zstd_compress
                if r1 ~= zstd.ZSTD_OK then
                    a0 = 100
                    a0 -= r1
                    invoke sys_exit_group
                end
                sv2 = r0
                addr.near @sv3, rw_out
            else
                // 'f': zstd_frame_content_size -> write 16 bytes (u64 size, i64 status)
                a0 = sv3
                a1 = sv2
                invoke zstd.zstd_frame_content_size
                mem64[stack + frame.fcs_res + 0] = r0
                mem64[stack + frame.fcs_res + 8] = r1
                addr_stack @sv3, frame.fcs_res
                sv2 = 16
            end

            // Write sv3[0..sv2) to out_file
            movi @a0, sys.AT_FDCWD
            a1 = mem64[stack + frame.out_p]
            movi @a2, sys.O_WRCREAT
            if_arch x86
                mov r10d, 0x1a4             // 0644
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0x1a4
                sys_trap sys.SYS_OPENAT
            end
            if r0 <s 0 then
                a0 = 97
                invoke sys_exit_group
            end
            sv1 = r0
            sv4 = 0
            while sv4 <u sv2 do
                a0 = sv1
                a1 = sv3
                a1 += sv4
                a2 = sv2
                a2 -= sv4
                if_arch x86
                    sys_trap sys.SYS_WRITE
                elseif_arch aarch64
                    sys_trap sys.SYS_WRITE
                end
                if r0 <=s 0 then
                    a0 = 96
                    invoke sys_exit_group
                end
                sv4 += r0
            end
            a0 = sv1
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            a0 = 0
            invoke sys_exit_group
        end
    end

align 0x1000
text_end:
rw_start:
file_end:
align 16
rw_scratch: fill zstd.ZSTD_COMPRESS_SCRATCH_SZ, 0
align 16
rw_in:      fill 262144, 0
align 16
rw_out:     fill 262144, 0
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/zstd_cli.asm" -o "$TMP/zstd_cli_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/zstd_cli.asm" -o "$TMP/zstd_cli_x64"
chmod +x "$TMP/zstd_cli_a64" "$TMP/zstd_cli_x64"
echo "PASS: Built zstd_cli_a64 ($(wc -c < "$TMP/zstd_cli_a64")B) and zstd_cli_x64 ($(wc -c < "$TMP/zstd_cli_x64")B)."

run_interop() {
    local runner="$1"
    local label="$2"
    echo "=== 4. Bidirectional libzstd Interop & Edge-Case Suite ($label) ==="
    python3 - "$runner" "$TMP" "$ROOT" <<'PYEOF'
import os, random, struct, subprocess, sys
from compression import zstd as ref_zstd

runner, tmp, root = sys.argv[1].split(), sys.argv[2], sys.argv[3]
fin = os.path.join(tmp, "in.bin")
fout = os.path.join(tmp, "out.bin")

def run_cli(mode, data, cap_override=None):
    with open(fin, "wb") as f:
        f.write(data)
    cmd = runner + [mode, fin, fout]
    if cap_override is not None:
        cmd.append(str(cap_override))
    r = subprocess.run(cmd)
    out = open(fout, "rb").read() if (r.returncode == 0 and os.path.exists(fout)) else b""
    return r.returncode, out

# ---- 1. Five libzstd-verified tricky RFC 8878 hex edge fixtures ----
edge_hex = [
    ("2-byte zero seq count", "28b52ffd000025000009418000", b"A"),
    ("all-RLE seq tables", "28b52ffd00004500000858015401000001", b"XXXX"),
    ("interleaved 2-state FSE Huff weights", "28b52ffd00005d000042c00104103f01271b0100", bytes([0, 2, 4, 5])),
    ("4-stream Huffman R=6 empty 4th", "28b52ffd0000850000660003801f0100010001000405070100", bytes([0, 0, 0, 1, 1, 1])),
    ("predefined-FSE seqs + trailing lits", "28b52ffd200f7500003041424358592102002981bddc10", b"ABCABCABXYBCAB!"),
]
for name, hx, exp in edge_hex:
    blob = bytes.fromhex(hx)
    assert ref_zstd.decompress(blob) == exp, f"ref_zstd disagreed on {name}"
    rc, got = run_cli("d", blob)
    assert rc == 0 and got == exp, f"FAIL edge fixture {name}: rc={rc}, got={got!r}, exp={exp!r}"
print("PASS: All 5 tricky RFC 8878 edge fixtures decoded bit-exactly.")

# ---- 2. Real libzstd -> Kyogre zstd_decompress across levels 1, 3, 9, 15, 19 ----
rng = random.Random(42)
src_code = open(os.path.join(root, "std/compress/zstd.asm"), "rb").read()
corpora = [
    ("empty", b""),
    ("1byte", b"Z"),
    ("rle_10k", b"A" * 10000),
    ("fcs_255", bytes(rng.randrange(256) for _ in range(255))),
    ("fcs_256", bytes(rng.randrange(256) for _ in range(256))),
    ("fcs_65791", (b"Kyogre RFC 8878 Zstandard test vector 0123456789! " * 1400)[:65791]),
    ("fcs_65792", (b"Kyogre RFC 8878 Zstandard test vector 0123456789! " * 1400)[:65792]),
    ("zstd_asm_src", src_code),
    ("multiblock_200k", (src_code * 3)[:200000]),
    ("random_32k", bytes(rng.randrange(256) for _ in range(32768))),
]

for cname, payload in corpora:
    for lvl in (1, 3, 9, 15, 19):
        for csum in (True, False):
            comp = ref_zstd.compress(payload, options={
                ref_zstd.CompressionParameter.compression_level: lvl,
                ref_zstd.CompressionParameter.checksum_flag: int(csum),
            })
            rc, got = run_cli("d", comp)
            assert rc == 0 and got == payload, f"FAIL libzstd->kyogre {cname} lvl={lvl} csum={csum}: rc={rc}, len={len(got)} vs {len(payload)}"

# Streaming libzstd without FCS (Single_Segment=0, FCS_Flag=0)
cobj = ref_zstd.ZstdCompressor(level=5)
stream_blob = cobj.compress(src_code[:40000]) + cobj.flush()
rc, got = run_cli("d", stream_blob)
assert rc == 0 and got == src_code[:40000], f"FAIL streaming no-FCS: rc={rc}"
rc, fcs_raw = run_cli("f", stream_blob)
fcs_sz, fcs_st = struct.unpack("<Qq", fcs_raw)
assert rc == 0 and fcs_st == 1, f"expected ZSTD_SIZE_UNKNOWN (1), got {(fcs_sz, fcs_st)}"

# Skippable frame + concatenated multi-frame stream
skip_frame = struct.pack("<II", 0x184D2A55, 5) + b"HELLO"
f1 = ref_zstd.compress(b"FrameOne!" * 100, level=3)
f2 = ref_zstd.compress(b"FrameTwo?" * 200, level=9)
multi = skip_frame + f1 + skip_frame + f2
rc, got = run_cli("d", multi)
assert rc == 0 and got == (b"FrameOne!" * 100 + b"FrameTwo?" * 200), f"FAIL multi+skip: rc={rc}"
rc, fcs_raw = run_cli("f", skip_frame)
assert struct.unpack("<Qq", fcs_raw) == (0, 0), "skippable frame FCS should be (0, OK)"
print("PASS: Real libzstd -> Kyogre zstd_decompress verified across levels 1/3/9/15/19, streaming, skippable & multi-frame.")

# ---- 3. Kyogre zstd_compress -> BOTH libzstd AND Kyogre zstd_decompress ----
enc_cases = [
    ("empty", b"", None),
    ("1byte", b"Q", None),
    ("rle_8k", b"Q" * 8000, 0.01),
    ("prose_20k", (b"The quick brown fox jumps over the lazy dog. Kyogre freestanding assembly! " * 300)[:20000], 0.55),
    ("zstd_src_50k", src_code[:50000], 0.70),
    ("multiblock_100k", (src_code * 2)[:100000], 0.70),
    ("random_16k", bytes(rng.randrange(256) for _ in range(16384)), None),
]
for cname, payload, max_ratio in enc_cases:
    rc, comp = run_cli("e", payload)
    assert rc == 0, f"FAIL zstd_compress {cname}: rc={rc}"
    if max_ratio is not None:
        ratio = len(comp) / len(payload)
        assert ratio < max_ratio, f"FAIL ratio {cname}: {len(comp)}/{len(payload)} = {ratio:.3f} >= {max_ratio}"
    # Decode with REAL libzstd!
    dec_ref = ref_zstd.decompress(comp)
    assert dec_ref == payload, f"FAIL kyogre->libzstd {cname}: len {len(dec_ref)} vs {len(payload)}"
    # Decode with Kyogre's own zstd_decompress!
    rc2, dec_ky = run_cli("d", comp)
    assert rc2 == 0 and dec_ky == payload, f"FAIL kyogre->kyogre {cname}: rc={rc2}"
    # Check zstd_frame_content_size matches exact len(payload)!
    rc3, fcs_raw = run_cli("f", comp)
    assert rc3 == 0 and struct.unpack("<Qq", fcs_raw) == (len(payload), 0), f"FAIL fcs {cname}"
print("PASS: Kyogre zstd_compress -> libzstd & Kyogre round-trip verified with real compression ratios.")

# ---- 4. Negative / Corrupt / Policy Oracle ----
good = ref_zstd.compress(b"Hello Zstd Checksum!" * 20, options={
    ref_zstd.CompressionParameter.compression_level: 3,
    ref_zstd.CompressionParameter.checksum_flag: 1,
})
# Flip last byte (checksum) -> ZSTD_ERR_CHECKSUM (-7 -> exit 107)
bad_csum = good[:-1] + bytes([good[-1] ^ 0xFF])
assert run_cli("d", bad_csum)[0] == 107, "expected ZSTD_ERR_CHECKSUM (107)"
# dst_cap 1 byte too small -> ZSTD_ERR_DST_TOO_SMALL (-3 -> exit 103)
assert run_cli("d", good, cap_override=len(b"Hello Zstd Checksum!" * 20) - 1)[0] == 103, "expected ZSTD_ERR_DST_TOO_SMALL (103)"
# Non-zero Dictionary_ID -> ZSTD_ERR_DICT (-5 -> exit 105)
dict_hdr = struct.pack("<IBBB", 0xFD2FB528, 0x21, 0x01, 0x00)
assert run_cli("d", dict_hdr)[0] == 105, "expected ZSTD_ERR_DICT (105)"
# Oversized window (> 8 MiB: Window_Descriptor 0x70 => 1<<(10+14) = 16 MiB) -> ZSTD_ERR_WINDOW (-6 -> exit 106)
big_win = struct.pack("<IBB", 0xFD2FB528, 0x00, 0x70)
assert run_cli("d", big_win)[0] == 106, "expected ZSTD_ERR_WINDOW (106)"
# Bad magic -> ZSTD_ERR_CORRUPT (-2 -> exit 102)
assert run_cli("d", b"NOPE1234")[0] == 102, "expected ZSTD_ERR_CORRUPT (102)"
# Truncated -> ZSTD_ERR_TRUNCATED (-4 -> exit 104)
assert run_cli("d", good[:10])[0] == 104, "expected ZSTD_ERR_TRUNCATED (104)"
print("PASS: Negative/corrupt/policy oracle verified (CHECKSUM, DST_TOO_SMALL, DICT, WINDOW, CORRUPT, TRUNCATED).")
PYEOF
}

RAN_ANY=0
if [ "$HOST_ARCH" = "x86_64" ]; then
    run_interop "$TMP/zstd_cli_x64" "native sysv_x64"
    RAN_ANY=1

    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        run_interop "$QEMU_A64 $TMP/zstd_cli_a64" "emulated aapcs64"
    else
        echo "INFO: qemu-aarch64 not installed; aapcs64 verified via dual-arch build + contract proofs."
    fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    run_interop "$TMP/zstd_cli_a64" "native aapcs64"
    RAN_ANY=1

    QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$QEMU_X64" ]; then
        run_interop "$QEMU_X64 $TMP/zstd_cli_x64" "emulated sysv_x64"
    fi
fi

if [ "$RAN_ANY" -eq 0 ]; then
    echo "FAIL: unsupported host arch $HOST_ARCH"
    exit 1
fi

echo "=== ALL STD/COMPRESS/ZSTD RFC 8878 TESTS PASSED ==="
