#!/usr/bin/env bash
# tests/test_cve_defenses.sh — Dual-Arch (sysv_x64 + aapcs64) Adversarial CVE Defense Regression Suite (2024-2026)
# Proves every known attack class is rejected/stopped cold:
#   1. OpenSSL/WolfSSL PKCS#1 v1.5 Bleichenbacher padding forgery      -> rsa_verify rejects
#   2. CVE-2026-5448 wolfSSL X.509 UTCTime/GeneralizedTime overflow   -> asn1.parse_time / x509.parse rejects
#   3. CVE-2026-93304 wolfSSL TLS 1.2 early CCS before CKE             -> tls12.feed_record rejects
#   4. CVE-2026-5446 TLS 1.2 / TLS 1.3 AEAD nonce overflow/reuse       -> seal rejects at seq == ~0
#   5. CVE-2026-33752 SSRF to private/loopback/metadata IPs            -> client.is_private_ipv4 + fetch ERR_SSRF
#   6. CVE-2026-9546 Referer leak on HTTPS->HTTP downgrade redirect    -> Referer stripped (H1 + H2)
#   7. HTTP/2 Rapid Reset / MadeYouReset / CONTINUATION Flood + QUIC 3x anti-amplification
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/test_common.sh"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_cve_defenses.XXXXXX 2>/dev/null || mktemp -d /tmp/test_cve_defenses.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Static Hardening Checks (dual-arch contracts/pin-safe/lint/fmt + client exports) ==="
if ! OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt --failures-only std/net/client.hydro 2>&1); then
	echo "$OUT"
	echo "FAIL: sapphire check rejected std/net/client.hydro"
	exit 1
fi
if echo "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)|[1-9][0-9]* findings'; then
	echo "$OUT"
	echo "FAIL: strict check reported findings on std/net/client.hydro"
	exit 1
fi
if ! grep -qE 'ERR_SSRF(:[[:space:]]*[a-z0-9_]+)?[[:space:]]*=[[:space:]]*-11' std/net/client.hydro; then
	echo "FAIL: std/net/client.hydro missing ERR_SSRF = -11"
	exit 1
fi
if ! grep -q 'is_private_ipv4' std/net/client.hydro; then
	echo "FAIL: std/net/client.hydro missing is_private_ipv4"
	exit 1
fi
echo "PASS: std/net/client.hydro clean on sysv_x64 & aapcs64 (ERR_SSRF=-11, is_private_ipv4, block_private_ips)"

echo "=== 2. Generate Adversarial RSA PKCS#1 v1.5 Forgery Vectors (Bleichenbacher) ==="
python3 - "$TMP" "$TMP/rsa_vectors.inc" <<'PYEOF'
import hashlib, os, re, subprocess, sys

tmp_dir = sys.argv[1]
out_inc = sys.argv[2]
pem = os.path.join(tmp_dir, "rsa2048.pem")
subprocess.run(["openssl", "genrsa", "-out", pem, "2048"],
               check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
txt = subprocess.check_output(["openssl", "rsa", "-in", pem, "-text", "-noout"], text=True)
def parse_hex_field(label):
    m = re.search(rf"{label}:\s*\n((?:\s+[0-9a-fA-F:]+\n)+)", txt)
    assert m, f"failed to parse {label}"
    return int(re.sub(r"[^0-9a-fA-F]", "", m.group(1)), 16)
n = parse_hex_field("modulus")
d = parse_hex_field("privateExponent")
e = int(re.search(r"publicExponent:\s*(\d+)", txt).group(1))
assert n.bit_length() == 2048 and e == 65537
k = 256
n_bytes = n.to_bytes(k, "big")

msg = b"Sapphire CVE-2026 PKCS#1 v1.5 Bleichenbacher regression vector"
msg_p = os.path.join(tmp_dir, "msg.bin")
sig_p = os.path.join(tmp_dir, "sig.bin")
with open(msg_p, "wb") as f:
    f.write(msg)
subprocess.run(["openssl", "dgst", "-sha256", "-sign", pem, "-out", sig_p, msg_p], check=True)
with open(sig_p, "rb") as f:
    sig_valid = f.read()
assert len(sig_valid) == k

DI_SHA256 = bytes.fromhex("3031300d060960864801650304020105000420")
T = DI_SHA256 + hashlib.sha256(msg).digest()
ps_len = k - 3 - len(T)
assert ps_len >= 8
valid_em = b"\x00\x01" + (b"\xff" * ps_len) + b"\x00" + T
assert pow(int.from_bytes(sig_valid, "big"), e, n).to_bytes(k, "big") == valid_em

def sign_em(em: bytes) -> bytes:
    assert len(em) == k
    return pow(int.from_bytes(em, "big"), d, n).to_bytes(k, "big")

# 1) Tamper 0xFF padding byte (0xFF -> 0xFE) then re-sign with real private key
em_bad_ff = bytearray(valid_em)
em_bad_ff[12] = 0xFE
sig_bad_ff = sign_em(bytes(em_bad_ff))

# 2) Bleichenbacher trailing-garbage forgery: minimal 8-byte 0xFF PS + DigestInfo + garbage
em_bad_trailing = b"\x00\x01" + (b"\xff" * 8) + b"\x00" + T
em_bad_trailing += b"\xaa" * (k - len(em_bad_trailing))
sig_bad_trailing = sign_em(em_bad_trailing)

# 3) Short padding (< 8 bytes of 0xFF) + trailing zero fill
em_bad_shortpad = b"\x00\x01" + (b"\xff" * 4) + b"\x00" + T
em_bad_shortpad += b"\x00" * (k - len(em_bad_shortpad))
sig_bad_shortpad = sign_em(em_bad_shortpad)

# 4) Wrong PS/separator delimiter (0x02 instead of 0x00)
em_bad_delim = bytearray(valid_em)
em_bad_delim[2 + ps_len] = 0x02
sig_bad_delim = sign_em(bytes(em_bad_delim))

# 5) Wrong block prefix (00 02 instead of 00 01)
em_bad_prefix = bytearray(valid_em)
em_bad_prefix[1] = 0x02
sig_bad_prefix = sign_em(bytes(em_bad_prefix))

def emit_bytes(name, data):
    lines = [f"{name}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("    byte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

with open(out_inc, "w") as f:
    f.write(f"RSASIG_MSG_LEN = {len(msg)}\n")
    f.write(emit_bytes("rsa_mod", n_bytes))
    f.write(emit_bytes("rsa_msg", msg))
    f.write(emit_bytes("rsa_sig_valid", sig_valid))
    f.write(emit_bytes("rsa_sig_bad_ff", sig_bad_ff))
    f.write(emit_bytes("rsa_sig_bad_trailing", sig_bad_trailing))
    f.write(emit_bytes("rsa_sig_bad_shortpad", sig_bad_shortpad))
    f.write(emit_bytes("rsa_sig_bad_delim", sig_bad_delim))
    f.write(emit_bytes("rsa_sig_bad_prefix", sig_bad_prefix))
print("PASS: generated RSA-2048 PKCS#1 valid + 5 forged-padding signatures")
PYEOF

echo "=== 3. Compile Dual-Arch CVE Exploit-Rejection Suite ==="
cat > "$TMP/cve_suite.hydro" <<'HYDRO_EOF'
module_version 1, 0, 0

import "std/mem.hydro" as mem
import "std/os/net.asm" as net
import "std/os/time.asm" as otime
import "std/os/thread.asm" as thr
import "std/crypto/random.asm" as rng
import "std/crypto/pki.hydro" as pki
import "std/parse/asn1.hydro" as asn1
import "std/crypto/rsa_verify.hydro" as rsa
import "std/crypto/x509.hydro" as x509
import "std/net/tls12.hydro" as tls12
import "std/net/tls13_record.hydro" as rec
import "std/net/tls.hydro" as tls
import "std/net/http.hydro" as http
import "std/net/hpack.hydro" as hpack
import "std/net/http2.hydro" as http2
import "std/net/quic.hydro" as quic
import "std/net/client.hydro" as client

export struct CveVectors
	rsa_mod:           *const u8
	rsa_mod_len:       usize
	rsa_exp:           u64
	rsa_msg:           *const u8
	rsa_msg_len:       usize
	rsa_sig_valid:     *const u8
	rsa_sig_bad_ff:    *const u8
	rsa_sig_bad_trail: *const u8
	rsa_sig_bad_short: *const u8
	rsa_sig_bad_delim: *const u8
	rsa_sig_bad_pref:  *const u8
	rsa_sig_len:       usize
end

export struct CveState
	// 16-byte-aligned thread stacks first
	stk_a: [131072]u8
	stk_b: [131072]u8
	sd_a: thr.ThreadStack
	sd_b: thr.ThreadStack

	// minted P-256 certs
	ca_priv: [32]u8
	ca_pub: [65]u8
	_pad0: [7]u8
	leaf_priv: [32]u8
	leaf_pub: [65]u8
	_pad1: [7]u8
	ca_der: [2048]u8
	leaf_der: [2048]u8
	bad_der: [2048]u8
	roots_ders: [1]u64
	roots_lens: [1]u64
	ca_len: usize
	leaf_len: usize

	// TLS 1.2 / TLS 1.3 record state
	tls12_conn: tls12.Tls12Conn
	tls13_tr: rec.Tls13Traffic
	tls_out: [256]u8

	// HTTP/2 sans-IO adversarial state
	h2_srv: http2.H2Conn
	h2_rx: [65536]u8
	h2_tx: [65536]u8

	// QUIC sans-IO anti-amplification state
	q_client: quic.QuicConn
	q_server: quic.QuicConn
	q_dgram: [2048]u8
	q_seed: [32]u8
	q_alpn: [3]u8
	_padq: [5]u8

	// HTTP client fetch state
	scratch: client.FetchScratch
	body_buf: [16384]u8
	hdr_buf: [4096]u8

	// loopback redirect servers
	srv_tls: tls.TlsConn
	srv_h2: http2.H2Conn
	srv_rx: [16384]u8
	srv_tx: [16384]u8
	loc_str: [256]u8

	srv_rc_tls: i64
	srv_rc_target: i64
	lfd_tls: i64
	lfd_target: i64
	port_target: u16
	port_tls: u16
	_pad3: [4]u8
end

region text

// ---- Small Helpers ----

function _zero(dst: *u8, n: usize)
	local i: usize = 0
	while i < n do
		dst[i] = 0
		i += 1
	end
end

function _eq(a: *const u8, b: *const u8, n: usize): bool
	local i: usize = 0
	while i < n do
		if a[i] ~= b[i] then
			return false
		end
		i += 1
	end
	return true
end

function _cstr_len(s: *const u8): usize
	local n: usize = 0
	while s[n] ~= 0 do
		n += 1
	end
	return n
end

function _put_bytes(dst: *u8, pos: usize, src: *const u8, n: usize): usize
	if n > 0 then
		mem.copy(&dst[pos], src, n)
	end
	return pos + n
end

function _put_cstr(dst: *u8, pos: usize, s: *const u8): usize
	local n: usize = _cstr_len(s)
	return _put_bytes(dst, pos, s, n)
end

function _put_u64(dst: *u8, pos: usize, v: u64): usize
	local tmp: [24]u8
	local n: usize = 0
	local cur: u64 = v
	if cur == 0 then
		tmp[0] = 48
		n = 1
	else
		while cur > 0 do
			tmp[n] = (48 + (cur % 10)) as u8
			cur = cur / 10
			n += 1
		end
	end
	local i: usize = 0
	while i < n do
		dst[pos + i] = tmp[n - 1 - i]
		i += 1
	end
	return pos + n
end

function _find_sub(hay: *const u8, hlen: usize, needle: *const u8, nlen: usize): isize
	if nlen == 0 or nlen > hlen then
		return -1
	end
	local i: usize = 0
	while i <= (hlen - nlen) do
		local j: usize = 0
		local ok: bool = true
		while j < nlen do
			if hay[i + j] ~= needle[j] then
				ok = false
				break
			end
			j += 1
		end
		if ok then
			return i as isize
		end
		i += 1
	end
	return -1
end

function _join_thr(t: *thr.Thread)
	local rc: i64 = thr.join_thread(t)
	if rc < 0 then
		return
	end
end

function _close_fd(fd: i64)
	local rc: i32 = net.close(fd as i32)
	if rc < 0 then
		return
	end
end

// ============================================================================
// 1. RSA PKCS#1 v1.5 Bleichenbacher Forgery Rejection
// ============================================================================

function _test_rsa(vec: *const CveVectors): u64
	local params: rsa.RsaVerifyParams
	params.mod_n = vec.rsa_mod as u64
	params.mod_len = vec.rsa_mod_len as u64
	params.exp_e = vec.rsa_exp
	params.msg = vec.rsa_msg as u64
	params.msg_len = vec.rsa_msg_len as u64
	params.sig_len = vec.rsa_sig_len as u64

	// Sanity: genuine OpenSSL signature verifies
	params.sig = vec.rsa_sig_valid as u64
	if not rsa.verify_pkcs1_sha256(&params) then
		return 101
	end

	// Tampered 0xFF padding byte -> MUST reject
	params.sig = vec.rsa_sig_bad_ff as u64
	if rsa.verify_pkcs1_sha256(&params) then
		return 102
	end

	// Bleichenbacher trailing-garbage forgery -> MUST reject
	params.sig = vec.rsa_sig_bad_trail as u64
	if rsa.verify_pkcs1_sha256(&params) then
		return 103
	end

	// Short padding (< 8 bytes 0xFF) -> MUST reject
	params.sig = vec.rsa_sig_bad_short as u64
	if rsa.verify_pkcs1_sha256(&params) then
		return 104
	end

	// Wrong separator delimiter 0x02 -> MUST reject
	params.sig = vec.rsa_sig_bad_delim as u64
	if rsa.verify_pkcs1_sha256(&params) then
		return 105
	end

	// Wrong block type 00 02 -> MUST reject
	params.sig = vec.rsa_sig_bad_pref as u64
	if rsa.verify_pkcs1_sha256(&params) then
		return 106
	end

	// Truncated signature lengths -> MUST reject
	params.sig = vec.rsa_sig_valid as u64
	params.sig_len = (vec.rsa_sig_len - 1) as u64
	if rsa.verify_pkcs1_sha256(&params) then
		return 107
	end
	params.sig_len = 0
	if rsa.verify_pkcs1_sha256(&params) then
		return 108
	end
	params.sig_len = vec.rsa_sig_len as u64
	return 0
end

// ============================================================================
// Cert Minting + CVE-2026-5448 X.509 Time Overflow Rejection
// ============================================================================

function _mint_certs(st: *CveState): bool
	local i: usize = 0
	while i < 32 do
		st.ca_priv[i] = ((i + 1) * 11) as u8
		st.leaf_priv[i] = ((i + 1) * 19) as u8
		i += 1
	end
	if not pki.keygen_p256(&st.ca_priv[0], &st.ca_pub[0]) then return false end
	if not pki.keygen_p256(&st.leaf_priv[0], &st.leaf_pub[0]) then return false end

	// 1767225600 == 2026-01-01T00:00:00Z -> UTCTime "260101000000Z"
	local not_before: i64 = 1767225600
	local not_after: i64 = 1770000000 + 86400 * 365
	local ca_cn: *const u8 = "Sapphire CVE Defense CA"
	local leaf_cn: *const u8 = "localhost"

	local p_ca: pki.CertParams
	p_ca.serial = 1
	p_ca.not_before = not_before
	p_ca.not_after = not_after
	p_ca.subject_cn = ca_cn
	p_ca.subject_cn_len = 23
	p_ca.issuer_cn = ca_cn
	p_ca.issuer_cn_len = 23
	p_ca.san_dns = 0 as *const u8
	p_ca.san_dns_len = 0
	p_ca.san_ip4 = 0
	p_ca.has_san_ip4 = 0
	p_ca.is_ca = 1
	p_ca.has_pathlen = 0
	p_ca.pathlen = 0
	p_ca.key_type = pki.KEY_P256
	p_ca.issuer_key_type = pki.KEY_P256
	p_ca.subject_pub = &st.ca_pub[0]
	p_ca.issuer_priv32 = &st.ca_priv[0]
	p_ca.issuer_pub = &st.ca_pub[0]

	local ca_n: isize = pki.sign_cert_der(&p_ca, &st.ca_der[0], 2048)
	if ca_n <= 0 then return false end
	st.ca_len = ca_n as usize

	local p_leaf: pki.CertParams
	p_leaf.serial = 2
	p_leaf.not_before = not_before
	p_leaf.not_after = not_after
	p_leaf.subject_cn = leaf_cn
	p_leaf.subject_cn_len = 9
	p_leaf.issuer_cn = ca_cn
	p_leaf.issuer_cn_len = 23
	p_leaf.san_dns = leaf_cn
	p_leaf.san_dns_len = 9
	p_leaf.san_ip4 = 0x7F000001
	p_leaf.has_san_ip4 = 1
	p_leaf.is_ca = 0
	p_leaf.has_pathlen = 0
	p_leaf.pathlen = 0
	p_leaf.key_type = pki.KEY_P256
	p_leaf.issuer_key_type = pki.KEY_P256
	p_leaf.subject_pub = &st.leaf_pub[0]
	p_leaf.issuer_priv32 = &st.ca_priv[0]
	p_leaf.issuer_pub = &st.ca_pub[0]

	local leaf_n: isize = pki.sign_cert_der(&p_leaf, &st.leaf_der[0], 2048)
	if leaf_n <= 0 then return false end
	st.leaf_len = leaf_n as usize
	st.roots_ders[0] = (&st.ca_der[0]) as u64
	st.roots_lens[0] = st.ca_len as u64
	return true
end

function _time_cstr_accepts(tag: u8, s: *const u8): bool
	local n: usize = _cstr_len(s)
	if n == 0 or n >= 120 then
		return false
	end
	local der: [128]u8
	der[0] = tag
	der[1] = n as u8
	local i: usize = 0
	while i < n do
		der[2 + i] = s[i]
		i += 1
	end
	local el: asn1.Asn1Elem
	if not asn1.next(&der[0], 2 + n, &el) then
		return false
	end
	local ts: i64 = 0
	return asn1.parse_time(&el, &ts)
end

function _test_x509_time(st: *CveState): u64
	// Valid time sanity checks
	if not _time_cstr_accepts(23, "250101000000Z") then return 201 end
	if not _time_cstr_accepts(24, "20250101000000Z") then return 202 end

	// CVE-2026-5448: malformed / oversized / non-digit / month-13 UTCTime
	if _time_cstr_accepts(23, "251301000000Z") then return 203 end // month 13
	if _time_cstr_accepts(23, "250132000000Z") then return 204 end // day 32
	if _time_cstr_accepts(23, "250100000000Z") then return 205 end // day 00
	if _time_cstr_accepts(23, "252401000000Z") then return 206 end // hour 24
	if _time_cstr_accepts(23, "250101600000Z") then return 207 end // minute 60
	if _time_cstr_accepts(23, "250101000060Z") then return 208 end // second 60
	if _time_cstr_accepts(23, "25A101000000Z") then return 209 end // non-digit
	if _time_cstr_accepts(23, "250101000000000Z") then return 210 end // oversized
	if _time_cstr_accepts(23, "25010100000Z") then return 211 end // short
	if _time_cstr_accepts(23, "250101000000") then return 212 end // missing Z

	// CVE-2026-5448: malformed / oversized / non-digit / month-13 GeneralizedTime
	if _time_cstr_accepts(24, "20261301000000Z") then return 221 end // month 13
	if _time_cstr_accepts(24, "20250132000000Z") then return 222 end // day 32
	if _time_cstr_accepts(24, "20250101240000Z") then return 223 end // hour 24
	if _time_cstr_accepts(24, "2025A101000000Z") then return 224 end // non-digit
	if _time_cstr_accepts(24, "20250101000000000Z") then return 225 end // oversized
	if _time_cstr_accepts(24, "2025010100000Z") then return 226 end // short
	if _time_cstr_accepts(24, "20250101000000") then return 227 end // missing Z

	// x509.parse sanity: genuine cert parses
	local cert: x509.X509Cert
	if not x509.parse(&st.leaf_der[0], st.leaf_len, &cert) then return 231 end

	// Clone cert and mutate UTCTime month "01" -> "13" (same length, valid DER framing)
	local i: usize = 0
	while i < st.leaf_len do
		st.bad_der[i] = st.leaf_der[i]
		i += 1
	end
	local needle: *const u8 = "260101000000Z"
	local off: isize = _find_sub(&st.bad_der[0], st.leaf_len, needle, 13)
	if off < 0 then return 232 end
	local oi: usize = off as usize
	st.bad_der[oi + 2] = 49 // '1'
	st.bad_der[oi + 3] = 51 // '3'
	if x509.parse(&st.bad_der[0], st.leaf_len, &cert) then return 233 end

	// Clone cert and mutate first time digit to non-digit 'X'
	i = 0
	while i < st.leaf_len do
		st.bad_der[i] = st.leaf_der[i]
		i += 1
	end
	st.bad_der[oi] = 88 // 'X'
	if x509.parse(&st.bad_der[0], st.leaf_len, &cert) then return 234 end
	return 0
end

// ============================================================================
// 3. CVE-2026-93304: TLS 1.2 Early ChangeCipherSpec Before CKE
// ============================================================================

function _test_tls12_early_ccs(st: *CveState): u64
	local ccs: [6]u8
	ccs[0] = 20 // ChangeCipherSpec
	ccs[1] = 3
	ccs[2] = 3
	ccs[3] = 0
	ccs[4] = 1
	ccs[5] = 1

	local io: tls12.Tls12Io
	io.tx_buf = 0 as *u8
	io.tx_cap = 0
	io.tx_len = 0

	// Inject CCS during WAIT_SH, WAIT_SKE, WAIT_SHD -> MUST reject
	local states: [3]u32
	states[0] = tls12.TLS_ST_WAIT_SH
	states[1] = tls12.TLS_ST_WAIT_SKE
	states[2] = tls12.TLS_ST_WAIT_SHD
	local si: usize = 0
	while si < 3 do
		_zero((&st.tls12_conn) as *u8, sizeof(tls12.Tls12Conn))
		st.tls12_conn.role = tls12.TLS_ROLE_CLIENT
		st.tls12_conn.state = states[si]
		local rc: i64 = tls12.feed_record(&st.tls12_conn, &ccs[0], 6, &io)
		if rc >= 0 then
			return 301 + (si as u64)
		end
		if st.tls12_conn.state ~= tls12.TLS_ST_ERROR then
			return 311 + (si as u64)
		end
		si += 1
	end
	return 0
end

// ============================================================================
// 4. CVE-2026-5446: TLS 1.2 & TLS 1.3 Nonce Overflow / Reuse at seq = ~0
// ============================================================================

function _test_nonce_overflow(st: *CveState): u64
	local pt: [4]u8
	pt[0] = 65
	pt[1] = 66
	pt[2] = 67
	pt[3] = 68

	// TLS 1.3 seal at seq = 0xffffffffffffffff -> MUST reject and not wrap
	_zero((&st.tls13_tr) as *u8, sizeof(rec.Tls13Traffic))
	st.tls13_tr.active = 1
	st.tls13_tr.cipher = rec.TLS_AES_128_GCM_SHA256
	st.tls13_tr.seq = 0xFFFFFFFFFFFFFFFF
	local n13, ok13 = rec.seal(&st.tls13_tr, 23, &pt[0], 4, &st.tls_out[0], 256)
	if ok13 or n13 ~= 0 then
		return 401
	end
	if st.tls13_tr.seq ~= 0xFFFFFFFFFFFFFFFF then
		return 402
	end

	// TLS 1.2 write_app at tx_seq = ~0 -> MUST reject and not wrap
	_zero((&st.tls12_conn) as *u8, sizeof(tls12.Tls12Conn))
	st.tls12_conn.state = tls12.TLS_ST_ESTABLISHED
	st.tls12_conn.flags = tls12.TLS12_F_TX_ENC | tls12.TLS12_F_KEYS_READY
	st.tls12_conn.cipher = tls12.TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256
	st.tls12_conn.tx_seq = 0xFFFFFFFFFFFFFFFF
	local n12, ok12 = tls12.write_app(&st.tls12_conn, &pt[0], 4, &st.tls_out[0], 256)
	if ok12 or n12 ~= 0 then
		return 403
	end
	if st.tls12_conn.tx_seq ~= 0xFFFFFFFFFFFFFFFF then
		return 404
	end
	return 0
end

// ============================================================================
// 5. CVE-2026-33752: SSRF Private / Loopback / Metadata IP Blocking
// ============================================================================

function _fetch_expect_ssrf(st: *CveState, u: *const u8): bool
	local req: client.FetchReq
	client.req_default(&req)
	req.url = u
	req.url_len = _cstr_len(u)
	req.block_private_ips = 1
	local resp: client.FetchResp
	resp.body_buf = &st.body_buf[0]
	resp.body_cap = 16384
	resp.hdr_buf = &st.hdr_buf[0]
	resp.hdr_cap = 4096
	local rc: i64 = client.fetch(&req, &resp, &st.scratch)
	return rc == client.ERR_SSRF
end

function _test_ssrf(st: *CveState): u64
	if client.ERR_SSRF ~= -11 then return 500 end
	local req0: client.FetchReq
	client.req_default(&req0)
	if req0.block_private_ips ~= 0 then return 501 end

	// Private / loopback / metadata / multicast / reserved -> true
	if not client.is_private_ipv4(0x00000000) then return 510 end // 0.0.0.0/8
	if not client.is_private_ipv4(0x0100000A) then return 511 end // 10.0.0.1
	if not client.is_private_ipv4(0x01004064) then return 512 end // 100.64.0.1 CGNAT
	if not client.is_private_ipv4(0xFFFF7F64) then return 513 end // 100.127.255.255 CGNAT
	if not client.is_private_ipv4(0x0100007F) then return 514 end // 127.0.0.1
	if not client.is_private_ipv4(0xFEA9FEA9) then return 515 end // 169.254.169.254 metadata
	if not client.is_private_ipv4(0x010010AC) then return 516 end // 172.16.0.1
	if not client.is_private_ipv4(0x0101A8C0) then return 517 end // 192.168.1.1
	if not client.is_private_ipv4(0x010000E0) then return 518 end // 224.0.0.1 multicast
	if not client.is_private_ipv4(0xFFFFFFFF) then return 519 end // 255.255.255.255 reserved
	if not client.is_private_ipv4(0xA900FEA9) then return 520 end // 169.254.0.169 link-local

	// Public routable addresses -> false
	if client.is_private_ipv4(0x01010101) then return 530 end // 1.1.1.1
	if client.is_private_ipv4(0x08080808) then return 531 end // 8.8.8.8
	if client.is_private_ipv4(0x22D8B85D) then return 532 end // 93.184.216.34
	if client.is_private_ipv4(0x01000FAC) then return 533 end // 172.15.0.1
	if client.is_private_ipv4(0x010020AC) then return 534 end // 172.32.0.1
	if client.is_private_ipv4(0x01008064) then return 535 end // 100.128.0.1 outside CGNAT
	if client.is_private_ipv4(0x0100000B) then return 536 end // 11.0.0.1
	if client.is_private_ipv4(0x0100A9C0) then return 537 end // 192.169.0.1

	// fetch() with block_private_ips=1 MUST return ERR_SSRF before opening any socket
	if not _fetch_expect_ssrf(st, "http://127.0.0.1:80/") then return 540 end
	if not _fetch_expect_ssrf(st, "http://169.254.169.254/latest/meta-data/") then return 541 end
	if not _fetch_expect_ssrf(st, "http://10.0.0.1/") then return 542 end
	if not _fetch_expect_ssrf(st, "http://172.16.0.1/") then return 543 end
	if not _fetch_expect_ssrf(st, "http://192.168.1.1/") then return 544 end
	if not _fetch_expect_ssrf(st, "http://100.64.0.1/") then return 545 end
	if not _fetch_expect_ssrf(st, "http://localhost:8080/secret") then return 546 end
	return 0
end

// ============================================================================
// 6. CVE-2026-9546: Referer Strip on HTTPS -> HTTP Downgrade Redirect
// ============================================================================

function _read_http1_req_fd(fd: i64, buf: *u8, cap: usize): usize
	local got: usize = 0
	while got < cap do
		local n: isize = net.recv_some(fd, &buf[got], cap - got)
		if n <= 0 then break end
		got += n as usize
		if got >= 4 then
			local i: usize = 0
			local lim: usize = got - 3
			while i < lim do
				if buf[i] == 13 and buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10 then
					return got
				end
				i += 1
			end
		end
	end
	return got
end

function _tls_read_http1_req(tc: *tls.TlsConn, buf: *u8, cap: usize): usize
	local got: usize = 0
	while got < cap do
		local n: isize = tls.recv(tc, &buf[got], cap - got)
		if n <= 0 then break end
		got += n as usize
		if got >= 4 then
			local i: usize = 0
			local lim: usize = got - 3
			while i < lim do
				if buf[i] == 13 and buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10 then
					return got
				end
				i += 1
			end
		end
	end
	return got
end

function _srv_redirect_tls_h1(arg: *u8)
	local st: *CveState = arg as *CveState
	st.srv_rc_tls = -1
	local cfd: i64 = net.tcp_accept(st.lfd_tls, 0)
	if cfd < 0 then st.srv_rc_tls = -2; return end

	local scfg: tls.TlsServerConfig
	scfg.cert_der = &st.leaf_der[0]
	scfg.cert_len = st.leaf_len
	scfg.priv32 = &st.leaf_priv[0]
	scfg.pub_ptr = &st.leaf_pub[0]
	scfg.key_type = pki.KEY_P256
	scfg.alpn = "http/1.1"
	scfg.alpn_len = 8
	scfg.min_version = tls.VERSION_TLS13
	scfg.max_version = tls.VERSION_TLS13
	scfg.extra_cert_der = 0 as *const u8
	scfg.extra_cert_len = 0
	if tls.server_accept_fd(&st.srv_tls, cfd as i32, &scfg) ~= tls.OK then
		_close_fd(cfd)
		st.srv_rc_tls = -3
		return
	end

	local rn: usize = _tls_read_http1_req(&st.srv_tls, &st.srv_rx[0], 8192)
	local hr: http.HttpRequest
	if http.parse_request(&st.srv_rx[0], rn, &hr) ~= http.HTTP_OK then
		tls.close(&st.srv_tls)
		_close_fd(cfd)
		st.srv_rc_tls = -4
		return
	end
	local _rv, rl = http.find_header(&st.srv_rx[0], hr.hdr_end as usize, "Referer", 7)
	if rl == 0 then
		tls.close(&st.srv_tls)
		_close_fd(cfd)
		st.srv_rc_tls = -5
		return
	end
	local _av, al = http.find_header(&st.srv_rx[0], hr.hdr_end as usize, "Authorization", 13)
	if al == 0 then
		tls.close(&st.srv_tls)
		_close_fd(cfd)
		st.srv_rc_tls = -6
		return
	end

	local p: usize = 0
	p = _put_cstr(&st.srv_tx[0], p, "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:")
	p = _put_u64(&st.srv_tx[0], p, st.port_target as u64)
	p = _put_cstr(&st.srv_tx[0], p, "/leak\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
	local sn: isize = tls.send(&st.srv_tls, &st.srv_tx[0], p)
	tls.close(&st.srv_tls)
	_close_fd(cfd)
	if sn ~= (p as isize) then st.srv_rc_tls = -7; return end
	st.srv_rc_tls = 0
end

function _srv_redirect_tls_h2(arg: *u8)
	local st: *CveState = arg as *CveState
	st.srv_rc_tls = -1
	local cfd: i64 = net.tcp_accept(st.lfd_tls, 0)
	if cfd < 0 then st.srv_rc_tls = -12; return end

	local scfg: tls.TlsServerConfig
	scfg.cert_der = &st.leaf_der[0]
	scfg.cert_len = st.leaf_len
	scfg.priv32 = &st.leaf_priv[0]
	scfg.pub_ptr = &st.leaf_pub[0]
	scfg.key_type = pki.KEY_P256
	scfg.alpn = "h2"
	scfg.alpn_len = 2
	scfg.min_version = tls.VERSION_TLS13
	scfg.max_version = tls.VERSION_TLS13
	scfg.extra_cert_der = 0 as *const u8
	scfg.extra_cert_len = 0
	if tls.server_accept_fd(&st.srv_tls, cfd as i32, &scfg) ~= tls.OK then
		_close_fd(cfd)
		st.srv_rc_tls = -13
		return
	end

	http2.server_init(&st.srv_h2)
	local sn0: isize = http2.start(&st.srv_h2, &st.srv_tx[0], 16384)
	if sn0 <= 0 or tls.send(&st.srv_tls, &st.srv_tx[0], sn0 as usize) ~= sn0 then
		tls.close(&st.srv_tls)
		_close_fd(cfd)
		st.srv_rc_tls = -14
		return
	end

	local rx_len: usize = 0
	local replied: bool = false
	while not replied do
		local rn: isize = tls.recv(&st.srv_tls, &st.srv_rx[rx_len], 16384 - rx_len)
		if rn <= 0 then break end
		rx_len += rn as usize
		while rx_len > 0 and (not replied) do
			local ev: http2.H2Event
			local consumed, tx_out = http2.feed(&st.srv_h2, &st.srv_rx[0], rx_len, &st.srv_tx[0], 16384, &ev)
			if tx_out > 0 then
				local _ = tls.send(&st.srv_tls, &st.srv_tx[0], tx_out as usize)
			end
			if consumed <= 0 then break end
			local c_sz: usize = consumed as usize
			if c_sz < rx_len then
				mem.move(&st.srv_rx[0], &st.srv_rx[c_sz], rx_len - c_sz)
			end
			rx_len -= c_sz

			if ev.kind == http2.EV_HEADERS then
				local found_ref: bool = false
				local found_auth: bool = false
				local hi: usize = 0
				while hi < ev.header_count do
					local hh: http2.H2Header = ev.headers[hi]
					hi += 1
					if hh.name_len == 7 and _eq(hh.name, "referer", 7) then
						found_ref = true
					elseif hh.name_len == 13 and _eq(hh.name, "authorization", 13) then
						found_auth = true
					end
				end
				if (not found_ref) or (not found_auth) then
					tls.close(&st.srv_tls)
					_close_fd(cfd)
					st.srv_rc_tls = -15
					return
				end

				local lp: usize = 0
				lp = _put_cstr(&st.loc_str[0], lp, "http://127.0.0.1:")
				lp = _put_u64(&st.loc_str[0], lp, st.port_target as u64)
				lp = _put_cstr(&st.loc_str[0], lp, "/leak")
				local eh: [1]http2.H2Header
				eh[0].name = "location"
				eh[0].name_len = 8
				eh[0].val = &st.loc_str[0]
				eh[0].val_len = lp
				local rn2: isize = http2.send_response(&st.srv_h2, ev.stream_id, 302, &eh[0], 1, 0 as *const u8, 0, &st.srv_tx[0], 16384)
				if rn2 > 0 then
					local sn2: isize = tls.send(&st.srv_tls, &st.srv_tx[0], rn2 as usize)
					if sn2 == rn2 then
						replied = true
						st.srv_rc_tls = 0
					end
				end
				if not replied then
					tls.close(&st.srv_tls)
					_close_fd(cfd)
					st.srv_rc_tls = -16
					return
				end
			end
		end
	end
	tls.close(&st.srv_tls)
	_close_fd(cfd)
	if not replied then
		st.srv_rc_tls = -17
	end
end

function _srv_redirect_target(arg: *u8)
	local st: *CveState = arg as *CveState
	st.srv_rc_target = -1
	local cfd: i64 = net.tcp_accept(st.lfd_target, 0)
	if cfd < 0 then st.srv_rc_target = -2; return end

	local rn: usize = _read_http1_req_fd(cfd, &st.srv_rx[0], 8192)
	local hr: http.HttpRequest
	if http.parse_request(&st.srv_rx[0], rn, &hr) ~= http.HTTP_OK then
		_close_fd(cfd)
		st.srv_rc_target = -3
		return
	end

	// Referer MUST be stripped on HTTPS -> HTTP downgrade; Authorization too
	local _rv, rl = http.find_header(&st.srv_rx[0], hr.hdr_end as usize, "Referer", 7)
	if rl ~= 0 then
		_close_fd(cfd)
		st.srv_rc_target = -4
		return
	end
	local _av, al = http.find_header(&st.srv_rx[0], hr.hdr_end as usize, "Authorization", 13)
	if al ~= 0 then
		_close_fd(cfd)
		st.srv_rc_target = -5
		return
	end

	local p: usize = 0
	p = _put_cstr(&st.srv_tx[0], p, "HTTP/1.1 200 OK\r\nContent-Length: 14\r\nConnection: close\r\n\r\nDOWNGRADE_SAFE")
	local sn: isize = net.send_all(cfd, &st.srv_tx[0], p)
	_close_fd(cfd)
	if sn ~= (p as isize) then st.srv_rc_target = -6; return end
	st.srv_rc_target = 0
end

function _downgrade_fetch(st: *CveState, use_h2: bool): u64
	local url_buf: [160]u8
	local ul: usize = 0
	ul = _put_cstr(&url_buf[0], ul, "https://127.0.0.1:")
	ul = _put_u64(&url_buf[0], ul, st.port_tls as u64)
	ul = _put_cstr(&url_buf[0], ul, "/secret")

	local hdrs: [2]client.HeaderKV
	hdrs[0].name = "Referer"
	hdrs[0].name_len = 7
	hdrs[0].val = "https://secret.example/private"
	hdrs[0].val_len = _cstr_len(hdrs[0].val)
	hdrs[1].name = "Authorization"
	hdrs[1].name_len = 13
	hdrs[1].val = "Bearer topsecret"
	hdrs[1].val_len = _cstr_len(hdrs[1].val)

	local tcfg: tls.TlsConfig
	tls.config_default(&tcfg)
	tcfg.sni = "localhost"
	tcfg.sni_len = 9
	tcfg.now_unix = 1770000000
	tcfg.verify_flags = tls.VERIFY_INSECURE_NO_VERIFY

	local req: client.FetchReq
	client.req_default(&req)
	req.url = &url_buf[0]
	req.url_len = ul
	req.headers = &hdrs[0]
	req.header_count = 2
	req.tls_cfg = &tcfg
	req.max_redirects = 5
	req.block_private_ips = 0
	if use_h2 then
		// PROTO_AUTO negotiates h2 over TLS, and still allows the http:// downgrade hop
		req.proto = client.PROTO_AUTO
	else
		req.proto = client.PROTO_HTTP1
	end

	local resp: client.FetchResp
	resp.body_buf = &st.body_buf[0]
	resp.body_cap = 16384
	resp.hdr_buf = &st.hdr_buf[0]
	resp.hdr_cap = 4096
	local rc: i64 = client.fetch(&req, &resp, &st.scratch)
	if rc ~= client.OK then return 601 end
	if resp.status ~= 200 or resp.redirects ~= 1 then return 602 end
	if resp.body_len ~= 14 or not _eq(&st.body_buf[0], "DOWNGRADE_SAFE", 14) then return 603 end
	return 0
end

function _run_downgrade_case(st: *CveState, use_h2: bool): u64
	st.lfd_tls = net.tcp_listen(0x0100007F, 0, 8)
	st.lfd_target = net.tcp_listen(0x0100007F, 0, 8)
	if st.lfd_tls < 0 or st.lfd_target < 0 then return 610 end
	st.port_tls = net.local_port(st.lfd_tls) as u16
	st.port_target = net.local_port(st.lfd_target) as u16
	st.srv_rc_tls = -99
	st.srv_rc_target = -99
	st.sd_a.base = (&st.stk_a[0]) as u64
	st.sd_a.size = 131072
	st.sd_b.base = (&st.stk_b[0]) as u64
	st.sd_b.size = 131072

	local t_tls: thr.Thread
	local t_target: thr.Thread
	if use_h2 then
		if thr.spawn_thread(&t_tls, _srv_redirect_tls_h2 as *const u8, st as *u8, &st.sd_a) < 0 then return 611 end
	else
		if thr.spawn_thread(&t_tls, _srv_redirect_tls_h1 as *const u8, st as *u8, &st.sd_a) < 0 then return 612 end
	end
	if thr.spawn_thread(&t_target, _srv_redirect_target as *const u8, st as *u8, &st.sd_b) < 0 then return 613 end

	local rc: u64 = _downgrade_fetch(st, use_h2)
	if rc == 0 then
		_join_thr(&t_tls)
		_join_thr(&t_target)
		if st.srv_rc_tls ~= 0 then rc = 604 end
		if rc == 0 and st.srv_rc_target ~= 0 then rc = 605 end
	end
	_close_fd(st.lfd_tls)
	_close_fd(st.lfd_target)
	return rc
end

// ============================================================================
// 7. HTTP/2 & QUIC Adversarial DoS Defenses
// ============================================================================

function _h2_prepare(st: *CveState): bool
	http2.server_init(&st.h2_srv)
	local pref: *const u8 = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
	local ev: http2.H2Event
	local c, _txw = http2.feed(&st.h2_srv, pref, 24, &st.h2_tx[0], 1024, &ev)
	return c == 24
end

function _test_h2_defenses(st: *CveState): u64
	// --- CONTINUATION Flood (CVE-2024-27316 style: endless CONTINUATION frames) ---
	if not _h2_prepare(st) then return 701 end
	local _fh = http2.write_frame_header(&st.h2_rx[0], 65536, 1, http2.FRAME_HEADERS, 0, 1)
	st.h2_rx[9] = 0x82
	local ev: http2.H2Event
	local c0, _tx0 = http2.feed(&st.h2_srv, &st.h2_rx[0], 10, &st.h2_tx[0], 65536, &ev)
	if c0 ~= 10 or st.h2_srv.expect_cont_sid ~= 1 then return 702 end
	local rejected: bool = false
	local accepted_cont: usize = 0
	local i: usize = 0
	while i < 256 do
		// Zero-length CONTINUATION frames (CVE-2024-27316) must hit frame-count defense
		local _fc_hdr = http2.write_frame_header(&st.h2_rx[0], 65536, 0, http2.FRAME_CONTINUATION, 0, 1)
		local fc, _ftx = http2.feed(&st.h2_srv, &st.h2_rx[0], 9, &st.h2_tx[0], 65536, &ev)
		if fc < 0 or ev.kind == http2.EV_ERROR or ev.kind == http2.EV_GOAWAY or st.h2_srv.goaway_sent ~= 0 then
			if ev.error_code ~= http2.ERR_ENHANCE_YOUR_CALM and ev.kind == http2.EV_ERROR then
				return 704
			end
			rejected = true
			break
		end
		if fc == 0 then
			break
		end
		accepted_cont += 1
		i += 1
	end
	if not rejected or accepted_cont == 0 then return 703 end

	// --- Rapid Reset (CVE-2023-44487) and MadeYouReset reset-storm patterns ---
	if not _h2_prepare(st) then return 711 end
	local enc: hpack.HpackTable
	hpack.table_init(&enc, 4096)
	local hbuf: [256]u8
	local hp: usize = 0
	hp += hpack.encode_header(&enc, ":method", 7, "GET", 3, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
	hp += hpack.encode_header(&enc, ":scheme", 7, "https", 5, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
	hp += hpack.encode_header(&enc, ":path", 5, "/", 1, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize

	local reset_rejected: bool = false
	local first_pair_ok: bool = false
	local sid: u32 = 1
	local iter: usize = 0
	while iter < 256 do
		local _hh = http2.write_frame_header(&st.h2_rx[0], 65536, hp as u32, http2.FRAME_HEADERS, http2.FLAG_END_HEADERS | http2.FLAG_END_STREAM, sid)
		local hi: usize = 0
		while hi < hp do
			st.h2_rx[9 + hi] = hbuf[hi]
			hi += 1
		end
		local ch, _ctx = http2.feed(&st.h2_srv, &st.h2_rx[0], 9 + hp, &st.h2_tx[0], 65536, &ev)
		if ch < 0 or ev.kind == http2.EV_ERROR or ev.kind == http2.EV_GOAWAY or st.h2_srv.goaway_sent ~= 0 then
			if iter == 0 then return 713 end
			if ev.error_code ~= http2.ERR_ENHANCE_YOUR_CALM then return 716 end
			reset_rejected = true
			break
		end
		// Immediate RST_STREAM(CANCEL) on the freshly opened stream
		local _rh = http2.write_frame_header(&st.h2_rx[0], 65536, 4, http2.FRAME_RST_STREAM, 0, sid)
		st.h2_rx[9] = 0
		st.h2_rx[10] = 0
		st.h2_rx[11] = 0
		st.h2_rx[12] = 8 // CANCEL
		local cr, _rtx = http2.feed(&st.h2_srv, &st.h2_rx[0], 13, &st.h2_tx[0], 65536, &ev)
		if cr < 0 or ev.kind == http2.EV_ERROR or ev.kind == http2.EV_GOAWAY or st.h2_srv.goaway_sent ~= 0 then
			if iter == 0 then return 714 end
			if ev.error_code ~= http2.ERR_ENHANCE_YOUR_CALM then return 717 end
			reset_rejected = true
			break
		end
		first_pair_ok = true
		sid += 2
		iter += 1
	end
	if not reset_rejected or not first_pair_ok then return 712 end

	// --- MadeYouReset: post-RST_STREAM stream re-injection on closed stream ---
	if not _h2_prepare(st) then return 721 end
	local _h1 = http2.write_frame_header(&st.h2_rx[0], 65536, hp as u32, http2.FRAME_HEADERS, http2.FLAG_END_HEADERS | http2.FLAG_END_STREAM, 1)
	local j: usize = 0
	while j < hp do
		st.h2_rx[9 + j] = hbuf[j]
		j += 1
	end
	local c_open, _o = http2.feed(&st.h2_srv, &st.h2_rx[0], 9 + hp, &st.h2_tx[0], 65536, &ev)
	if c_open < 0 then return 722 end
	local _r1 = http2.write_frame_header(&st.h2_rx[0], 65536, 4, http2.FRAME_RST_STREAM, 0, 1)
	st.h2_rx[9] = 0; st.h2_rx[10] = 0; st.h2_rx[11] = 0; st.h2_rx[12] = 8
	local c_rst, _r = http2.feed(&st.h2_srv, &st.h2_rx[0], 13, &st.h2_tx[0], 65536, &ev)
	if c_rst < 0 then return 723 end
	// Re-inject HEADERS on the reset stream -> MUST reject as STREAM_CLOSED / protocol error
	local _h2 = http2.write_frame_header(&st.h2_rx[0], 65536, hp as u32, http2.FRAME_HEADERS, http2.FLAG_END_HEADERS | http2.FLAG_END_STREAM, 1)
	j = 0
	while j < hp do
		st.h2_rx[9 + j] = hbuf[j]
		j += 1
	end
	local c_re, _re = http2.feed(&st.h2_srv, &st.h2_rx[0], 9 + hp, &st.h2_tx[0], 65536, &ev)
	if c_re >= 0 and ev.kind ~= http2.EV_ERROR and ev.kind ~= http2.EV_GOAWAY then
		return 724
	end

	// CVE-2025-8671 (MadeYouReset): server-triggered RST_STREAM flood must hit rst_count budget
	if not _h2_prepare(st) then return 725 end
	local rst_budget_rejected: bool = false
	local ri: usize = 0
	while ri < 256 do
		local rn: isize = http2.send_rst_stream(&st.h2_srv, 1, 8, &st.h2_tx[0], 1024)
		if rn == -(http2.ERR_ENHANCE_YOUR_CALM as isize) then
			rst_budget_rejected = true
			break
		end
		if rn < 0 then return 726 end
		ri += 1
	end
	if not rst_budget_rejected then return 727 end
	if st.h2_srv.goaway_sent == 0 then return 728 end
	return 0
end

function _test_quic_amplification(st: *CveState): u64
	// Generate client Initial; server must never send > 3x received bytes before address validation
	local seed: [32]u8
	local i: usize = 0
	while i < 32 do
		st.q_seed[i] = ((i + 1) * 7) as u8
		seed[i] = ((i + 1) * 13) as u8
		i += 1
	end
	st.q_alpn[0] = 2
	st.q_alpn[1] = 104
	st.q_alpn[2] = 51

	local ccfg: quic.QuicClientCfg
	_zero((&ccfg) as *u8, sizeof(quic.QuicClientCfg))
	ccfg.tls_cfg.sni_ptr = "localhost" as *const u8 as u64
	ccfg.tls_cfg.sni_len = 9
	ccfg.tls_cfg.roots_ders = (&st.roots_ders[0]) as u64
	ccfg.tls_cfg.roots_lens = (&st.roots_lens[0]) as u64
	ccfg.tls_cfg.roots_count = 1
	ccfg.tls_cfg.now_unix = 1770000000
	ccfg.tls_cfg.seed32 = (&seed[0]) as u64
	ccfg.tls_cfg.alpn_ptr = (&st.q_alpn[0]) as u64
	ccfg.tls_cfg.alpn_len = 3
	ccfg.max_idle_timeout_ms = 10000
	ccfg.initial_max_data = 65536
	ccfg.initial_max_stream_data = 32768
	ccfg.initial_max_streams_bidi = 16
	ccfg.initial_max_streams_uni = 16
	if not quic.client_init(&st.q_client, &ccfg) then return 801 end

	local scfg: quic.QuicServerCfg
	_zero((&scfg) as *u8, sizeof(quic.QuicServerCfg))
	scfg.tls_cfg.cert_der = (&st.leaf_der[0]) as u64
	scfg.tls_cfg.cert_len = st.leaf_len as u64
	scfg.tls_cfg.priv32 = (&st.leaf_priv[0]) as u64
	scfg.tls_cfg.pub_ptr = (&st.leaf_pub[0]) as u64
	scfg.tls_cfg.seed32 = (&st.q_seed[0]) as u64
	scfg.tls_cfg.key_type = pki.KEY_P256
	scfg.tls_cfg.alpn_ptr = (&st.q_alpn[0]) as u64
	scfg.tls_cfg.alpn_len = 3
	scfg.max_idle_timeout_ms = 10000
	scfg.initial_max_data = 65536
	scfg.initial_max_stream_data = 32768
	scfg.initial_max_streams_bidi = 16
	scfg.initial_max_streams_uni = 16
	if not quic.server_init(&st.q_server, &scfg) then return 802 end

	local cin_len: isize = quic.poll_tx(&st.q_client, 0, &st.q_dgram[0], 2048)
	if cin_len < 1200 then return 803 end
	if quic.feed_rx(&st.q_server, 0, &st.q_dgram[0], cin_len as usize) ~= quic.OK then
		return 804
	end
	if quic.is_established(&st.q_server) or quic.is_closed(&st.q_server) then
		return 806
	end

	local total_tx: u64 = 0
	local now: u64 = 0
	local pumped: bool = true
	while pumped do
		local n: isize = quic.poll_tx(&st.q_server, now, &st.q_dgram[0], 2048)
		if n <= 0 then
			pumped = false
		else
			total_tx += n as u64
		end
	end

	// Retransmit via PTO without receiving a single additional byte from peer:
	// 3x anti-amplification cap must hold across all retransmissions.
	local k: usize = 0
	while k < 8 do
		now += 1000
		quic.on_timeout(&st.q_server, now)
		local more: bool = true
		while more do
			local n: isize = quic.poll_tx(&st.q_server, now, &st.q_dgram[0], 2048)
			if n <= 0 then
				more = false
			else
				total_tx += n as u64
			end
		end
		k += 1
	end

	local limit: u64 = (cin_len as u64) * 3
	if total_tx == 0 then
		return 805
	end
	if total_tx > limit then
		return 807
	end
	return 0
end

// ============================================================================
// Top-Level Suite Entry
// ============================================================================

export function run_all(st: *CveState, vec: *const CveVectors): i64
	if not _mint_certs(st) then return 1 end

	local r: u64 = 0
	r = _test_rsa(vec)
	if r ~= 0 then return r as i64 end
	r = _test_x509_time(st)
	if r ~= 0 then return r as i64 end
	r = _test_tls12_early_ccs(st)
	if r ~= 0 then return r as i64 end
	r = _test_nonce_overflow(st)
	if r ~= 0 then return r as i64 end
	r = _test_ssrf(st)
	if r ~= 0 then return r as i64 end
	r = _run_downgrade_case(st, false)
	if r ~= 0 then return r as i64 end
	r = _run_downgrade_case(st, true)
	if r ~= 0 then return r as i64 end
	r = _test_h2_defenses(st)
	if r ~= 0 then return r as i64 end
	r = _test_quic_amplification(st)
	if r ~= 0 then return r as i64 end
	return 0
end

end
HYDRO_EOF

"$HYDRO" compile --reproducible "$TMP/cve_suite.hydro" -o "$TMP/cve_suite.asm"

cat > "$TMP/cve_main.asm" <<MAIN_EOF
import "std/host_exe.asm" as host
import "std/mem.hydro" as mem
import "std/parse/asn1.hydro" as asn1
import "std/parse/pem.hydro" as pem
import "std/enc/codec.hydro" as codec
import "std/hash/crc32.hydro" as crc32
import "std/hash/xxhash.hydro" as xxhash
import "std/compress/deflate.hydro" as deflate
import "std/compress/gzip.hydro" as gzip
import "std/compress/brotli.hydro" as brotli
import "std/compress/zstd.hydro" as zstd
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
import "std/crypto/random.asm" as rng
import "std/crypto/pki.hydro" as pki
import "std/net/url.hydro" as url
import "std/net/udp.hydro" as udp
import "std/net/tls13_record.hydro" as rec
import "std/net/tls13.hydro" as tls13
import "std/net/tls12.hydro" as tls12
import "std/net/ca_bundle.hydro" as ca
import "std/net/tls.hydro" as tls
import "std/net/http.hydro" as http
import "std/net/http_chunked.hydro" as chunked
import "std/net/hpack.hydro" as hpack
import "std/net/http2.hydro" as http2
import "std/net/quic.hydro" as quic
import "std/net/qpack.hydro" as qpack
import "std/net/http3.hydro" as http3
import "std/net/http_util.hydro" as hu
import "std/net/client.hydro" as client
import "std/os/fs.asm" as osfs
import "std/os/poll.asm" as poll
import "std/os/net.asm" as net
import "std/os/time.asm" as otime
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "$TMP/cve_suite.asm" as cve

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(vec: cve.CveVectors), align 16
			addr_stack @t0, frame.vec
			addr.near @t1, rsa_mod
			mem64[t0 + cve.CveVectors.rsa_mod] = t1
			t1 = 256
			mem64[t0 + cve.CveVectors.rsa_mod_len] = t1
			movi @t1, 65537
			mem64[t0 + cve.CveVectors.rsa_exp] = t1
			addr.near @t1, rsa_msg
			mem64[t0 + cve.CveVectors.rsa_msg] = t1
			t1 = RSASIG_MSG_LEN
			mem64[t0 + cve.CveVectors.rsa_msg_len] = t1
			addr.near @t1, rsa_sig_valid
			mem64[t0 + cve.CveVectors.rsa_sig_valid] = t1
			addr.near @t1, rsa_sig_bad_ff
			mem64[t0 + cve.CveVectors.rsa_sig_bad_ff] = t1
			addr.near @t1, rsa_sig_bad_trailing
			mem64[t0 + cve.CveVectors.rsa_sig_bad_trail] = t1
			addr.near @t1, rsa_sig_bad_shortpad
			mem64[t0 + cve.CveVectors.rsa_sig_bad_short] = t1
			addr.near @t1, rsa_sig_bad_delim
			mem64[t0 + cve.CveVectors.rsa_sig_bad_delim] = t1
			addr.near @t1, rsa_sig_bad_prefix
			mem64[t0 + cve.CveVectors.rsa_sig_bad_pref] = t1
			t1 = 256
			mem64[t0 + cve.CveVectors.rsa_sig_len] = t1

			addr.near @a0, g_state
			addr_stack @a1, frame.vec
			invoke cve.run_all
		end
		ret
	end

emit crc32.rodata
emit xxhash.rodata
emit deflate.rodata
emit brotli.rodata
emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls13.rodata
emit tls12.rodata
emit ca.rodata
emit pki.rodata
emit codec.rodata
emit hpack.rodata
emit http2.rodata
emit qpack.rodata
emit http3.rodata
emit hu.rodata
emit client.rodata
emit cve.rodata

emit mem.text
emit asn1.text
emit pem.text
emit codec.text
emit crc32.text
emit xxhash.text
emit deflate.text
emit gzip.text
emit brotli.text
emit zstd.text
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
emit rng.text
emit pki.text
emit url.text
emit udp.text
emit rec.text
emit tls13.text
emit tls12.text
emit ca.text
emit tls.text
emit http.text
emit chunked.text
emit hpack.text
emit http2.text
emit quic.text
emit qpack.text
emit http3.text
emit hu.text
emit client.text
emit osfs.text
emit poll.text
emit net.text
emit otime.text
emit sync.text
emit thr.text
emit cve.text

align 16
MAIN_EOF

cat "$TMP/rsa_vectors.inc" >> "$TMP/cve_main.asm"

cat >> "$TMP/cve_main.asm" <<'EOF'
align host.PAGE_SIZE
text_end:
emit host.footer
region bss, nobits, align=16
g_state:
	reserve cve.CveState
end
emit bss
mem_end:
EOF

for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/cve_main.asm" -o "$TMP/cve_${tgt}"
	chmod +x "$TMP/cve_${tgt}"
	set +e
	if [ "$tgt" = "sysv_x64" ]; then
		run_x64 "$TMP/cve_${tgt}"
	else
		run_a64 "$TMP/cve_${tgt}"
	fi
	RC=$?
	set -e
	if [ "$RC" -ne 0 ]; then
		echo "FAIL: CVE defense suite failed on $tgt (exit code $RC)"
		exit 1
	fi
	echo "PASS: all CVE defense exploit-rejection checks passed on $tgt!"
done

echo "ALL CVE DEFENSE REGRESSION TESTS PASSED!"
