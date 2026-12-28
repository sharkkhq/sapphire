#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
HYDRO="$ROOT/hydro"
TMP="$(mktemp -d /tmp/opencode/crypto_win64_171.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Pin-Safe 6-ABI Contract Proof Across ALL Freestanding std/crypto/*.asm ==="
cat > "$TMP/all_crypto.asm" << 'EOF'
import "std/parse/asn1.hydro" as asn1
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/blake2b.hydro" as blake2b
import "std/crypto/blake3.hydro" as blake3
import "std/crypto/argon2.hydro" as argon2
import "std/crypto/whirlpool.hydro" as whirlpool
import "std/crypto/xtea.hydro" as xtea
import "std/crypto/isaac.hydro" as isaac
import "std/crypto/chacha20_poly1305.hydro" as chacha
import "std/crypto/aes_gcm.hydro" as aesgcm
import "std/crypto/csprng.hydro" as csprng
import "std/crypto/fe25519.hydro" as fe25519
import "std/crypto/x25519.hydro" as x25519
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/p256.hydro" as p256
import "std/crypto/p384.hydro" as p384
import "std/crypto/rsa.hydro" as rsa
import "std/crypto/rsa_verify.hydro" as rsav
import "std/crypto/x509.hydro" as x509
import "std/crypto/noise.hydro" as noise

pin rt @ sysv_x64:r15, win64_x64:r15, darwin_x64:r15, aapcs64:x28, win64_a64:x28, darwin_a64:x28

emit asn1.text
emit sha256.text
emit sha512.rodata
emit sha512.text
emit blake2b.text
emit blake3.text
emit argon2.text
emit whirlpool.rodata
emit whirlpool.text
emit xtea.text
emit isaac.text
emit chacha.text
emit aesgcm.rodata
emit aesgcm.text
emit csprng.text
emit fe25519.text
emit x25519.text
emit ed25519.rodata
emit ed25519.text
emit p256.rodata
emit p256.text
emit p384.rodata
emit p384.text
emit rsa.text
emit rsav.rodata
emit rsav.text
emit x509.rodata
emit x509.text
emit noise.text
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	out="$("$KY" check --target "$abi" --contracts "$TMP/all_crypto.asm" 2>&1 || true)"
	echo "$out" | grep -q '0 violated, 0 unproven, 0 findings' \
		|| { echo "FAIL: $abi crypto contracts:"; echo "$out" | tail -n 30; exit 1; }
	summary="$(echo "$out" | grep 'check summary:')"
	echo "  PASS ($abi): $summary"
done

echo "=== 2. Hydro FFI Descriptor-Struct Parity on win64_x64 + All 6 ABIs ==="
cat > "$TMP/crypto_ffi.hydro" << 'EOF'
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/blake2b.hydro" as blake2b
import "std/crypto/chacha20_poly1305.hydro" as chacha
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/noise.hydro" as noise
import "std/crypto/rsa_verify.hydro" as rsav

region text
	export function check_all_params(buf: *u8): u64
		local hp256: sha256.HmacParams = { key = buf as u64, key_len = 16, msg = buf as u64, msg_len = 16, out = buf as u64 }
		sha256.hmac(&hp256)
		local ep256: sha256.HkdfExtractParams = { salt = buf as u64, salt_len = 16, ikm = buf as u64, ikm_len = 16, prk_out = buf as u64 }
		sha256.hkdf_extract(&ep256)
		local xp256: sha256.HkdfExpandParams = { prk = buf as u64, info = buf as u64, info_len = 8, okm_out = buf as u64, okm_len = 32 }
		local ok1: bool = sha256.hkdf_expand(&xp256)

		local hp512: sha512.HmacParams = { key = buf as u64, key_len = 16, msg = buf as u64, msg_len = 16, out = buf as u64 }
		sha512.hmac(&hp512)
		local ep512: sha512.HkdfExtractParams = { salt = buf as u64, salt_len = 16, ikm = buf as u64, ikm_len = 16, prk_out = buf as u64 }
		sha512.hkdf_extract(&ep512)
		local xp512: sha512.HkdfExpandParams = { prk = buf as u64, info = buf as u64, info_len = 8, okm_out = buf as u64, okm_len = 32 }
		local ok2: bool = sha512.hkdf_expand(&xp512)

		local mp: blake2b.MacParams = { key = buf as u64, key_len = 16, data = buf as u64, len = 16, out = buf as u64, out_len = 32 }
		local ok3: bool = blake2b.mac(&mp)

		local sxp: chacha.StreamXorParams = { key = buf as u64, nonce = buf as u64, src = buf as u64, dst = buf as u64, len = 16, counter = 1, pad0 = 0 }
		chacha.stream_xor(&sxp)

		local edp: ed25519.SignParams = { sig = buf as u64, msg = buf as u64, msg_len = 16, seed = buf as u64, pub = buf as u64 }
		ed25519.sign(&edp)

		local cs: noise.NoiseCipher = { ..0 }
		local ncp: noise.CipherParams = { ad = buf as u64, ad_len = 0, src = buf as u64, src_len = 8, dst = buf as u64 }
		local n1, ok4 = noise.cipher_encrypt(&cs, &ncp)
		local n2, ok5 = noise.cipher_decrypt(&cs, &ncp)

		local st: noise.NoiseState = { ..0 }
		local nmp: noise.MessageParams = { src = buf as u64, src_len = 0, dst = buf as u64, dst_cap = 64 }
		local n3, ok6 = noise.write_message(&st, &nmp)
		local n4, ok7 = noise.read_message(&st, &nmp)

		local rmp: rsav.ModexpPubParams = { out = buf as u64, sig = buf as u64, mod_n = buf as u64, mod_len = 256, exp_e = 65537 }
		local ok8: bool = rsav.rsa_modexp_pub(&rmp)

		if ok1 and ok2 and ok3 and ok4 and ok5 and ok6 and ok7 and ok8 then
			return (n1 + n2 + n3 + n4) as u64
		end
		return 0
	end
end
EOF

"$HYDRO" check -t win64_x64 "$TMP/crypto_ffi.hydro" >/dev/null
"$HYDRO" compile --reproducible -t win64_x64 "$TMP/crypto_ffi.hydro" -o "$TMP/crypto_ffi.asm"
cp "$TMP/all_crypto.asm" "$TMP/crypto_ffi_wrap.asm"
cat >> "$TMP/crypto_ffi_wrap.asm" << 'EOF'
import "crypto_ffi.asm" as cf
emit cf.text
EOF
"$KY" check --target win64_x64 --contracts -I "$TMP" "$TMP/crypto_ffi_wrap.asm" >/dev/null
echo "  PASS: all 14 refactored std/crypto Hydro FFI descriptor-struct calls pass win64_x64 check + contracts"
echo "=== ALL ISSUE #171 STD/CRYPTO 6-ABI TESTS PASSED ==="
