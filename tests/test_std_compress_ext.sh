#!/usr/bin/env bash
# tests/test_std_compress_ext.sh — Dual-Arch + Live Oracle Verification Suite for Issue #116
# Modules: std/compress/gzip.hydro, std/compress/bzip2.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_compress_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_compress_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/compress/gzip.hydro
	std/compress/bzip2.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/gzip.hydro" as gzip
import "std/compress/bzip2.hydro" as bzip2
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in "${MODULES[@]}"; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
if grep -vE '^[[:space:]]*//' std/compress/gzip.hydro | grep -E '\bimport\b' | grep -qvE 'std/(compress/deflate|hash/crc32)\.hydro'; then
	echo "FAIL: std/compress/gzip.hydro has unexpected imports"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/compress/bzip2.hydro | grep -E '\bimport\b' | grep -qv 'std/enc/bitstream\.hydro'; then
	echo "FAIL: std/compress/bzip2.hydro has unexpected imports"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --contracts --lint --fmt --pin-safe Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: both modules passed direct --no-simd --contracts --lint --fmt --pin-safe with 0 findings on all 3 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across Both Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/compress/deflate.hydro" as deflate
import "std/hash/crc32.hydro" as crc32
import "std/enc/bitstream.hydro" as bs
import "std/compress/gzip.hydro" as gzip
import "std/compress/bzip2.hydro" as bzip2

org 0x400000

emit crc32.rodata
emit deflate.rodata
emit bzip2.rodata
emit crc32.text
emit deflate.text
emit bs.text
emit gzip.text
emit bzip2.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '56 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: expected '56 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 56/56 contracts PROVEN (168/168 across 3 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing Both Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/gzip.hydro" as gzip
import "std/compress/bzip2.hydro" as bzip2

region text
export function check_ffi(
	src: *const u8,
	dst: *u8,
	scratch: *u8,
	hdr: *gzip.GzipHeader
): isize
	local ok_h: bool = gzip.parse_header(src, 64, hdr)
	local d1: isize = gzip.decompress(src, 64, dst, 256)
	local d2: isize = gzip.decompress_bounded(src, 64, dst, 256, 10)
	local c1: isize = gzip.compress(src, 64, dst, 256)
	local c2: isize = gzip.compress_with_os(src, 64, dst, 256, 3)

	local ss: usize = bzip2.scratch_size(1)
	local crc: u32 = bzip2.crc32_update(0, src, 64)
	local bd1: isize = bzip2.decompress(src, 64, dst, 256, scratch, ss)
	local bd2: isize = bzip2.decompress_raw_block1(src, 64, dst, 256, scratch, ss)
	local bc1: isize = bzip2.compress(src, 64, dst, 256, scratch, ss)
	local bc2: isize = bzip2.compress_level(src, 64, dst, 256, scratch, 1)

	if ok_h and crc == 0 then
		return d1 + d2 + c1 + c2 + bd1 + bd2 + bc1 + bc2
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed for both gzip.asm and bzip2.asm!"
fi

echo "=== 5. Build Dual-Arch Live-Oracle Codec Harness ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/compress/deflate.hydro" as deflate
import "std/hash/crc32.hydro" as crc32
import "std/enc/bitstream.hydro" as bs
import "std/compress/gzip.hydro" as gzip
import "std/compress/bzip2.hydro" as bzip2

BASE = 0x400000
org BASE

IN_CAP      = 524288
OUT_CAP     = 524288
SCRATCH_CAP = 5242880
BSS_TOTAL   = IN_CAP + OUT_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit crc32.rodata
emit deflate.rodata
emit bzip2.rodata
emit crc32.text
emit deflate.text
emit bs.text
emit gzip.text
emit bzip2.text

// Mode byte in argv[1][0]:
// '0' = gzip.decompress
// '1' = gzip.decompress_bounded (max_ratio=10)
// '2' = gzip.compress
// '3' = gzip.compress_with_os (os_byte=3)
// '4' = gzip.parse_header (writes 16B GzipHeader)
// '5' = bzip2.decompress
// '6' = bzip2.decompress_raw_block1
// '7' = bzip2.compress
// '8' = bzip2.compress_level (level=2)
// '9' = gzip.decompress with small dst_cap=10 (tests ERR_OVERFLOW = -2)
// 'a' = bzip2.crc32_update(0x12345678, 0, 10) null guard check
// 'b' = bzip2.decompress with small scratch_len=1024 (tests ERR_SCRATCH = -3)
// 'c' = bzip2.compress with small scratch_len=1024 (tests ERR_SCRATCH = -3)

assert bzip2.MAX_SCRATCH_BYTES == 4565536

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_mode @ abi.s0, s_inlen @ abi.s1, s_outlen @ abi.s2, s_in @ abi.s3, s_out @ abi.s4

		// Read argv[1][0] from initial Linux stack: [sp] = argc, [sp+16] = argv[1]
		if_arch x86
			mov @t0, [rsp]
			mov @t1, [rsp + 16]
		elseif_arch aarch64
			ldr @t0, [sp]
			ldr @t1, [sp, #16]
		end
		if t0 <u 2 then
			a0 = 1
			sys_trap sys.SYS_EXIT
		end
		s_mode = mem8[t1]

		addr.near @s_in, bss_base
		s_out = s_in
		movi @t0, IN_CAP
		s_out += t0

		// Read all of stdin into in_buf
		s_inlen = 0
		.read_loop:
		movi @t0, IN_CAP
		t0 -= s_inlen
		if t0 == 0 then
			goto .read_done
		end
		a0 = 0
		a1 = s_in
		a1 += s_inlen
		a2 = t0
		sys_trap sys.SYS_READ
		if res <=s 0 then
			goto .read_done
		end
		s_inlen += res
		goto .read_loop

		.read_done:
		match s_mode
			when 0x30 goto .m_gz_dec
			when 0x31 goto .m_gz_dec_b
			when 0x32 goto .m_gz_enc
			when 0x33 goto .m_gz_enc_os
			when 0x34 goto .m_gz_hdr
			when 0x35 goto .m_bz_dec
			when 0x36 goto .m_bz_dec_r1
			when 0x37 goto .m_bz_enc
			when 0x38 goto .m_bz_enc_l2
			when 0x39 goto .m_gz_dec_small
			when 0x61 goto .m_bz_crc_null
			when 0x62 goto .m_bz_dec_small_scr
			when 0x63 goto .m_bz_enc_small_scr
			else
				a0 = 1
				sys_trap sys.SYS_EXIT
		end

		.m_gz_dec:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		invoke gzip.decompress
		goto .check_out

		.m_gz_dec_b:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		a4 = 10
		invoke gzip.decompress_bounded
		goto .check_out

		.m_gz_dec_small:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		a3 = 10
		invoke gzip.decompress
		goto .check_out

		.m_bz_crc_null:
		movi @a0, 0x12345678
		a1 = 0
		a2 = 10
		invoke bzip2.crc32_update
		movi @t0, 0x12345678
		if res:32 == t0:32 then
			a0 = 0
			sys_trap sys.SYS_EXIT
		end
		a0 = 1
		sys_trap sys.SYS_EXIT

		.m_bz_dec_small_scr:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		a4 = s_out
		movi @t0, OUT_CAP
		a4 += t0
		a5 = 1024
		invoke bzip2.decompress
		goto .check_out

		.m_bz_enc_small_scr:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		a4 = s_out
		movi @t0, OUT_CAP
		a4 += t0
		a5 = 1024
		invoke bzip2.compress
		goto .check_out

		.m_gz_enc:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		invoke gzip.compress
		goto .check_out

		.m_gz_enc_os:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		a4 = 3
		invoke gzip.compress_with_os
		goto .check_out

		.m_gz_hdr:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		invoke gzip.parse_header
		if res == 0 then
			a0 = 2
			sys_trap sys.SYS_EXIT
		end
		res = 16
		goto .check_out

		.m_bz_dec:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		a4 = s_out
		movi @t0, OUT_CAP
		a4 += t0
		movi @a5, SCRATCH_CAP
		invoke bzip2.decompress
		goto .check_out

		.m_bz_dec_r1:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		a4 = s_out
		movi @t0, OUT_CAP
		a4 += t0
		movi @a5, SCRATCH_CAP
		invoke bzip2.decompress_raw_block1
		goto .check_out

		.m_bz_enc:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		a4 = s_out
		movi @t0, OUT_CAP
		a4 += t0
		movi @a5, SCRATCH_CAP
		invoke bzip2.compress
		goto .check_out

		.m_bz_enc_l2:
		a0 = s_in
		a1 = s_inlen
		a2 = s_out
		movi @a3, OUT_CAP
		a4 = s_out
		movi @t0, OUT_CAP
		a4 += t0
		a5 = 2
		invoke bzip2.compress_level
		goto .check_out

		.check_out:
		// Map negative error codes explicitly: -1 -> exit 10, -2 -> exit 11, -3 -> exit 12
		if res <s 0 then
			t0 = -1
			if res == t0 then
				a0 = 10
				sys_trap sys.SYS_EXIT
			end
			t0 = -2
			if res == t0 then
				a0 = 11
				sys_trap sys.SYS_EXIT
			end
			t0 = -3
			if res == t0 then
				a0 = 12
				sys_trap sys.SYS_EXIT
			end
			a0 = 13
			sys_trap sys.SYS_EXIT
		end
		s_outlen = res

		// Write s_out[0..s_outlen) to stdout
		s_inlen = 0
		.write_loop:
		if s_inlen >=u s_outlen then
			a0 = 0
			sys_trap sys.SYS_EXIT
		end
		a0 = 1
		a1 = s_out
		a1 += s_inlen
		a2 = s_outlen
		a2 -= s_inlen
		sys_trap sys.SYS_WRITE
		if res <=s 0 then
			a0 = 4
			sys_trap sys.SYS_EXIT
		end
		s_inlen += res
		goto .write_loop
	end

file_end:
align 4096
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"

RUN_A64_BIN=""
if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "$A64_QEMU" ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
	chmod +x "$TMP/harness_a64"
	RUN_A64_BIN="$TMP/harness_a64"
fi

echo "=== 6. Run Live Python gzip & bz2 Oracle Interop Tests ==="
run_oracle() {
	local arch_label="$1"
	shift
	python3 - "$arch_label" "$@" <<'PYEOF'
import bz2, gzip, random, struct, subprocess, sys, zlib
from concurrent.futures import ThreadPoolExecutor

arch = sys.argv[1]
cmd_prefix = sys.argv[2:]

def invoke(mode: str, data: bytes):
    p = subprocess.run(cmd_prefix + [mode], input=data, capture_output=True)
    return p.returncode, p.stdout, p.stderr

rng = random.Random(0x5A9912E)
payloads = [
    ("empty", b""),
    ("single", b"X"),
    ("short", b"Hello, Sapphire RFC 1952 GZIP & freestanding BZIP2!"),
    ("repetitive", b"A" * 20000 + b"B" * 500 + b"ABCD" * 5000),
    ("random_32k", rng.randbytes(32768)),
    ("large_150k", (b"The quick brown fox jumps over the lazy dog. 0123456789\n" * 2700)[:150000]),
]

# 1. GZIP Oracle Interop
for name, raw in payloads:
    gz = gzip.compress(raw)
    rc, out, _ = invoke("0", gz)
    assert rc == 0 and out == raw, f"[{arch}] gzip.decompress failed on {name}: rc={rc}, len={len(out)} vs {len(raw)}"

    rc, comp, _ = invoke("2", raw)
    assert rc == 0, f"[{arch}] gzip.compress failed on {name}: rc={rc}"
    assert comp[0:2] == b"\x1f\x8b" and comp[2] == 8 and comp[9] == 255
    assert gzip.decompress(comp) == raw, f"[{arch}] Python gzip.decompress failed on Sapphire output for {name}"

    rc, comp_os, _ = invoke("3", raw)
    assert rc == 0 and comp_os[9] == 3, f"[{arch}] gzip.compress_with_os failed on {name}"
    assert gzip.decompress(comp_os) == raw

# 2. GZIP Optional Headers (FEXTRA + FNAME + FCOMMENT + FHCRC)
raw_msg = b"GZIP optional headers payload 12345!"
extra = b"EX\x04\x00ABCD"
fname = b"hello.txt\x00"
fcomment = b"sapphire test comment\x00"
flags = 0x02 | 0x04 | 0x08 | 0x10  # FHCRC | FEXTRA | FNAME | FCOMMENT
mtime = 0x65001234
hdr_prefix = struct.pack("<BBBBIBB", 0x1f, 0x8b, 8, flags, mtime, 2, 3)
hdr_body = hdr_prefix + struct.pack("<H", len(extra)) + extra + fname + fcomment
fhcrc = zlib.crc32(hdr_body) & 0xffff
hdr_full = hdr_body + struct.pack("<H", fhcrc)
co = zlib.compressobj(level=6, method=zlib.DEFLATED, wbits=-15)
raw_deflate = co.compress(raw_msg) + co.flush()
trailer = struct.pack("<II", zlib.crc32(raw_msg) & 0xffffffff, len(raw_msg) & 0xffffffff)
gz_opt = hdr_full + raw_deflate + trailer

rc, hdr_out, _ = invoke("4", gz_opt)
assert rc == 0 and len(hdr_out) == 16, f"[{arch}] parse_header failed: rc={rc}"
h_method, h_flags, h_xfl, h_os, h_mtime, h_off = struct.unpack("<BBBBIQ", hdr_out)
assert (h_method, h_flags, h_xfl, h_os, h_mtime, h_off) == (8, flags, 2, 3, mtime, len(hdr_full)), \
    f"[{arch}] GzipHeader mismatch: {(h_method, h_flags, h_xfl, h_os, h_mtime, h_off)}"

rc, out, _ = invoke("0", gz_opt)
assert rc == 0 and out == raw_msg, f"[{arch}] gzip.decompress failed with optional headers"

# Negative GZIP tests
# Bad FHCRC
bad_fhcrc = bytearray(gz_opt)
bad_fhcrc[len(hdr_full) - 1] ^= 0x01
assert invoke("4", bytes(bad_fhcrc))[0] != 0, f"[{arch}] bad FHCRC was accepted by parse_header"
assert invoke("0", bytes(bad_fhcrc))[0] != 0, f"[{arch}] bad FHCRC was accepted by decompress"

# Reserved flag bit 0x20
bad_rsv = bytearray(gz_opt)
bad_rsv[3] |= 0x20
assert invoke("4", bytes(bad_rsv))[0] != 0, f"[{arch}] reserved flag bit was accepted"

# Bad trailing CRC32
gz_simple = gzip.compress(raw_msg)
bad_crc = bytearray(gz_simple)
bad_crc[-8] ^= 0x80
assert invoke("0", bytes(bad_crc))[0] != 0, f"[{arch}] corrupted GZIP CRC32 was accepted"

# Bad trailing ISIZE
bad_isize = bytearray(gz_simple)
bad_isize[-1] ^= 0x01
assert invoke("0", bytes(bad_isize))[0] != 0, f"[{arch}] corrupted GZIP ISIZE was accepted"

# Truncated GZIP stream
assert invoke("0", gz_simple[:-3])[0] != 0, f"[{arch}] truncated GZIP stream was accepted"

# GZIP bomb guard (decompress_bounded with max_ratio=10)
bomb_raw = b"\x00" * 50000
bomb_gz = gzip.compress(bomb_raw)
assert len(bomb_gz) * 10 < len(bomb_raw)
rc_unbounded, out_unbounded, _ = invoke("0", bomb_gz)
assert rc_unbounded == 0 and out_unbounded == bomb_raw
rc_bomb, _, _ = invoke("1", bomb_gz)
assert rc_bomb == 12, f"[{arch}] expected ERR_BOMB (rc=12) for gzip bomb, got rc={rc_bomb}"

# GZIP dst_cap overflow -> ERR_OVERFLOW (-2 -> rc=11)
rc_ovf, _, _ = invoke("9", gzip.compress(b"0123456789ABCDEF"))
assert rc_ovf == 11, f"[{arch}] expected ERR_OVERFLOW (rc=11) for small dst_cap, got rc={rc_ovf}"

# Truncated/corrupt GZIP under decompress_bounded -> ERR_INVALID (-1 -> rc=10, NEVER ERR_BOMB!)
trunc_gz = gzip.compress(b"A" * 5000)[:-12]
rc_trunc_b, _, _ = invoke("1", trunc_gz)
assert rc_trunc_b == 10, f"[{arch}] expected ERR_INVALID (rc=10) for truncated stream under decompress_bounded, got rc={rc_trunc_b}"

# Multi-member concatenated GZIP (RFC 1952 §2.2) + trailing garbage rejection
concat_gz = gzip.compress(b"part1-") + gzip.compress(b"part2")
rc_cat, out_cat, _ = invoke("0", concat_gz)
assert rc_cat == 0 and out_cat == b"part1-part2", f"[{arch}] concatenated GZIP failed: rc={rc_cat}, out={out_cat!r}"
rc_junk, _, _ = invoke("0", gzip.compress(b"ok") + b"junk")
assert rc_junk == 10, f"[{arch}] trailing garbage after GZIP member was accepted: rc={rc_junk}"

# 3. BZIP2 Oracle Interop (levels 1 and 9 decode, raw block-1 decode, level 1 & 2 encode)
# Including adversarial near-repetitive non-periodic 20,002-byte BWT input
bwt_adv = (b"ab" * 5000) + b"X" + (b"ab" * 5000) + b"Y"
for name, raw in payloads + [("bwt_near_rep_20k", bwt_adv)]:
    for lvl in (1, 9):
        bz = bz2.compress(raw, compresslevel=lvl)
        rc, out, _ = invoke("5", bz)
        assert rc == 0 and out == raw, f"[{arch}] bzip2.decompress (lvl={lvl}) failed on {name}: rc={rc}, len={len(out)} vs {len(raw)}"

    # Headerless raw block-1
    bz1 = bz2.compress(raw, compresslevel=1)
    assert bz1[:4] == b"BZh1"
    rc, out, _ = invoke("6", bz1[4:])
    assert rc == 0 and out == raw, f"[{arch}] bzip2.decompress_raw_block1 failed on {name}: rc={rc}"

    # The two BWT encoders are independent, including on the large QEMU fixture.
    with ThreadPoolExecutor(max_workers=2) as pool:
        (rc, comp, _), (rc2, comp2, _) = pool.map(lambda mode: invoke(mode, raw), ("7", "8"))

    # Sapphire bzip2.compress (level 1) -> Python bz2.decompress AND Sapphire bzip2.decompress
    assert rc == 0 and comp[:4] == b"BZh1", f"[{arch}] bzip2.compress failed on {name}: rc={rc}"
    assert bz2.decompress(comp) == raw, f"[{arch}] Python bz2.decompress failed on Sapphire output for {name}"
    rc_rt, out_rt, _ = invoke("5", comp)
    assert rc_rt == 0 and out_rt == raw, f"[{arch}] Sapphire bzip2 round-trip failed on {name}: rc={rc_rt}"

    # Sapphire bzip2.compress_level(2) -> Python bz2.decompress
    assert rc2 == 0 and comp2[:4] == b"BZh2", f"[{arch}] bzip2.compress_level(2) failed on {name}: rc={rc2}"
    assert bz2.decompress(comp2) == raw, f"[{arch}] Python bz2.decompress failed on Sapphire lvl2 output for {name}"

# bzip2.crc32_update(0x12345678, NULL, 10) null-pointer guard
assert invoke("a", b"")[0] == 0, f"[{arch}] bzip2.crc32_update null guard failed"

# bzip2 scratch_len < scratch_size(level) -> ERR_SCRATCH (-3 -> rc=12)
bz_sample = bz2.compress(raw_msg, compresslevel=1)
assert invoke("b", bz_sample)[0] == 12, f"[{arch}] expected ERR_SCRATCH (rc=12) for small decode scratch"
assert invoke("c", raw_msg)[0] == 12, f"[{arch}] expected ERR_SCRATCH (rc=12) for small encode scratch"

# Crafted bzip2 nblock == 0 stream -> ERR_INVALID (-1 -> rc=10)
def pack_bits(bit_str: str) -> bytes:
    pad = (-len(bit_str)) % 8
    bit_str += "0" * pad
    return bytes(int(bit_str[i:i+8], 2) for i in range(0, len(bit_str), 8))

# Block with 1 inUse symbol ('A'), alpha_size=3 (RUNA, RUNB, EOB=2), 2 groups, 1 selector (0),
# code lengths [1, 2, 2] -> RUNA='0', RUNB='10', EOB='11'; immediately emit EOB ('11') -> nblock=0!
bits = ""
bits += f"{0x314159265359:048b}" # block magic
bits += f"{0:032b}"              # block_crc = 0
bits += "0"                      # randomized = 0
bits += f"{0:024b}"              # orig_ptr = 0
bits += f"{0x0800:016b}"         # inUse16: group 4 (0x40..0x4f)
bits += f"{0x4000:016b}"         # group 4 bit 1 -> 0x41 ('A')
bits += f"{2:03b}"               # n_groups = 2
bits += f"{1:015b}"              # n_selectors = 1
bits += "0"                      # selector[0] = 0
for _ in range(2):
    bits += f"{1:05b}"           # start len = 1
    bits += "0"                  # sym 0 (RUNA): len 1
    bits += "100"                # sym 1 (RUNB): +1 -> len 2
    bits += "0"                  # sym 2 (EOB): len 2
bits += "11"                     # EOB immediately -> nblock = 0
bits += f"{0x177245385090:048b}" # EOS magic
bits += f"{0:032b}"              # combined_crc = 0
bz_nblock0 = b"BZh1" + pack_bits(bits)
assert invoke("5", bz_nblock0)[0] == 10, f"[{arch}] crafted nblock==0 bzip2 stream was accepted"

# Trailing garbage bytes after BZIP2 EOS CRC -> ERR_INVALID (-1 -> rc=10)
assert invoke("5", bz_sample + b"\x00")[0] == 10, f"[{arch}] trailing garbage after BZIP2 EOS was accepted"

# Negative BZIP2 tests
# Bad magic
bad_bz = bytearray(bz_sample)
bad_bz[0] = ord('X')
assert invoke("5", bytes(bad_bz))[0] == 10, f"[{arch}] bad BZIP2 header was accepted"

# Corrupted combined CRC (last byte)
bad_bz_crc = bytearray(bz_sample)
bad_bz_crc[-1] ^= 0xFF
assert invoke("5", bytes(bad_bz_crc))[0] == 10, f"[{arch}] corrupted BZIP2 combined CRC was accepted"

# Corrupted block CRC (byte 11 inside block header)
bad_bz_bcrc = bytearray(bz_sample)
bad_bz_bcrc[11] ^= 0x40
assert invoke("5", bytes(bad_bz_bcrc))[0] == 10, f"[{arch}] corrupted BZIP2 block CRC was accepted"

# Truncated BZIP2 stream
assert invoke("5", bz_sample[:-5])[0] == 10, f"[{arch}] truncated BZIP2 stream was accepted"

print(f"PASS [{arch}]: all GZIP & BZIP2 live oracle interop, header, bomb, and corruption checks passed!")
PYEOF
}

run_oracle "sysv_x64" "$TMP/harness_x64"

if [ -n "$RUN_A64_BIN" ]; then
	if [ "$HOST_ARCH" = "aarch64" ]; then
		run_oracle "aapcs64" "$RUN_A64_BIN"
	elif [ -n "$A64_QEMU" ] && [ -n "$A64_SYSROOT" ]; then
		run_oracle "aapcs64" "$A64_QEMU" -L "$A64_SYSROOT" "$RUN_A64_BIN"
	elif [ -n "$A64_QEMU" ]; then
		run_oracle "aapcs64" "$A64_QEMU" "$RUN_A64_BIN"
	fi
fi

# Bonus: if system bzip2 CLI is available, verify direct CLI interop (including near-repetitive 20KB BWT!)
if command -v bzip2 >/dev/null 2>&1; then
	python3 -c 'import sys; sys.stdout.buffer.write((b"ab"*5000) + b"X" + (b"ab"*5000) + b"Y")' > "$TMP/cli_in.txt"
	"$TMP/harness_x64" 7 < "$TMP/cli_in.txt" > "$TMP/cli_out.bz2"
	bzip2 -d < "$TMP/cli_out.bz2" > "$TMP/cli_dec.txt"
	cmp -s "$TMP/cli_in.txt" "$TMP/cli_dec.txt"
	echo "PASS: system 'bzip2 -d' CLI decoded Sapphire bzip2.asm 20KB near-repetitive BWT output byte-for-byte!"
fi

echo "ALL TESTS PASSED: tests/test_std_compress_ext.sh"
