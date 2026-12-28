#!/usr/bin/env bash
# tests/test_std_crypto_ciphers_b.sh — Dual-Arch Verification Suite for Camellia, SM4 & Kuznyechik
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_ciphers_b.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_ciphers_b.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/camellia.hydro
	std/crypto/sm4.hydro
	std/crypto/kuznyechik.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/camellia.hydro" as camellia
import "std/crypto/sm4.hydro" as sm4
import "std/crypto/kuznyechik.hydro" as kuz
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
		echo "FAIL: $m touches abi.s5"
		exit 1
	fi
done
echo "PASS: 0-byte import on 4 ABIs; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module 4-ABI Proof ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 3 modules passed 4-ABI proof with 0 findings."

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/camellia.hydro" as cam
import "std/crypto/sm4.hydro" as sm4
import "std/crypto/kuznyechik.hydro" as kuz

region text
export function check_ffi(
	ck: *cam.CamelliaKey,
	sk: *sm4.Sm4Key,
	kk: *kuz.KuznyechikKey,
	buf: *u8
): bool
	local ok: bool = cam.init(ck, buf, 16)
	cam.encrypt_block(ck, buf, buf)
	cam.decrypt_block(ck, buf, buf)
	sm4.init(sk, buf)
	sm4.encrypt_block(sk, buf, buf)
	sm4.decrypt_block(sk, buf, buf)
	kuz.init(kk, buf)
	kuz.encrypt_block(kk, buf, buf)
	kuz.decrypt_block(kk, buf, buf)
	return ok
end
end
EOF
	"$HYDRO" check "$TMP/check_hydro.hydro"
	echo "PASS: Hydro FFI check ok."
fi

echo "=== 4. Live OpenSSL Cross-Check of Reference Vectors ==="
python3 - <<'PY'
import subprocess

def ossl_ecb(cipher, key_hex, pt_hex):
    p = subprocess.run(
        ["openssl", "enc", f"-{cipher}", "-K", key_hex, "-nopad"],
        input=bytes.fromhex(pt_hex),
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True
    )
    return p.stdout.hex()

# RFC 3713 Appendix A Camellia vectors
pt = "0123456789abcdeffedcba9876543210"
assert ossl_ecb("camellia-128-ecb", "0123456789abcdeffedcba9876543210", pt) == "67673138549669730857065648eabe43"
assert ossl_ecb("camellia-192-ecb", "0123456789abcdeffedcba98765432100011223344556677", pt) == "b4993401b3e996f84ee5cee7d79b09b9"
assert ossl_ecb("camellia-256-ecb", "0123456789abcdeffedcba987654321000112233445566778899aabbccddeeff", pt) == "9acc237dff16d76c20ef7c919e3a7509"
# GB/T 32907 SM4 vector
assert ossl_ecb("sm4-ecb", "0123456789abcdeffedcba9876543210", pt) == "681edf34d206965e86b3e94f536e4246"
print("PASS: OpenSSL live oracle matches RFC 3713 Camellia-128/192/256 & GB/T 32907 SM4!")
PY

echo "=== 5. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/test_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as sys
import "std/crypto/camellia.hydro" as cam
import "std/crypto/sm4.hydro" as sm4
import "std/crypto/kuznyechik.hydro" as kuz

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

emit cam.rodata
emit sm4.rodata
emit kuz.rodata

align 16
pt_std:
	byte 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0xfe, 0xdc, 0xba, 0x98, 0x76, 0x54, 0x32, 0x10
key_cam256:
	byte 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0xfe, 0xdc, 0xba, 0x98, 0x76, 0x54, 0x32, 0x10
	byte 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff
exp_cam128:
	byte 0x67, 0x67, 0x31, 0x38, 0x54, 0x96, 0x69, 0x73, 0x08, 0x57, 0x06, 0x56, 0x48, 0xea, 0xbe, 0x43
exp_cam192:
	byte 0xb4, 0x99, 0x34, 0x01, 0xb3, 0xe9, 0x96, 0xf8, 0x4e, 0xe5, 0xce, 0xe7, 0xd7, 0x9b, 0x09, 0xb9
exp_cam256:
	byte 0x9a, 0xcc, 0x23, 0x7d, 0xff, 0x16, 0xd7, 0x6c, 0x20, 0xef, 0x7c, 0x91, 0x9e, 0x3a, 0x75, 0x09
exp_sm4:
	byte 0x68, 0x1e, 0xdf, 0x34, 0xd2, 0x06, 0x96, 0x5e, 0x86, 0xb3, 0xe9, 0x4f, 0x53, 0x6e, 0x42, 0x46
key_kuz:
	byte 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77
	byte 0xfe, 0xdc, 0xba, 0x98, 0x76, 0x54, 0x32, 0x10, 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef
pt_kuz:
	byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x00, 0xff, 0xee, 0xdd, 0xcc, 0xbb, 0xaa, 0x99, 0x88
exp_kuz:
	byte 0x7f, 0x67, 0x9d, 0x90, 0xbe, 0xbc, 0x24, 0x30, 0x5a, 0x46, 0x8d, 0x42, 0xb9, 0xd4, 0xed, 0xcd

emit cam.text
emit sm4.text
emit kuz.text

align 16

memeq16:
	do
		let a @ abi.arg0, b @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		t0 = mem64[a + 0]
		t1 = mem64[b + 0]
		if t0 ~= t1 then
			rv = 0
			ret
		end
		t0 = mem64[a + 8]
		t1 = mem64[b + 8]
		if t0 ~= t1 then
			rv = 0
			ret
		end
		rv = 1
		ret
	end

fail_exit:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0

		frame locals(ck: u8[280], sk: u8[128], kk: u8[160], out1: u8[16], out2: u8[16]), align 16
			// 1. Camellia-128
			addr_stack @a0, frame.ck
			addr.near @a1, key_cam256
			a2 = 16
			invoke cam.init
			if rv == 0 then
				a0 = 1
				invoke fail_exit
			end
			addr_stack @a0, frame.ck
			addr.near @a1, pt_std
			addr_stack @a2, frame.out1
			invoke cam.encrypt_block
			addr_stack @a0, frame.out1
			addr.near @a1, exp_cam128
			invoke memeq16
			if rv == 0 then
				a0 = 2
				invoke fail_exit
			end
			addr_stack @a0, frame.ck
			addr_stack @a1, frame.out1
			addr_stack @a2, frame.out2
			invoke cam.decrypt_block
			addr_stack @a0, frame.out2
			addr.near @a1, pt_std
			invoke memeq16
			if rv == 0 then
				a0 = 3
				invoke fail_exit
			end

			// 2. Camellia-192
			addr_stack @a0, frame.ck
			addr.near @a1, key_cam256
			a2 = 24
			invoke cam.init
			if rv == 0 then
				a0 = 4
				invoke fail_exit
			end
			addr_stack @a0, frame.ck
			addr.near @a1, pt_std
			addr_stack @a2, frame.out1
			invoke cam.encrypt_block
			addr_stack @a0, frame.out1
			addr.near @a1, exp_cam192
			invoke memeq16
			if rv == 0 then
				a0 = 5
				invoke fail_exit
			end
			addr_stack @a0, frame.ck
			addr_stack @a1, frame.out1
			addr_stack @a2, frame.out2
			invoke cam.decrypt_block
			addr_stack @a0, frame.out2
			addr.near @a1, pt_std
			invoke memeq16
			if rv == 0 then
				a0 = 6
				invoke fail_exit
			end

			// 3. Camellia-256
			addr_stack @a0, frame.ck
			addr.near @a1, key_cam256
			a2 = 32
			invoke cam.init
			if rv == 0 then
				a0 = 7
				invoke fail_exit
			end
			addr_stack @a0, frame.ck
			addr.near @a1, pt_std
			addr_stack @a2, frame.out1
			invoke cam.encrypt_block
			addr_stack @a0, frame.out1
			addr.near @a1, exp_cam256
			invoke memeq16
			if rv == 0 then
				a0 = 8
				invoke fail_exit
			end
			addr_stack @a0, frame.ck
			addr_stack @a1, frame.out1
			addr_stack @a2, frame.out2
			invoke cam.decrypt_block
			addr_stack @a0, frame.out2
			addr.near @a1, pt_std
			invoke memeq16
			if rv == 0 then
				a0 = 9
				invoke fail_exit
			end

			// Invalid key length rejection
			addr_stack @a0, frame.ck
			addr.near @a1, key_cam256
			a2 = 15
			invoke cam.init
			if rv ~= 0 then
				a0 = 10
				invoke fail_exit
			end

			// 4. SM4
			addr_stack @a0, frame.sk
			addr.near @a1, pt_std
			invoke sm4.init
			addr_stack @a0, frame.sk
			addr.near @a1, pt_std
			addr_stack @a2, frame.out1
			invoke sm4.encrypt_block
			addr_stack @a0, frame.out1
			addr.near @a1, exp_sm4
			invoke memeq16
			if rv == 0 then
				a0 = 11
				invoke fail_exit
			end
			addr_stack @a0, frame.sk
			addr_stack @a1, frame.out1
			addr_stack @a2, frame.out2
			invoke sm4.decrypt_block
			addr_stack @a0, frame.out2
			addr.near @a1, pt_std
			invoke memeq16
			if rv == 0 then
				a0 = 12
				invoke fail_exit
			end

			// 5. Kuznyechik (RFC 7801 Section 5.4)
			addr_stack @a0, frame.kk
			addr.near @a1, key_kuz
			invoke kuz.init
			addr_stack @a0, frame.kk
			addr.near @a1, pt_kuz
			addr_stack @a2, frame.out1
			invoke kuz.encrypt_block
			addr_stack @a0, frame.out1
			addr.near @a1, exp_kuz
			invoke memeq16
			if rv == 0 then
				a0 = 13
				invoke fail_exit
			end
			addr_stack @a0, frame.kk
			addr_stack @a1, frame.out1
			addr_stack @a2, frame.out2
			invoke kuz.decrypt_block
			addr_stack @a0, frame.out2
			addr.near @a1, pt_kuz
			invoke memeq16
			if rv == 0 then
				a0 = 14
				invoke fail_exit
			end

			a0 = 0
			invoke fail_exit
		end
	end
_text_end:
align 0x1000
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_rt.asm" -o "$TMP/rt_x64"
chmod +x "$TMP/rt_x64"
run_x64 "$TMP/rt_x64"
echo "PASS: sysv_x64 native runtime verification (Camellia-128/192/256, SM4, Kuznyechik)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_rt.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_a64"
run_a64 "$TMP/rt_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (Camellia-128/192/256, SM4, Kuznyechik)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_ciphers_b.sh"
