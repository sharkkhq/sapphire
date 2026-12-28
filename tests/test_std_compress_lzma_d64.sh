#!/usr/bin/env bash
# tests/test_std_compress_lzma_d64.sh — Dual-Arch Verification Suite for std/compress/lzma.hydro & std/compress/deflate64.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_lzma_d64.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_lzma_d64.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/compress/lzma.hydro
	std/compress/deflate64.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/lzma.hydro" as lzma
import "std/compress/deflate64.hydro" as d64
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
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
out_d64=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/compress/deflate64.hydro 2>&1)
if [ "$(printf '%s\n' "$out_d64" | grep -c '10 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$out_d64"
	echo "FAIL: direct check failed on std/compress/deflate64.hydro"
	exit 1
fi
out_lzma_a64=$("$SAPPHIRE" check --target aapcs64,darwin_a64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/compress/lzma.hydro 2>&1)
if [ "$(printf '%s\n' "$out_lzma_a64" | grep -c '85 proven, 0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	printf '%s\n' "$out_lzma_a64"
	echo "FAIL: direct check failed on std/compress/lzma.hydro (aapcs64,darwin_a64)"
	exit 1
fi
echo "PASS: deflate64.asm (4/4 targets) & lzma.asm (aapcs64,darwin_a64) passed direct check with 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 4 Targets (sysv_x64, aapcs64, darwin_a64, win64_x64) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/enc/range_coder.hydro" as rc
import "std/enc/transforms.hydro" as xform
import "std/hash/crc.hydro" as crc
import "std/hash/crc32.hydro" as crc32
import "std/crypto/sha256.hydro" as sha256
import "std/compress/lzma.hydro" as lzma
import "std/compress/deflate64.hydro" as d64

org 0x400000

emit crc.rodata
emit crc32.rodata
emit d64.rodata
emit rc.text
emit xform.text
emit crc.text
emit crc32.text
emit sha256.text
emit lzma.text
emit d64.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '95 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: expected '95 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 95/95 contracts PROVEN (380/380 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing Both Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/lzma.hydro" as lzma
import "std/compress/deflate64.hydro" as d64

region text
export function check_lzma_ffi(p: *const lzma.LzmaParams): usize
	local sc: usize = lzma.lzma_scratch_size(3, 0, 65536)
	local n1: usize, ok1: bool = lzma.lzma_decode_raw(p)
	local n2: usize, ok2: bool = lzma.lzma_decode(p)
	local n3: usize, ok3: bool = lzma.lzma_encode(p)
	local n4: usize, ok4: bool = lzma.lzma2_decode(p)
	local n5: usize, ok5: bool = lzma.lzma2_encode(p)
	local n6: usize, ok6: bool = lzma.xz_decompress(p)
	local n7: usize, ok7: bool = lzma.xz_compress(p)
	if ok1 and ok2 and ok3 and ok4 and ok5 and ok6 and ok7 then
		return sc + n1 + n2 + n3 + n4 + n5 + n6 + n7
	end
	return 0
end

export function check_d64_ffi(p: *const d64.Deflate64Params): usize
	local sc: usize = d64.scratch_size()
	local n1: usize, ok1: bool = d64.compress(p)
	local n2: usize, ok2: bool = d64.decompress(p)
	if ok1 and ok2 then
		return sc + n1 + n2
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
	echo "PASS: Hydro FFI check passed for both lzma.asm and deflate64.asm!"
fi

echo "=== 5. Build Dual-Arch Runtime Harness (x86_64 + AArch64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/enc/range_coder.hydro" as rc
import "std/enc/transforms.hydro" as xform
import "std/hash/crc.hydro" as crc
import "std/hash/crc32.hydro" as crc32
import "std/crypto/sha256.hydro" as sha256
import "std/compress/lzma.hydro" as lzma
import "std/compress/deflate64.hydro" as d64

BASE = 0x400000
org BASE

IN_CAP      = 262144
OUT_CAP     = 262144
SCRATCH_CAP = 524288
WORK_CAP    = 1024
BSS_TOTAL   = IN_CAP + OUT_CAP + SCRATCH_CAP + WORK_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit crc.rodata
emit crc32.rodata
emit d64.rodata
emit rc.text
emit xform.text
emit crc.text
emit crc32.text
emit sha256.text
emit lzma.text
emit d64.text

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_mode @ abi.s0, s_inlen @ abi.s1, s_in @ abi.s2, s_out @ abi.s3, s_scr @ abi.s4

		// Read argv[1][0] from Linux initial stack
		if_arch x86_64
			mov @t0, [rsp]
			mov @t1, [rsp + 16]
		elseif_arch aarch64
			ldr @t0, [sp]
			ldr @t1, [sp, #16]
		end
		if t0 <u 2 then
			a0 = 2
			sys_trap sys.SYS_EXIT
		end
		s_mode = mem8[t1]

		addr.near @s_in, bss_base
		s_out := s_in
		movi @t0, IN_CAP
		s_out += t0
		s_scr := s_out
		movi @t0, OUT_CAP
		s_scr += t0

		// Read stdin into s_in[0..IN_CAP]
		s_inlen = 0
		t0 = 1
		while t0 ~= 0 do
			movi @t1, IN_CAP
			if s_inlen >=u t1 then
				break
			end
			a0 = 0
			a1 := s_in
			a1 += s_inlen
			a2 := t1
			a2 -= s_inlen
			sys_trap sys.SYS_READ
			if r0 <=s 0 then
				break
			end
			s_inlen += r0
			t0 = 1
		end

		// Pointer to params struct at s_scr + SCRATCH_CAP
		t0 := s_scr
		movi @t1, SCRATCH_CAP
		t0 += t1

		// Fill LzmaParams / Deflate64Params (first 6 qwords are identical!)
		mem64[t0 + lzma.LzmaParams.src] = s_in
		mem64[t0 + lzma.LzmaParams.src_len] = s_inlen
		mem64[t0 + lzma.LzmaParams.dst] = s_out
		movi @t1, OUT_CAP
		// Modes 'A', 'B', 'C' test tiny dst_cap (4 bytes)
		if s_mode == 65 then
			t1 = 4
		elseif s_mode == 66 then
			t1 = 4
		elseif s_mode == 67 then
			t1 = 4
		end
		mem64[t0 + lzma.LzmaParams.dst_cap] = t1
		mem64[t0 + lzma.LzmaParams.scratch] = s_scr
		movi @t1, SCRATCH_CAP
		mem64[t0 + lzma.LzmaParams.scratch_len] = t1
		// Default props = 0x5D (lc=3, lp=0, pb=2), dict_size = 65536
		t1 = 0x5D
		mem32[t0 + lzma.LzmaParams.props] = t1
		movi @t1, 65536
		mem32[t0 + lzma.LzmaParams.dict_size] = t1

		a0 := t0
		// Mode dispatch:
		// '1' (49): lzma_decode
		// '2' (50): lzma_encode
		// '3' (51): lzma2_decode
		// '4' (52): lzma2_encode
		// '5' (53): xz_decompress
		// '6' (54): xz_compress
		// '7' (55): d64.decompress
		// '8' (56): d64.compress
		// 'A' (65): lzma_decode with dst_cap=4
		// 'B' (66): xz_decompress with dst_cap=4
		// 'C' (67): d64.decompress with dst_cap=4
		if s_mode == 49 then
			invoke lzma.lzma_decode
		elseif s_mode == 50 then
			invoke lzma.lzma_encode
		elseif s_mode == 51 then
			invoke lzma.lzma2_decode
		elseif s_mode == 52 then
			invoke lzma.lzma2_encode
		elseif s_mode == 53 then
			invoke lzma.xz_decompress
		elseif s_mode == 54 then
			invoke lzma.xz_compress
		elseif s_mode == 55 then
			invoke d64.decompress
		elseif s_mode == 56 then
			invoke d64.compress
		elseif s_mode == 65 then
			invoke lzma.lzma_decode
		elseif s_mode == 66 then
			invoke lzma.xz_decompress
		elseif s_mode == 67 then
			invoke d64.decompress
		else
			r0 = 0
			r1 = 0
		end

		if r1 == 0 then
			a0 = 1
			sys_trap sys.SYS_EXIT
		end

		// Write r0 bytes from s_out to stdout
		s_inlen := r0
		s_mode = 0
		while s_mode <u s_inlen do
			a0 = 1
			a1 := s_out
			a1 += s_mode
			a2 := s_inlen
			a2 -= s_mode
			sys_trap sys.SYS_WRITE
			if r0 <=s 0 then
				a0 = 3
				sys_trap sys.SYS_EXIT
			end
			s_mode += r0
		end

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

file_end:
align 4096
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"
echo "PASS: built both harness_x64 and harness_a64."

echo "=== 6. Dual-Arch Runtime Interop & Stress Verification (x86_64 + AArch64 QEMU) ==="

run_py_suite() {
	local arch="$1"
	local runner="$2"
	python3 - "$arch" "$runner" "$TMP/harness_${arch}" <<'PYEOF'
import lzma, os, random, struct, subprocess, sys

arch, runner, binpath = sys.argv[1], sys.argv[2], sys.argv[3]
cmd_prefix = ([runner] if runner else []) + [binpath]

def run_bin(mode: str, data: bytes):
    p = subprocess.run(cmd_prefix + [mode], input=data, capture_output=True)
    return p.returncode, p.stdout

def run_xz(args, data: bytes):
    p = subprocess.run(["xz"] + args, input=data, capture_output=True)
    assert p.returncode == 0, f"xz {args} failed: {p.stderr}"
    return p.stdout

rng = random.Random(20261217)
payloads = {
    "empty": b"",
    "single": b"X",
    "tiny": b"Hello, Sapphire LZMA & Deflate64!",
    "repetitive": (b"The quick brown fox jumps over the lazy dog. 0123456789! " * 200),
    "binary_mixed": bytes(rng.getrandbits(8) for _ in range(1024)) + b"ABCD" * 512 + bytes(rng.getrandbits(8) for _ in range(1024)),
    "incompressible": bytes(rng.getrandbits(8) for _ in range(4096)),
}

# ------------------------------------------------------------------
# 1. LZMA1: Python FORMAT_ALONE -> Sapphire lzma_decode
# ------------------------------------------------------------------
for name, data in payloads.items():
    comp = lzma.compress(data, format=lzma.FORMAT_ALONE)
    rc, out = run_bin("1", comp)
    assert rc == 0 and out == data, f"[{arch}] lzma_decode(py FORMAT_ALONE, {name}) failed: rc={rc}, len={len(out)} vs {len(data)}"

# Custom lc/lp/pb combinations
for (lc, lp, pb) in [(0, 0, 0), (3, 0, 2), (2, 2, 1), (4, 0, 0)]:
    data = payloads["repetitive"]
    comp = lzma.compress(data, format=lzma.FORMAT_ALONE, filters=[{"id": lzma.FILTER_LZMA1, "lc": lc, "lp": lp, "pb": pb, "dict_size": 16384}])
    rc, out = run_bin("1", comp)
    assert rc == 0 and out == data, f"[{arch}] lzma_decode(lc={lc},lp={lp},pb={pb}) failed: rc={rc}"

# Unknown unpack_size (0xFFFFFFFFFFFFFFFF) + EOS marker (streaming LZMACompressor!)
for name in ("empty", "tiny", "repetitive"):
    data = payloads[name]
    c = lzma.LZMACompressor(format=lzma.FORMAT_ALONE)
    comp = c.compress(data) + c.flush()
    # Verify header has 0xFFFFFFFFFFFFFFFF
    assert struct.unpack_from("<Q", comp, 5)[0] == 0xFFFFFFFFFFFFFFFF
    rc, out = run_bin("1", comp)
    assert rc == 0 and out == data, f"[{arch}] lzma_decode(EOS unknown size, {name}) failed: rc={rc}, len={len(out)}"

# ------------------------------------------------------------------
# 2. LZMA1: Sapphire lzma_encode -> Python FORMAT_ALONE & /usr/bin/xz
# ------------------------------------------------------------------
for name, data in payloads.items():
    rc, comp = run_bin("2", data)
    assert rc == 0, f"[{arch}] lzma_encode({name}) failed: rc={rc}"
    dec_py = lzma.decompress(comp, format=lzma.FORMAT_ALONE)
    assert dec_py == data, f"[{arch}] py lzma.decompress(sapphire lzma_encode, {name}) mismatch"
    dec_xz = run_xz(["--format=lzma", "-d"], comp)
    assert dec_xz == data, f"[{arch}] xz -d(sapphire lzma_encode, {name}) mismatch"
    rc2, dec_sap = run_bin("1", comp)
    assert rc2 == 0 and dec_sap == data, f"[{arch}] sapphire self-roundtrip lzma({name}) failed"

# ------------------------------------------------------------------
# 3. LZMA2: Sapphire lzma2_encode <-> lzma2_decode (multi-chunk + incompressible fallback)
# ------------------------------------------------------------------
lzma2_big = (b"SAPPHIRE_LZMA2_BLOCK_" * 2000) + bytes(rng.getrandbits(8) for _ in range(30000)) + (b"END_PATTERN_999" * 1000)
for name, data in list(payloads.items()) + [("multi_chunk_80k", lzma2_big)]:
    rc, comp = run_bin("4", data)
    assert rc == 0, f"[{arch}] lzma2_encode({name}) failed: rc={rc}"
    rc2, dec = run_bin("3", comp)
    assert rc2 == 0 and dec == data, f"[{arch}] lzma2_decode({name}) failed: rc={rc2}, len={len(dec)} vs {len(data)}"

# ------------------------------------------------------------------
# 4. .xz Container: Python FORMAT_XZ (ALL checks + x86/ARM64 BCJ!) -> Sapphire xz_decompress
# ------------------------------------------------------------------
for check_name, check_id in [
    ("NONE", lzma.CHECK_NONE),
    ("CRC32", lzma.CHECK_CRC32),
    ("CRC64", lzma.CHECK_CRC64),
    ("SHA256", lzma.CHECK_SHA256),
]:
    for name in ("empty", "tiny", "repetitive", "binary_mixed"):
        data = payloads[name]
        comp = lzma.compress(data, format=lzma.FORMAT_XZ, check=check_id)
        rc, out = run_bin("5", comp)
        assert rc == 0 and out == data, f"[{arch}] xz_decompress(check={check_name}, {name}) failed: rc={rc}"

# Synthetic x86 machine code with E8 CALL / E9 JMP for x86 BCJ filter
x86_code = bytearray()
for i in range(400):
    x86_code += bytes([0x55, 0x48, 0x89, 0xE5, 0xE8]) + struct.pack("<i", -((i * 17) & 0xFFFF)) + bytes([0xE9]) + struct.pack("<i", (i * 13) & 0xFFFF) + bytes([0xC3, 0x90])
x86_code = bytes(x86_code)
xz_x86_py = lzma.compress(x86_code, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC64, filters=[{"id": lzma.FILTER_X86}, {"id": lzma.FILTER_LZMA2}])
rc, out = run_bin("5", xz_x86_py)
assert rc == 0 and out == x86_code, f"[{arch}] xz_decompress(x86 BCJ py) failed: rc={rc}"
xz_x86_cli = run_xz(["--x86", "--lzma2"], x86_code)
rc, out = run_bin("5", xz_x86_cli)
assert rc == 0 and out == x86_code, f"[{arch}] xz_decompress(x86 BCJ /usr/bin/xz) failed: rc={rc}"

# Synthetic ARM64 machine code with BL (0x94000000) & ADRP (0x90000000) for ARM64 BCJ filter
a64_code = bytearray()
for i in range(400):
    bl_ins = 0x94000000 | ((0x1000 - i) & 0x03FFFFFF)
    adrp_ins = 0x90000000 | ((i & 3) << 29) | ((i & 0x7FFFF) << 5) | (i & 31)
    a64_code += struct.pack("<III", bl_ins, adrp_ins, 0xD65F03C0)
a64_code = bytes(a64_code)
xz_a64_cli = run_xz(["--arm64", "--lzma2", "--check=sha256"], a64_code)
rc, out = run_bin("5", xz_a64_cli)
assert rc == 0 and out == a64_code, f"[{arch}] xz_decompress(arm64 BCJ + SHA256 /usr/bin/xz) failed: rc={rc}"

# ------------------------------------------------------------------
# 5. .xz Container: Sapphire xz_compress -> Python FORMAT_XZ & /usr/bin/xz -d
# ------------------------------------------------------------------
for name, data in payloads.items():
    rc, comp = run_bin("6", data)
    assert rc == 0, f"[{arch}] xz_compress({name}) failed: rc={rc}"
    dec_py = lzma.decompress(comp, format=lzma.FORMAT_XZ)
    assert dec_py == data, f"[{arch}] py lzma.decompress(sapphire xz_compress, {name}) mismatch"
    dec_xz = run_xz(["-d"], comp)
    assert dec_xz == data, f"[{arch}] /usr/bin/xz -d(sapphire xz_compress, {name}) mismatch"
    rc2, dec_sap = run_bin("5", comp)
    assert rc2 == 0 and dec_sap == data, f"[{arch}] sapphire self-roundtrip xz({name}) failed"

# ------------------------------------------------------------------
# 6. Negative / Corrupt Tests for LZMA & .xz
# ------------------------------------------------------------------
valid_xz_c64 = lzma.compress(payloads["tiny"], format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC64)
valid_xz_c32 = lzma.compress(payloads["tiny"], format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32)
valid_xz_sha = lzma.compress(payloads["tiny"], format=lzma.FORMAT_XZ, check=lzma.CHECK_SHA256)
valid_lzma   = lzma.compress(payloads["tiny"], format=lzma.FORMAT_ALONE)

def flip(b: bytes, idx: int) -> bytes:
    arr = bytearray(b)
    arr[idx] ^= 0xFF
    return bytes(arr)

assert run_bin("5", flip(valid_xz_c64, 0))[0] != 0, f"[{arch}] bad xz magic not rejected"
assert run_bin("5", flip(valid_xz_c64, 8))[0] != 0, f"[{arch}] bad xz header CRC32 not rejected"
assert run_bin("5", flip(valid_xz_c64, -1))[0] != 0, f"[{arch}] bad xz footer magic not rejected"
assert run_bin("5", flip(valid_xz_c64, -12))[0] != 0, f"[{arch}] bad xz footer CRC32 not rejected"
assert run_bin("5", valid_xz_c64[:-5])[0] != 0, f"[{arch}] truncated xz not rejected"
assert run_bin("1", valid_lzma[:-3])[0] != 0, f"[{arch}] truncated lzma not rejected"
# Corrupt check fields (CRC32, CRC64, SHA256 sit right before index/footer)
# Find check offset: 12 footer + index (8 or 12 bytes) -> test flipping byte inside check
assert run_bin("5", flip(valid_xz_c32, len(valid_xz_c32) - 24))[0] != 0, f"[{arch}] corrupt xz CRC32 not rejected"
assert run_bin("5", flip(valid_xz_c64, len(valid_xz_c64) - 24))[0] != 0, f"[{arch}] corrupt xz CRC64 not rejected"
assert run_bin("5", flip(valid_xz_sha, len(valid_xz_sha) - 30))[0] != 0, f"[{arch}] corrupt xz SHA256 not rejected"
# dst_cap too small (4 bytes)
assert run_bin("A", valid_lzma)[0] != 0, f"[{arch}] lzma_decode small dst_cap not rejected"
assert run_bin("B", valid_xz_c64)[0] != 0, f"[{arch}] xz_decompress small dst_cap not rejected"

# ------------------------------------------------------------------
# 7. Deflate64: Empty, Tiny, Repetitive, 96 KiB (>40 KiB distance + code 285!), Stored/Dynamic, Negative
# ------------------------------------------------------------------
for name, data in payloads.items():
    rc, comp = run_bin("8", data)
    assert rc == 0, f"[{arch}] d64.compress({name}) failed: rc={rc}"
    rc2, dec = run_bin("7", comp)
    assert rc2 == 0 and dec == data, f"[{arch}] d64.decompress({name}) failed: rc={rc2}, len={len(dec)} vs {len(data)}"

# 96 KiB payload with repeated 8 KiB block separated by 44 KiB of random data (> 32 KiB -> exercises distance codes 30/31 & length code 285!)
block_8k = bytes((i * 37 + 13) & 0xFF for i in range(8192))
filler_44k = bytes(rng.getrandbits(8) for _ in range(44000))
payload_96k = block_8k + filler_44k + block_8k + filler_44k[:36000]
assert len(payload_96k) == 8192 + 44000 + 8192 + 36000
rc, comp_96k = run_bin("8", payload_96k)
assert rc == 0, f"[{arch}] d64.compress(96k) failed"
# Because the second 8 KiB block matches at distance 52192 (code 31!) with length 8192 (code 285!),
# compressed output MUST be significantly smaller than 96 KiB (saving ~8 KiB from that single match alone!)
assert len(comp_96k) < len(payload_96k) - 4000, f"[{arch}] d64 96k did not exploit >32KiB distance: comp={len(comp_96k)} vs raw={len(payload_96k)}"
rc2, dec_96k = run_bin("7", comp_96k)
assert rc2 == 0 and dec_96k == payload_96k, f"[{arch}] d64.decompress(96k) mismatch"

# Test Deflate64 stored block (BTYPE=00) + negative corrupt inputs
stored_blk = bytes([0x01, 0x05, 0x00, 0xFA, 0xFF]) + b"HELLO"
rc, dec_stored = run_bin("7", stored_blk)
assert rc == 0 and dec_stored == b"HELLO", f"[{arch}] d64 stored block failed"

# Negative Deflate64 tests
assert run_bin("7", bytes([0x07]))[0] != 0, f"[{arch}] d64 BTYPE=3 not rejected"
assert run_bin("7", bytes([0x01, 0x05, 0x00, 0x00, 0x00]) + b"HELLO")[0] != 0, f"[{arch}] d64 bad stored NLEN not rejected"
assert run_bin("7", b"")[0] != 0, f"[{arch}] d64 empty input not rejected"
assert run_bin("C", stored_blk)[0] != 0, f"[{arch}] d64 small dst_cap not rejected"

print(f"PASS [{arch}]: ALL LZMA1/LZMA2/.xz (CRC32/CRC64/SHA256/x86-BCJ/ARM64-BCJ) & Deflate64 (96KiB dist>40KiB + code285) tests passed! (96KiB raw={len(payload_96k)} -> d64={len(comp_96k)})")
PYEOF
}

run_py_suite x64 ""

if command -v qemu-aarch64 >/dev/null 2>&1; then
	run_py_suite a64 "qemu-aarch64"
elif command -v qemu-aarch64-static >/dev/null 2>&1; then
	run_py_suite a64 "qemu-aarch64-static"
else
	echo "WARN: qemu-aarch64 not found; skipping AArch64 runtime execution"
fi

echo "ALL TESTS PASSED!"
