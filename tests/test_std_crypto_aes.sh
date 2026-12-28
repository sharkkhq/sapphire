#!/usr/bin/env bash
# tests/test_std_crypto_aes.sh — Dual-Arch Verification Suite for std/crypto/aes.hydro
# Covers FIPS 197 AES-128/192/256, NIST SP 800-38A (ECB/CBC/CTR/CFB128/OFB + OpenSSL oracle),
# IEEE P1619 XTS (incl. ciphertext stealing), RFC 4493 CMAC, RFC 3394 AES-KW,
# RFC 3610 AES-CCM, RFC 8452 AES-GCM-SIV (128 & 256), and RFC 7253 AES-OCB3.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_aes.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_aes.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/aes.hydro" as aes
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' std/crypto/aes.hydro | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/crypto/aes.hydro contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/crypto/aes.hydro | grep -q 'abi\.s5'; then
	echo "FAIL: std/crypto/aes.hydro touches abi.s5 (violates pin-safety)"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; Layer 1 freestanding & pin-safe."

echo "=== 2. Direct 4-Target --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/crypto/aes.hydro 2>&1)
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '57 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '57 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 57/57 contracts PROVEN across all 4 targets (228/228) with 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Check Calling All 24 Public Functions ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/aes.hydro" as aes

region text
export function check_ffi(
	k: *aes.AesKey,
	mp: *const aes.AesModeParams,
	xp: *const aes.AesXtsParams,
	ap: *const aes.AesAeadParams,
	buf: *u8
): bool
	aes.init_128(k, buf)
	aes.init_192(k, buf)
	aes.init_256(k, buf)
	aes.encrypt_block(k, buf, buf)
	aes.decrypt_block(k, buf, buf)

	local b1: bool = aes.ecb_encrypt(mp)
	local b2: bool = aes.ecb_decrypt(mp)
	local b3: bool = aes.cbc_encrypt(mp)
	local b4: bool = aes.cbc_decrypt(mp)
	local b5: bool = aes.ctr_xor(mp)
	local b6: bool = aes.cfb128_encrypt(mp)
	local b7: bool = aes.cfb128_decrypt(mp)
	local b8: bool = aes.ofb_xor(mp)

	local b9: bool = aes.xts_encrypt(xp)
	local b10: bool = aes.xts_decrypt(xp)
	aes.cmac(k, buf, 16, buf)
	local wlen: usize, wok: bool = aes.kw_wrap(k, buf, 16, buf)
	local ulen: usize, uok: bool = aes.kw_unwrap(k, buf, 24, buf)

	local b11: bool = aes.ccm_seal(ap)
	local b12: bool = aes.ccm_open(ap)
	local b13: bool = aes.gcm_siv_seal(ap)
	local b14: bool = aes.gcm_siv_open(ap)
	local b15: bool = aes.ocb3_seal(ap)
	local b16: bool = aes.ocb3_open(ap)
	return b1 and b2 and b3 and b4 and b5 and b6 and b7 and b8 and b9 and b10 and wok and uok and b11 and b12 and b13 and b14 and b15 and b16
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check verified all 24 public functions!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 4. Generating Verified Reference Vectors & Live OpenSSL Oracle Cross-Check ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, subprocess

def ossl_enc(cipher, key_hex, iv_hex, pt: bytes) -> bytes:
    cmd = ["openssl", "enc", f"-{cipher}", "-K", key_hex, "-nopad"]
    if iv_hex is not None:
        cmd += ["-iv", iv_hex]
    return subprocess.run(cmd, input=pt, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True).stdout

def fmt_bytes(label, data: bytes) -> str:
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

out = []

# --- 1. FIPS 197 Appendix C (AES-128, AES-192, AES-256) ---
fips_pt  = bytes.fromhex("00112233445566778899aabbccddeeff")
fips_k128 = bytes.fromhex("000102030405060708090a0b0c0d0e0f")
fips_k192 = bytes.fromhex("000102030405060708090a0b0c0d0e0f1011121314151617")
fips_k256 = bytes.fromhex("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
fips_c128 = bytes.fromhex("69c4e0d86a7b0430d8cdb78070b4c55a")
fips_c192 = bytes.fromhex("dda97ca4864cdfe06eaf70a0ec0d7191")
fips_c256 = bytes.fromhex("8ea2b7ca516745bfeafc49904b496089")
assert ossl_enc("aes-128-ecb", fips_k128.hex(), None, fips_pt) == fips_c128
assert ossl_enc("aes-192-ecb", fips_k192.hex(), None, fips_pt) == fips_c192
assert ossl_enc("aes-256-ecb", fips_k256.hex(), None, fips_pt) == fips_c256
out += [
    fmt_bytes("fips_pt", fips_pt),
    fmt_bytes("fips_k128", fips_k128), fmt_bytes("fips_c128", fips_c128),
    fmt_bytes("fips_k192", fips_k192), fmt_bytes("fips_c192", fips_c192),
    fmt_bytes("fips_k256", fips_k256), fmt_bytes("fips_c256", fips_c256),
]

# --- 2. NIST SP 800-38A ECB/CBC/CTR/CFB128/OFB (cross-checked live with openssl enc!) ---
sp_key = bytes.fromhex("2b7e151628aed2a6abf7158809cf4f3c")
sp_iv  = bytes.fromhex("000102030405060708090a0b0c0d0e0f")
sp_ctr = bytes.fromhex("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff")
sp_pt  = bytes.fromhex(
    "6bc1bee22e409f96e93d7e117393172a"
    "ae2d8a571e03ac9c9eb76fac45af8e51"
    "30c81c46a35ce411e5fbc1191a0a52ef"
    "f69f2445df4f9b17ad2b417be66c3710"
)
sp_ecb = ossl_enc("aes-128-ecb", sp_key.hex(), None, sp_pt)
sp_cbc = ossl_enc("aes-128-cbc", sp_key.hex(), sp_iv.hex(), sp_pt)
sp_ctro = ossl_enc("aes-128-ctr", sp_key.hex(), sp_ctr.hex(), sp_pt)
sp_cfb = ossl_enc("aes-128-cfb", sp_key.hex(), sp_iv.hex(), sp_pt)
sp_ofb = ossl_enc("aes-128-ofb", sp_key.hex(), sp_iv.hex(), sp_pt)
assert sp_ecb.hex() == "3ad77bb40d7a3660a89ecaf32466ef97f5d3d58503b9699de785895a96fdbaaf43b1cd7f598ece23881b00e3ed0306887b0c785e27e8ad3f8223207104725dd4"
assert sp_cbc.hex() == "7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b273bed6b8e3c1743b7116e69e222295163ff1caa1681fac09120eca307586e1a7"
assert sp_ctro.hex() == "874d6191b620e3261bef6864990db6ce9806f66b7970fdff8617187bb9fffdff5ae4df3edbd5d35e5b4f09020db03eab1e031dda2fbe03d1792170a0f3009cee"
assert sp_cfb.hex() == "3b3fd92eb72dad20333449f8e83cfb4ac8a64537a0b3a93fcde3cdad9f1ce58b26751f67a3cbb140b1808cf187a4f4dfc04b05357c5d1c0eeac4c66f9ff7f2e6"
assert sp_ofb.hex() == "3b3fd92eb72dad20333449f8e83cfb4a7789508d16918f03f53c52dac54ed8259740051e9c5fecf64344f7a82260edcc304c6528f659c77866a510d9c1d6ae5e"
out += [
    fmt_bytes("sp_key", sp_key), fmt_bytes("sp_iv", sp_iv), fmt_bytes("sp_ctr", sp_ctr),
    fmt_bytes("sp_pt", sp_pt), fmt_bytes("sp_ecb", sp_ecb), fmt_bytes("sp_cbc", sp_cbc),
    fmt_bytes("sp_ctro", sp_ctro), fmt_bytes("sp_cfb", sp_cfb), fmt_bytes("sp_ofb", sp_ofb),
]

# --- 3. IEEE P1619 XTS (32-byte multiple-of-16 AND 40-byte ciphertext stealing!) ---
xts_k1 = bytes.fromhex("27182818284590452353602874713526")
xts_k2 = bytes.fromhex("31415926535897932384626433832795")
xts_twk0 = bytes(16)
xts_pt32 = bytes(32)
xts_ct32 = bytes.fromhex("50cf374a28c4eb3fee68f192bf753265dadc9413df059f9980b0f108d2a30c10")
xts_twk1 = bytes.fromhex("01000000000000000000000000000000")
xts_pt40 = bytes(range(40))
xts_ct40 = bytes.fromhex("bbf9d6a74a7465fee20f42adf9a623fca67274362ff7d06bcd66896b82cfda2a954f3b55587e8e42")
out += [
    fmt_bytes("xts_k1", xts_k1), fmt_bytes("xts_k2", xts_k2),
    fmt_bytes("xts_twk0", xts_twk0), fmt_bytes("xts_pt32", xts_pt32), fmt_bytes("xts_ct32", xts_ct32),
    fmt_bytes("xts_twk1", xts_twk1), fmt_bytes("xts_pt40", xts_pt40), fmt_bytes("xts_ct40", xts_ct40),
]

# --- 4. RFC 4493 AES-CMAC (0, 16, 40, 64 bytes with sp_key & sp_pt) ---
cmac_0  = bytes.fromhex("bb1d6929e95937287fa37d129b756746")
cmac_16 = bytes.fromhex("070a16b46b4d4144f79bdd9dd04a287c")
cmac_40 = bytes.fromhex("dfa66747de9ae63030ca32611497c827")
cmac_64 = bytes.fromhex("51f0bebf7e3b9d92fc49741779363cfe")
out += [
    fmt_bytes("cmac_0", cmac_0), fmt_bytes("cmac_16", cmac_16),
    fmt_bytes("cmac_40", cmac_40), fmt_bytes("cmac_64", cmac_64),
]

# --- 5. RFC 3394 AES-KW (128-bit & 256-bit) ---
kw128_kek = bytes.fromhex("000102030405060708090a0b0c0d0e0f")
kw128_pt  = bytes.fromhex("00112233445566778899aabbccddeeff")
kw128_ct  = bytes.fromhex("1fa68b0a8112b447aef34bd8fb5a7b829d3e862371d2cfe5")
kw256_kek = bytes.fromhex("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
kw256_pt  = bytes.fromhex("00112233445566778899aabbccddeeff000102030405060708090a0b0c0d0e0f")
kw256_ct  = bytes.fromhex("28c9f404c4b810f4cbccb35cfb87f8263f5786e2d80ed326cbc7f0e71a99f43bfb988b9b7a02dd21")
out += [
    fmt_bytes("kw128_kek", kw128_kek), fmt_bytes("kw128_pt", kw128_pt), fmt_bytes("kw128_ct", kw128_ct),
    fmt_bytes("kw256_kek", kw256_kek), fmt_bytes("kw256_pt", kw256_pt), fmt_bytes("kw256_ct", kw256_ct),
]

# --- 6. RFC 3610 AES-CCM Packet Vector #1 ---
ccm_key = bytes.fromhex("c0c1c2c3c4c5c6c7c8c9cacbcccdcecf")
ccm_n   = bytes.fromhex("00000003020100a0a1a2a3a4a5")
ccm_aad = bytes.fromhex("0001020304050607")
ccm_pt  = bytes.fromhex("08090a0b0c0d0e0f101112131415161718191a1b1c1d1e")
ccm_ct  = bytes.fromhex("588c979a61c663d2f066d0c2c0f989806d5f6b61dac384")
ccm_tag = bytes.fromhex("17e8d12cfdf926e0")
out += [
    fmt_bytes("ccm_key", ccm_key), fmt_bytes("ccm_n", ccm_n), fmt_bytes("ccm_aad", ccm_aad),
    fmt_bytes("ccm_pt", ccm_pt), fmt_bytes("ccm_ct", ccm_ct), fmt_bytes("ccm_tag", ccm_tag),
]

# --- 7. RFC 8452 AES-128-GCM-SIV & AES-256-GCM-SIV ---
gs128_k   = bytes.fromhex("01000000000000000000000000000000")
gs128_n   = bytes.fromhex("030000000000000000000000")
gs128_aad = bytes.fromhex("01")
gs128_pt  = bytes.fromhex("0200000000000000000000000000000000000000")
gs128_ct  = bytes.fromhex("4fb4c69d374e4aef84f1a0d1c43529c55bbf1772")
gs128_tag = bytes.fromhex("a3a34caec4b42e09afa009ff51ea2fb5")

gs256_k   = bytes.fromhex("0100000000000000000000000000000000000000000000000000000000000000")
gs256_n   = bytes.fromhex("030000000000000000000000")
gs256_aad = bytes.fromhex("0102030405060708090a0b0c0d0e0f101112")
gs256_pt  = bytes.fromhex("0200000000000000000000000000000000000000000000000000000000000000000000")
gs256_ct  = bytes.fromhex("63977cf8022dd067ec5cce94d6d4ebc207f6af45baa77e7403bd16e8390171f8d136c1")
gs256_tag = bytes.fromhex("6997e1c6ab787b51dbeeff29decadd43")
out += [
    fmt_bytes("gs128_k", gs128_k), fmt_bytes("gs128_n", gs128_n), fmt_bytes("gs128_aad", gs128_aad),
    fmt_bytes("gs128_pt", gs128_pt), fmt_bytes("gs128_ct", gs128_ct), fmt_bytes("gs128_tag", gs128_tag),
    fmt_bytes("gs256_k", gs256_k), fmt_bytes("gs256_n", gs256_n), fmt_bytes("gs256_aad", gs256_aad),
    fmt_bytes("gs256_pt", gs256_pt), fmt_bytes("gs256_ct", gs256_ct), fmt_bytes("gs256_tag", gs256_tag),
]

# --- 8. RFC 7253 Appendix A AES-128-OCB3 (empty & 40-byte AAD + 40-byte PT) ---
ocb_k    = bytes.fromhex("000102030405060708090a0b0c0d0e0f")
ocb_n0   = bytes.fromhex("bbaa99887766554433221100")
ocb_tag0 = bytes.fromhex("785407bfffc8ad9edcc5520ac9111ee6")
ocb_n40  = bytes.fromhex("bbaa9988776655443322110d")
ocb_data = bytes(range(40))
ocb_ct40 = bytes.fromhex("d5ca91748410c1751ff8a2f618255b68a0a12e093ff454606e59f9c1d0ddc54b65e8628e568bad7a")
ocb_tag40 = bytes.fromhex("ed07ba06a4a69483a7035490c5769e60")
out += [
    fmt_bytes("ocb_k", ocb_k), fmt_bytes("ocb_n0", ocb_n0), fmt_bytes("ocb_tag0", ocb_tag0),
    fmt_bytes("ocb_n40", ocb_n40), fmt_bytes("ocb_data", ocb_data),
    fmt_bytes("ocb_ct40", ocb_ct40), fmt_bytes("ocb_tag40", ocb_tag40),
]

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
print("PASS: All NIST SP 800-38A modes verified live against openssl enc; vectors generated.")
PYEOF

echo "=== 5. Building & Running Dual-Arch Runtime Harness (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as sys
import "std/crypto/ct.hydro" as ct
import "std/crypto/aes.hydro" as aes

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_is_zero:
	do
		let p @ abi.arg0, n @ abi.arg1, i @ abi.arg2, t0 @ abi.t0, rv @ abi.ret0
		i = 0
		while i <u n do
			t0 = mem8[p + i]
			if t0 ~= 0 then
				rv = 0
				ret
			end
			i += 1
		end
		rv = 1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let key1_p @ abi.s0, key2_p @ abi.s1, mp @ abi.s2, buf1_p @ abi.s3, buf2_p @ abi.s4

		frame locals(key1: aes.AesKey, key2: aes.AesKey, mprm: aes.AesModeParams, xprm: aes.AesXtsParams, aprm: aes.AesAeadParams, buf1: u8[80], buf2: u8[80], ivb: u8[16], tagb: u8[16]), align 16
			addr_stack @key1_p, frame.key1
			addr_stack @key2_p, frame.key2
			addr_stack @mp, frame.mprm
			addr_stack @buf1_p, frame.buf1
			addr_stack @buf2_p, frame.buf2

			// ========================================================
			// 1. FIPS 197 Appendix C: AES-128, AES-192, AES-256
			// ========================================================
			a0 := key1_p
			addr.near @a1, fips_k128
			invoke aes.init_128
			a0 := key1_p
			addr.near @a1, fips_pt
			a2 := buf1_p
			invoke aes.encrypt_block
			a0 := buf1_p
			addr.near @a1, fips_c128
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end
			a0 := key1_p
			a1 := buf1_p
			a2 := buf2_p
			invoke aes.decrypt_block
			a0 := buf2_p
			addr.near @a1, fips_pt
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			a0 := key1_p
			addr.near @a1, fips_k192
			invoke aes.init_192
			a0 := key1_p
			addr.near @a1, fips_pt
			a2 := buf1_p
			invoke aes.encrypt_block
			a0 := buf1_p
			addr.near @a1, fips_c192
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end
			a0 := key1_p
			a1 := buf1_p
			a2 := buf2_p
			invoke aes.decrypt_block
			a0 := buf2_p
			addr.near @a1, fips_pt
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			a0 := key1_p
			addr.near @a1, fips_k256
			invoke aes.init_256
			a0 := key1_p
			addr.near @a1, fips_pt
			a2 := buf1_p
			invoke aes.encrypt_block
			a0 := buf1_p
			addr.near @a1, fips_c256
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end
			a0 := key1_p
			a1 := buf1_p
			a2 := buf2_p
			invoke aes.decrypt_block
			a0 := buf2_p
			addr.near @a1, fips_pt
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end

			// ========================================================
			// 2. NIST SP 800-38A: ECB, CBC, CTR, CFB128, OFB
			// ========================================================
			a0 := key1_p
			addr.near @a1, sp_key
			invoke aes.init_128

			// ECB encrypt & decrypt + reject non-multiple-of-16
			mem64[mp + aes.AesModeParams.key] = key1_p
			t0 = 0
			mem64[mp + aes.AesModeParams.iv] = t0
			addr.near @t0, sp_pt
			mem64[mp + aes.AesModeParams.src] = t0
			mem64[mp + aes.AesModeParams.dst] = buf1_p
			t0 = 64
			mem64[mp + aes.AesModeParams.len] = t0
			a0 := mp
			invoke aes.ecb_encrypt
			if rv ~= 1 then
				a0 = 20
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, sp_ecb
			a2 = 64
			invoke ct.eq
			if rv ~= 1 then
				a0 = 21
				invoke _exit_code
			end
			mem64[mp + aes.AesModeParams.src] = buf1_p
			mem64[mp + aes.AesModeParams.dst] = buf2_p
			a0 := mp
			invoke aes.ecb_decrypt
			if rv ~= 1 then
				a0 = 22
				invoke _exit_code
			end
			a0 := buf2_p
			addr.near @a1, sp_pt
			a2 = 64
			invoke ct.eq
			if rv ~= 1 then
				a0 = 23
				invoke _exit_code
			end
			// Reject len = 17
			t0 = 17
			mem64[mp + aes.AesModeParams.len] = t0
			a0 := mp
			invoke aes.ecb_encrypt
			if rv ~= 0 then
				a0 = 24
				invoke _exit_code
			end

			// CBC encrypt & decrypt
			addr_stack @a0, frame.ivb
			addr.near @a1, sp_iv
			t0 = 0
			while t0 <u 16 do
				t1 = mem8[a1 + t0]
				mem8[a0 + t0] = t1
				t0 += 1
			end
			mem64[mp + aes.AesModeParams.iv] = a0
			addr.near @t0, sp_pt
			mem64[mp + aes.AesModeParams.src] = t0
			mem64[mp + aes.AesModeParams.dst] = buf1_p
			t0 = 64
			mem64[mp + aes.AesModeParams.len] = t0
			a0 := mp
			invoke aes.cbc_encrypt
			if rv ~= 1 then
				a0 = 25
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, sp_cbc
			a2 = 64
			invoke ct.eq
			if rv ~= 1 then
				a0 = 26
				invoke _exit_code
			end
			// Reset IV & decrypt CBC
			addr_stack @a0, frame.ivb
			addr.near @a1, sp_iv
			t0 = 0
			while t0 <u 16 do
				t1 = mem8[a1 + t0]
				mem8[a0 + t0] = t1
				t0 += 1
			end
			mem64[mp + aes.AesModeParams.src] = buf1_p
			mem64[mp + aes.AesModeParams.dst] = buf2_p
			a0 := mp
			invoke aes.cbc_decrypt
			if rv ~= 1 then
				a0 = 27
				invoke _exit_code
			end
			a0 := buf2_p
			addr.near @a1, sp_pt
			a2 = 64
			invoke ct.eq
			if rv ~= 1 then
				a0 = 28
				invoke _exit_code
			end

			// CTR
			addr_stack @a0, frame.ivb
			addr.near @a1, sp_ctr
			t0 = 0
			while t0 <u 16 do
				t1 = mem8[a1 + t0]
				mem8[a0 + t0] = t1
				t0 += 1
			end
			addr.near @t0, sp_pt
			mem64[mp + aes.AesModeParams.src] = t0
			mem64[mp + aes.AesModeParams.dst] = buf1_p
			t0 = 64
			mem64[mp + aes.AesModeParams.len] = t0
			a0 := mp
			invoke aes.ctr_xor
			if rv ~= 1 then
				a0 = 29
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, sp_ctro
			a2 = 64
			invoke ct.eq
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end

			// CFB128 encrypt & decrypt
			addr_stack @a0, frame.ivb
			addr.near @a1, sp_iv
			t0 = 0
			while t0 <u 16 do
				t1 = mem8[a1 + t0]
				mem8[a0 + t0] = t1
				t0 += 1
			end
			addr.near @t0, sp_pt
			mem64[mp + aes.AesModeParams.src] = t0
			mem64[mp + aes.AesModeParams.dst] = buf1_p
			a0 := mp
			invoke aes.cfb128_encrypt
			if rv ~= 1 then
				a0 = 31
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, sp_cfb
			a2 = 64
			invoke ct.eq
			if rv ~= 1 then
				a0 = 32
				invoke _exit_code
			end
			addr_stack @a0, frame.ivb
			addr.near @a1, sp_iv
			t0 = 0
			while t0 <u 16 do
				t1 = mem8[a1 + t0]
				mem8[a0 + t0] = t1
				t0 += 1
			end
			mem64[mp + aes.AesModeParams.src] = buf1_p
			mem64[mp + aes.AesModeParams.dst] = buf2_p
			a0 := mp
			invoke aes.cfb128_decrypt
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end
			a0 := buf2_p
			addr.near @a1, sp_pt
			a2 = 64
			invoke ct.eq
			if rv ~= 1 then
				a0 = 34
				invoke _exit_code
			end

			// OFB
			addr_stack @a0, frame.ivb
			addr.near @a1, sp_iv
			t0 = 0
			while t0 <u 16 do
				t1 = mem8[a1 + t0]
				mem8[a0 + t0] = t1
				t0 += 1
			end
			addr.near @t0, sp_pt
			mem64[mp + aes.AesModeParams.src] = t0
			mem64[mp + aes.AesModeParams.dst] = buf1_p
			a0 := mp
			invoke aes.ofb_xor
			if rv ~= 1 then
				a0 = 35
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, sp_ofb
			a2 = 64
			invoke ct.eq
			if rv ~= 1 then
				a0 = 36
				invoke _exit_code
			end

			// ========================================================
			// 3. IEEE P1619 XTS (32-byte AND 40-byte CTS + reject <16)
			// ========================================================
			a0 := key1_p
			addr.near @a1, xts_k1
			invoke aes.init_128
			a0 := key2_p
			addr.near @a1, xts_k2
			invoke aes.init_128

			addr_stack @a0, frame.xprm
			mem64[a0 + aes.AesXtsParams.key1] = key1_p
			mem64[a0 + aes.AesXtsParams.key2] = key2_p
			addr.near @t0, xts_twk0
			mem64[a0 + aes.AesXtsParams.tweak16] = t0
			addr.near @t0, xts_pt32
			mem64[a0 + aes.AesXtsParams.src] = t0
			mem64[a0 + aes.AesXtsParams.dst] = buf1_p
			t0 = 32
			mem64[a0 + aes.AesXtsParams.len] = t0
			invoke aes.xts_encrypt
			if rv ~= 1 then
				a0 = 40
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, xts_ct32
			a2 = 32
			invoke ct.eq
			if rv ~= 1 then
				a0 = 41
				invoke _exit_code
			end
			// XTS 40-byte Ciphertext Stealing encrypt & decrypt
			addr_stack @a0, frame.xprm
			addr.near @t0, xts_twk1
			mem64[a0 + aes.AesXtsParams.tweak16] = t0
			addr.near @t0, xts_pt40
			mem64[a0 + aes.AesXtsParams.src] = t0
			mem64[a0 + aes.AesXtsParams.dst] = buf1_p
			t0 = 40
			mem64[a0 + aes.AesXtsParams.len] = t0
			invoke aes.xts_encrypt
			if rv ~= 1 then
				a0 = 42
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, xts_ct40
			a2 = 40
			invoke ct.eq
			if rv ~= 1 then
				a0 = 43
				invoke _exit_code
			end
			addr_stack @a0, frame.xprm
			mem64[a0 + aes.AesXtsParams.src] = buf1_p
			mem64[a0 + aes.AesXtsParams.dst] = buf2_p
			invoke aes.xts_decrypt
			if rv ~= 1 then
				a0 = 44
				invoke _exit_code
			end
			a0 := buf2_p
			addr.near @a1, xts_pt40
			a2 = 40
			invoke ct.eq
			if rv ~= 1 then
				a0 = 45
				invoke _exit_code
			end
			// Reject len = 15
			addr_stack @a0, frame.xprm
			t0 = 15
			mem64[a0 + aes.AesXtsParams.len] = t0
			invoke aes.xts_encrypt
			if rv ~= 0 then
				a0 = 46
				invoke _exit_code
			end

			// ========================================================
			// 4. RFC 4493 AES-CMAC (0, 16, 40, 64 bytes)
			// ========================================================
			a0 := key1_p
			addr.near @a1, sp_key
			invoke aes.init_128

			a0 := key1_p
			addr.near @a1, sp_pt
			a2 = 0
			addr_stack @a3, frame.tagb
			invoke aes.cmac
			addr_stack @a0, frame.tagb
			addr.near @a1, cmac_0
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end

			a0 := key1_p
			addr.near @a1, sp_pt
			a2 = 16
			addr_stack @a3, frame.tagb
			invoke aes.cmac
			addr_stack @a0, frame.tagb
			addr.near @a1, cmac_16
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 51
				invoke _exit_code
			end

			a0 := key1_p
			addr.near @a1, sp_pt
			a2 = 40
			addr_stack @a3, frame.tagb
			invoke aes.cmac
			addr_stack @a0, frame.tagb
			addr.near @a1, cmac_40
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 52
				invoke _exit_code
			end

			a0 := key1_p
			addr.near @a1, sp_pt
			a2 = 64
			addr_stack @a3, frame.tagb
			invoke aes.cmac
			addr_stack @a0, frame.tagb
			addr.near @a1, cmac_64
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 53
				invoke _exit_code
			end

			// ========================================================
			// 5. RFC 3394 AES-KW (128 & 256 + corrupted wrap rejection)
			// ========================================================
			a0 := key1_p
			addr.near @a1, kw128_kek
			invoke aes.init_128
			a0 := key1_p
			addr.near @a1, kw128_pt
			a2 = 16
			a3 := buf1_p
			invoke aes.kw_wrap
			if rv1 ~= 1 then
				a0 = 60
				invoke _exit_code
			end
			if rv ~= 24 then
				a0 = 61
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, kw128_ct
			a2 = 24
			invoke ct.eq
			if rv ~= 1 then
				a0 = 62
				invoke _exit_code
			end
			a0 := key1_p
			a1 := buf1_p
			a2 = 24
			a3 := buf2_p
			invoke aes.kw_unwrap
			if rv1 ~= 1 then
				a0 = 63
				invoke _exit_code
			end
			if rv ~= 16 then
				a0 = 64
				invoke _exit_code
			end
			a0 := buf2_p
			addr.near @a1, kw128_pt
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 65
				invoke _exit_code
			end
			// Corrupt wrapped byte -> must reject & wipe b2
			t0 = mem8[buf1_p]
			t0 ^= 1
			mem8[buf1_p] = t0
			a0 := key1_p
			a1 := buf1_p
			a2 = 24
			a3 := buf2_p
			invoke aes.kw_unwrap
			if rv1 ~= 0 then
				a0 = 66
				invoke _exit_code
			end
			a0 := buf2_p
			a1 = 16
			invoke _is_zero
			if rv ~= 1 then
				a0 = 67
				invoke _exit_code
			end

			// AES-256-KW
			a0 := key1_p
			addr.near @a1, kw256_kek
			invoke aes.init_256
			a0 := key1_p
			addr.near @a1, kw256_pt
			a2 = 32
			a3 := buf1_p
			invoke aes.kw_wrap
			if rv1 ~= 1 then
				a0 = 68
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, kw256_ct
			a2 = 40
			invoke ct.eq
			if rv ~= 1 then
				a0 = 69
				invoke _exit_code
			end

			// ========================================================
			// 6. RFC 3610 AES-CCM + tampered tag & AAD rejection + wipe
			// ========================================================
			a0 := key1_p
			addr.near @a1, ccm_key
			invoke aes.init_128

			addr_stack @a0, frame.aprm
			mem64[a0 + aes.AesAeadParams.key] = key1_p
			addr.near @t0, ccm_n
			mem64[a0 + aes.AesAeadParams.nonce] = t0
			t0 = 13
			mem64[a0 + aes.AesAeadParams.nonce_len] = t0
			addr.near @t0, ccm_aad
			mem64[a0 + aes.AesAeadParams.aad] = t0
			t0 = 8
			mem64[a0 + aes.AesAeadParams.aad_len] = t0
			addr.near @t0, ccm_pt
			mem64[a0 + aes.AesAeadParams.src] = t0
			mem64[a0 + aes.AesAeadParams.dst] = buf1_p
			t0 = 23
			mem64[a0 + aes.AesAeadParams.len] = t0
			addr_stack @t0, frame.tagb
			mem64[a0 + aes.AesAeadParams.tag] = t0
			t0 = 8
			mem64[a0 + aes.AesAeadParams.tag_len] = t0
			invoke aes.ccm_seal
			if rv ~= 1 then
				a0 = 70
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, ccm_ct
			a2 = 23
			invoke ct.eq
			if rv ~= 1 then
				a0 = 71
				invoke _exit_code
			end
			addr_stack @a0, frame.tagb
			addr.near @a1, ccm_tag
			a2 = 8
			invoke ct.eq
			if rv ~= 1 then
				a0 = 72
				invoke _exit_code
			end
			// Open valid CCM
			addr_stack @a0, frame.aprm
			mem64[a0 + aes.AesAeadParams.src] = buf1_p
			mem64[a0 + aes.AesAeadParams.dst] = buf2_p
			invoke aes.ccm_open
			if rv ~= 1 then
				a0 = 73
				invoke _exit_code
			end
			a0 := buf2_p
			addr.near @a1, ccm_pt
			a2 = 23
			invoke ct.eq
			if rv ~= 1 then
				a0 = 74
				invoke _exit_code
			end
			// Tamper tag -> must fail & wipe b2
			addr_stack @a1, frame.tagb
			t0 = mem8[a1]
			t0 ^= 1
			mem8[a1] = t0
			addr_stack @a0, frame.aprm
			invoke aes.ccm_open
			if rv ~= 0 then
				a0 = 75
				invoke _exit_code
			end
			a0 := buf2_p
			a1 = 23
			invoke _is_zero
			if rv ~= 1 then
				a0 = 76
				invoke _exit_code
			end

			// ========================================================
			// 7. RFC 8452 AES-128-GCM-SIV & AES-256-GCM-SIV + tamper
			// ========================================================
			a0 := key1_p
			addr.near @a1, gs128_k
			invoke aes.init_128

			addr_stack @a0, frame.aprm
			mem64[a0 + aes.AesAeadParams.key] = key1_p
			addr.near @t0, gs128_n
			mem64[a0 + aes.AesAeadParams.nonce] = t0
			t0 = 12
			mem64[a0 + aes.AesAeadParams.nonce_len] = t0
			addr.near @t0, gs128_aad
			mem64[a0 + aes.AesAeadParams.aad] = t0
			t0 = 1
			mem64[a0 + aes.AesAeadParams.aad_len] = t0
			addr.near @t0, gs128_pt
			mem64[a0 + aes.AesAeadParams.src] = t0
			mem64[a0 + aes.AesAeadParams.dst] = buf1_p
			t0 = 20
			mem64[a0 + aes.AesAeadParams.len] = t0
			addr_stack @t0, frame.tagb
			mem64[a0 + aes.AesAeadParams.tag] = t0
			t0 = 16
			mem64[a0 + aes.AesAeadParams.tag_len] = t0
			invoke aes.gcm_siv_seal
			if rv ~= 1 then
				a0 = 80
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, gs128_ct
			a2 = 20
			invoke ct.eq
			if rv ~= 1 then
				a0 = 81
				invoke _exit_code
			end
			addr_stack @a0, frame.tagb
			addr.near @a1, gs128_tag
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 82
				invoke _exit_code
			end
			addr_stack @a0, frame.aprm
			mem64[a0 + aes.AesAeadParams.src] = buf1_p
			mem64[a0 + aes.AesAeadParams.dst] = buf2_p
			invoke aes.gcm_siv_open
			if rv ~= 1 then
				a0 = 83
				invoke _exit_code
			end
			a0 := buf2_p
			addr.near @a1, gs128_pt
			a2 = 20
			invoke ct.eq
			if rv ~= 1 then
				a0 = 84
				invoke _exit_code
			end
			// Tamper tag -> must fail & wipe b2
			addr_stack @a1, frame.tagb
			t0 = mem8[a1]
			t0 ^= 1
			mem8[a1] = t0
			addr_stack @a0, frame.aprm
			invoke aes.gcm_siv_open
			if rv ~= 0 then
				a0 = 85
				invoke _exit_code
			end
			a0 := buf2_p
			a1 = 20
			invoke _is_zero
			if rv ~= 1 then
				a0 = 86
				invoke _exit_code
			end

			// AES-256-GCM-SIV
			a0 := key1_p
			addr.near @a1, gs256_k
			invoke aes.init_256
			addr_stack @a0, frame.aprm
			addr.near @t0, gs256_n
			mem64[a0 + aes.AesAeadParams.nonce] = t0
			addr.near @t0, gs256_aad
			mem64[a0 + aes.AesAeadParams.aad] = t0
			t0 = 18
			mem64[a0 + aes.AesAeadParams.aad_len] = t0
			addr.near @t0, gs256_pt
			mem64[a0 + aes.AesAeadParams.src] = t0
			mem64[a0 + aes.AesAeadParams.dst] = buf1_p
			t0 = 35
			mem64[a0 + aes.AesAeadParams.len] = t0
			invoke aes.gcm_siv_seal
			if rv ~= 1 then
				a0 = 87
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, gs256_ct
			a2 = 35
			invoke ct.eq
			if rv ~= 1 then
				a0 = 88
				invoke _exit_code
			end
			addr_stack @a0, frame.tagb
			addr.near @a1, gs256_tag
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 89
				invoke _exit_code
			end

			// ========================================================
			// 8. RFC 7253 Appendix A AES-OCB3 (empty & 40-byte + tamper)
			// ========================================================
			a0 := key1_p
			addr.near @a1, ocb_k
			invoke aes.init_128

			// Empty AAD, empty PT
			addr_stack @a0, frame.aprm
			mem64[a0 + aes.AesAeadParams.key] = key1_p
			addr.near @t0, ocb_n0
			mem64[a0 + aes.AesAeadParams.nonce] = t0
			t0 = 12
			mem64[a0 + aes.AesAeadParams.nonce_len] = t0
			t0 = 0
			mem64[a0 + aes.AesAeadParams.aad] = t0
			mem64[a0 + aes.AesAeadParams.aad_len] = t0
			mem64[a0 + aes.AesAeadParams.src] = t0
			mem64[a0 + aes.AesAeadParams.dst] = t0
			mem64[a0 + aes.AesAeadParams.len] = t0
			addr_stack @t0, frame.tagb
			mem64[a0 + aes.AesAeadParams.tag] = t0
			t0 = 16
			mem64[a0 + aes.AesAeadParams.tag_len] = t0
			invoke aes.ocb3_seal
			if rv ~= 1 then
				a0 = 90
				invoke _exit_code
			end
			addr_stack @a0, frame.tagb
			addr.near @a1, ocb_tag0
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 91
				invoke _exit_code
			end

			// 40-byte AAD + 40-byte PT
			addr_stack @a0, frame.aprm
			addr.near @t0, ocb_n40
			mem64[a0 + aes.AesAeadParams.nonce] = t0
			addr.near @t0, ocb_data
			mem64[a0 + aes.AesAeadParams.aad] = t0
			mem64[a0 + aes.AesAeadParams.src] = t0
			t0 = 40
			mem64[a0 + aes.AesAeadParams.aad_len] = t0
			mem64[a0 + aes.AesAeadParams.len] = t0
			mem64[a0 + aes.AesAeadParams.dst] = buf1_p
			invoke aes.ocb3_seal
			if rv ~= 1 then
				a0 = 92
				invoke _exit_code
			end
			a0 := buf1_p
			addr.near @a1, ocb_ct40
			a2 = 40
			invoke ct.eq
			if rv ~= 1 then
				a0 = 93
				invoke _exit_code
			end
			addr_stack @a0, frame.tagb
			addr.near @a1, ocb_tag40
			a2 = 16
			invoke ct.eq
			if rv ~= 1 then
				a0 = 94
				invoke _exit_code
			end
			// Open valid OCB3
			addr_stack @a0, frame.aprm
			mem64[a0 + aes.AesAeadParams.src] = buf1_p
			mem64[a0 + aes.AesAeadParams.dst] = buf2_p
			invoke aes.ocb3_open
			if rv ~= 1 then
				a0 = 95
				invoke _exit_code
			end
			a0 := buf2_p
			addr.near @a1, ocb_data
			a2 = 40
			invoke ct.eq
			if rv ~= 1 then
				a0 = 96
				invoke _exit_code
			end
			// Tamper tag -> must fail & wipe b2
			addr_stack @a1, frame.tagb
			t0 = mem8[a1]
			t0 ^= 1
			mem8[a1] = t0
			addr_stack @a0, frame.aprm
			invoke aes.ocb3_open
			if rv ~= 0 then
				a0 = 97
				invoke _exit_code
			end
			a0 := buf2_p
			a1 = 40
			invoke _is_zero
			if rv ~= 1 then
				a0 = 98
				invoke _exit_code
			end

			// All runtime tests passed!
			a0 = 0
			invoke _exit_code
		end
	end
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'

emit aes.rodata
emit ct.text
emit aes.text

_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 native runtime verification (FIPS 197, NIST SP 800-38A, XTS+CTS, CMAC, KW, CCM, GCM-SIV, OCB3)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (FIPS 197, NIST SP 800-38A, XTS+CTS, CMAC, KW, CCM, GCM-SIV, OCB3)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_aes.sh"
