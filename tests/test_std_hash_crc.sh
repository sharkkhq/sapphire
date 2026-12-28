#!/usr/bin/env bash
# tests/test_std_hash_crc.sh — Dual-Arch Verification Suite for Hash/CRC/Checksum Modules
# Modules: std/hash/adler32.hydro, std/hash/crc.hydro, std/hash/fletcher.hydro, std/hash/checksum.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_hash_crc.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_hash_crc.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/hash/adler32.hydro
	std/hash/crc.hydro
	std/hash/fletcher.hydro
	std/hash/checksum.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hash/adler32.hydro" as adler32
import "std/hash/crc.hydro" as crc
import "std/hash/fletcher.hydro" as fletcher
import "std/hash/checksum.hydro" as checksum
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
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
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\bimport\b'; then
		echo "FAIL: $m has unexpected imports"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 4 modules passed direct check with 0 violated, 0 unproven, 0 findings on all 4 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 4 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/hash/adler32.hydro" as adler32
import "std/hash/crc.hydro" as crc
import "std/hash/fletcher.hydro" as fletcher
import "std/hash/checksum.hydro" as checksum

org 0x400000

emit crc.rodata
emit checksum.rodata
emit adler32.text
emit crc.text
emit fletcher.text
emit checksum.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: adler32 (3) + crc (22) + fletcher (6) + checksum (10) = 41
if [ "$(printf '%s\n' "$check_out" | grep -c '41 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '41 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 41/41 contracts PROVEN (164/164 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 4 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/hash/adler32.hydro" as adler32
import "std/hash/crc.hydro" as crc
import "std/hash/fletcher.hydro" as fletcher
import "std/hash/checksum.hydro" as checksum

region text
export function check_ffi(
	st: *crc.CrcState,
	spec: *const crc.CrcSpec,
	buf: *const u8,
	len: usize
): u64
	local a1: u32 = adler32.hash(buf, len)
	local a2: u32 = adler32.update(a1, buf, len)
	local a3: u32 = adler32.combine(a1, a2, len)

	crc.init(st, spec)
	local c1: u64 = crc.update(st, 0, buf, len)
	local c2: u64 = crc.finish(st, c1)
	local c3: u64 = crc.hash(st, buf, len)
	local c4: u64 = crc.compute(spec, buf, len)
	local p1: u8 = crc.crc8_smbus(buf, len)
	local p2: u8 = crc.crc8_maxim(buf, len)
	local p3: u16 = crc.crc16_ccitt(buf, len)
	local p4: u16 = crc.crc16_ibm(buf, len)
	local p5: u16 = crc.crc16_modbus(buf, len)
	local p6: u16 = crc.crc16_kermit(buf, len)
	local p7: u32 = crc.crc32_ieee(buf, len)
	local p8: u32 = crc.crc32_bzip2(buf, len)
	local p9: u32 = crc.crc32_mpeg2(buf, len)
	local p10: u32 = crc.crc32_posix(buf, len)
	local p11: u32 = crc.crc32c(buf, len)
	local p12: u64 = crc.crc64_ecma(buf, len)
	local p13: u64 = crc.crc64_iso(buf, len)
	local p14: u64 = crc.crc64_xz(buf, len)
	local p15: u64 = crc.crc64_nvme(buf, len)

	local f1: u16 = fletcher.fletcher16(buf, len)
	local f2: u16 = fletcher.fletcher16_update(f1, buf, len)
	local f3: u32 = fletcher.fletcher32(buf, len)
	local f4: u32 = fletcher.fletcher32_update(f3, buf, len)
	local f5: u64 = fletcher.fletcher64(buf, len)
	local f6: u64 = fletcher.fletcher64_update(f5, buf, len)

	local k1: u16 = checksum.bsd16(buf, len)
	local k2: u16 = checksum.sysv(buf, len)
	local k3: bool = checksum.luhn_check(buf, len)
	local k4: i32 = checksum.luhn_digit(buf, len)
	local k5: bool = checksum.verhoeff_check(buf, len)
	local k6: i32 = checksum.verhoeff_digit(buf, len)
	local k7: bool = checksum.damm_check(buf, len)
	local k8: i32 = checksum.damm_digit(buf, len)
	local k9: u8 = checksum.pearson8(buf, len)
	local k10: u64 = checksum.pearson64(buf, len)

	return c2 ^ c3 ^ c4 ^ p12 ^ p13 ^ p14 ^ p15 ^ f5 ^ f6 ^ k10 ^ (a3 as u64)
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 4 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Generating Verified Reference Vectors (Adler-32, 15 CRCs, Fletcher-16/32/64, Checksums) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, zlib, struct

# Generate deterministic 12000-byte buffer (crosses multiple 5552-byte Adler-32 boundaries!)
big_buf = bytes((i * 31 + 17) & 0xFF for i in range(12000))

def adler32_ref(data):
    return zlib.adler32(data) & 0xFFFFFFFF

def fletcher16_ref(data):
    s1 = s2 = 0
    for b in data:
        s1 = (s1 + b) % 255
        s2 = (s2 + s1) % 255
    return (s2 << 8) | s1

def fletcher32_ref(data):
    s1 = s2 = 0
    n = len(data)
    for i in range(0, n - (n & 1), 2):
        w = data[i] | (data[i+1] << 8)
        s1 = (s1 + w) % 65535
        s2 = (s2 + s1) % 65535
    if n & 1:
        s1 = (s1 + data[-1]) % 65535
        s2 = (s2 + s1) % 65535
    return (s2 << 16) | s1

def fletcher64_ref(data):
    s1 = s2 = 0
    n = len(data)
    full = n & ~3
    for i in range(0, full, 4):
        w = struct.unpack_from("<I", data, i)[0]
        s1 = (s1 + w) % 0xFFFFFFFF
        s2 = (s2 + s1) % 0xFFFFFFFF
    rem = n & 3
    if rem:
        w = 0
        for j in range(rem):
            w |= data[full + j] << (8 * j)
        s1 = (s1 + w) % 0xFFFFFFFF
        s2 = (s2 + s1) % 0xFFFFFFFF
    return (s2 << 32) | s1

def bsd16_ref(data):
    c = 0
    for b in data:
        c = ((c >> 1) | ((c & 1) << 15))
        c = (c + b) & 0xFFFF
    return c

def sysv_ref(data):
    s = sum(data) & 0xFFFFFFFF
    r = (s & 0xFFFF) + (s >> 16)
    return (r & 0xFFFF) + (r >> 16)

PEARSON_T = [
    98, 6, 85, 150, 36, 23, 112, 164, 135, 207, 169, 5, 26, 64, 165, 219,
    61, 20, 68, 89, 130, 63, 52, 102, 24, 229, 132, 245, 80, 216, 195, 115,
    90, 168, 156, 203, 177, 120, 2, 190, 188, 7, 100, 185, 174, 243, 162, 10,
    237, 18, 253, 225, 8, 208, 172, 244, 255, 126, 101, 79, 145, 235, 228, 121,
    123, 251, 67, 250, 161, 0, 107, 97, 241, 111, 181, 82, 249, 33, 69, 55,
    59, 153, 29, 9, 213, 167, 84, 93, 30, 46, 94, 75, 151, 114, 73, 222,
    197, 96, 210, 45, 16, 227, 248, 202, 51, 152, 252, 125, 81, 206, 215, 186,
    39, 158, 178, 187, 131, 136, 1, 49, 50, 17, 141, 91, 47, 129, 60, 99,
    154, 35, 86, 171, 105, 34, 38, 200, 147, 58, 77, 118, 173, 246, 76, 254,
    133, 232, 196, 144, 198, 124, 53, 4, 108, 74, 223, 234, 134, 230, 157, 139,
    189, 205, 199, 128, 176, 19, 211, 236, 127, 192, 231, 70, 233, 88, 146, 44,
    183, 201, 22, 83, 13, 214, 116, 109, 159, 32, 95, 226, 140, 220, 57, 12,
    221, 31, 209, 182, 143, 92, 149, 184, 148, 62, 113, 65, 37, 27, 106, 166,
    3, 14, 204, 72, 21, 41, 56, 66, 28, 193, 40, 217, 25, 54, 179, 117,
    238, 87, 240, 155, 180, 170, 242, 212, 191, 163, 78, 218, 137, 194, 175, 110,
    43, 119, 224, 71, 122, 142, 42, 160, 104, 48, 247, 103, 15, 11, 138, 239
]
assert len(PEARSON_T) == 256 and len(set(PEARSON_T)) == 256

def pearson8_ref(data):
    h = 0
    for b in data:
        h = PEARSON_T[h ^ b]
    return h

def pearson64_ref(data):
    out = 0
    for j in range(8):
        if len(data) == 0:
            h = PEARSON_T[j]
        else:
            h = PEARSON_T[(data[0] + j) & 0xFF]
            for b in data[1:]:
                h = PEARSON_T[h ^ b]
        out = (out << 8) | h
    return out

def reflect(val, width):
    r = 0
    for i in range(width):
        if (val >> i) & 1:
            r |= 1 << (width - 1 - i)
    return r

def crc_generic(data, width, poly, init, ref_in, ref_out, xor_out):
    mask = (1 << width) - 1
    if ref_in:
        rpoly = reflect(poly, width)
        crc = reflect(init & mask, width)
        for b in data:
            crc ^= b
            for _ in range(8):
                crc = ((crc >> 1) ^ rpoly) if (crc & 1) else (crc >> 1)
    else:
        top = 1 << (width - 1)
        shift = width - 8
        crc = init & mask
        for b in data:
            crc ^= (b << shift)
            for _ in range(8):
                crc = (((crc << 1) ^ poly) & mask) if (crc & top) else ((crc << 1) & mask)
    if bool(ref_in) != bool(ref_out):
        crc = reflect(crc, width)
    return (crc ^ xor_out) & mask

# Custom asymmetric ref_in=0, ref_out=1 CRC-16 test
custom_asym = crc_generic(b"123456789", 16, 0x1021, 0x1D0F, 0, 1, 0xFFFF)

# Sanity check Wikipedia Fletcher-16 vectors
assert fletcher16_ref(b"abcde") == 0xC8F0
assert fletcher16_ref(b"abcdef") == 0x2057
assert fletcher16_ref(b"abcdefgh") == 0x0627
assert adler32_ref(b"Wikipedia") == 0x11E60398

out_path = sys.argv[1]
with open(out_path, "w") as f:
    f.write("align 8\n")
    f.write("exp_tbl:\n")
    vals = [
        ("EXP_ADLER_WIKI",      adler32_ref(b"Wikipedia")),
        ("EXP_ADLER_CHECK",     adler32_ref(b"123456789")),
        ("EXP_ADLER_BIG6000",   adler32_ref(big_buf[:6000])),
        ("EXP_ADLER_BIG12000",  adler32_ref(big_buf)),
        ("EXP_F16_ABCDE",       fletcher16_ref(b"abcde")),
        ("EXP_F16_ABCDEF",      fletcher16_ref(b"abcdef")),
        ("EXP_F16_ABCDEFGH",    fletcher16_ref(b"abcdefgh")),
        ("EXP_F16_BIG6000",     fletcher16_ref(big_buf[:6000])),
        ("EXP_F32_ABCDE",       fletcher32_ref(b"abcde")),
        ("EXP_F32_ABCDEF",      fletcher32_ref(b"abcdef")),
        ("EXP_F32_BIG6001",     fletcher32_ref(big_buf[:6001])),
        ("EXP_F64_ABCDE",       fletcher64_ref(b"abcde")),
        ("EXP_F64_ABCDEF",      fletcher64_ref(b"abcdef")),
        ("EXP_F64_ABCDEFG",     fletcher64_ref(b"abcdefg")),
        ("EXP_F64_ABCDEFGH",    fletcher64_ref(b"abcdefgh")),
        ("EXP_F64_BIG6003",     fletcher64_ref(big_buf[:6003])),
        ("EXP_BSD16_CHECK",     bsd16_ref(b"123456789")),
        ("EXP_BSD16_BIG6000",   bsd16_ref(big_buf[:6000])),
        ("EXP_SYSV_CHECK",      sysv_ref(b"123456789")),
        ("EXP_SYSV_BIG6000",    sysv_ref(big_buf[:6000])),
        ("EXP_P8_EMPTY",        pearson8_ref(b"")),
        ("EXP_P8_CHECK",        pearson8_ref(b"123456789")),
        ("EXP_P8_ABC",          pearson8_ref(b"abc")),
        ("EXP_P64_EMPTY",       pearson64_ref(b"")),
        ("EXP_P64_CHECK",       pearson64_ref(b"123456789")),
        ("EXP_P64_ABC",         pearson64_ref(b"abc")),
        ("EXP_CRC_CUSTOM_ASYM", custom_asym),
    ]
    for idx, (name, val) in enumerate(vals):
        f.write(f"\tqword 0x{val:016x} // [{idx}] {name}\n")

    f.write("\nalign 8\n")
    f.write("big_buf:\n")
    for i in range(0, len(big_buf), 16):
        chunk = big_buf[i:i+16]
        f.write("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk) + "\n")
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/hash/adler32.hydro" as adler32
import "std/hash/crc.hydro" as crc
import "std/hash/fletcher.hydro" as fletcher
import "std/hash/checksum.hydro" as checksum

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let exp @ abi.s0, tmp1 @ abi.s1, tmp2 @ abi.s2, stp @ abi.s3, spcp @ abi.s4

		frame locals(st: u8[2080], spc: u8[32]), align 16
			addr.near @exp, exp_tbl
			addr_stack @stp, frame.st
			addr_stack @spcp, frame.spc

			// ================================================================
			// 1. Adler-32 tests (empty, Wikipedia, 123456789, 6000B, 12000B, chunked, combine)
			// ================================================================
			// Empty -> 1
			addr.near @a0, str_check
			a1 = 0
			invoke adler32.hash
			if rv ~= 1 then
				a0 = 1
				invoke _exit_code
			end

			// "Wikipedia"
			addr.near @a0, str_wiki
			a1 = 9
			invoke adler32.hash
			tmp1 = mem64[exp + 0 * 8]
			if rv ~= tmp1 then
				a0 = 2
				invoke _exit_code
			end

			// "123456789"
			addr.near @a0, str_check
			a1 = 9
			invoke adler32.hash
			tmp1 = mem64[exp + 1 * 8]
			if rv ~= tmp1 then
				a0 = 3
				invoke _exit_code
			end

			// 6000 bytes (crosses 5552 modulo boundary)
			addr.near @a0, big_buf
			a1 = 6000
			invoke adler32.hash
			tmp1 = mem64[exp + 2 * 8]
			if rv ~= tmp1 then
				a0 = 4
				invoke _exit_code
			end

			// 12000 bytes (crosses 2x 5552 boundaries)
			addr.near @a0, big_buf
			a1 = 12000
			invoke adler32.hash
			tmp1 = mem64[exp + 3 * 8]
			if rv ~= tmp1 then
				a0 = 5
				invoke _exit_code
			end

			// Incremental update: 3000 + 5553 + 3447 = 12000 bytes
			a0 = 1
			addr.near @a1, big_buf
			a2 = 3000
			invoke adler32.update
			a0 = rv
			addr.near @a1, big_buf
			tmp2 = 3000
			a1 += tmp2
			a2 = 5553
			invoke adler32.update
			a0 = rv
			addr.near @a1, big_buf
			tmp2 = 8553
			a1 += tmp2
			a2 = 3447
			invoke adler32.update
			tmp1 = mem64[exp + 3 * 8]
			if rv ~= tmp1 then
				a0 = 6
				invoke _exit_code
			end

			// combine(hash(big_buf[0..6000]), hash(big_buf[6000..12000]), 6000) == hash(big_buf[0..12000])
			addr.near @a0, big_buf
			a1 = 6000
			invoke adler32.hash
			tmp1 = rv
			addr.near @a0, big_buf
			tmp2 = 6000
			a0 += tmp2
			a1 = 6000
			invoke adler32.hash
			a1 = rv
			a0 = tmp1
			a2 = 6000
			invoke adler32.combine
			tmp1 = mem64[exp + 3 * 8]
			if rv ~= tmp1 then
				a0 = 7
				invoke _exit_code
			end

			// combine with empty second part (len2 = 0)
			addr.near @a0, str_wiki
			a1 = 9
			invoke adler32.hash
			tmp1 = rv
			a0 = tmp1
			a1 = 1
			a2 = 0
			invoke adler32.combine
			if rv ~= tmp1 then
				a0 = 8
				invoke _exit_code
			end

			// ================================================================
			// 2. All 15 CRC direct presets on "123456789"
			// ================================================================
			// crc8_smbus -> 0xF4
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc8_smbus
			if rv ~= 0xf4 then
				a0 = 10
				invoke _exit_code
			end

			// crc8_maxim -> 0xA1
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc8_maxim
			if rv ~= 0xa1 then
				a0 = 11
				invoke _exit_code
			end

			// crc16_ccitt -> 0x31C3
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc16_ccitt
			tmp1 = 0x31c3
			if rv ~= tmp1 then
				a0 = 12
				invoke _exit_code
			end

			// crc16_ibm -> 0xBB3D
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc16_ibm
			tmp1 = 0xbb3d
			if rv ~= tmp1 then
				a0 = 13
				invoke _exit_code
			end

			// crc16_modbus -> 0x4B37
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc16_modbus
			tmp1 = 0x4b37
			if rv ~= tmp1 then
				a0 = 14
				invoke _exit_code
			end

			// crc16_kermit -> 0x2189
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc16_kermit
			tmp1 = 0x2189
			if rv ~= tmp1 then
				a0 = 15
				invoke _exit_code
			end

			// crc32_ieee -> 0xCBF43926
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc32_ieee
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 0 * 8]
			if rv ~= tmp1 then
				a0 = 16
				invoke _exit_code
			end

			// crc32_bzip2 -> 0xFC891918
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc32_bzip2
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 1 * 8]
			if rv ~= tmp1 then
				a0 = 17
				invoke _exit_code
			end

			// crc32_mpeg2 -> 0x0376E6E7
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc32_mpeg2
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 2 * 8]
			if rv ~= tmp1 then
				a0 = 18
				invoke _exit_code
			end

			// crc32_posix -> 0x765E7680
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc32_posix
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 3 * 8]
			if rv ~= tmp1 then
				a0 = 19
				invoke _exit_code
			end

			// crc32c -> 0xE3069283
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc32c
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 4 * 8]
			if rv ~= tmp1 then
				a0 = 20
				invoke _exit_code
			end

			// crc64_ecma -> 0x6C40DF5F0B497347
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc64_ecma
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 5 * 8]
			if rv ~= tmp1 then
				a0 = 21
				invoke _exit_code
			end

			// crc64_iso -> 0xB90956C775A41001
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc64_iso
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 6 * 8]
			if rv ~= tmp1 then
				a0 = 22
				invoke _exit_code
			end

			// crc64_xz -> 0x995DC9BBDF1939FA
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc64_xz
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 7 * 8]
			if rv ~= tmp1 then
				a0 = 23
				invoke _exit_code
			end

			// crc64_nvme -> 0xAE8B14860A799888
			addr.near @a0, str_check
			a1 = 9
			invoke crc.crc64_nvme
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 8 * 8]
			if rv ~= tmp1 then
				a0 = 24
				invoke _exit_code
			end

			// Empty input preset checks
			addr.near @a0, str_check
			a1 = 0
			invoke crc.crc32_ieee
			if rv ~= 0 then
				a0 = 25
				invoke _exit_code
			end

			addr.near @a0, str_check
			a1 = 0
			invoke crc.crc16_modbus
			tmp1 = 0xffff
			if rv ~= tmp1 then
				a0 = 26
				invoke _exit_code
			end

			// ================================================================
			// 3. Generic table-driven CRC (init + hash + chunked update + finish)
			// ================================================================
			// Reflected 32-bit (CRC-32 IEEE) table-driven + chunked "1234" + "56789"
			addr.near @a1, spec_t_ieee
			a0 = stp
			invoke crc.init
			a0 = stp
			addr.near @a1, str_check
			a2 = 9
			invoke crc.hash
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 0 * 8]
			if rv ~= tmp1 then
				a0 = 27
				invoke _exit_code
			end

			// Incremental update + finish for reflected CRC-32 IEEE
			a0 = stp
			a1 = 1
			a1 <<= 32
			a1 -= 1
			addr.near @a2, str_check
			a3 = 4
			invoke crc.update
			a1 = rv
			a0 = stp
			addr.near @a2, str_check
			a2 += 4
			a3 = 5
			invoke crc.update
			a1 = rv
			a0 = stp
			invoke crc.finish
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 0 * 8]
			if rv ~= tmp1 then
				a0 = 28
				invoke _exit_code
			end

			// Normal 64-bit (CRC-64 ECMA) table-driven + chunked "1234" + "56789"
			addr.near @a1, spec_t_ecma
			a0 = stp
			invoke crc.init
			a0 = stp
			addr.near @a1, str_check
			a2 = 9
			invoke crc.hash
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 5 * 8]
			if rv ~= tmp1 then
				a0 = 29
				invoke _exit_code
			end

			a0 = stp
			a1 = 0
			addr.near @a2, str_check
			a3 = 4
			invoke crc.update
			a1 = rv
			a0 = stp
			addr.near @a2, str_check
			a2 += 4
			a3 = 5
			invoke crc.update
			a1 = rv
			a0 = stp
			invoke crc.finish
			addr.near @tmp2, crc_exp_tbl
			tmp1 = mem64[tmp2 + 5 * 8]
			if rv ~= tmp1 then
				a0 = 30
				invoke _exit_code
			end

			// Normal 8-bit (CRC-8 SMBUS) table-driven
			addr.near @a1, spec_t_smbus
			a0 = stp
			invoke crc.init
			a0 = stp
			addr.near @a1, str_check
			a2 = 9
			invoke crc.hash
			if rv ~= 0xf4 then
				a0 = 31
				invoke _exit_code
			end

			// Custom asymmetric ref_in=0, ref_out=1 CRC-16: both compute and init+hash
			addr.near @a0, spec_t_asym
			addr.near @a1, str_check
			a2 = 9
			invoke crc.compute
			tmp1 = mem64[exp + 26 * 8]
			if rv ~= tmp1 then
				a0 = 32
				invoke _exit_code
			end
			addr.near @a1, spec_t_asym
			a0 = stp
			invoke crc.init
			a0 = stp
			addr.near @a1, str_check
			a2 = 9
			invoke crc.hash
			tmp1 = mem64[exp + 26 * 8]
			if rv ~= tmp1 then
				a0 = 33
				invoke _exit_code
			end

			// ================================================================
			// 4. Fletcher-16, Fletcher-32, Fletcher-64 (empty, Wikipedia, odd tails, large, chunked)
			// ================================================================
			// Fletcher-16
			addr.near @a0, str_abcdefgh
			a1 = 0
			invoke fletcher.fletcher16
			if rv ~= 0 then
				a0 = 40
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 5
			invoke fletcher.fletcher16
			tmp1 = mem64[exp + 4 * 8]
			if rv ~= tmp1 then
				a0 = 41
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 6
			invoke fletcher.fletcher16
			tmp1 = mem64[exp + 5 * 8]
			if rv ~= tmp1 then
				a0 = 42
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 8
			invoke fletcher.fletcher16
			tmp1 = mem64[exp + 6 * 8]
			if rv ~= tmp1 then
				a0 = 43
				invoke _exit_code
			end

			addr.near @a0, big_buf
			a1 = 6000
			invoke fletcher.fletcher16
			tmp1 = mem64[exp + 7 * 8]
			if rv ~= tmp1 then
				a0 = 44
				invoke _exit_code
			end

			// Fletcher-16 incremental update
			a0 = 0
			addr.near @a1, big_buf
			a2 = 2500
			invoke fletcher.fletcher16_update
			a0 = rv
			addr.near @a1, big_buf
			tmp2 = 2500
			a1 += tmp2
			a2 = 3500
			invoke fletcher.fletcher16_update
			tmp1 = mem64[exp + 7 * 8]
			if rv ~= tmp1 then
				a0 = 45
				invoke _exit_code
			end

			// Fletcher-32 (odd 5 bytes, even 6 bytes, large 6001 bytes, chunked)
			addr.near @a0, str_abcdefgh
			a1 = 5
			invoke fletcher.fletcher32
			tmp1 = mem64[exp + 8 * 8]
			if rv ~= tmp1 then
				a0 = 46
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 6
			invoke fletcher.fletcher32
			tmp1 = mem64[exp + 9 * 8]
			if rv ~= tmp1 then
				a0 = 47
				invoke _exit_code
			end

			addr.near @a0, big_buf
			a1 = 6001
			invoke fletcher.fletcher32
			tmp1 = mem64[exp + 10 * 8]
			if rv ~= tmp1 then
				a0 = 48
				invoke _exit_code
			end

			a0 = 0
			addr.near @a1, big_buf
			a2 = 2000
			invoke fletcher.fletcher32_update
			a0 = rv
			addr.near @a1, big_buf
			tmp2 = 2000
			a1 += tmp2
			a2 = 4001
			invoke fletcher.fletcher32_update
			tmp1 = mem64[exp + 10 * 8]
			if rv ~= tmp1 then
				a0 = 49
				invoke _exit_code
			end

			// Fletcher-64 (5, 6, 7, 8, 6003 bytes, chunked)
			addr.near @a0, str_abcdefgh
			a1 = 5
			invoke fletcher.fletcher64
			tmp1 = mem64[exp + 11 * 8]
			if rv ~= tmp1 then
				a0 = 50
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 6
			invoke fletcher.fletcher64
			tmp1 = mem64[exp + 12 * 8]
			if rv ~= tmp1 then
				a0 = 51
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 7
			invoke fletcher.fletcher64
			tmp1 = mem64[exp + 13 * 8]
			if rv ~= tmp1 then
				a0 = 52
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 8
			invoke fletcher.fletcher64
			tmp1 = mem64[exp + 14 * 8]
			if rv ~= tmp1 then
				a0 = 53
				invoke _exit_code
			end

			addr.near @a0, big_buf
			a1 = 6003
			invoke fletcher.fletcher64
			tmp1 = mem64[exp + 15 * 8]
			if rv ~= tmp1 then
				a0 = 54
				invoke _exit_code
			end

			a0 = 0
			addr.near @a1, big_buf
			a2 = 2000
			invoke fletcher.fletcher64_update
			a0 = rv
			addr.near @a1, big_buf
			tmp2 = 2000
			a1 += tmp2
			a2 = 4003
			invoke fletcher.fletcher64_update
			tmp1 = mem64[exp + 15 * 8]
			if rv ~= tmp1 then
				a0 = 55
				invoke _exit_code
			end

			// ================================================================
			// 5. Checksums: bsd16, sysv, luhn, verhoeff, damm, pearson8/64
			// ================================================================
			// bsd16
			addr.near @a0, str_check
			a1 = 0
			invoke checksum.bsd16
			if rv ~= 0 then
				a0 = 60
				invoke _exit_code
			end

			addr.near @a0, str_check
			a1 = 9
			invoke checksum.bsd16
			tmp1 = mem64[exp + 16 * 8]
			if rv ~= tmp1 then
				a0 = 61
				invoke _exit_code
			end

			addr.near @a0, big_buf
			a1 = 6000
			invoke checksum.bsd16
			tmp1 = mem64[exp + 17 * 8]
			if rv ~= tmp1 then
				a0 = 62
				invoke _exit_code
			end

			// sysv
			addr.near @a0, str_check
			a1 = 0
			invoke checksum.sysv
			if rv ~= 0 then
				a0 = 63
				invoke _exit_code
			end

			addr.near @a0, str_check
			a1 = 9
			invoke checksum.sysv
			tmp1 = mem64[exp + 18 * 8]
			if rv ~= tmp1 then
				a0 = 64
				invoke _exit_code
			end

			addr.near @a0, big_buf
			a1 = 6000
			invoke checksum.sysv
			tmp1 = mem64[exp + 19 * 8]
			if rv ~= tmp1 then
				a0 = 65
				invoke _exit_code
			end

			// Luhn: "7992739871" -> digit 3; "79927398713" -> valid; "79927398714" -> invalid
			addr.near @a0, str_luhn_base
			a1 = 10
			invoke checksum.luhn_digit
			if rv ~= 3 then
				a0 = 66
				invoke _exit_code
			end

			addr.near @a0, str_luhn_ok
			a1 = 11
			invoke checksum.luhn_check
			if rv ~= 1 then
				a0 = 67
				invoke _exit_code
			end

			addr.near @a0, str_luhn_bad
			a1 = 11
			invoke checksum.luhn_check
			if rv ~= 0 then
				a0 = 68
				invoke _exit_code
			end

			// Luhn negative tests (empty & invalid chars)
			addr.near @a0, str_luhn_ok
			a1 = 0
			invoke checksum.luhn_check
			if rv ~= 0 then
				a0 = 69
				invoke _exit_code
			end

			addr.near @a0, str_luhn_ok
			a1 = 0
			invoke checksum.luhn_digit
			tmp1 = 0
			tmp1 -= 1
			if rv ~= tmp1 then
				a0 = 70
				invoke _exit_code
			end

			addr.near @a0, str_bad_digits
			a1 = 5
			invoke checksum.luhn_digit
			tmp1 = 0
			tmp1 -= 1
			if rv ~= tmp1 then
				a0 = 71
				invoke _exit_code
			end

			// Verhoeff: "236" -> 3, "2363" -> valid, "2364" -> invalid, empty/bad -> false/-1
			addr.near @a0, str_verh_base
			a1 = 3
			invoke checksum.verhoeff_digit
			if rv ~= 3 then
				a0 = 72
				invoke _exit_code
			end

			addr.near @a0, str_verh_ok
			a1 = 4
			invoke checksum.verhoeff_check
			if rv ~= 1 then
				a0 = 73
				invoke _exit_code
			end

			addr.near @a0, str_verh_bad
			a1 = 4
			invoke checksum.verhoeff_check
			if rv ~= 0 then
				a0 = 74
				invoke _exit_code
			end

			addr.near @a0, str_bad_digits
			a1 = 5
			invoke checksum.verhoeff_digit
			tmp1 = 0
			tmp1 -= 1
			if rv ~= tmp1 then
				a0 = 75
				invoke _exit_code
			end

			addr.near @a0, str_verh_ok
			a1 = 0
			invoke checksum.verhoeff_check
			if rv ~= 0 then
				a0 = 76
				invoke _exit_code
			end

			// Damm: "572" -> 4, "5724" -> valid, "5725" -> invalid, empty/bad -> false/-1
			addr.near @a0, str_damm_base
			a1 = 3
			invoke checksum.damm_digit
			if rv ~= 4 then
				a0 = 77
				invoke _exit_code
			end

			addr.near @a0, str_damm_ok
			a1 = 4
			invoke checksum.damm_check
			if rv ~= 1 then
				a0 = 78
				invoke _exit_code
			end

			addr.near @a0, str_damm_bad
			a1 = 4
			invoke checksum.damm_check
			if rv ~= 0 then
				a0 = 79
				invoke _exit_code
			end

			addr.near @a0, str_bad_digits
			a1 = 5
			invoke checksum.damm_digit
			tmp1 = 0
			tmp1 -= 1
			if rv ~= tmp1 then
				a0 = 80
				invoke _exit_code
			end

			addr.near @a0, str_damm_ok
			a1 = 0
			invoke checksum.damm_check
			if rv ~= 0 then
				a0 = 81
				invoke _exit_code
			end

			// Pearson8 & Pearson64 (empty, "123456789", "abc")
			addr.near @a0, str_check
			a1 = 0
			invoke checksum.pearson8
			tmp1 = mem64[exp + 20 * 8]
			if rv ~= tmp1 then
				a0 = 82
				invoke _exit_code
			end

			addr.near @a0, str_check
			a1 = 9
			invoke checksum.pearson8
			tmp1 = mem64[exp + 21 * 8]
			if rv ~= tmp1 then
				a0 = 83
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 3
			invoke checksum.pearson8
			tmp1 = mem64[exp + 22 * 8]
			if rv ~= tmp1 then
				a0 = 84
				invoke _exit_code
			end

			addr.near @a0, str_check
			a1 = 0
			invoke checksum.pearson64
			tmp1 = mem64[exp + 23 * 8]
			if rv ~= tmp1 then
				a0 = 85
				invoke _exit_code
			end

			addr.near @a0, str_check
			a1 = 9
			invoke checksum.pearson64
			tmp1 = mem64[exp + 24 * 8]
			if rv ~= tmp1 then
				a0 = 86
				invoke _exit_code
			end

			addr.near @a0, str_abcdefgh
			a1 = 3
			invoke checksum.pearson64
			tmp1 = mem64[exp + 25 * 8]
			if rv ~= tmp1 then
				a0 = 87
				invoke _exit_code
			end

			// All checks passed!
			a0 = 0
			invoke _exit_code
		end
	end

str_wiki:
	byte "Wikipedia"
str_check:
	byte "123456789"
str_abcdefgh:
	byte "abcdefgh"
str_luhn_base:
	byte "7992739871"
str_luhn_ok:
	byte "79927398713"
str_luhn_bad:
	byte "79927398714"
str_verh_base:
	byte "236"
str_verh_ok:
	byte "2363"
str_verh_bad:
	byte "2364"
str_damm_base:
	byte "572"
str_damm_ok:
	byte "5724"
str_damm_bad:
	byte "5725"
str_bad_digits:
	byte "12a45"

align 8
crc_exp_tbl:
	qword 0x00000000cbf43926 // [0] crc32_ieee
	qword 0x00000000fc891918 // [1] crc32_bzip2
	qword 0x000000000376e6e7 // [2] crc32_mpeg2
	qword 0x00000000765e7680 // [3] crc32_posix
	qword 0x00000000e3069283 // [4] crc32c
	qword 0x6c40df5f0b497347 // [5] crc64_ecma
	qword 0xb90956c775a41001 // [6] crc64_iso
	qword 0x995dc9bbdf1939fa // [7] crc64_xz
	qword 0xae8b14860a799888 // [8] crc64_nvme

spec_t_ieee:
	qword 0x04c11db7, 0xffffffff, 0xffffffff
	byte 32, 1, 1, 0, 0, 0, 0, 0

spec_t_ecma:
	qword 0x42f0e1eba9ea3693, 0x0000000000000000, 0x0000000000000000
	byte 64, 0, 0, 0, 0, 0, 0, 0

spec_t_smbus:
	qword 0x07, 0x00, 0x00
	byte 8, 0, 0, 0, 0, 0, 0, 0

spec_t_asym:
	qword 0x1021, 0x1d0f, 0xffff
	byte 16, 0, 1, 0, 0, 0, 0, 0
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'

emit crc.rodata
emit checksum.rodata
emit adler32.text
emit crc.text
emit fletcher.text
emit checksum.text

_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (Adler-32, 15 CRCs + table engine, Fletcher-16/32/64, BSD16/SysV/Luhn/Verhoeff/Damm/Pearson)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (Adler-32, 15 CRCs + table engine, Fletcher-16/32/64, BSD16/SysV/Luhn/Verhoeff/Damm/Pearson)!"

echo "ALL TESTS PASSED: tests/test_std_hash_crc.sh"
