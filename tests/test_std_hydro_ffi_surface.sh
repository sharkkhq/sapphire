#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_std_hydro_ffi.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. ./hydro check on comprehensive Layer 1 std/ FFI surface ==="
"$HYDRO" check tests/hydro/test_std_ffi_surface.hydro
echo "  PASS: ./hydro check tests/hydro/test_std_ffi_surface.hydro"

# A public alias and the header type in the imported contracts must agree.
"$HYDRO" check - <<'EOF'
import "std/alloc/buffer_vm.asm" as vb
region text
export function buffer_roundtrip(): i64
	local storage: vb.VmBuffer
	local status = vb.init(&storage, 1, 0)
	if status ~= 0 then
		return status
	end
	return vb.destroy(&storage)
end
end
EOF

echo "=== 2. Compile & execute Hydro FFI surface + official BLAKE3 init_keyed/init_derive_key vectors (sysv_x64 + aapcs64) ==="
"$HYDRO" compile tests/hydro/test_std_ffi_surface.hydro -o "$TMP/ffi_mod.asm"

cat <<'EOF' > "$TMP/driver.asm"
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as smem0
import "std/str.hydro" as sstr
import "std/fmt.hydro" as sfmt
import "std/fmt_float.hydro" as sfmtf
import "std/algo.hydro" as salgo
import "std/math/math.hydro" as smath
import "std/crypto/blake3.hydro" as blake3
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/blake2b.hydro" as blake2b
import "std/net/http.hydro" as shttp
import "std/net/http_chunked.hydro" as schunk
import "std/net/url.hydro" as surl
import "std/enc/codec.hydro" as codec
import "std/net/ws.hydro" as sws
import "std/net/dns.hydro" as sdns
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f16.hydro" as sf16
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
import "std/math/gemm.hydro" as sgemm
import "ffi_mod.asm" as ffi

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		let exit_code @ abi.s0

		addr.near @a0, b3_key32
		addr.near @a1, b3_ctx_str
		a2 = 47
		addr.near @a3, b3_inp64
		addr.near @a4, b3_exp_keyed_empty
		addr.near @a5, b3_exp_keyed_64
		invoke ffi.check_blake3_vectors
		if r0 ~= 0 then
			exit_code = r0
			goto .exit
		end

		addr.near @a0, ip_str
		addr.near @a1, req_str
		a2 = 38
		invoke ffi.check_core_net_simd
		exit_code := r0

	.exit:
		a0 := exit_code
		sys_trap sys.SYS_EXIT
	end

emit ffi.text
emit smem0.text
emit sstr.text
emit sfmt.text
emit sfmtf.text
emit salgo.text
emit smath.text
emit blake3.text
emit sha256.text
emit blake2b.text
emit shttp.text
emit schunk.text
emit surl.text
emit codec.text
emit codec.rodata
emit sws.text
emit sws.rodata
emit sdns.text
emit scpu.text
emit smem.text
emit sf16.text
emit sf32.text
emit sf64.text
emit sgemm.text

align 16
b3_key32:
	byte "whats the Elvish word for friend"
b3_ctx_str:
	byte "BLAKE3 2019-12-27 16:29:52 test vectors context"
b3_inp64:
	byte 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
	byte 16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
	byte 32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47
	byte 48,49,50,51,52,53,54,55,56,57,58,59,60,61,62,63
b3_exp_keyed_empty:
	byte 0x92,0xb2,0xb7,0x56,0x04,0xed,0x3c,0x76,0x1f,0x9d,0x6f,0x62,0x39,0x2c,0x8a,0x92
	byte 0x27,0xad,0x0e,0xa3,0xf0,0x95,0x73,0xe7,0x83,0xf1,0x49,0x8a,0x4e,0xd6,0x0d,0x26
b3_exp_keyed_64:
	byte 0xba,0x8c,0xed,0x36,0xf3,0x27,0x70,0x0d,0x21,0x3f,0x12,0x0b,0x1a,0x20,0x7a,0x3b
	byte 0x8c,0x04,0x33,0x05,0x28,0x58,0x6f,0x41,0x4d,0x09,0xf2,0xf7,0xd9,0xcc,0xb7,0xe6
ip_str:
	byte "127.0.0.1", 0
req_str:
	byte "GET /hi HTTP/1.1\r\nHost: localhost\r\n\r\n", 0

text_end:
align 0x1000
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/driver_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/driver_a64"
chmod +x "$TMP/driver_x64" "$TMP/driver_a64"

run_x64 "$TMP/driver_x64"
echo "  PASS: sysv_x64 runtime (BLAKE3 keyed/derive_key vectors + core/net/simd FFI)"
run_a64 "$TMP/driver_a64"
echo "  PASS: aapcs64 runtime (BLAKE3 keyed/derive_key vectors + core/net/simd FFI)"

echo "=== 3. Symmetric // hydro: function signatures across *_abi*.asm siblings ==="
python3 -c '
import glob, re, sys
from collections import defaultdict

groups = defaultdict(dict)
for p in sorted(glob.glob("std/**/*_abi*.asm", recursive=True)):
    base = re.sub(r"_abi[^/]+\.asm$", "", p)
    sigs = sorted(re.findall(r"^\s*//\s*hydro:\s*function\s+(.+)$", open(p).read(), re.M))
    groups[base][p] = sigs

bad = 0
for base, files in sorted(groups.items()):
    if len(files) < 2:
        continue
    vals = list(files.values())
    if not all(v == vals[0] for v in vals[1:]):
        # Only flag if any sibling has hydro annotations
        if any(vals):
            print(f"MISMATCH in {base}_abi*.asm:")
            for fp, sigs in files.items():
                print(f"  {fp}: {len(sigs)} sigs")
            bad += 1
if bad:
    sys.exit(1)
print(f"  PASS: checked {len(groups)} *_abi*.asm sibling groups — all symmetric")
'

echo "=== 4. Pin-safe contract proofs on all modified modules (sysv_x64, aapcs64, + win64_x64 for simd) ==="
cat <<'EOF' > "$TMP/contracts_all.asm"
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/str.hydro" as sstr
import "std/fmt.hydro" as sfmt
import "std/algo.hydro" as salgo
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/blake2b.hydro" as blake2b
import "std/crypto/blake3.hydro" as blake3
import "std/crypto/argon2.hydro" as argon2
import "std/net/http.hydro" as shttp
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f16.hydro" as sf16
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
import "std/math/gemm.hydro" as sgemm

emit sstr.text
emit sfmt.text
emit salgo.text
emit sha256.text
emit blake2b.text
emit blake3.text
emit argon2.text
emit shttp.text
emit scpu.text
emit smem.text
emit sf16.text
emit sf32.text
emit sf64.text
emit sgemm.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/contracts_all.asm"
echo "  PASS: all 14 modified modules contract-proven & pin-safe on sysv_x64 + aapcs64"

cat <<'EOF' > "$TMP/contracts_simd_win64.asm"
pin rt @ win64_x64:r15
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f16.hydro" as sf16
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
import "std/math/gemm.hydro" as sgemm

emit scpu.text
emit smem.text
emit smem.text_avx2
emit sf16.text
emit sf32.text
emit sf32.text_avx2
emit sf32.text_avx2_fma
emit sf64.text
emit sf64.text_avx2
emit sf64.text_avx2_fma
emit sgemm.text
EOF
"$SAPPHIRE" check --target win64_x64 --contracts "$TMP/contracts_simd_win64.asm"
echo "  PASS: all 6 std/simd/*.asm modules contract-proven on win64_x64 (incl. XMM6..15 preservation)"

echo "=== 5. Zero-byte-on-import verification ==="
cat <<'EOF' > "$TMP/zero_import.asm"
import "std/str.hydro" as sstr
import "std/fmt.hydro" as sfmt
import "std/algo.hydro" as salgo
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/blake2b.hydro" as blake2b
import "std/crypto/blake3.hydro" as blake3
import "std/crypto/argon2.hydro" as argon2
import "std/net/http.hydro" as shttp
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f16.hydro" as sf16
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
import "std/math/gemm.hydro" as sgemm
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_import.asm" -o "$TMP/zero_$tgt.bin"
	sz="$(wc -c < "$TMP/zero_$tgt.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: non-zero import size ($sz bytes) on $tgt"
		exit 1
	fi
done
cat <<'EOF' > "$TMP/zero_simd_win64.asm"
import "std/arch/cpu.asm" as scpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f16.hydro" as sf16
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
import "std/math/gemm.hydro" as sgemm
EOF
"$SAPPHIRE" build --target win64_x64 "$TMP/zero_simd_win64.asm" -o "$TMP/zero_win64.bin"
sz="$(wc -c < "$TMP/zero_win64.bin")"
if [ "$sz" -ne 0 ]; then
	echo "FAIL: non-zero SIMD import size ($sz bytes) on win64_x64"
	exit 1
fi
echo "  PASS: 0 bytes emitted on import across sysv_x64, aapcs64, and win64_x64 (simd)"

echo "ALL TESTS PASSED: test_std_hydro_ffi_surface"
