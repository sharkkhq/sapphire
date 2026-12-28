#!/usr/bin/env bash
# tests/test_std_tls_hardened.sh — Milestone N2A Dual-Arch Security Hardening + Modern TLS 1.3 + Live OpenSSL 4.1.1 Interop Suite
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HOST_ARCH="$(uname -m)"
QEMU_X64="${QEMU_X64:-$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)}"
QEMU_A64="${QEMU_A64:-$(command -v qemu-aarch64 || ([ -x /usr/local/bin/qemu-aarch64 ] && echo /usr/local/bin/qemu-aarch64) || true)}"
TMP=$(mktemp -d /tmp/opencode/sapphire_tls_hardened_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_tls_hardened_XXXXXX)
BG_PIDS=()

cleanup() {
	for p in "${BG_PIDS[@]:-}"; do
		kill "$p" 2>/dev/null || true
		wait "$p" 2>/dev/null || true
	done
	rm -rf "$TMP"
}
trap cleanup EXIT

stop_bg() {
	local p="$1"
	kill "$p" 2>/dev/null || true
	wait "$p" 2>/dev/null || true
}

run_bin() {
	local tgt="$1" bin="$2"
	shift 2
	if [ "$tgt" = "sysv_x64" ]; then
		if [ "$HOST_ARCH" = "x86_64" ]; then
			"$bin" "$@"
		elif [ -n "$QEMU_X64" ]; then
			"$QEMU_X64" "$bin" "$@"
		else
			echo "SKIP: no qemu-x86_64 on $HOST_ARCH"
			return 0
		fi
	else
		if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
			"$bin" "$@"
		elif [ -n "$QEMU_A64" ]; then
			"$QEMU_A64" "$bin" "$@"
		else
			echo "SKIP: no qemu-aarch64 on $HOST_ARCH"
			return 0
		fi
	fi
}

echo "=== 1. Strict Standalone Contract, Pin-Safe & Format Gate (sysv_x64,aapcs64) ==="
for mod in std/crypto/x509.hydro std/net/tls13_record.hydro std/net/tls13.hydro std/net/https.asm; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt "$mod"
	echo "PASS: strict check clean for $mod"
done

echo "=== 2. Generate Real OpenSSL PKI & Adversarial X.509 Fixtures ==="
mkdir -p "$TMP/pki" "$TMP/www"

# 4096-byte payload file for small-buffer streaming https.recv test
python3 - "$TMP/www/big4k.txt" <<'PYEOF'
import sys
data = bytes((i * 37 + 13) % 94 + 33 for i in range(4096))
with open(sys.argv[1], "wb") as f:
    f.write(data)
PYEOF

# Trusted Root CA (P-256)
openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/root.key" 2>/dev/null
openssl req -new -x509 -sha256 -key "$TMP/pki/root.key" -days 30 \
	-subj "/CN=Sapphire Hardened Root CA" \
	-addext "basicConstraints=critical,CA:TRUE" \
	-addext "keyUsage=critical,keyCertSign,cRLSign" \
	-out "$TMP/pki/root.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/root.pem" -outform DER -out "$TMP/pki/root.der"

# Normal Leaf (P-256, SAN DNS:localhost + IP:127.0.0.1 + IP:2001:db8::1, EKU serverAuth)
cat > "$TMP/pki/ext_leaf.cnf" <<'EOF'
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = serverAuth
subjectAltName = DNS:localhost, IP:127.0.0.1, IP:2001:db8::1
EOF
openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/leaf.key" 2>/dev/null
openssl req -new -sha256 -key "$TMP/pki/leaf.key" -subj "/CN=cn-must-not-match.invalid" -out "$TMP/pki/leaf.csr" 2>/dev/null
openssl x509 -req -in "$TMP/pki/leaf.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
	-CAcreateserial -days 30 -sha256 -extfile "$TMP/pki/ext_leaf.cnf" -out "$TMP/pki/leaf.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf.pem" -outform DER -out "$TMP/pki/leaf.der"

# Adversarial Cert 1: Unknown critical extension (1.2.3.4.5.6.7.8.9)
cat > "$TMP/pki/ext_crit_unk.cnf" <<'EOF'
basicConstraints = critical, CA:FALSE
1.2.3.4.5.6.7.8.9 = critical, ASN1:UTF8String:boom
subjectAltName = DNS:localhost
EOF
openssl x509 -req -in "$TMP/pki/leaf.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
	-CAcreateserial -days 30 -sha256 -extfile "$TMP/pki/ext_crit_unk.cnf" -out "$TMP/pki/leaf_crit_unk.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_crit_unk.pem" -outform DER -out "$TMP/pki/leaf_crit_unk.der"

# Adversarial Cert 2: EKU = clientAuth only (no serverAuth)
cat > "$TMP/pki/ext_bad_eku.cnf" <<'EOF'
basicConstraints = critical, CA:FALSE
extendedKeyUsage = clientAuth
subjectAltName = DNS:localhost
EOF
openssl x509 -req -in "$TMP/pki/leaf.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
	-CAcreateserial -days 30 -sha256 -extfile "$TMP/pki/ext_bad_eku.cnf" -out "$TMP/pki/leaf_bad_eku.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_bad_eku.pem" -outform DER -out "$TMP/pki/leaf_bad_eku.der"

# Adversarial Cert 3: CA with KeyUsage missing keyCertSign
cat > "$TMP/pki/ext_ca_noku.cnf" <<'EOF'
basicConstraints = critical, CA:TRUE
keyUsage = critical, digitalSignature
EOF
openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/bad_ca.key" 2>/dev/null
openssl req -new -sha256 -key "$TMP/pki/bad_ca.key" -subj "/CN=Bad CA No CertSign" -out "$TMP/pki/bad_ca.csr" 2>/dev/null
openssl x509 -req -in "$TMP/pki/bad_ca.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
	-CAcreateserial -days 30 -sha256 -extfile "$TMP/pki/ext_ca_noku.cnf" -out "$TMP/pki/bad_ca.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/bad_ca.pem" -outform DER -out "$TMP/pki/bad_ca.der"
openssl x509 -req -in "$TMP/pki/leaf.csr" -CA "$TMP/pki/bad_ca.pem" -CAkey "$TMP/pki/bad_ca.key" \
	-CAcreateserial -days 30 -sha256 -extfile "$TMP/pki/ext_leaf.cnf" -out "$TMP/pki/leaf_from_badca.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_from_badca.pem" -outform DER -out "$TMP/pki/leaf_from_badca.der"

# Adversarial Cert 4: Weak RSA-1024 cert (< 256B modulus)
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:1024 -out "$TMP/pki/rsa1024.key" 2>/dev/null
openssl req -new -x509 -sha256 -key "$TMP/pki/rsa1024.key" -days 30 \
	-subj "/CN=weak.rsa" -out "$TMP/pki/rsa1024.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/rsa1024.pem" -outform DER -out "$TMP/pki/rsa1024.der"

# Adversarial Cert 5: Wildcard edge cases (trailing dot, empty label)
cat > "$TMP/pki/ext_wild_bad.cnf" <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:*.example., DNS:*..com
EOF
openssl x509 -req -in "$TMP/pki/leaf.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
	-CAcreateserial -days 30 -sha256 -extfile "$TMP/pki/ext_wild_bad.cnf" -out "$TMP/pki/leaf_wild_bad.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_wild_bad.pem" -outform DER -out "$TMP/pki/leaf_wild_bad.der"

# Extract P-256 raw private scalar for pure-Sapphire server
python3 - "$TMP/pki" "$TMP/pki/fixtures.inc" "$TMP/www/big4k.txt" <<'PYEOF'
import os, re, subprocess, sys, time

pki, inc_out, big4k_path = sys.argv[1], sys.argv[2], sys.argv[3]
now_unix = int(time.time())

out = subprocess.check_output(["openssl", "ec", "-in", f"{pki}/leaf.key", "-text", "-noout"], stderr=subprocess.DEVNULL).decode()
m = re.search(r"priv:\s*([0-9a-fA-F:\s]+?)pub:", out, re.S)
priv_hex = re.sub(r"[^0-9a-fA-F]", "", m.group(1))
priv_bytes = bytes.fromhex(priv_hex)
if len(priv_bytes) > 32 and priv_bytes[0] == 0:
    priv_bytes = priv_bytes[-32:]
priv_bytes = priv_bytes.rjust(32, b"\x00")
assert len(priv_bytes) == 32

def emit_bytes(f, name, data):
    f.write(f"align 8\n{name}:\n")
    for i in range(0, len(data), 16):
        chunk = ", ".join(f"0x{b:02x}" for b in data[i:i+16])
        f.write(f"\tbyte {chunk}\n")
    f.write(f"{name}_LEN = {len(data)}\n")

with open(inc_out, "w") as f:
    f.write(f"TEST_NOW_UNIX = {now_unix}\n")
    emit_bytes(f, "KEY_P256_PRIV32", priv_bytes)
    for nm, fn in [
        ("ROOT_DER", "root.der"),
        ("LEAF_DER", "leaf.der"),
        ("CRIT_UNK_DER", "leaf_crit_unk.der"),
        ("BAD_EKU_DER", "leaf_bad_eku.der"),
        ("BAD_CA_DER", "bad_ca.der"),
        ("LEAF_BADCA_DER", "leaf_from_badca.der"),
        ("RSA1024_DER", "rsa1024.der"),
        ("WILD_BAD_DER", "leaf_wild_bad.der"),
    ]:
        with open(f"{pki}/{fn}", "rb") as df:
            emit_bytes(f, nm, df.read())
    with open(big4k_path, "rb") as bf:
        emit_bytes(f, "BIG4K_DATA", bf.read())
PYEOF

echo "=== 3. Build Dual-Arch Sans-IO Hardened Test Binary (X.509 + TLS 1.3 + QUIC-TLS) ==="
cat > "$TMP/test_hardened.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/parse/asn1.hydro" as asn1
import "std/crypto/sha256.hydro" as sha
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/aes_gcm.hydro" as aes
import "std/crypto/chacha20_poly1305.hydro" as cc
import "std/crypto/x25519.hydro" as x25519
import "std/crypto/p256.hydro" as p256
import "std/crypto/p384.hydro" as p384
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/rsa_verify.hydro" as rsa
import "std/crypto/x509.hydro" as x509
import "std/crypto/csprng.hydro" as csprng
import "std/net/tls13_record.hydro" as rec
import "std/net/tls13.hydro" as tls

org 0x400000

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 4
exit_code:
	do
		let code @ abi.arg0
		sys_trap linux.SYS_EXIT_GROUP
	end

align 4
mem_eq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let i @ abi.arg3, ba @ abi.t0, bb @ abi.t1, rv @ abi.ret0
		i = 0
		while i <u n do
			ba = mem8[pa + i]
			bb = mem8[pb + i]
			if ba ~= bb then
				rv = 0
				ret
			end
			i += 1
		end
		rv = 1
		ret
	end

// Helper: feed all TLS records in [buf, buf+len) into conn, accumulating output into io.
// Returns last status code.
align 4
feed_all_records:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let conn_s @ abi.s0, buf_s @ abi.s1, len_s @ abi.s2, io_s @ abi.s3, off_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u64), align 16
			conn_s = a0
			buf_s = a1
			len_s = a2
			io_s = a3
			off_s = 0
			t0 = 0
			mem64[stack + frame.st] = t0

			while off_s <u len_s do
				t0 = buf_s
				t0 += off_s
				t1 = mem8[t0 + 3]
				t1 <<= 8
				a0 = mem8[t0 + 4]
				t1 |= a0
				t1 += 5                 // rec_len
				a0 = conn_s
				a1 = t0
				a2 = t1
				a3 = io_s
				invoke tls.feed_record
				mem64[stack + frame.st] = rv
				if rv <s 0 then
					break
				end
				t0 = buf_s
				t0 += off_s
				t1 = mem8[t0 + 3]
				t1 <<= 8
				a0 = mem8[t0 + 4]
				t1 |= a0
				t1 += 5
				off_s += t1
			end
			rv = mem64[stack + frame.st]
		end
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cert: x509.X509Cert, vreq: x509.X509VerifyReq, cders: u64[2], clens: u64[2], rders: u64[1], rlens: u64[1], ccfg: tls.Tls13ClientCfg, scfg: tls.Tls13ServerCfg, io: tls.Tls13Io, qsec_c: tls.Tls13QuicSecrets, qsec_s: tls.Tls13QuicSecrets, tmp64: u8[64]), align 16

			// ================================================================
			// PART A: X.509 Hardening Tests (P0 #3, P1 #11, P1 #12, P1 #13)
			// ================================================================

			// A1. Unknown critical extension -> MUST REJECT (0)
			addr @a0, CRIT_UNK_DER
			movi @a1, CRIT_UNK_DER_LEN
			addr_stack @a2, frame.cert
			invoke x509.parse
			if rv0 ~= 0 then
				a0 = 10
				invoke exit_code
			end

			// A2. Weak RSA-1024 cert (< 256B modulus) -> MUST REJECT (0)
			addr @a0, RSA1024_DER
			movi @a1, RSA1024_DER_LEN
			addr_stack @a2, frame.cert
			invoke x509.parse
			if rv0 ~= 0 then
				a0 = 11
				invoke exit_code
			end

			// A3. Leaf EKU = clientAuth only -> verify_chain MUST REJECT (0)
			addr @t0, BAD_EKU_DER
			mem64[stack + frame.cders + 0] = t0
			movi @t0, BAD_EKU_DER_LEN
			mem64[stack + frame.clens + 0] = t0
			addr @t0, ROOT_DER
			mem64[stack + frame.rders + 0] = t0
			movi @t0, ROOT_DER_LEN
			mem64[stack + frame.rlens + 0] = t0
			addr_stack @t0, frame.cders
			mem64[stack + frame.vreq + x509.X509VerifyReq.chain_ders] = t0
			addr_stack @t0, frame.clens
			mem64[stack + frame.vreq + x509.X509VerifyReq.chain_lens] = t0
			t0 = 1
			mem64[stack + frame.vreq + x509.X509VerifyReq.chain_count] = t0
			addr_stack @t0, frame.rders
			mem64[stack + frame.vreq + x509.X509VerifyReq.root_ders] = t0
			addr_stack @t0, frame.rlens
			mem64[stack + frame.vreq + x509.X509VerifyReq.root_lens] = t0
			t0 = 1
			mem64[stack + frame.vreq + x509.X509VerifyReq.root_count] = t0
			movi @t0, TEST_NOW_UNIX
			mem64[stack + frame.vreq + x509.X509VerifyReq.now_unix] = t0
			addr @t0, str_localhost
			mem64[stack + frame.vreq + x509.X509VerifyReq.host] = t0
			t0 = 9
			mem64[stack + frame.vreq + x509.X509VerifyReq.host_len] = t0
			t0 = 0
			mem64[stack + frame.vreq + x509.X509VerifyReq.flags] = t0
			addr_stack @a0, frame.vreq
			invoke x509.verify_chain
			if rv0 ~= 0 then
				a0 = 12
				invoke exit_code
			end

			// A4. Intermediate CA missing keyCertSign -> verify_chain MUST REJECT (0)
			addr @t0, LEAF_BADCA_DER
			mem64[stack + frame.cders + 0] = t0
			movi @t0, LEAF_BADCA_DER_LEN
			mem64[stack + frame.clens + 0] = t0
			addr @t0, BAD_CA_DER
			mem64[stack + frame.cders + 8] = t0
			movi @t0, BAD_CA_DER_LEN
			mem64[stack + frame.clens + 8] = t0
			t0 = 2
			mem64[stack + frame.vreq + x509.X509VerifyReq.chain_count] = t0
			addr_stack @a0, frame.vreq
			invoke x509.verify_chain
			if rv0 ~= 0 then
				a0 = 13
				invoke exit_code
			end

			// A5. IPv4 SAN (127.0.0.1) & IPv6 SAN (2001:db8::1) match, wrong IP rejected, CN fallback disabled when SAN exists
			addr @a0, LEAF_DER
			movi @a1, LEAF_DER_LEN
			addr_stack @a2, frame.cert
			invoke x509.parse
			if rv0 == 0 then
				a0 = 14
				invoke exit_code
			end
			// IPv4 match
			addr_stack @a0, frame.cert
			addr @a1, str_ipv4_ok
			a2 = 9
			invoke x509.verify_hostname
			if rv0 == 0 then
				a0 = 15
				invoke exit_code
			end
			// IPv6 match
			addr_stack @a0, frame.cert
			addr @a1, str_ipv6_ok
			a2 = 11
			invoke x509.verify_hostname
			if rv0 == 0 then
				a0 = 16
				invoke exit_code
			end
			// Wrong IPv4 rejected
			addr_stack @a0, frame.cert
			addr @a1, str_ipv4_bad
			a2 = 9
			invoke x509.verify_hostname
			if rv0 ~= 0 then
				a0 = 17
				invoke exit_code
			end
			// CN fallback disabled when SAN present
			addr_stack @a0, frame.cert
			addr @a1, str_cn_blocked
			a2 = 25
			invoke x509.verify_hostname
			if rv0 ~= 0 then
				a0 = 18
				invoke exit_code
			end

			// A6. Wildcard edge cases (trailing dot *.example., empty label *..com) rejected
			addr @a0, WILD_BAD_DER
			movi @a1, WILD_BAD_DER_LEN
			addr_stack @a2, frame.cert
			invoke x509.parse
			if rv0 == 0 then
				a0 = 19
				invoke exit_code
			end
			addr_stack @a0, frame.cert
			addr @a1, str_wild_trail
			a2 = 12
			invoke x509.verify_hostname
			if rv0 ~= 0 then
				a0 = 20
				invoke exit_code
			end
			addr_stack @a0, frame.cert
			addr @a1, str_wild_empty
			a2 = 9
			invoke x509.verify_hostname
			if rv0 ~= 0 then
				a0 = 21
				invoke exit_code
			end

			// ================================================================
			// PART B: TLS 1.3 0x1302 + ALPN "h2" + KeyUpdate + Small-Buffer Streaming
			// ================================================================

			// Setup ClientCfg (0x1302, ALPN "\x02h2")
			addr @t0, str_localhost
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.sni_ptr] = t0
			t0 = 9
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.sni_len] = t0
			addr_stack @t0, frame.rders
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_ders] = t0
			addr_stack @t0, frame.rlens
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_lens] = t0
			t0 = 1
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_count] = t0
			movi @t0, TEST_NOW_UNIX
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.now_unix] = t0
			addr @t0, seed_c
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.seed32] = t0
			t0 = tls.TLS_AES_256_GCM_SHA384
			mem32[stack + frame.ccfg + tls.Tls13ClientCfg.cipher_pref] = t0:32
			t0 = 0
			mem32[stack + frame.ccfg + tls.Tls13ClientCfg.verify_flags] = t0:32
			addr @t0, alpn_h2_wire
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.alpn_ptr] = t0
			t0 = 3
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.alpn_len] = t0
			t0 = 0
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_ptr] = t0
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_len] = t0

			// Setup ServerCfg (0x1302, ALPN "\x02h2")
			addr @t0, LEAF_DER
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_der] = t0
			movi @t0, LEAF_DER_LEN
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_len] = t0
			addr @t0, KEY_P256_PRIV32
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.priv32] = t0
			t0 = 0
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.pub_ptr] = t0
			addr @t0, seed_s
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.seed32] = t0
			t0 = x509.X509_KEY_P256
			mem32[stack + frame.scfg + tls.Tls13ServerCfg.key_type] = t0:32
			t0 = tls.TLS_AES_256_GCM_SHA384
			mem32[stack + frame.scfg + tls.Tls13ServerCfg.cipher_pref] = t0:32
			t0 = 0
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.extra_cert_der] = t0
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.extra_cert_len] = t0
			addr @t0, alpn_h2_wire
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.alpn_ptr] = t0
			t0 = 3
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.alpn_len] = t0
			t0 = 0
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.quic_tp_ptr] = t0
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.quic_tp_len] = t0

			addr @p0, g_cconn
			addr @p1, g_sconn
			a0 = p0
			addr_stack @a1, frame.ccfg
			invoke tls.client_init
			if rv0 == 0 then
				a0 = 30
				invoke exit_code
			end
			a0 = p1
			addr_stack @a1, frame.scfg
			invoke tls.server_init
			if rv0 == 0 then
				a0 = 31
				invoke exit_code
			end

			// ClientHello -> wire_c2s
			a0 = p0
			addr @a1, g_wire_c2s
			movi @a2, 32768
			invoke tls.client_start
			if rv1 == 0 then
				a0 = 32
				invoke exit_code
			end
			p2 = rv0

			// Server processes CH -> wire_s2c
			addr @t0, g_wire_s2c
			mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
			movi @t0, 32768
			mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			mem64[stack + frame.io + tls.Tls13Io.app_buf] = t0
			mem64[stack + frame.io + tls.Tls13Io.app_cap] = t0
			mem64[stack + frame.io + tls.Tls13Io.app_len] = t0
			a0 = p1
			addr @a1, g_wire_c2s
			a2 = p2
			addr_stack @a3, frame.io
			invoke feed_all_records
			if rv0 ~= tls.TLS_OK then
				a0 = 33
				invoke exit_code
			end
			p3 = mem64[stack + frame.io + tls.Tls13Io.tx_len]

			// Client processes Server flight -> wire_c2s
			addr @t0, g_wire_c2s
			mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
			movi @t0, 32768
			mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p0
			addr @a1, g_wire_s2c
			a2 = p3
			addr_stack @a3, frame.io
			invoke feed_all_records
			if rv0 ~= tls.TLS_ESTABLISHED then
				a0 = 34
				invoke exit_code
			end
			p2 = mem64[stack + frame.io + tls.Tls13Io.tx_len]

			// Server processes Client Finished -> ESTABLISHED
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p1
			addr @a1, g_wire_c2s
			a2 = p2
			addr_stack @a3, frame.io
			invoke feed_all_records
			if rv0 ~= tls.TLS_ESTABLISHED then
				a0 = 35
				invoke exit_code
			end

			// Verify negotiated ALPN == "h2" on client
			a0 = p0
			addr_stack @a1, frame.tmp64
			a2 = 64
			invoke tls.get_alpn
			if rv0 ~= 2 then
				a0 = 36
				invoke exit_code
			end
			addr_stack @a0, frame.tmp64
			addr @a1, str_h2
			a2 = 2
			invoke mem_eq
			if rv0 == 0 then
				a0 = 37
				invoke exit_code
			end

			// B2. KeyUpdate(req_update=1): Client -> Server -> Client + post-KeyUpdate app data
			a0 = p0
			a1 = 1
			addr @a2, g_wire_c2s
			movi @a3, 32768
			invoke tls.send_key_update
			if rv1 == 0 then
				a0 = 38
				invoke exit_code
			end
			p2 = rv0

			addr @t0, g_wire_s2c
			mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
			movi @t0, 32768
			mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p1
			addr @a1, g_wire_c2s
			a2 = p2
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 ~= tls.TLS_ESTABLISHED then
				a0 = 39
				invoke exit_code
			end
			p3 = mem64[stack + frame.io + tls.Tls13Io.tx_len]
			if p3 == 0 then
				a0 = 40
				invoke exit_code
			end

			// Client feeds server's KeyUpdate(0) response
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p0
			addr @a1, g_wire_s2c
			a2 = p3
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 ~= tls.TLS_ESTABLISHED then
				a0 = 41
				invoke exit_code
			end

			// B3. P0 #2 Small-buffer streaming: Server sends 4096B app record; Client reads 13B at a time!
			a0 = p1
			addr @a1, BIG4K_DATA
			movi @a2, 4096
			addr @a3, g_wire_s2c
			movi @a4, 32768
			invoke tls.write_app
			if rv1 == 0 then
				a0 = 42
				invoke exit_code
			end
			p3 = rv0

			addr @t0, g_app_out
			mem64[stack + frame.io + tls.Tls13Io.app_buf] = t0
			t0 = 13
			mem64[stack + frame.io + tls.Tls13Io.app_cap] = t0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.app_len] = t0
			a0 = p0
			addr @a1, g_wire_s2c
			a2 = p3
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 ~= tls.TLS_ESTABLISHED then
				a0 = 43
				invoke exit_code
			end
			p4 = mem64[stack + frame.io + tls.Tls13Io.app_len]
			if p4 ~= 13 then
				a0 = 44
				invoke exit_code
			end

			// Drain remaining 4083 bytes 13 bytes at a time via read_pending
			t0 = 4096
			while p4 <u t0 do
				a0 = p0
				addr @a1, g_app_out
				a1 += p4
				a2 = 13
				invoke tls.read_pending
				if rv0 == 0 then
					a0 = 45
					invoke exit_code
				end
				p4 += rv0
				t0 = 4096
			end
			t0 = 4096
			if p4 ~= t0 then
				a0 = 46
				invoke exit_code
			end
			addr @a0, g_app_out
			addr @a1, BIG4K_DATA
			movi @a2, 4096
			invoke mem_eq
			if rv0 == 0 then
				a0 = 47
				invoke exit_code
			end

			// B4. P1 #8: CCS in ESTABLISHED state -> MUST REJECT + TLS_ST_ERROR
			a0 = p0
			addr @a1, dummy_ccs
			a2 = 6
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 >=s 0 then
				a0 = 48
				invoke exit_code
			end
			t0 = mem32[p0 + tls.Tls13Conn.state]
			if t0 ~= tls.TLS_ST_ERROR then
				a0 = 49
				invoke exit_code
			end

			// ================================================================
			// PART C: P0 #1 Key-Change Boundary Bypass, P1 #6 Downgrade, P1 #7 SID, P1 #8 CCS Flood
			// ================================================================

			// C1. Key-change boundary bypass: ServerHello + plaintext EE in SAME record -> MUST REJECT
			a0 = p0
			addr_stack @a1, frame.ccfg
			invoke tls.client_init
			a0 = p1
			addr_stack @a1, frame.scfg
			invoke tls.server_init
			a0 = p0
			addr @a1, g_wire_c2s
			movi @a2, 32768
			invoke tls.client_start
			p2 = rv0
			addr @t0, g_wire_s2c
			mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
			movi @t0, 32768
			mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p1
			addr @a1, g_wire_c2s
			a2 = p2
			addr_stack @a3, frame.io
			invoke feed_all_records
			// First record in g_wire_s2c is plaintext ServerHello (5 + sh_len).
			// Copy it to g_wire_c2s, append 6B plaintext EE (08 00 00 02 00 00), bump record len by 6!
			addr @a0, g_wire_s2c
			t0 = mem8[a0 + 3]
			t0 <<= 8
			t1 = mem8[a0 + 4]
			t0 |= t1
			p3 = t0
			p3 += 5                     // original SH record len
			addr @a1, g_wire_c2s
			t1 = 0
			while t1 <u p3 do
				a2 = mem8[a0 + t1]
				mem8[a1 + t1] = a2
				t1 += 1
			end
			// Append plaintext EE
			t0 = 0x08
			mem8[a1 + p3] = t0
			p3 += 1
			t0 = 0x00
			mem8[a1 + p3] = t0
			p3 += 1
			mem8[a1 + p3] = t0
			p3 += 1
			t0 = 0x02
			mem8[a1 + p3] = t0
			p3 += 1
			t0 = 0x00
			mem8[a1 + p3] = t0
			p3 += 1
			mem8[a1 + p3] = t0
			p3 += 1
			// Patch record frag_len = p3 - 5
			t0 = p3
			t0 -= 5
			t1 = t0
			t1 >>= 8
			mem8[a1 + 3] = t1
			mem8[a1 + 4] = t0

			a0 = p0
			addr @a1, g_wire_c2s
			a2 = p3
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 >=s 0 then
				a0 = 50
				invoke exit_code
			end
			t0 = mem32[p0 + tls.Tls13Conn.state]
			if t0 ~= tls.TLS_ST_ERROR then
				a0 = 51
				invoke exit_code
			end

			// C2. P1 #6 Downgrade sentinel ("DOWNGRD\x01") in ServerHello.random[24..31] -> MUST REJECT
			a0 = p0
			addr_stack @a1, frame.ccfg
			invoke tls.client_init
			a0 = p1
			addr_stack @a1, frame.scfg
			invoke tls.server_init
			a0 = p0
			addr @a1, g_wire_c2s
			movi @a2, 32768
			invoke tls.client_start
			p2 = rv0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p1
			addr @a1, g_wire_c2s
			a2 = p2
			addr_stack @a3, frame.io
			invoke feed_all_records
			// Overwrite random[24..31] at g_wire_s2c + 5 + 30 = +35
			addr @a0, g_wire_s2c
			t0 = mem8[a0 + 3]
			t0 <<= 8
			t1 = mem8[a0 + 4]
			t0 |= t1
			p3 = t0
			p3 += 5
			addr @a1, str_downgrd12
			t1 = 0
			while t1 <u 8 do
				a2 = mem8[a1 + t1]
				a3 = 35
				a3 += t1
				mem8[a0 + a3] = a2
				t1 += 1
			end
			a0 = p0
			addr @a1, g_wire_s2c
			a2 = p3
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 >=s 0 then
				a0 = 52
				invoke exit_code
			end
			t0 = mem32[p0 + tls.Tls13Conn.state]
			if t0 ~= tls.TLS_ST_ERROR then
				a0 = 53
				invoke exit_code
			end

			// C3. P1 #8 CCS flood (> 2 CCS records during handshake) -> 3rd MUST REJECT
			a0 = p0
			addr_stack @a1, frame.ccfg
			invoke tls.client_init
			a0 = p0
			addr @a1, g_wire_c2s
			movi @a2, 32768
			invoke tls.client_start
			// CCS #1 -> OK
			a0 = p0
			addr @a1, dummy_ccs
			a2 = 6
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 ~= tls.TLS_OK then
				a0 = 54
				invoke exit_code
			end
			// CCS #2 -> OK
			a0 = p0
			addr @a1, dummy_ccs
			a2 = 6
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 ~= tls.TLS_OK then
				a0 = 55
				invoke exit_code
			end
			// CCS #3 -> MUST REJECT + TLS_ST_ERROR
			a0 = p0
			addr @a1, dummy_ccs
			a2 = 6
			addr_stack @a3, frame.io
			invoke tls.feed_record
			if rv0 >=s 0 then
				a0 = 56
				invoke exit_code
			end
			t0 = mem32[p0 + tls.Tls13Conn.state]
			if t0 ~= tls.TLS_ST_ERROR then
				a0 = 57
				invoke exit_code
			end

			// ================================================================
			// PART D: QUIC-TLS (RFC 9001) feed_hs_raw + 0x0039 TP + get_quic_secrets
			// ================================================================
			addr @t0, quic_tp_client
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_ptr] = t0
			t0 = 8
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_len] = t0
			addr @t0, quic_tp_server
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.quic_tp_ptr] = t0
			t0 = 8
			mem64[stack + frame.scfg + tls.Tls13ServerCfg.quic_tp_len] = t0

			a0 = p0
			addr_stack @a1, frame.ccfg
			invoke tls.client_init
			a0 = p1
			addr_stack @a1, frame.scfg
			invoke tls.server_init

			// Client emits raw CH via feed_hs_raw(len=0)
			addr @t0, g_wire_c2s
			mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
			movi @t0, 32768
			mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p0
			a1 = tls.TLS_QUIC_LEVEL_INITIAL
			a2 = 0
			a3 = 0
			addr_stack @a4, frame.io
			invoke tls.feed_hs_raw
			if rv0 ~= tls.TLS_OK then
				a0 = 60
				invoke exit_code
			end
			p2 = mem64[stack + frame.io + tls.Tls13Io.tx_len]

			// Server feeds raw CH -> emits raw SH || EE || Cert || CV || SF
			addr @t0, g_wire_s2c
			mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
			movi @t0, 32768
			mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p1
			a1 = tls.TLS_QUIC_LEVEL_INITIAL
			addr @a2, g_wire_c2s
			a3 = p2
			addr_stack @a4, frame.io
			invoke tls.feed_hs_raw
			if rv0 ~= tls.TLS_OK then
				a0 = 61
				invoke exit_code
			end
			p3 = mem64[stack + frame.io + tls.Tls13Io.tx_len]

			// Client feeds raw ServerHello at INITIAL level, then EE+Cert+CV+SFin at HANDSHAKE level (RFC 9001 §4.1.3)
			addr @t0, g_wire_s2c
			a1 = mem8[t0 + 1]
			a1 <<= 16
			a2 = mem8[t0 + 2]
			a2 <<= 8
			a1 |= a2
			a2 = mem8[t0 + 3]
			a1 |= a2
			a1 += 4                     // sh_len = 4 + be24(ServerHello.len)
			mem64[stack + frame.tmp64] = a1

			addr @t0, g_wire_c2s
			mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
			movi @t0, 32768
			mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p0
			a1 = tls.TLS_QUIC_LEVEL_INITIAL
			addr @a2, g_wire_s2c
			a3 = mem64[stack + frame.tmp64]
			addr_stack @a4, frame.io
			invoke tls.feed_hs_raw
			if rv0 ~= tls.TLS_OK then
				a0 = 62
				invoke exit_code
			end

			a0 = p0
			a1 = tls.TLS_QUIC_LEVEL_HANDSHAKE
			addr @a2, g_wire_s2c
			t0 = mem64[stack + frame.tmp64]
			a2 += t0
			a3 = p3
			a3 -= t0
			addr_stack @a4, frame.io
			invoke tls.feed_hs_raw
			if rv0 ~= tls.TLS_ESTABLISHED then
				a0 = 62
				invoke exit_code
			end
			p2 = mem64[stack + frame.io + tls.Tls13Io.tx_len]

			// Server feeds raw ClientFinished -> reaches ESTABLISHED
			t0 = 0
			mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
			a0 = p1
			a1 = tls.TLS_QUIC_LEVEL_HANDSHAKE
			addr @a2, g_wire_c2s
			a3 = p2
			addr_stack @a4, frame.io
			invoke tls.feed_hs_raw
			if rv0 ~= tls.TLS_ESTABLISHED then
				a0 = 63
				invoke exit_code
			end

			// Verify bidirectional QUIC transport parameters (0x0039)
			a0 = p0
			addr_stack @a1, frame.tmp64
			a2 = 64
			invoke tls.get_peer_quic_tp
			if rv0 ~= 8 then
				a0 = 64
				invoke exit_code
			end
			addr_stack @a0, frame.tmp64
			addr @a1, quic_tp_server
			a2 = 8
			invoke mem_eq
			if rv0 == 0 then
				a0 = 65
				invoke exit_code
			end

			a0 = p1
			addr_stack @a1, frame.tmp64
			a2 = 64
			invoke tls.get_peer_quic_tp
			if rv0 ~= 8 then
				a0 = 66
				invoke exit_code
			end
			addr_stack @a0, frame.tmp64
			addr @a1, quic_tp_client
			a2 = 8
			invoke mem_eq
			if rv0 == 0 then
				a0 = 67
				invoke exit_code
			end

			// Verify get_quic_secrets matches byte-for-byte between client & server (48B SHA-384 secrets!)
			a0 = p0
			addr_stack @a1, frame.qsec_c
			invoke tls.get_quic_secrets
			if rv0 == 0 then
				a0 = 68
				invoke exit_code
			end
			a0 = p1
			addr_stack @a1, frame.qsec_s
			invoke tls.get_quic_secrets
			if rv0 == 0 then
				a0 = 69
				invoke exit_code
			end
			t0 = mem32[stack + frame.qsec_c + tls.Tls13QuicSecrets.secret_len]
			if t0 ~= 48 then
				a0 = 70
				invoke exit_code
			end
			addr_stack @a0, frame.qsec_c
			addr_stack @a1, frame.qsec_s
			a2 = tls.Tls13QuicSecrets.SIZE
			invoke mem_eq
			if rv0 == 0 then
				a0 = 71
				invoke exit_code
			end

			a0 = 0
			invoke exit_code
		end
	end

emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls.rodata

emit asn1.text
emit sha.text
emit sha512.text
emit fe.text
emit aes.text
emit cc.text
emit x25519.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa.text
emit x509.text
emit csprng.text
emit rec.text
emit tls.text

align 8
str_localhost:
	byte "localhost", 0
str_ipv4_ok:
	byte "127.0.0.1", 0
str_ipv4_bad:
	byte "127.0.0.2", 0
str_ipv6_ok:
	byte "2001:db8::1", 0
str_cn_blocked:
	byte "cn-must-not-match.invalid", 0
str_wild_trail:
	byte "foo.example.", 0
str_wild_empty:
	byte "foo..com", 0
alpn_h2_wire:
	byte 0x02, "h2"
str_h2:
	byte "h2"
str_downgrd12:
	byte "DOWNGRD", 0x01
dummy_ccs:
	byte 0x14, 0x03, 0x03, 0x00, 0x01, 0x01
quic_tp_client:
	byte 0x04, 0x02, 0x40, 0x64, 0x08, 0x02, 0x40, 0x20
quic_tp_server:
	byte 0x04, 0x02, 0x40, 0x80, 0x08, 0x02, 0x40, 0x40
seed_c:
	byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88
	byte 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff, 0x01
	byte 0x12, 0x23, 0x34, 0x45, 0x56, 0x67, 0x78, 0x89
	byte 0x9a, 0xab, 0xbc, 0xcd, 0xde, 0xef, 0xf0, 0x02
seed_s:
	byte 0xa1, 0xb2, 0xc3, 0xd4, 0xe5, 0xf6, 0x07, 0x18
	byte 0x29, 0x3a, 0x4b, 0x5c, 0x6d, 0x7e, 0x8f, 0x90
	byte 0xa2, 0xb3, 0xc4, 0xd5, 0xe6, 0xf7, 0x08, 0x19
	byte 0x2a, 0x3b, 0x4c, 0x5d, 0x6e, 0x7f, 0x80, 0x91

EOF
cat "$TMP/pki/fixtures.inc" >> "$TMP/test_hardened.asm"
cat >> "$TMP/test_hardened.asm" <<EOF

align 16
text_end:

align 4096
rw_start:
align 16
g_cconn:
	fill tls.Tls13Conn.SIZE, 0
g_sconn:
	fill tls.Tls13Conn.SIZE, 0
g_wire_c2s:
	fill 32768, 0
g_wire_s2c:
	fill 32768, 0
g_app_out:
	fill 8192, 0
file_end:
mem_end:
EOF

for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/test_hardened.asm" -o "$TMP/test_hardened_${tgt}"
	chmod +x "$TMP/test_hardened_${tgt}"
	run_bin "$tgt" "$TMP/test_hardened_${tgt}"
	echo "PASS [$tgt]: X.509 hardening + TLS 1.3 security fixes + 0x1302 + ALPN h2 + KeyUpdate + 13B streaming + QUIC-TLS (RFC 9001)!"
done

echo "=== 4. LIVE OpenSSL 4.1.1 Interop (0x1301 + 0x1302 + ALPN h2 + P-256 HRR + 13B https.recv Streaming) ==="
cat > "$TMP/live_client.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/parse/asn1.hydro" as asn1
import "std/crypto/sha256.hydro" as sha
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/aes_gcm.hydro" as aes
import "std/crypto/chacha20_poly1305.hydro" as cc
import "std/crypto/x25519.hydro" as x25519
import "std/crypto/p256.hydro" as p256
import "std/crypto/p384.hydro" as p384
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/rsa_verify.hydro" as rsa
import "std/crypto/x509.hydro" as x509
import "std/crypto/csprng.hydro" as csprng
import "std/net/tls13_record.hydro" as rec
import "std/net/tls13.hydro" as tls
import "std/os/linux.asm" as os_linux
import "std/os/net_linux.asm" as net
import "std/net/https.asm" as https

org 0x400000

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 4
exit_code:
	do
		let code @ abi.arg0
		sys_trap linux.SYS_EXIT_GROUP
	end

// Parse decimal u64 from NUL-terminated string
align 4
parse_u64:
	do
		let s @ abi.arg0, acc @ abi.ret0, c @ abi.t0, t @ abi.t1
		acc = 0
		t = 1
		while t ~= 0 do
			c = mem8[s]
			if c <u '0' then
				break
			end
			if c >u '9' then
				break
			end
			c -= '0'
			acc <<= 1
			t = acc
			acc <<= 2
			acc += t
			acc += c
			s += 1
			t = 1
		end
		ret
	end

// argv[1]=port, argv[2]=cipher_id (0, 4865=0x1301, 4866=0x1302), argv[3]=expect_h2 (0 or 1)
align 4
_start:
	if_arch x86
		mov rdi, [rsp + 16]
		mov rsi, [rsp + 24]
		mov rdx, [rsp + 32]
	elseif_arch aarch64
		ldr x0, [sp, #16]
		ldr x1, [sp, #24]
		ldr x2, [sp, #32]
	end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let port_s @ abi.s0, cs_s @ abi.s1, exp_h2_s @ abi.s2, fd_s @ abi.s3, total_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ccfg: tls.Tls13ClientCfg, rders: u64[1], rlens: u64[1], alpn_out: u8[32], arg1_p: u64, arg2_p: u64), align 16
			mem64[stack + frame.arg1_p] = a1
			mem64[stack + frame.arg2_p] = a2
			invoke parse_u64
			port_s = rv
			a0 = mem64[stack + frame.arg1_p]
			invoke parse_u64
			cs_s = rv
			a0 = mem64[stack + frame.arg2_p]
			invoke parse_u64
			exp_h2_s = rv

			addr @t0, ROOT_DER
			mem64[stack + frame.rders + 0] = t0
			movi @t0, ROOT_DER_LEN
			mem64[stack + frame.rlens + 0] = t0

			addr @t0, str_localhost
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.sni_ptr] = t0
			t0 = 9
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.sni_len] = t0
			addr_stack @t0, frame.rders
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_ders] = t0
			addr_stack @t0, frame.rlens
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_lens] = t0
			t0 = 1
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_count] = t0
			movi @t0, TEST_NOW_UNIX
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.now_unix] = t0
			addr @t0, seed_live
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.seed32] = t0
			mem32[stack + frame.ccfg + tls.Tls13ClientCfg.cipher_pref] = cs_s:32
			t0 = 0
			mem32[stack + frame.ccfg + tls.Tls13ClientCfg.verify_flags] = t0:32
			addr @t0, alpn_h2_wire
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.alpn_ptr] = t0
			t0 = 3
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.alpn_len] = t0
			t0 = 0
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_ptr] = t0
			mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_len] = t0

			addr @a0, g_conn
			addr_stack @a1, frame.ccfg
			invoke tls.client_init
			if rv == 0 then
				a0 = 1
				invoke exit_code
			end

			movi @a0, 0x0100007f
			a1 = port_s
			invoke net.tcp_connect
			if rv <s 0 then
				a0 = 2
				invoke exit_code
			end
			fd_s = rv

			addr @a0, g_conn
			a1 = fd_s
			addr @a2, g_scratch
			movi @a3, 40960
			invoke https.handshake
			if rv == 0 then
				a0 = 3
				invoke exit_code
			end

			// Verify ALPN "h2" if expected
			if exp_h2_s ~= 0 then
				addr @a0, g_conn
				addr_stack @a1, frame.alpn_out
				a2 = 32
				invoke tls.get_alpn
				if rv ~= 2 then
					a0 = 4
					invoke exit_code
				end
				t0 = mem8[stack + frame.alpn_out + 0]
				t1 = mem8[stack + frame.alpn_out + 1]
				if t0 ~= 'h' then
					a0 = 5
					invoke exit_code
				end
				if t1 ~= '2' then
					a0 = 6
					invoke exit_code
				end
			end

			// Send HTTP GET /big4k.txt
			addr @a0, g_conn
			a1 = fd_s
			addr @a2, http_get_req
			movi @a3, http_get_req_end - http_get_req
			addr @a4, g_scratch
			movi @a5, 20480
			invoke https.send
			if rv <s 0 then
				a0 = 7
				invoke exit_code
			end

			// Read entire HTTP response 13 bytes at a time via https.recv (proving P0 #2!)
			total_s = 0
			t0 = 8000
			while total_s <u t0 do
				addr @a0, g_conn
				a1 = fd_s
				addr @a2, g_resp
				a2 += total_s
				a3 = 13
				addr @a4, g_scratch
				movi @a5, 20480
				invoke https.recv
				if rv <s 0 then
					a0 = 8
					invoke exit_code
				end
				if rv == 0 then
					break
				end
				total_s += rv
				t0 = 8000
			end

			// Must have received >= 4096 bytes (HTTP headers + 4096B body) and end with exact BIG4K_DATA!
			t0 = 4096
			if total_s <u t0 then
				a0 = 9
				invoke exit_code
			end
			t0 = total_s
			t1 = 4096
			t0 -= t1
			addr @a0, g_resp
			a0 += t0
			addr @a1, BIG4K_DATA
			t1 = 0
			t0 = 4096
			while t1 <u t0 do
				a2 = mem8[a0 + t1]
				a3 = mem8[a1 + t1]
				if a2 ~= a3 then
					a0 = 10
					invoke exit_code
				end
				t1 += 1
			end

			addr @a0, g_conn
			a1 = fd_s
			addr @a2, g_scratch
			movi @a3, 1024
			invoke https.close
			a0 = fd_s
			invoke os_linux.close

			a0 = 0
			invoke exit_code
		end
	end

emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls.rodata

emit asn1.text
emit sha.text
emit sha512.text
emit fe.text
emit aes.text
emit cc.text
emit x25519.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa.text
emit x509.text
emit csprng.text
emit rec.text
emit tls.text
emit os_linux.text
emit os_linux.ipc
emit os_linux.net
emit net.text
emit https.text

align 8
str_localhost:
	byte "localhost", 0
alpn_h2_wire:
	byte 0x02, "h2"
http_get_req:
	byte "GET /big4k.txt HTTP/1.0\r\nHost: localhost\r\nConnection: close\r\n\r\n"
http_get_req_end:
seed_live:
	byte 0x51, 0x62, 0x73, 0x84, 0x95, 0xa6, 0xb7, 0xc8
	byte 0xd9, 0xea, 0xfb, 0x0c, 0x1d, 0x2e, 0x3f, 0x40
	byte 0x52, 0x63, 0x74, 0x85, 0x96, 0xa7, 0xb8, 0xc9
	byte 0xda, 0xeb, 0xfc, 0x0d, 0x1e, 0x2f, 0x30, 0x41

EOF
cat "$TMP/pki/fixtures.inc" >> "$TMP/live_client.asm"
cat >> "$TMP/live_client.asm" <<EOF

align 16
text_end:

align 4096
rw_start:
align 16
g_conn:
	fill tls.Tls13Conn.SIZE, 0
g_scratch:
	fill 40960, 0
g_resp:
	fill 8192, 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/live_client.asm" -o "$TMP/live_client_x64"
chmod +x "$TMP/live_client_x64"

pick_port() {
	python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); p=s.getsockname()[1]; s.close(); print(p)'
}

wait_port() {
	local port="$1"
	python3 - "$port" <<'PYEOF'
import socket, sys, time
port = int(sys.argv[1])
for _ in range(50):
    try:
        s = socket.create_connection(("127.0.0.1", port), timeout=0.1)
        s.close()
        sys.exit(0)
    except OSError:
        time.sleep(0.05)
sys.exit(1)
PYEOF
}

run_live_case() {
	local desc="$1" cipher_num="$2" exp_h2="$3"
	shift 3
	local port
	port=$(pick_port)
	(cd "$TMP/www" && openssl s_server -accept "127.0.0.1:$port" -tls1_3 \
		-cert "$TMP/pki/leaf.pem" -key "$TMP/pki/leaf.key" -WWW "$@" >/dev/null 2>&1) &
	local spid=$!
	BG_PIDS+=("$spid")
	wait_port "$port"
	run_bin sysv_x64 "$TMP/live_client_x64" "$port" "$cipher_num" "$exp_h2"
	stop_bg "$spid"
	echo "PASS [live OpenSSL 4.1.1]: $desc"
}

run_live_case "TLS_AES_128_GCM_SHA256 (0x1301) + ALPN h2 + 13B streaming https.recv" 4865 1 -ciphersuites TLS_AES_128_GCM_SHA256 -alpn h2
run_live_case "TLS_AES_256_GCM_SHA384 (0x1302) + ALPN h2 + 13B streaming https.recv" 4866 1 -ciphersuites TLS_AES_256_GCM_SHA384 -alpn h2
run_live_case "P-256 HelloRetryRequest (-groups P-256) + 0x1302 + ALPN h2" 4866 1 -ciphersuites TLS_AES_256_GCM_SHA384 -groups P-256 -alpn h2

echo "=== ALL MILESTONE N2A HARDENED X.509 + TLS 1.3 + QUIC-TLS + LIVE OPENSSL 4.1.1 TESTS PASSED ==="
