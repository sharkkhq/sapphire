#!/usr/bin/env bash
# tests/test_std_tls_unified.sh — Dual-Arch (sysv_x64 + aapcs64) Unified TLS 1.3/1.2 Facade
# (std/net/tls.hydro -> std/net/tls.hydro) + Native PKI Self-to-Self + Live OpenSSL Interop
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/test_common.sh"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP=$(mktemp -d /tmp/opencode/sapphire_tls_unified_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_tls_unified_XXXXXX)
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

pick_port() {
    python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

wait_listen_port() {
    local port="$1"
    local hex_port
    hex_port=$(printf '%04X' "$port")
    for _ in $(seq 1 80); do
        if grep -q ":${hex_port} 00000000:0000 0A " /proc/net/tcp 2>/dev/null; then
            return 0
        fi
        sleep 0.05
    done
    return 1
}

echo "=== 1. Zero-Byte-on-Import Check (sysv_x64 & aapcs64) ==="
cat > "$TMP/import_only.asm" <<'IMPORT_EOF'
import "std/net/tls.hydro" as tls
IMPORT_EOF

for tgt in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: std/net/tls.hydro import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

echo "=== 2. Strict Dual-Target Contract, Pin-Safe, Lint & Format Check ==="
if ! OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt --failures-only std/net/tls.hydro 2>&1); then
    echo "$OUT"
    echo "FAIL: sapphire check rejected std/net/tls.hydro"
    exit 1
fi
echo "$OUT"
if echo "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)|[1-9][0-9]* findings'; then
    echo "FAIL: strict contract/pin-safe/lint/fmt check reported findings"
    exit 1
fi
SUM_COUNT=$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUM_COUNT" -ne 2 ]; then
    echo "FAIL: expected clean check summaries for both targets (got $SUM_COUNT)"
    exit 1
fi
echo "PASS: 0 violated, 0 unproven, 0 findings on sysv_x64 & aapcs64"

echo "=== 3. Dual-Arch Native PKI Self-to-Self Test (TLS 1.3 + ALPN h2 + 20KB / 37B chunked recv) ==="
cat > "$TMP/self_test.hydro" <<'HYDRO_EOF'
module_version 1, 0, 0

import "std/net/tls.hydro" as tls
import "std/crypto/pki.hydro" as pki
import "std/os/net.asm" as net
import "std/os/thread.asm" as thr

export struct TestState
	listen_fd:  i64
	port:       u16
	_pad0:      u16
	srv_rc:     i64
	srv_ver:    u16
	_pad1:      u16
	srv_alpn_n: u32
	srv_alpn:   [16]u8
	ca_priv:    [32]u8
	ca_pub:     [65]u8
	_pad2:      [7]u8
	leaf_priv:  [32]u8
	leaf_pub:   [65]u8
	_pad3:      [7]u8
	ca_der:     [2048]u8
	ca_len:     usize
	leaf_der:   [2048]u8
	leaf_len:   usize
	roots_ders: [1]u64
	roots_lens: [1]u64
	srv_conn:   tls.TlsConn
	cli_conn:   tls.TlsConn
	tx_20k:     [20000]u8
	srv_stack:  [131072]u8
end

region text

function _eq_bytes(a: *const u8, b: *const u8, n: usize): bool
	local i: usize = 0
	while i < n do
		if a[i] ~= b[i] then
			return false
		end
		i += 1
	end
	return true
end

function _srv_entry(arg: *u8)
	local st: *TestState = arg as *TestState
	st.srv_rc = -100

	local cfd: i64 = net.tcp_accept(st.listen_fd, 0)
	if cfd < 0 then
		st.srv_rc = -101
		return
	end

	local alpn_str: *const u8 = "h2,http/1.1"
	local scfg: tls.TlsServerConfig
	scfg.cert_der = &st.leaf_der[0]
	scfg.cert_len = st.leaf_len
	scfg.priv32 = &st.leaf_priv[0]
	scfg.pub_ptr = &st.leaf_pub[0]
	scfg.key_type = 2 // X509_KEY_P256
	scfg.alpn = alpn_str
	scfg.alpn_len = 11
	scfg.min_version = tls.VERSION_TLS12
	scfg.max_version = tls.VERSION_TLS13
	scfg.extra_cert_der = 0 as *const u8
	scfg.extra_cert_len = 0

	local rc: i64 = tls.server_accept_fd(&st.srv_conn, cfd as i32, &scfg)
	if rc ~= tls.OK then
		local _ = net.close(cfd as i32)
		st.srv_rc = -102
		return
	end

	st.srv_ver = tls.negotiated_version(&st.srv_conn)
	local an: usize = tls.negotiated_alpn(&st.srv_conn, &st.srv_alpn[0], 16)
	st.srv_alpn_n = an as u32

	// Receive 20,000 bytes 37 bytes at a time to thoroughly test read_pending + multi-record framing!
	local chunk: [37]u8
	local total: usize = 0
	while total < 20000 do
		local want: usize = 37
		if (20000 - total) < want then
			want = 20000 - total
		end
		local n: isize = tls.recv(&st.srv_conn, &chunk[0], want)
		if n <= 0 then
			tls.close(&st.srv_conn)
			local _ = net.close(cfd as i32)
			st.srv_rc = -103
			return
		end
		local j: usize = 0
		while j < (n as usize) do
			local idx: usize = total + j
			local expected: u8 = ((idx * 31 + 17) & 0xFF) as u8
			if chunk[j] ~= expected then
				tls.close(&st.srv_conn)
				local _ = net.close(cfd as i32)
				st.srv_rc = -104
				return
			end
			j += 1
		end
		total += n as usize
	end

	local reply: *const u8 = "SERVER_20KB_OK"
	local sw: isize = tls.send(&st.srv_conn, reply, 14)
	if sw ~= 14 then
		tls.close(&st.srv_conn)
		local _ = net.close(cfd as i32)
		st.srv_rc = -105
		return
	end

	tls.close(&st.srv_conn)
	local _ = net.close(cfd as i32)
	st.srv_rc = 0
end

export function run_selftest(st: *TestState): i64
	// 1. Mint native P-256 Root CA + Leaf cert via std/crypto/pki.hydro (ZERO openssl!)
	local i: usize = 0
	while i < 32 do
		st.ca_priv[i] = ((i + 1) * 7) as u8
		st.leaf_priv[i] = ((i + 1) * 13) as u8
		i += 1
	end
	if not pki.keygen_p256(&st.ca_priv[0], &st.ca_pub[0]) then
		return 1
	end
	if not pki.keygen_p256(&st.leaf_priv[0], &st.leaf_pub[0]) then
		return 2
	end

	local now_u: i64 = 1770000000
	local ca_cn: *const u8 = "Sapphire Test Root"
	local leaf_cn: *const u8 = "localhost"

	local p_ca: pki.CertParams
	p_ca.serial = 1
	p_ca.not_before = now_u - 86400
	p_ca.not_after = now_u + 86400 * 365
	p_ca.subject_cn = ca_cn
	p_ca.subject_cn_len = 18
	p_ca.issuer_cn = ca_cn
	p_ca.issuer_cn_len = 18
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
	if ca_n <= 0 then
		return 3
	end
	st.ca_len = ca_n as usize

	local p_leaf: pki.CertParams
	p_leaf.serial = 2
	p_leaf.not_before = now_u - 86400
	p_leaf.not_after = now_u + 86400 * 365
	p_leaf.subject_cn = leaf_cn
	p_leaf.subject_cn_len = 9
	p_leaf.issuer_cn = ca_cn
	p_leaf.issuer_cn_len = 18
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
	if leaf_n <= 0 then
		return 4
	end
	st.leaf_len = leaf_n as usize

	st.roots_ders[0] = (&st.ca_der[0]) as u64
	st.roots_lens[0] = st.ca_len as u64

	// 2. Negative check: fail-closed with ERR_CA when roots_count == 0 and verify_flags == VERIFY_NONE
	local bad_cfg: tls.TlsConfig
	tls.config_default(&bad_cfg)
	bad_cfg.now_unix = now_u
	local bad_rc: i64 = tls.connect_tcp(&st.cli_conn, "127.0.0.1", 443, &bad_cfg)
	if bad_rc ~= tls.ERR_CA then
		return 5
	end

	// 3. Listen on 127.0.0.1 ephemeral port
	local lfd: i64 = net.tcp_listen(0x0100007F, 0, 8)
	if lfd < 0 then
		return 6
	end
	local port_i: i64 = net.local_port(lfd)
	if port_i <= 0 then
		local _ = net.close(lfd as i32)
		return 7
	end
	st.listen_fd = lfd
	st.port = port_i as u16

	// 4. Spawn server thread
	local sdesc: thr.ThreadStack
	sdesc.base = (&st.srv_stack[0]) as u64
	sdesc.size = 131072
	local t: thr.Thread
	if thr.spawn_thread(&t, _srv_entry as *const u8, st as *u8, &sdesc) < 0 then
		local _ = net.close(lfd as i32)
		return 8
	end

	// 5. Connect client via tls.connect_tcp with ALPN "h2,http/1.1"
	local cfg: tls.TlsConfig
	tls.config_default(&cfg)
	cfg.sni = "localhost"
	cfg.sni_len = 9
	cfg.alpn = "h2,http/1.1"
	cfg.alpn_len = 11
	cfg.roots_ders = &st.roots_ders[0]
	cfg.roots_lens = &st.roots_lens[0]
	cfg.roots_count = 1
	cfg.now_unix = now_u

	local rc: i64 = tls.connect_tcp(&st.cli_conn, "127.0.0.1", st.port, &cfg)
	if rc ~= tls.OK then
		thr.join_thread(&t)
		net.close(lfd as i32)
		return 10
	end

	if tls.negotiated_version(&st.cli_conn) ~= tls.VERSION_TLS13 then
		tls.close(&st.cli_conn)
		thr.join_thread(&t)
		net.close(lfd as i32)
		return 11
	end

	local alpn_out: [16]u8
	local alpn_n: usize = tls.negotiated_alpn(&st.cli_conn, &alpn_out[0], 16)
	if alpn_n ~= 2 or not _eq_bytes(&alpn_out[0], "h2", 2) then
		tls.close(&st.cli_conn)
		thr.join_thread(&t)
		net.close(lfd as i32)
		return 12
	end

	// 6. Send 20,000 bytes (> 16 KiB single TLS record -> auto-chunked by tls.send)
	local k: usize = 0
	while k < 20000 do
		st.tx_20k[k] = ((k * 31 + 17) & 0xFF) as u8
		k += 1
	end
	local sw: isize = tls.send(&st.cli_conn, &st.tx_20k[0], 20000)
	if sw ~= 20000 then
		tls.close(&st.cli_conn)
		thr.join_thread(&t)
		net.close(lfd as i32)
		return 13
	end

	// 7. Receive 14-byte server reply in 5-byte chunks (exercises client read_pending too)
	local rbuf: [32]u8
	local rgot: usize = 0
	while rgot < 14 do
		local rwant: usize = 5
		if (14 - rgot) < rwant then
			rwant = 14 - rgot
		end
		local rn: isize = tls.recv(&st.cli_conn, &rbuf[rgot], rwant)
		if rn <= 0 then
			tls.close(&st.cli_conn)
			thr.join_thread(&t)
			net.close(lfd as i32)
			return 14
		end
		rgot += rn as usize
	end
	if not _eq_bytes(&rbuf[0], "SERVER_20KB_OK", 14) then
		tls.close(&st.cli_conn)
		thr.join_thread(&t)
		net.close(lfd as i32)
		return 15
	end

	tls.close(&st.cli_conn)
	thr.join_thread(&t)
	net.close(lfd as i32)

	if st.srv_rc ~= 0 then
		return 20
	end
	if st.srv_ver ~= tls.VERSION_TLS13 then
		return 21
	end
	if st.srv_alpn_n ~= 2 or not _eq_bytes(&st.srv_alpn[0], "h2", 2) then
		return 22
	end
	return 0
end

end
HYDRO_EOF

"$HYDRO" compile --reproducible "$TMP/self_test.hydro" -o "$TMP/self_test.asm"

cat > "$TMP/self_main.asm" <<MAIN_EOF
import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/parse/asn1.hydro" as asn1
import "std/parse/pem.hydro" as pem
import "std/enc/codec.hydro" as codec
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
import "std/net/tls13_record.hydro" as rec
import "std/net/tls13.hydro" as tls13
import "std/net/tls12.hydro" as tls12
import "std/net/ca_bundle.hydro" as ca
import "std/net/tls.hydro" as tls
import "std/os/fs.asm" as osfs
import "std/os/net.asm" as net
import "std/os/poll.asm" as poll
import "std/os/time.asm" as otime
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "$TMP/self_test.asm" as stest

org 0x400000
ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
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
emit stest.rodata

align 16
emit asn1.text
emit pem.text
emit codec.text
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
emit rec.text
emit tls13.text
emit tls12.text
emit ca.text
emit osfs.text
emit net.text
emit poll.text
emit otime.text
emit sync.text
emit thr.text
emit linux.text
emit tls.text
emit stest.text

align 16
_start:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		addr.near @a0, g_state
		invoke stest.run_selftest
		a0 = rv
		invoke linux.exit
	end

text_end:
align 4096
rw_start:
file_end:
align 16
g_state:
mem_end = g_state + stest.TestState.SIZE
MAIN_EOF

for tgt in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/self_main.asm" -o "$TMP/self_${tgt}"
    chmod +x "$TMP/self_${tgt}"
done

run_x64 "$TMP/self_sysv_x64"
echo "PASS: sysv_x64 native PKI self-to-self (TLS 1.3 + ALPN h2 + 20KB / 37B chunked recv + ERR_CA)"

if [ "$A64_CAN_RUN" -eq 1 ]; then
    run_a64 "$TMP/self_aapcs64"
    echo "PASS: aapcs64 QEMU native PKI self-to-self (TLS 1.3 + ALPN h2 + 20KB / 37B chunked recv + ERR_CA)"
else
    echo "SKIP: aapcs64 QEMU not available"
fi

echo "=== 4. Live OpenSSL Interop (TLS 1.3 + ALPN h2 AND Automatic TLS 1.3 -> TLS 1.2 Fallback) ==="
if ! command -v openssl >/dev/null 2>&1; then
    echo "FAIL: openssl required for live interop tests"
    exit 1
fi
echo "OpenSSL version: $(openssl version)"

mkdir -p "$TMP/certs" "$TMP/www"
printf 'SAPPHIRE_TLS_UNIFIED_OK\n' > "$TMP/www/index.txt"

openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/certs/srv.key" >/dev/null 2>&1
openssl req -new -x509 -sha256 -key "$TMP/certs/srv.key" -days 30 -subj "/CN=localhost" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,digitalSignature,keyCertSign" \
    -addext "extendedKeyUsage=serverAuth" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
    -out "$TMP/certs/srv.pem" >/dev/null 2>&1
openssl x509 -in "$TMP/certs/srv.pem" -outform DER -out "$TMP/certs/srv.der" >/dev/null 2>&1

NOW_UNIX=$(date +%s)
CA_DER_LEN=$(wc -c < "$TMP/certs/srv.der")
PORT_13=$(pick_port)
PORT_12=$(pick_port)

cat > "$TMP/live_client.hydro" <<LIVE_HYDRO_EOF
module_version 1, 0, 0

import "std/net/tls.hydro" as tls

export struct LiveState
	conn:       tls.TlsConn
	roots_ders: [1]u64
	roots_lens: [1]u64
	rx_buf:     [4096]u8
end

region text

function _contains(hay: *const u8, hlen: usize, needle: *const u8, nlen: usize): bool
	if nlen == 0 or nlen > hlen then
		return false
	end
	local i: usize = 0
	local limit: usize = hlen - nlen + 1
	while i < limit do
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
			return true
		end
		i += 1
	end
	return false
end

export function run_live_13(st: *LiveState, ca_der: *const u8, ca_len: usize, port: u16, now_u: i64): i64
	st.roots_ders[0] = ca_der as u64
	st.roots_lens[0] = ca_len as u64

	local cfg: tls.TlsConfig
	tls.config_default(&cfg)
	cfg.sni = "localhost"
	cfg.sni_len = 9
	cfg.alpn = "h2,http/1.1"
	cfg.alpn_len = 11
	cfg.roots_ders = &st.roots_ders[0]
	cfg.roots_lens = &st.roots_lens[0]
	cfg.roots_count = 1
	cfg.now_unix = now_u
	cfg.min_version = tls.VERSION_TLS13
	cfg.max_version = tls.VERSION_TLS13

	local rc: i64 = tls.connect_tcp(&st.conn, "127.0.0.1", port, &cfg)
	if rc ~= tls.OK then
		return 100 - rc
	end
	if tls.negotiated_version(&st.conn) ~= tls.VERSION_TLS13 then
		tls.close(&st.conn)
		return 31
	end
	local alpn_out: [16]u8
	local an: usize = tls.negotiated_alpn(&st.conn, &alpn_out[0], 16)
	if an ~= 2 or alpn_out[0] ~= 104 or alpn_out[1] ~= 50 then
		tls.close(&st.conn)
		return 32
	end

	local req: *const u8 = "GET /index.txt HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
	local sw: isize = tls.send(&st.conn, req, 61)
	if sw ~= 61 then
		tls.close(&st.conn)
		return 33
	end

	local got: usize = 0
	while got < 4096 do
		local n: isize = tls.recv(&st.conn, &st.rx_buf[got], 4096 - got)
		if n <= 0 then
			break
		end
		got += n as usize
	end
	tls.close(&st.conn)

	if not _contains(&st.rx_buf[0], got, "SAPPHIRE_TLS_UNIFIED_OK", 23) then
		return 34
	end
	return 0
end

export function run_live_12_fallback(st: *LiveState, ca_der: *const u8, ca_len: usize, port: u16, now_u: i64): i64
	st.roots_ders[0] = ca_der as u64
	st.roots_lens[0] = ca_len as u64

	local cfg: tls.TlsConfig
	tls.config_default(&cfg)
	cfg.sni = "localhost"
	cfg.sni_len = 9
	cfg.roots_ders = &st.roots_ders[0]
	cfg.roots_lens = &st.roots_lens[0]
	cfg.roots_count = 1
	cfg.now_unix = now_u
	cfg.min_version = tls.VERSION_TLS12
	cfg.max_version = tls.VERSION_TLS13

	// Server only speaks TLS 1.2 -> connect_tcp must try TLS 1.3 and automatically fall back to TLS 1.2!
	local rc: i64 = tls.connect_tcp(&st.conn, "127.0.0.1", port, &cfg)
	if rc ~= tls.OK then
		return 150 - rc
	end
	if tls.negotiated_version(&st.conn) ~= tls.VERSION_TLS12 then
		tls.close(&st.conn)
		return 41
	end

	local req: *const u8 = "GET /index.txt HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
	local sw: isize = tls.send(&st.conn, req, 61)
	if sw ~= 61 then
		tls.close(&st.conn)
		return 42
	end

	local got: usize = 0
	while got < 4096 do
		local n: isize = tls.recv(&st.conn, &st.rx_buf[got], 4096 - got)
		if n <= 0 then
			break
		end
		got += n as usize
	end
	tls.close(&st.conn)

	if not _contains(&st.rx_buf[0], got, "SAPPHIRE_TLS_UNIFIED_OK", 23) then
		return 43
	end
	return 0
end

end
LIVE_HYDRO_EOF

"$HYDRO" compile --reproducible "$TMP/live_client.hydro" -o "$TMP/live_client.asm"

python3 - "$TMP/certs/srv.der" "$TMP/ca_der.inc" <<'PYDER_EOF'
import sys
data = open(sys.argv[1], "rb").read()
with open(sys.argv[2], "w") as f:
    f.write("align 8\nCA_DER:\n")
    for i in range(0, len(data), 16):
        f.write("\tbyte " + ", ".join(f"0x{b:02x}" for b in data[i:i+16]) + "\n")
    f.write(f"CA_DER_LEN = {len(data)}\n")
PYDER_EOF

cat > "$TMP/live_main.asm" <<LIVE_MAIN_EOF
import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/parse/asn1.hydro" as asn1
import "std/parse/pem.hydro" as pem
import "std/enc/codec.hydro" as codec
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
import "std/net/tls13_record.hydro" as rec
import "std/net/tls13.hydro" as tls13
import "std/net/tls12.hydro" as tls12
import "std/net/ca_bundle.hydro" as ca
import "std/net/tls.hydro" as tls
import "std/os/fs.asm" as osfs
import "std/os/net.asm" as net
import "std/os/poll.asm" as poll
import "std/os/time.asm" as otime
import "$TMP/live_client.asm" as lc

org 0x400000
ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
$(cat "$TMP/ca_der.inc")
align 8
g_now_unix:
	qword $NOW_UNIX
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
emit codec.rodata
emit lc.rodata

align 16
emit asn1.text
emit pem.text
emit codec.text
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
emit rec.text
emit tls13.text
emit tls12.text
emit ca.text
emit osfs.text
emit net.text
emit poll.text
emit otime.text
emit linux.text
emit tls.text
emit lc.text

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, rv @ abi.ret0
		// 1. Live OpenSSL TLS 1.3 + ALPN h2
		addr.near @a0, g_live
		addr.near @a1, CA_DER
		a2 = $CA_DER_LEN
		a3 = $PORT_13
		addr.near @a4, g_now_unix
		a4 = mem64[a4]
		invoke lc.run_live_13
		if rv ~= 0 then
			a0 = rv
			invoke linux.exit
		end
		// 2. Live OpenSSL TLS 1.2 automatic fallback
		addr.near @a0, g_live
		addr.near @a1, CA_DER
		a2 = $CA_DER_LEN
		a3 = $PORT_12
		addr.near @a4, g_now_unix
		a4 = mem64[a4]
		invoke lc.run_live_12_fallback
		a0 = rv
		invoke linux.exit
	end

text_end:
align 4096
rw_start:
file_end:
align 16
g_live:
mem_end = g_live + lc.LiveState.SIZE
LIVE_MAIN_EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/live_main.asm" -o "$TMP/live_x64"
chmod +x "$TMP/live_x64"

(cd "$TMP/www" && exec openssl s_server -accept "127.0.0.1:${PORT_13}" \
    -cert "$TMP/certs/srv.pem" -key "$TMP/certs/srv.key" \
    -tls1_3 -alpn h2 -WWW >"$TMP/s13.log" 2>&1) &
PID13=$!
BG_PIDS+=("$PID13")

(cd "$TMP/www" && exec openssl s_server -accept "127.0.0.1:${PORT_12}" \
    -cert "$TMP/certs/srv.pem" -key "$TMP/certs/srv.key" \
    -tls1_2 -WWW >"$TMP/s12.log" 2>&1) &
PID12=$!
BG_PIDS+=("$PID12")

if ! wait_listen_port "$PORT_13"; then
    cat "$TMP/s13.log" || true
    echo "FAIL: openssl s_server -tls1_3 failed to listen on $PORT_13"
    exit 1
fi
if ! wait_listen_port "$PORT_12"; then
    cat "$TMP/s12.log" || true
    echo "FAIL: openssl s_server -tls1_2 failed to listen on $PORT_12"
    exit 1
fi

RC=0
run_x64 "$TMP/live_x64" || RC=$?
if [ "$RC" -ne 0 ]; then
    echo "FAIL: live OpenSSL interop client exited with $RC"
    echo "--- s13.log ---"
    cat "$TMP/s13.log" || true
    echo "--- s12.log ---"
    cat "$TMP/s12.log" || true
    exit 1
fi

stop_bg "$PID13"
stop_bg "$PID12"
echo "PASS: Live OpenSSL TLS 1.3 + ALPN h2 AND automatic TLS 1.3 -> AEAD-only TLS 1.2 fallback"
echo "ALL TESTS PASSED: tests/test_std_tls_unified.sh"
