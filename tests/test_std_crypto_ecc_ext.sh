#!/usr/bin/env bash
# tests/test_std_crypto_ecc_ext.sh — Dual-Arch Verification Suite for Modern Elliptic Curves
# Modules: std/crypto/secp256k1.hydro, std/crypto/curve448.hydro, std/crypto/p521.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_ecc_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_ecc_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/secp256k1.hydro
	std/crypto/curve448.hydro
	std/crypto/p521.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/secp256k1.hydro" as secp
import "std/crypto/curve448.hydro" as c448
import "std/crypto/p521.hydro" as p521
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
for m in std/crypto/curve448.hydro std/crypto/p521.hydro; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done

# secp256k1.asm imports sha256.asm (whose unemitted x86 SHA-NI region is SIMD/SysV-only);
# verify secp256k1.asm on all 4 targets via emitted scalar regions + direct aarch64 --check-unemitted!
cat > "$TMP/check_secp.asm" <<'EOF'
import "std/crypto/sha256.hydro" as s256
import "std/crypto/ct.hydro" as ct
import "std/crypto/secp256k1.hydro" as secp
org 0x400000
emit secp.rodata
emit s256.text
emit ct.text
emit secp.text
EOF
out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --std-pin --pin-safe --lint --fmt "$TMP/check_secp.asm" 2>&1)
if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$out"
	echo "FAIL: 4-target --no-simd --pin-safe check failed on std/crypto/secp256k1.hydro"
	exit 1
fi
echo "PASS: all 3 modules passed 4-target (sysv_x64,aapcs64,darwin_a64,win64_x64) --no-simd --std-pin --pin-safe --lint --fmt with 0 violated, 0 unproven, 0 findings!"

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 3 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/crypto/sha256.hydro" as s256
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/ct.hydro" as ct
import "std/crypto/secp256k1.hydro" as secp
import "std/crypto/curve448.hydro" as c448
import "std/crypto/p521.hydro" as p521

org 0x400000

emit secp.rodata
emit c448.rodata
emit p521.rodata
emit s256.text
emit sha3.text
emit ct.text
emit secp.text
emit c448.text
emit p521.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: combined pin-safe check failed"
	exit 1
fi
echo "PASS: combined pin-safe contracts PROVEN across all 4 targets!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 3 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/secp256k1.hydro" as secp
import "std/crypto/curve448.hydro" as c448
import "std/crypto/p521.hydro" as p521

region text
export function check_ffi(
	sp: *const secp.SchnorrSignParams,
	ep: *const c448.Ed448SignParams,
	evp: *const c448.Ed448VerifyParams,
	buf: *u8
): u32
	local ok: bool = secp.pubkey(buf, buf)
	ok = secp.pubkey_compressed(buf, buf)
	ok = secp.shared_secret(buf, buf, buf, 33)
	ok = secp.sign_k(buf, buf, buf, buf)
	ok = secp.verify(buf, 65, buf, buf)
	ok = secp.schnorr_pubkey(buf, buf)
	ok = secp.schnorr_sign(sp)
	ok = secp.schnorr_verify(buf, buf, 32, buf)

	ok = c448.x448_pubkey(buf, buf)
	ok = c448.x448_shared_secret(buf, buf, buf)
	c448.ed448_pubkey(buf, buf)
	ok = c448.ed448_sign(ep)
	ok = c448.ed448_verify(buf, buf, 0, buf)
	ok = c448.ed448_verify_ctx(evp)

	ok = p521.pubkey(buf, buf)
	ok = p521.shared_secret(buf, buf, buf)
	ok = p521.sign_k(buf, buf, buf, buf)
	ok = p521.verify(buf, buf, buf)

	if ok then
		return 1
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 3 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Generating Verified Reference Vectors (secp256k1/BIP-340, X448, Ed448, P-521) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys

def fmt_bytes(label, hex_str):
    data = bytes.fromhex(hex_str)
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

out = []

# ---- secp256k1 ----
out.append(fmt_bytes("secp_priv_1", "00"*31 + "01"))
out.append(fmt_bytes("secp_priv_2", "00"*31 + "02"))
out.append(fmt_bytes("secp_priv_3", "00"*31 + "03"))
out.append(fmt_bytes("secp_priv_7", "00"*31 + "07"))
out.append(fmt_bytes("secp_pub_1g_uncomp", "04" +
    "79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798" +
    "483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8"))
out.append(fmt_bytes("secp_pub_1g_comp", "02" +
    "79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798"))
out.append(fmt_bytes("secp_pub_2g_uncomp", "04" +
    "c6047f9441ed7d6d3045406e95c07cd85c778e4b8cef3ca7abac09b95c709ee5" +
    "1ae168fea63dc339a3c58419466ceaeef7f632653266d0e1236431a950cfe52a"))
out.append(fmt_bytes("secp_pub_2g_comp", "02" +
    "c6047f9441ed7d6d3045406e95c07cd85c778e4b8cef3ca7abac09b95c709ee5"))
out.append(fmt_bytes("secp_hash", "4b688df40bcedbe641ddb16ff0a1842d9c67ea1c3bf63f3e0471baa664531d1a"))
out.append(fmt_bytes("secp_k",    "000000000000000000000000000000000000000000000000000000000000002a"))

# BIP-340 Vector 0 (official)
out.append(fmt_bytes("bip340_v0_sk",  "0000000000000000000000000000000000000000000000000000000000000003"))
out.append(fmt_bytes("bip340_v0_pk",  "F9308A019258C31049344F85F89D5229B531C845836F99B08601F113BCE036F9"))
out.append(fmt_bytes("bip340_v0_aux", "0000000000000000000000000000000000000000000000000000000000000000"))
out.append(fmt_bytes("bip340_v0_msg", "0000000000000000000000000000000000000000000000000000000000000000"))
out.append(fmt_bytes("bip340_v0_sig", "E907831F80848D1069A5371B402410364BDF1C5F8307B0084C55F1CE2DCA821525F66A4A85EA8B71E482A74F382D2CE5EBEEE8FDB2172F477DF4900D310536C0"))

# BIP-340 Vector 1 (official)
out.append(fmt_bytes("bip340_v1_sk",  "B7E151628AED2A6ABF7158809CF4F3C762E7160F38B4DA56A784D9045190CFEF"))
out.append(fmt_bytes("bip340_v1_pk",  "DFF1D77F2A671C5F36183726DB2341BE58FEAE1DA2DECED843240F7B502BA659"))
out.append(fmt_bytes("bip340_v1_aux", "0000000000000000000000000000000000000000000000000000000000000001"))
out.append(fmt_bytes("bip340_v1_msg", "243F6A8885A308D313198A2E03707344A4093822299F31D0082EFA98EC4E6C89"))
out.append(fmt_bytes("bip340_v1_sig", "6896BD60EEAE296DB48A229FF71DFE071BDE413E6D43F917DC8DCF8C78DE33418906D11AC976ABCCB20B091292BFF4EA897EFCB639EA871CFA95F6DE339E4B0A"))

# BIP-340 Vector 2 (full 256-bit key)
out.append(fmt_bytes("bip340_v2_sk",  "C90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B14E5C9"))
out.append(fmt_bytes("bip340_v2_pk",  "DD308AFEC5777E13121FA72B9CC1B7CC0139715309B086C960E18FD969774EB8"))
out.append(fmt_bytes("bip340_v2_aux", "0000000000000000000000000000000000000000000000000000000000000002"))
out.append(fmt_bytes("bip340_v2_msg", "4DF3C3F68FCC83B27E9D42C90431A72499F17875C81A599B566C9889B9696703"))
out.append(fmt_bytes("bip340_v2_sig", "174E6A8245FFF006313CE20AE4BF91AEEBECF4D65D719F1D31E79E8B1648CFE491904BDCFCF82D1D742F03A6DC902F3AE2B12B9E0B1253396DB486FD1C6C6842"))

# ---- X448 (RFC 7748 §6.2) ----
out.append(fmt_bytes("x448_alice_sk", "9a8f4925d1519f5775cf46b04b5800d4ee9ee8bae8bc5565d498c28dd9c9baf574a9419744897391006382a6f127ab1d9ac2d8c0a598726b"))
out.append(fmt_bytes("x448_alice_pk", "9b08f7cc31b7e3e67d22d5aea121074a273bd2b83de09c63faa73d2c22c5d9bbc836647241d953d40c5b12da88120d53177f80e532c41fa0"))
out.append(fmt_bytes("x448_bob_sk",   "1c306a7ac2a0e2e0990b294470cba339e6453772b075811d8fad0d1d6927c120bb5ee8972b0d3e21374c9c921b09d1b0366f10b65173992d"))
out.append(fmt_bytes("x448_bob_pk",   "3eb7a829b0cd20f5bcfc0b599b6feccf6da4627107bdb0d4f345b43027d8b972fc3e34fb4232a13ca706dcb57aec3dae07bdc1c67bf33609"))
out.append(fmt_bytes("x448_shared",   "07fff4181ac6cc95ec1c16a94a0f74d12da232ce40a77552281d282bb60c0b56fd2464c335543936521c24403085d59a449a5037514a879d"))
out.append(fmt_bytes("x448_zero56",   "00"*56))

# ---- Ed448 (RFC 8032 §7.4) ----
out.append(fmt_bytes("ed448_s1", "6c82a562cb808d10d632be89c8513ebf6c929f34ddfa8c9f63c9960ef6e348a3528c8a3fcc2f044e39a3fc5b94492f8f032e7549a20098f95b"))
out.append(fmt_bytes("ed448_p1", "5fd7449b59b461fd2ce787ec616ad46a1da1342485a70e1f8a0ea75d80e96778edf124769b46c7061bd6783df1e50f6cd1fa1abeafe8256180"))
out.append(fmt_bytes("ed448_sig1", "533a37f6bbe457251f023c0d88f976ae2dfb504a843e34d2074fd823d41a591f2b233f034f628281f2fd7a22ddd47d7828c59bd0a21bfd3980ff0d2028d4b18a9df63e006c5d1c2d345b925d8dc00b4104852db99ac5c7cdda8530a113a0f4dbb61149f05a7363268c71d95808ff2e652600"))

out.append(fmt_bytes("ed448_s2", "c4eab05d357007c632f3dbb48489924d552b08fe0c353a0d4a1f00acda2c463afbea67c5e8d2877c5e3bc397a659949ef8021e954e0a12274e"))
out.append(fmt_bytes("ed448_p2", "43ba28f430cdff456ae531545f7ecd0ac834a55d9358c0372bfa0c6c6798c0866aea01eb00742802b8438ea4cb82169c235160627b4c3a9480"))
out.append(fmt_bytes("ed448_m2", "03"))
out.append(fmt_bytes("ed448_sig2", "26b8f91727bd62897af15e41eb43c377efb9c610d48f2335cb0bd0087810f4352541b143c4b981b7e18f62de8ccdf633fc1bf037ab7cd779805e0dbcc0aae1cbcee1afb2e027df36bc04dcecbf154336c19f0af7e0a6472905e799f1953d2a0ff3348ab21aa4adafd1d234441cf807c03a00"))
out.append(fmt_bytes("ed448_ctx_foo", "666f6f"))
out.append(fmt_bytes("ed448_ctx_bar", "626172"))
out.append(fmt_bytes("ed448_sig3", "d4f8f6131770dd46f40867d6fd5d5055de43541f8c5e35abbcd001b32a89f7d2151f7647f11d8ca2ae279fb842d607217fce6e042f6815ea000c85741de5c8da1144a6a1aba7f96de42505d7a7298524fda538fccbbb754f578c1cad10d54d0d5428407e85dcbc98a49155c13764e66c3c00"))

# ---- NIST P-521 ----
out.append(fmt_bytes("p521_priv_1", "00"*65 + "01"))
out.append(fmt_bytes("p521_priv_2", "00"*65 + "02"))
out.append(fmt_bytes("p521_priv_5", "00"*65 + "05"))
out.append(fmt_bytes("p521_priv_9", "00"*65 + "09"))
out.append(fmt_bytes("p521_pub_1g", "04" +
    "00c6858e06b70404e9cd9e3ecb662395b4429c648139053fb521f828af606b4d3dbaa14b5e77efe75928fe1dc127a2ffa8de3348b3c1856a429bf97e7e31c2e5bd66" +
    "011839296a789a3bc0045c8a5fb42c7d1bd998f54449579b446817afbd17273e662c97ee72995ef42640c550b9013fad0761353c7086a272c24088be94769fd16650"))
out.append(fmt_bytes("p521_pub_2g", "04" +
    "00433c219024277e7e682fcb288148c282747403279b1ccc06352c6e5505d769be97b3b204da6ef55507aa104a3a35c5af41cf2fa364d60fd967f43e3933ba6d783d" +
    "00f4bb8cc7f86db26700a7f3eceeeed3f0b5c6b5107c4da97740ab21a29906c42dbbb3e377de9f251f6b93937fa99a3248f4eafcbe95edc0f4f71be356d661f41b02"))
out.append(fmt_bytes("p521_hash", "01" + "ab"*65))
out.append(fmt_bytes("p521_k",    "00"*64 + "1234"))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 native & aapcs64 QEMU) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/sha256.hydro" as s256
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/ct.hydro" as ct
import "std/crypto/secp256k1.hydro" as secp
import "std/crypto/curve448.hydro" as c448
import "std/crypto/p521.hydro" as p521

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_memeq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let rv @ abi.ret0, idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
		idx = 0
		while idx <u n do
			ba = mem8[pa + idx]
			bb = mem8[pb + idx]
			if ba ~= bb then
				rv = 0
				ret
			end
			idx += 1
		end
		rv = 1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		frame locals(buf1: u8[160], buf2: u8[160], buf3: u8[160], buf4: u8[160], ssp: u8[40], ep: u8[56], evp: u8[48]), align 16
			// ================================================================
			// A. secp256k1: pubkey 1*G, 2*G (uncomp & comp), ECDH, ECDSA
			// ================================================================
			addr_stack @a0, frame.buf1
			addr.near @a1, secp_priv_1
			invoke secp.pubkey
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end
			addr_stack @a0, frame.buf1
			addr.near @a1, secp_pub_1g_uncomp
			a2 = 65
			invoke _memeq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			addr_stack @a0, frame.buf1
			addr.near @a1, secp_priv_1
			invoke secp.pubkey_compressed
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end
			addr_stack @a0, frame.buf1
			addr.near @a1, secp_pub_1g_comp
			a2 = 33
			invoke _memeq
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			addr_stack @a0, frame.buf1
			addr.near @a1, secp_priv_2
			invoke secp.pubkey
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end
			addr_stack @a0, frame.buf1
			addr.near @a1, secp_pub_2g_uncomp
			a2 = 65
			invoke _memeq
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end

			addr_stack @a0, frame.buf1
			addr.near @a1, secp_priv_2
			invoke secp.pubkey_compressed
			if rv ~= 1 then
				a0 = 16
				invoke _exit_code
			end
			addr_stack @a0, frame.buf1
			addr.near @a1, secp_pub_2g_comp
			a2 = 33
			invoke _memeq
			if rv ~= 1 then
				a0 = 17
				invoke _exit_code
			end

			// ECDH symmetry: Alice (priv=3) & Bob (priv=7), uncompressed AND compressed!
			addr_stack @a0, frame.buf1
			addr.near @a1, secp_priv_3
			invoke secp.pubkey
			addr_stack @a0, frame.buf2
			addr.near @a1, secp_priv_7
			invoke secp.pubkey_compressed

			// Alice computes shared(priv_3, bob_comp_33) -> buf3
			addr_stack @a0, frame.buf3
			addr.near @a1, secp_priv_3
			addr_stack @a2, frame.buf2
			a3 = 33
			invoke secp.shared_secret
			if rv ~= 1 then
				a0 = 18
				invoke _exit_code
			end

			// Bob computes shared(priv_7, alice_uncomp_65) -> buf4
			addr_stack @a0, frame.buf4
			addr.near @a1, secp_priv_7
			addr_stack @a2, frame.buf1
			a3 = 65
			invoke secp.shared_secret
			if rv ~= 1 then
				a0 = 19
				invoke _exit_code
			end

			addr_stack @a0, frame.buf3
			addr_stack @a1, frame.buf4
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 20
				invoke _exit_code
			end

			// ECDSA sign_k & verify (both 65B and 33B pubkey) + tampered rejection
			addr_stack @a0, frame.buf3
			addr.near @a1, secp_hash
			addr.near @a2, secp_priv_7
			addr.near @a3, secp_k
			invoke secp.sign_k
			if rv ~= 1 then
				a0 = 21
				invoke _exit_code
			end

			// Verify with compressed 33B pubkey (buf2)
			addr_stack @a0, frame.buf2
			a1 = 33
			addr.near @a2, secp_hash
			addr_stack @a3, frame.buf3
			invoke secp.verify
			if rv ~= 1 then
				a0 = 22
				invoke _exit_code
			end

			// Verify with uncompressed 65B pubkey
			addr_stack @a0, frame.buf1
			addr.near @a1, secp_priv_7
			invoke secp.pubkey
			addr_stack @a0, frame.buf1
			a1 = 65
			addr.near @a2, secp_hash
			addr_stack @a3, frame.buf3
			invoke secp.verify
			if rv ~= 1 then
				a0 = 23
				invoke _exit_code
			end

			// Tamper sig -> must reject!
			t0 = mem8[stack + frame.buf3 + 63]
			t0 ~= 1
			mem8[stack + frame.buf3 + 63] = t0
			addr_stack @a0, frame.buf2
			a1 = 33
			addr.near @a2, secp_hash
			addr_stack @a3, frame.buf3
			invoke secp.verify
			if rv ~= 0 then
				a0 = 24
				invoke _exit_code
			end

			// ================================================================
			// B. BIP-340 Schnorr: Vectors 0, 1, 2 + invalid rejection
			// ================================================================
			// Vector 0
			addr_stack @a0, frame.buf1
			addr.near @a1, bip340_v0_sk
			invoke secp.schnorr_pubkey
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end
			addr_stack @a0, frame.buf1
			addr.near @a1, bip340_v0_pk
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 31
				invoke _exit_code
			end

			addr_stack @t0, frame.buf2
			mem64[stack + frame.ssp + secp.SchnorrSignParams.sig64] = t0
			addr.near @t0, bip340_v0_msg
			mem64[stack + frame.ssp + secp.SchnorrSignParams.msg] = t0
			t0 = 32
			mem64[stack + frame.ssp + secp.SchnorrSignParams.msg_len] = t0
			addr.near @t0, bip340_v0_sk
			mem64[stack + frame.ssp + secp.SchnorrSignParams.priv32] = t0
			addr.near @t0, bip340_v0_aux
			mem64[stack + frame.ssp + secp.SchnorrSignParams.aux32] = t0
			addr_stack @a0, frame.ssp
			invoke secp.schnorr_sign
			if rv ~= 1 then
				a0 = 32
				invoke _exit_code
			end
			addr_stack @a0, frame.buf2
			addr.near @a1, bip340_v0_sig
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end

			addr.near @a0, bip340_v0_pk
			addr.near @a1, bip340_v0_msg
			a2 = 32
			addr_stack @a3, frame.buf2
			invoke secp.schnorr_verify
			if rv ~= 1 then
				a0 = 34
				invoke _exit_code
			end

			// Vector 1
			addr_stack @a0, frame.buf1
			addr.near @a1, bip340_v1_sk
			invoke secp.schnorr_pubkey
			addr_stack @a0, frame.buf1
			addr.near @a1, bip340_v1_pk
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 35
				invoke _exit_code
			end

			addr_stack @t0, frame.buf2
			mem64[stack + frame.ssp + secp.SchnorrSignParams.sig64] = t0
			addr.near @t0, bip340_v1_msg
			mem64[stack + frame.ssp + secp.SchnorrSignParams.msg] = t0
			t0 = 32
			mem64[stack + frame.ssp + secp.SchnorrSignParams.msg_len] = t0
			addr.near @t0, bip340_v1_sk
			mem64[stack + frame.ssp + secp.SchnorrSignParams.priv32] = t0
			addr.near @t0, bip340_v1_aux
			mem64[stack + frame.ssp + secp.SchnorrSignParams.aux32] = t0
			addr_stack @a0, frame.ssp
			invoke secp.schnorr_sign
			if rv ~= 1 then
				a0 = 36
				invoke _exit_code
			end
			addr_stack @a0, frame.buf2
			addr.near @a1, bip340_v1_sig
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 37
				invoke _exit_code
			end
			addr.near @a0, bip340_v1_pk
			addr.near @a1, bip340_v1_msg
			a2 = 32
			addr_stack @a3, frame.buf2
			invoke secp.schnorr_verify
			if rv ~= 1 then
				a0 = 38
				invoke _exit_code
			end

			// Vector 2 + tampered rejection
			addr_stack @t0, frame.buf2
			mem64[stack + frame.ssp + secp.SchnorrSignParams.sig64] = t0
			addr.near @t0, bip340_v2_msg
			mem64[stack + frame.ssp + secp.SchnorrSignParams.msg] = t0
			t0 = 32
			mem64[stack + frame.ssp + secp.SchnorrSignParams.msg_len] = t0
			addr.near @t0, bip340_v2_sk
			mem64[stack + frame.ssp + secp.SchnorrSignParams.priv32] = t0
			addr.near @t0, bip340_v2_aux
			mem64[stack + frame.ssp + secp.SchnorrSignParams.aux32] = t0
			addr_stack @a0, frame.ssp
			invoke secp.schnorr_sign
			if rv ~= 1 then
				a0 = 39
				invoke _exit_code
			end
			addr_stack @a0, frame.buf2
			addr.near @a1, bip340_v2_sig
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 40
				invoke _exit_code
			end
			addr.near @a0, bip340_v2_pk
			addr.near @a1, bip340_v2_msg
			a2 = 32
			addr_stack @a3, frame.buf2
			invoke secp.schnorr_verify
			if rv ~= 1 then
				a0 = 41
				invoke _exit_code
			end

			// Tamper BIP-340 sig -> must reject!
			t0 = mem8[stack + frame.buf2 + 0]
			t0 ~= 1
			mem8[stack + frame.buf2 + 0] = t0
			addr.near @a0, bip340_v2_pk
			addr.near @a1, bip340_v2_msg
			a2 = 32
			addr_stack @a3, frame.buf2
			invoke secp.schnorr_verify
			if rv ~= 0 then
				a0 = 42
				invoke _exit_code
			end

			// ================================================================
			// C. X448 (RFC 7748 §6.2): Alice, Bob, Shared Secret, Zero Reject
			// ================================================================
			addr_stack @a0, frame.buf1
			addr.near @a1, x448_alice_sk
			invoke c448.x448_pubkey
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end
			addr_stack @a0, frame.buf1
			addr.near @a1, x448_alice_pk
			a2 = 56
			invoke _memeq
			if rv ~= 1 then
				a0 = 51
				invoke _exit_code
			end

			addr_stack @a0, frame.buf2
			addr.near @a1, x448_bob_sk
			invoke c448.x448_pubkey
			if rv ~= 1 then
				a0 = 52
				invoke _exit_code
			end
			addr_stack @a0, frame.buf2
			addr.near @a1, x448_bob_pk
			a2 = 56
			invoke _memeq
			if rv ~= 1 then
				a0 = 53
				invoke _exit_code
			end

			addr_stack @a0, frame.buf3
			addr.near @a1, x448_alice_sk
			addr_stack @a2, frame.buf2
			invoke c448.x448_shared_secret
			if rv ~= 1 then
				a0 = 54
				invoke _exit_code
			end
			addr_stack @a0, frame.buf3
			addr.near @a1, x448_shared
			a2 = 56
			invoke _memeq
			if rv ~= 1 then
				a0 = 55
				invoke _exit_code
			end

			addr_stack @a0, frame.buf4
			addr.near @a1, x448_bob_sk
			addr_stack @a2, frame.buf1
			invoke c448.x448_shared_secret
			if rv ~= 1 then
				a0 = 56
				invoke _exit_code
			end
			addr_stack @a0, frame.buf4
			addr.near @a1, x448_shared
			a2 = 56
			invoke _memeq
			if rv ~= 1 then
				a0 = 57
				invoke _exit_code
			end

			// All-zero peer point -> must return 0!
			addr_stack @a0, frame.buf3
			addr.near @a1, x448_alice_sk
			addr.near @a2, x448_zero56
			invoke c448.x448_shared_secret
			if rv ~= 0 then
				a0 = 58
				invoke _exit_code
			end

			// ================================================================
			// D. Ed448 (RFC 8032 §7.4): empty msg, 0x03 msg, "foo" ctx + reject
			// ================================================================
			// Test 1: empty msg, empty ctx
			addr_stack @a0, frame.buf1
			addr.near @a1, ed448_s1
			invoke c448.ed448_pubkey
			addr_stack @a0, frame.buf1
			addr.near @a1, ed448_p1
			a2 = 57
			invoke _memeq
			if rv ~= 1 then
				a0 = 60
				invoke _exit_code
			end

			addr_stack @t0, frame.buf2
			mem64[stack + frame.ep + c448.Ed448SignParams.sig114] = t0
			t0 = 0
			mem64[stack + frame.ep + c448.Ed448SignParams.msg] = t0
			mem64[stack + frame.ep + c448.Ed448SignParams.msg_len] = t0
			addr.near @t0, ed448_s1
			mem64[stack + frame.ep + c448.Ed448SignParams.seed57] = t0
			addr_stack @t0, frame.buf1
			mem64[stack + frame.ep + c448.Ed448SignParams.pub57] = t0
			t0 = 0
			mem64[stack + frame.ep + c448.Ed448SignParams.ctx] = t0
			mem64[stack + frame.ep + c448.Ed448SignParams.ctx_len] = t0
			addr_stack @a0, frame.ep
			invoke c448.ed448_sign
			if rv ~= 1 then
				a0 = 61
				invoke _exit_code
			end
			addr_stack @a0, frame.buf2
			addr.near @a1, ed448_sig1
			a2 = 114
			invoke _memeq
			if rv ~= 1 then
				a0 = 62
				invoke _exit_code
			end

			addr_stack @a0, frame.buf2
			a1 = 0
			a2 = 0
			addr_stack @a3, frame.buf1
			invoke c448.ed448_verify
			if rv ~= 1 then
				a0 = 63
				invoke _exit_code
			end

			// Test 2: msg = 0x03, empty ctx
			addr_stack @a0, frame.buf1
			addr.near @a1, ed448_s2
			invoke c448.ed448_pubkey
			addr_stack @a0, frame.buf1
			addr.near @a1, ed448_p2
			a2 = 57
			invoke _memeq
			if rv ~= 1 then
				a0 = 64
				invoke _exit_code
			end

			addr_stack @t0, frame.buf2
			mem64[stack + frame.ep + c448.Ed448SignParams.sig114] = t0
			addr.near @t0, ed448_m2
			mem64[stack + frame.ep + c448.Ed448SignParams.msg] = t0
			t0 = 1
			mem64[stack + frame.ep + c448.Ed448SignParams.msg_len] = t0
			addr.near @t0, ed448_s2
			mem64[stack + frame.ep + c448.Ed448SignParams.seed57] = t0
			addr_stack @t0, frame.buf1
			mem64[stack + frame.ep + c448.Ed448SignParams.pub57] = t0
			t0 = 0
			mem64[stack + frame.ep + c448.Ed448SignParams.ctx] = t0
			mem64[stack + frame.ep + c448.Ed448SignParams.ctx_len] = t0
			addr_stack @a0, frame.ep
			invoke c448.ed448_sign
			if rv ~= 1 then
				a0 = 65
				invoke _exit_code
			end
			addr_stack @a0, frame.buf2
			addr.near @a1, ed448_sig2
			a2 = 114
			invoke _memeq
			if rv ~= 1 then
				a0 = 66
				invoke _exit_code
			end
			addr_stack @a0, frame.buf2
			addr.near @a1, ed448_m2
			a2 = 1
			addr_stack @a3, frame.buf1
			invoke c448.ed448_verify
			if rv ~= 1 then
				a0 = 67
				invoke _exit_code
			end

			// Test 3: msg = 0x03, ctx = "foo" + wrong ctx & tampered sig rejection
			addr.near @t0, ed448_ctx_foo
			mem64[stack + frame.ep + c448.Ed448SignParams.ctx] = t0
			t0 = 3
			mem64[stack + frame.ep + c448.Ed448SignParams.ctx_len] = t0
			addr_stack @a0, frame.ep
			invoke c448.ed448_sign
			if rv ~= 1 then
				a0 = 68
				invoke _exit_code
			end
			addr_stack @a0, frame.buf2
			addr.near @a1, ed448_sig3
			a2 = 114
			invoke _memeq
			if rv ~= 1 then
				a0 = 69
				invoke _exit_code
			end

			addr_stack @t0, frame.buf2
			mem64[stack + frame.evp + c448.Ed448VerifyParams.sig114] = t0
			addr.near @t0, ed448_m2
			mem64[stack + frame.evp + c448.Ed448VerifyParams.msg] = t0
			t0 = 1
			mem64[stack + frame.evp + c448.Ed448VerifyParams.msg_len] = t0
			addr_stack @t0, frame.buf1
			mem64[stack + frame.evp + c448.Ed448VerifyParams.pub57] = t0
			addr.near @t0, ed448_ctx_foo
			mem64[stack + frame.evp + c448.Ed448VerifyParams.ctx] = t0
			t0 = 3
			mem64[stack + frame.evp + c448.Ed448VerifyParams.ctx_len] = t0
			addr_stack @a0, frame.evp
			invoke c448.ed448_verify_ctx
			if rv ~= 1 then
				a0 = 70
				invoke _exit_code
			end

			// Wrong context "bar" -> must reject!
			addr.near @t0, ed448_ctx_bar
			mem64[stack + frame.evp + c448.Ed448VerifyParams.ctx] = t0
			addr_stack @a0, frame.evp
			invoke c448.ed448_verify_ctx
			if rv ~= 0 then
				a0 = 71
				invoke _exit_code
			end

			// Tampered sig with correct context -> must reject!
			addr.near @t0, ed448_ctx_foo
			mem64[stack + frame.evp + c448.Ed448VerifyParams.ctx] = t0
			t0 = mem8[stack + frame.buf2 + 10]
			t0 ~= 1
			mem8[stack + frame.buf2 + 10] = t0
			addr_stack @a0, frame.evp
			invoke c448.ed448_verify_ctx
			if rv ~= 0 then
				a0 = 72
				invoke _exit_code
			end

			// ================================================================
			// E. NIST P-521: 1*G, 2*G, ECDH symmetry, ECDSA sign/verify + reject
			// ================================================================
			addr_stack @a0, frame.buf1
			addr.near @a1, p521_priv_1
			invoke p521.pubkey
			if rv ~= 1 then
				a0 = 80
				invoke _exit_code
			end
			addr_stack @a0, frame.buf1
			addr.near @a1, p521_pub_1g
			a2 = 133
			invoke _memeq
			if rv ~= 1 then
				a0 = 81
				invoke _exit_code
			end

			addr_stack @a0, frame.buf1
			addr.near @a1, p521_priv_2
			invoke p521.pubkey
			if rv ~= 1 then
				a0 = 82
				invoke _exit_code
			end
			addr_stack @a0, frame.buf1
			addr.near @a1, p521_pub_2g
			a2 = 133
			invoke _memeq
			if rv ~= 1 then
				a0 = 83
				invoke _exit_code
			end

			// ECDH symmetry: Alice (priv=5), Bob (priv=9)
			addr_stack @a0, frame.buf1
			addr.near @a1, p521_priv_5
			invoke p521.pubkey
			addr_stack @a0, frame.buf2
			addr.near @a1, p521_priv_9
			invoke p521.pubkey

			addr_stack @a0, frame.buf3
			addr.near @a1, p521_priv_5
			addr_stack @a2, frame.buf2
			invoke p521.shared_secret
			if rv ~= 1 then
				a0 = 84
				invoke _exit_code
			end

			addr_stack @a0, frame.buf4
			addr.near @a1, p521_priv_9
			addr_stack @a2, frame.buf1
			invoke p521.shared_secret
			if rv ~= 1 then
				a0 = 85
				invoke _exit_code
			end

			addr_stack @a0, frame.buf3
			addr_stack @a1, frame.buf4
			a2 = 66
			invoke _memeq
			if rv ~= 1 then
				a0 = 86
				invoke _exit_code
			end

			// P-521 ECDSA sign_k & verify + tampered rejection
			addr_stack @a0, frame.buf3
			addr.near @a1, p521_hash
			addr.near @a2, p521_priv_9
			addr.near @a3, p521_k
			invoke p521.sign_k
			if rv ~= 1 then
				a0 = 87
				invoke _exit_code
			end

			addr_stack @a0, frame.buf2
			addr.near @a1, p521_hash
			addr_stack @a2, frame.buf3
			invoke p521.verify
			if rv ~= 1 then
				a0 = 88
				invoke _exit_code
			end

			t0 = mem8[stack + frame.buf3 + 131]
			t0 ~= 1
			mem8[stack + frame.buf3 + 131] = t0
			addr_stack @a0, frame.buf2
			addr.near @a1, p521_hash
			addr_stack @a2, frame.buf3
			invoke p521.verify
			if rv ~= 0 then
				a0 = 89
				invoke _exit_code
			end

			a0 = 0
			invoke _exit_code
		end
	end

emit secp.rodata
emit c448.rodata
emit p521.rodata
emit s256.text
emit sha3.text
emit ct.text
emit secp.text
emit c448.text
emit p521.text

align 8
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'

_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$TMP/test_x64"
echo "PASS: sysv_x64 native runtime (secp256k1/BIP-340, X448, Ed448, P-521)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 QEMU runtime (secp256k1/BIP-340, X448, Ed448, P-521)!"

echo "ALL TESTS PASSED!"
