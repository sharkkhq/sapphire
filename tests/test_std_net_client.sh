#!/usr/bin/env bash
# tests/test_std_net_client.sh — Dual-Arch (sysv_x64 + aapcs64) Unified HTTP/1.0, HTTP/1.1, HTTP/2 & HTTP/3 Client Suite
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/test_common.sh"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_net_client.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_net_client.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import Check (sysv_x64 & aapcs64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/net/client.asm" as client
EOF

for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	SZ="$(wc -c < "$TMP/imp_${tgt}.bin")"
	if [ "$SZ" -ne 0 ]; then
		echo "FAIL: std/net/client.asm import-only emitted $SZ bytes on $tgt (expected 0)"
		exit 1
	fi
	echo "PASS: import-only emits 0 bytes on $tgt"
done

echo "=== 2. Strict Dual-Target Contract, Pin-Safe, Lint & Format Check ==="
if ! OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt --failures-only std/net/client.asm 2>&1); then
	echo "$OUT"
	echo "FAIL: sapphire check rejected std/net/client.asm"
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

echo "=== 3. Dual-Arch End-to-End cURL Composition Suite (HTTP/1.1+gzip+302+Cookie+Auth-Strip, HTTPS+H2, HTTP/3+QUIC) ==="
cat > "$TMP/client_e2e.hydro" <<'HYDRO_EOF'
module_version 1, 0, 0

import "std/mem.asm" as mem
import "std/os/net.asm" as net
import "std/os/time.asm" as otime
import "std/os/thread.asm" as thr
import "std/crypto/random.asm" as rng
import "std/crypto/pki.asm" as pki
import "std/compress/gzip.asm" as gzip
import "std/net/udp.asm" as udp
import "std/net/tls.asm" as tls
import "std/net/http.asm" as http
import "std/net/http2.asm" as http2
import "std/net/quic.asm" as quic
import "std/net/http3.asm" as http3
import "std/net/http_util.asm" as hu
import "std/net/client.asm" as client

export struct E2EState
	// Shared PKI certs (minted natively via std/crypto/pki.asm)
	ca_priv:    [32]u8
	ca_pub:     [65]u8
	_pad0:      [7]u8
	leaf_priv:  [32]u8
	leaf_pub:   [65]u8
	_pad1:      [7]u8
	ca_der:     [2048]u8
	ca_len:     usize
	leaf_der:   [2048]u8
	leaf_len:   usize
	roots_ders: [1]u64
	roots_lens: [1]u64

	// Server sockets & ports
	lfd_h1_gz:  i64
	port_h1_gz: u16
	port_rd_a:  u16
	port_rd_b:  u16
	port_h2:    u16
	lfd_rd_a:   i64
	lfd_rd_b:   i64
	lfd_h2:     i64
	udp_h3:     udp.UdpSocket
	port_h3:    u16
	_pad2:      u16
	srv_rc_gz:  i64
	srv_rc_rda: i64
	srv_rc_rdb: i64
	srv_rc_h2:  i64
	srv_rc_h3:  i64

	// Server workspaces
	srv_tls:    tls.TlsConn
	srv_h2:     http2.H2Conn
	srv_quic:   quic.QuicConn
	srv_h3:     http3.H3Conn
	srv_rx:     [16384]u8
	srv_tx:     [16384]u8
	srv_hdrs:   [32]http3.H3Header

	// Client workspaces
	jar:        hu.CookieJar
	scratch:    client.FetchScratch
	body_buf:   [8192]u8
	hdr_buf:    [4096]u8

	// Thread stacks
	stk_a:      [131072]u8
	stk_b:      [131072]u8
end

region text

function _close_fd(fd: i64)
	local rc: i32 = net.close(fd as i32)
	if rc < 0 then
		return
	end
end

function _join_thr(t: *thr.Thread)
	local rc: i64 = thr.join_thread(t)
	if rc < 0 then
		return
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

function _put_bytes(dst: *u8, pos: usize, src: *const u8, n: usize): usize
	if n > 0 then
		mem.copy(&dst[pos], src, n)
	end
	return pos + n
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

function _read_http1_req(fd: i64, buf: *u8, cap: usize): usize
	local got: usize = 0
	while got < cap do
		local n: isize = net.recv_some(fd, &buf[got], cap - got)
		if n <= 0 then
			break
		end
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

// ---- Server 1a: HTTP/1.1 gzip + Alt-Svc ----

function _srv_h1_gz(arg: *u8)
	local st: *E2EState = arg as *E2EState
	st.srv_rc_gz = -1
	local cfd: i64 = net.tcp_accept(st.lfd_h1_gz, 0)
	if cfd < 0 then st.srv_rc_gz = -2; return end

	local rn: usize = _read_http1_req(cfd, &st.srv_rx[0], 4096)
	if rn == 0 then _close_fd(cfd); st.srv_rc_gz = -3; return end

	local plain: *const u8 = "Hello from Sapphire unified HTTP/1.1 gzip server!"
	local gz_buf: [512]u8
	local gz_len: isize = gzip.compress(plain, 49, &gz_buf[0], 512)
	if gz_len <= 0 then _close_fd(cfd); st.srv_rc_gz = -4; return end

	local p: usize = 0
	p = _put_bytes(&st.srv_tx[0], p, "HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nAlt-Svc: h3=\":443\"; ma=3600\r\nContent-Length: ", 86)
	p = _put_u64(&st.srv_tx[0], p, gz_len as u64)
	p = _put_bytes(&st.srv_tx[0], p, "\r\nConnection: close\r\n\r\n", 23)
	p = _put_bytes(&st.srv_tx[0], p, &gz_buf[0], gz_len as usize)

	local sn: isize = net.send_all(cfd, &st.srv_tx[0], p)
	if sn < 0 then _close_fd(cfd); st.srv_rc_gz = -5; return end
	_close_fd(cfd)
	st.srv_rc_gz = 0
end

// ---- Server 1b-A: 302 cross-origin redirect + Set-Cookie + verifies Authorization present ----

function _srv_rd_a(arg: *u8)
	local st: *E2EState = arg as *E2EState
	st.srv_rc_rda = -1
	local cfd: i64 = net.tcp_accept(st.lfd_rd_a, 0)
	if cfd < 0 then st.srv_rc_rda = -2; return end

	local rn: usize = _read_http1_req(cfd, &st.srv_rx[0], 4096)
	local hr: http.HttpRequest
	if http.parse_request(&st.srv_rx[0], rn, &hr) ~= http.HTTP_OK then
		_close_fd(cfd)
		st.srv_rc_rda = -3
		return
	end
	// Verify Authorization header WAS sent to original origin
	local aval, alen = http.find_header(&st.srv_rx[0], hr.hdr_end as usize, "Authorization", 13)
	if alen ~= 16 or not _eq(aval, "Bearer secret123", 16) then
		_close_fd(cfd)
		st.srv_rc_rda = -4
		return
	end

	local p: usize = 0
	p = _put_bytes(&st.srv_tx[0], p, "HTTP/1.1 302 Found\r\nSet-Cookie: sid=saph42; Path=/\r\nLocation: http://127.0.0.1:", 79)
	p = _put_u64(&st.srv_tx[0], p, st.port_rd_b as u64)
	p = _put_bytes(&st.srv_tx[0], p, "/target\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", 49)
	local sn: isize = net.send_all(cfd, &st.srv_tx[0], p)
	if sn < 0 then _close_fd(cfd); st.srv_rc_rda = -5; return end
	_close_fd(cfd)
	st.srv_rc_rda = 0
end

// ---- Server 1b-B: redirect target; verifies Cookie echoed AND Authorization stripped ----

function _srv_rd_b(arg: *u8)
	local st: *E2EState = arg as *E2EState
	st.srv_rc_rdb = -1
	local cfd: i64 = net.tcp_accept(st.lfd_rd_b, 0)
	if cfd < 0 then st.srv_rc_rdb = -2; return end

	local rx_b: [4096]u8
	local rn: usize = _read_http1_req(cfd, &rx_b[0], 4096)
	local hr: http.HttpRequest
	if http.parse_request(&rx_b[0], rn, &hr) ~= http.HTTP_OK then
		_close_fd(cfd)
		st.srv_rc_rdb = -3
		return
	end
	// Verify Cookie header echoed
	local cval, clen = http.find_header(&rx_b[0], hr.hdr_end as usize, "Cookie", 6)
	if clen ~= 10 or not _eq(cval, "sid=saph42", 10) then
		_close_fd(cfd)
		st.srv_rc_rdb = -4
		return
	end
	// Verify Authorization header was STRIPPED on cross-origin redirect!
	local ap_ign, alen = http.find_header(&rx_b[0], hr.hdr_end as usize, "Authorization", 13)
	if alen ~= 0 then
		_close_fd(cfd)
		st.srv_rc_rdb = -5
		return
	end

	local resp: *const u8 = "HTTP/1.1 200 OK\r\nContent-Length: 14\r\nConnection: close\r\n\r\nREDIRECT_OK_42"
	local sn: isize = net.send_all(cfd, resp, 72)
	if sn < 0 then _close_fd(cfd); st.srv_rc_rdb = -6; return end
	_close_fd(cfd)
	st.srv_rc_rdb = 0
end

// ---- Server 2: HTTPS + HTTP/2 (ALPN "h2,http/1.1") ----

function _srv_h2_entry(arg: *u8)
	local st: *E2EState = arg as *E2EState
	st.srv_rc_h2 = -1
	local cfd: i64 = net.tcp_accept(st.lfd_h2, 0)
	if cfd < 0 then st.srv_rc_h2 = -2; return end

	local scfg: tls.TlsServerConfig
	scfg.cert_der = &st.leaf_der[0]
	scfg.cert_len = st.leaf_len
	scfg.priv32 = &st.leaf_priv[0]
	scfg.pub_ptr = &st.leaf_pub[0]
	scfg.key_type = pki.KEY_P256
	scfg.alpn = "h2,http/1.1"
	scfg.alpn_len = 11
	scfg.min_version = tls.VERSION_TLS13
	scfg.max_version = tls.VERSION_TLS13
	scfg.extra_cert_der = 0 as *const u8
	scfg.extra_cert_len = 0

	if tls.server_accept_fd(&st.srv_tls, cfd as i32, &scfg) ~= tls.OK then
		local _ = net.close(cfd as i32)
		st.srv_rc_h2 = -3
		return
	end

	http2.server_init(&st.srv_h2)
	local sn: isize = http2.start(&st.srv_h2, &st.srv_tx[0], 16384)
	if sn <= 0 or tls.send(&st.srv_tls, &st.srv_tx[0], sn as usize) ~= sn then
		tls.close(&st.srv_tls)
		local _ = net.close(cfd as i32)
		st.srv_rc_h2 = -4
		return
	end

	local rx_len: usize = 0
	local replied: bool = false
	while not replied do
		local rn: isize = tls.recv(&st.srv_tls, &st.srv_rx[rx_len], 16384 - rx_len)
		if rn <= 0 then
			break
		end
		rx_len += rn as usize
		while rx_len > 0 and (not replied) do
			local ev: http2.H2Event
			local consumed, tx_out = http2.feed(&st.srv_h2, &st.srv_rx[0], rx_len, &st.srv_tx[0], 16384, &ev)
			if tx_out > 0 then
				local _ = tls.send(&st.srv_tls, &st.srv_tx[0], tx_out as usize)
			end
			if consumed <= 0 then
				break
			end
			local c_sz: usize = consumed as usize
			if c_sz < rx_len then
				mem.move(&st.srv_rx[0], &st.srv_rx[c_sz], rx_len - c_sz)
			end
			rx_len -= c_sz

			if ev.kind == http2.EV_HEADERS then
				local body: *const u8 = "HELLO_FROM_H2_SERVER"
				local rn2: isize = http2.send_response(&st.srv_h2, ev.stream_id, 200, 0 as *const http2.H2Header, 0, body, 20, &st.srv_tx[0], 16384)
				if rn2 > 0 then
					local _ = tls.send(&st.srv_tls, &st.srv_tx[0], rn2 as usize)
					replied = true
					st.srv_rc_h2 = 0
				end
			end
		end
	end

	tls.close(&st.srv_tls)
	local _ = net.close(cfd as i32)
end

// ---- Server 3: HTTP/3 over QUIC v1 + UDP ----

function _srv_h3_entry(arg: *u8)
	local st: *E2EState = arg as *E2EState
	st.srv_rc_h3 = -1

	local seed32: [32]u8
	if rng.fill_bytes(&seed32[0], 32) ~= 0 then st.srv_rc_h3 = -2; return end

	local alpn_wire: [3]u8
	alpn_wire[0] = 2
	alpn_wire[1] = 104 // 'h'
	alpn_wire[2] = 51  // '3'

	local qcfg: quic.QuicServerCfg
	mem.set((&qcfg) as *u8, 0, sizeof(quic.QuicServerCfg))
	qcfg.tls_cfg.cert_der = (&st.leaf_der[0]) as u64
	qcfg.tls_cfg.cert_len = st.leaf_len as u64
	qcfg.tls_cfg.priv32 = (&st.leaf_priv[0]) as u64
	qcfg.tls_cfg.pub_ptr = (&st.leaf_pub[0]) as u64
	qcfg.tls_cfg.seed32 = (&seed32[0]) as u64
	qcfg.tls_cfg.key_type = pki.KEY_P256
	qcfg.tls_cfg.alpn_ptr = (&alpn_wire[0]) as u64
	qcfg.tls_cfg.alpn_len = 3
	qcfg.max_idle_timeout_ms = 10000
	qcfg.initial_max_data = 65536
	qcfg.initial_max_stream_data = 32768
	qcfg.initial_max_streams_bidi = 16
	qcfg.initial_max_streams_uni = 16

	if not quic.server_init(&st.srv_quic, &qcfg) then
		st.srv_rc_h3 = -3
		return
	end
	http3.server_init(&st.srv_h3)

	local peer: udp.UdpAddr
	local have_peer: bool = false
	local dgram: [2048]u8
	local req_buf_len: usize = 0
	local req_fin: u8 = 0
	local replied: bool = false

	local start_ms: u64 = otime.clock_monotonic_ns() / 1000000
	local deadline_ms: u64 = start_ms + 8000

	while true do
		local now_ms: u64 = otime.clock_monotonic_ns() / 1000000
		if now_ms >= deadline_ms then
			break
		end

		if have_peer then
			local it: usize = 0
			while it < 16 do
				local tn: isize = quic.poll_tx(&st.srv_quic, now_ms, &dgram[0], 2048)
				if tn <= 0 then break end
				local _ = udp.send_to(&st.udp_h3, &peer, &dgram[0], tn as usize)
				it += 1
			end
		end

		if quic.is_established(&st.srv_quic) and (not replied) then
			local sr: isize = quic.stream_read(&st.srv_quic, 0, &st.srv_rx[req_buf_len], 16384 - req_buf_len, &req_fin)
			if sr > 0 then
				req_buf_len += sr as usize
			end
			if req_fin ~= 0 and req_buf_len > 0 then
				local msg: http3.H3Message
				local drc: i64 = http3.decode_request_stream(&st.srv_h3, &st.srv_rx[0], req_buf_len, &msg, &st.srv_hdrs[0], 32, &st.srv_tx[0], 8192)
				if drc < 0 then
					st.srv_rc_h3 = -4
					return
				end
				local body: *const u8 = "HELLO_FROM_H3_QUIC_SERVER"
				local en: isize = http3.encode_response(&st.srv_h3, 200, 0 as *const http3.H3Header, 0, body, 25, &st.srv_tx[0], 16384)
				if en <= 0 then
					st.srv_rc_h3 = -5
					return
				end
				local wn: isize = quic.stream_write(&st.srv_quic, 0, &st.srv_tx[0], en as usize, true)
				if wn < 0 then
					st.srv_rc_h3 = -6
					return
				end
				replied = true
				st.srv_rc_h3 = 0
				// Immediately flush response packets
				local t2: u64 = otime.clock_monotonic_ns() / 1000000
				local it2: usize = 0
				while it2 < 16 do
					local tn2: isize = quic.poll_tx(&st.srv_quic, t2, &dgram[0], 2048)
					if tn2 <= 0 then break end
					local _ = udp.send_to(&st.udp_h3, &peer, &dgram[0], tn2 as usize)
					it2 += 1
				end
			end
		end

		if quic.is_closed(&st.srv_quic) then
			break
		end

		local from: udp.UdpAddr
		local rn: isize = udp.recv_from_timeout(&st.udp_h3, &dgram[0], 2048, &from, 50)
		local after_ms: u64 = otime.clock_monotonic_ns() / 1000000
		if rn > 0 then
			if not have_peer then
				mem.copy((&peer) as *u8, (&from) as *const u8, sizeof(udp.UdpAddr))
				have_peer = true
			end
			local _ = quic.feed_rx(&st.srv_quic, after_ms, &dgram[0], rn as usize)
		elseif rn == (udp.ERR_TIMEOUT as isize) then
			if replied then
				// Client may already have finished and closed
				break
			end
			quic.on_timeout(&st.srv_quic, after_ms)
		end
	end
end

// ---- Main E2E Test Entry ----

export function run_e2e(st: *E2EState): i64
	// 0. Mint native P-256 Root CA + Leaf cert (SAN IP 127.0.0.1 + DNS localhost)
	local i: usize = 0
	while i < 32 do
		st.ca_priv[i] = ((i + 1) * 11) as u8
		st.leaf_priv[i] = ((i + 1) * 19) as u8
		i += 1
	end
	if not pki.keygen_p256(&st.ca_priv[0], &st.ca_pub[0]) then return 1 end
	if not pki.keygen_p256(&st.leaf_priv[0], &st.leaf_pub[0]) then return 2 end

	local now_u: i64 = 1770000000
	local ca_cn: *const u8 = "Sapphire Client CA"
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
	if ca_n <= 0 then return 3 end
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
	if leaf_n <= 0 then return 4 end
	st.leaf_len = leaf_n as usize

	st.roots_ders[0] = (&st.ca_der[0]) as u64
	st.roots_lens[0] = st.ca_len as u64

	// =========================================================================
	// TEST 1a: HTTP/1.1 plain TCP + gzip auto-decompression + Alt-Svc
	// =========================================================================
	st.lfd_h1_gz = net.tcp_listen(0x0100007F, 0, 8)
	if st.lfd_h1_gz < 0 then return 10 end
	st.port_h1_gz = net.local_port(st.lfd_h1_gz) as u16

	local sd_a: thr.ThreadStack
	sd_a.base = (&st.stk_a[0]) as u64
	sd_a.size = 131072
	local t_gz: thr.Thread
	if thr.spawn_thread(&t_gz, _srv_h1_gz as *const u8, st as *u8, &sd_a) < 0 then return 11 end

	local ubuf: [128]u8
	local ulen: usize = _put_bytes(&ubuf[0], 0, "http://127.0.0.1:", 17)
	ulen = _put_u64(&ubuf[0], ulen, st.port_h1_gz as u64)
	ulen = _put_bytes(&ubuf[0], ulen, "/gz", 3)

	local req: client.FetchReq
	client.req_default(&req)
	req.url = &ubuf[0]
	req.url_len = ulen
	req.auto_decompress = 1

	local resp: client.FetchResp
	resp.body_buf = &st.body_buf[0]
	resp.body_cap = 8192
	resp.hdr_buf = &st.hdr_buf[0]
	resp.hdr_cap = 4096

	local rc1a: i64 = client.fetch(&req, &resp, &st.scratch)
	_join_thr(&t_gz)
	_close_fd(st.lfd_h1_gz)

	if rc1a ~= client.OK then return 12 end
	if st.srv_rc_gz ~= 0 then return 13 end
	if resp.status ~= 200 or resp.proto_used ~= client.PROTO_HTTP1 then return 14 end
	if resp.body_len ~= 49 or not _eq(&st.body_buf[0], "Hello from Sapphire unified HTTP/1.1 gzip server!", 49) then return 15 end
	if resp.has_alt_svc ~= 1 or resp.alt_svc.port ~= 443 then return 16 end

	// =========================================================================
	// TEST 1b: HTTP/1.1 302 cross-origin redirect + Set-Cookie -> Cookie echo + Authorization stripped
	// =========================================================================
	st.lfd_rd_a = net.tcp_listen(0x0100007F, 0, 8)
	st.lfd_rd_b = net.tcp_listen(0x0100007F, 0, 8)
	if st.lfd_rd_a < 0 or st.lfd_rd_b < 0 then return 20 end
	st.port_rd_a = net.local_port(st.lfd_rd_a) as u16
	st.port_rd_b = net.local_port(st.lfd_rd_b) as u16

	local sd_b: thr.ThreadStack
	sd_b.base = (&st.stk_b[0]) as u64
	sd_b.size = 131072
	local t_rda: thr.Thread
	local t_rdb: thr.Thread
	if thr.spawn_thread(&t_rda, _srv_rd_a as *const u8, st as *u8, &sd_a) < 0 then return 21 end
	if thr.spawn_thread(&t_rdb, _srv_rd_b as *const u8, st as *u8, &sd_b) < 0 then return 22 end

	hu.cookie_jar_init(&st.jar)
	ulen = _put_bytes(&ubuf[0], 0, "http://127.0.0.1:", 17)
	ulen = _put_u64(&ubuf[0], ulen, st.port_rd_a as u64)
	ulen = _put_bytes(&ubuf[0], ulen, "/start", 6)

	local auth_hdr: [1]client.HeaderKV
	auth_hdr[0].name = "Authorization"
	auth_hdr[0].name_len = 13
	auth_hdr[0].val = "Bearer secret123"
	auth_hdr[0].val_len = 16

	client.req_default(&req)
	req.url = &ubuf[0]
	req.url_len = ulen
	req.headers = &auth_hdr[0]
	req.header_count = 1
	req.cookies = &st.jar
	req.max_redirects = 5

	resp.body_buf = &st.body_buf[0]
	resp.body_cap = 8192
	resp.hdr_buf = &st.hdr_buf[0]
	resp.hdr_cap = 4096

	local rc1b: i64 = client.fetch(&req, &resp, &st.scratch)
	_join_thr(&t_rda)
	_join_thr(&t_rdb)
	_close_fd(st.lfd_rd_a)
	_close_fd(st.lfd_rd_b)

	if rc1b ~= client.OK then return 23 end
	if st.srv_rc_rda ~= 0 then return 24 end
	if st.srv_rc_rdb ~= 0 then return 25 end
	if resp.status ~= 200 or resp.redirects ~= 1 then return 26 end
	if resp.body_len ~= 14 or not _eq(&st.body_buf[0], "REDIRECT_OK_42", 14) then return 27 end

	// =========================================================================
	// TEST 2: HTTPS + HTTP/2 (PROTO_AUTO negotiating ALPN "h2")
	// =========================================================================
	st.lfd_h2 = net.tcp_listen(0x0100007F, 0, 8)
	if st.lfd_h2 < 0 then return 30 end
	st.port_h2 = net.local_port(st.lfd_h2) as u16

	local t_h2: thr.Thread
	if thr.spawn_thread(&t_h2, _srv_h2_entry as *const u8, st as *u8, &sd_a) < 0 then return 31 end

	local tcfg: tls.TlsConfig
	tls.config_default(&tcfg)
	tcfg.sni = "localhost"
	tcfg.sni_len = 9
	tcfg.roots_ders = &st.roots_ders[0]
	tcfg.roots_lens = &st.roots_lens[0]
	tcfg.roots_count = 1
	tcfg.now_unix = now_u
	tcfg.verify_flags = tls.VERIFY_NONE

	ulen = _put_bytes(&ubuf[0], 0, "https://127.0.0.1:", 18)
	ulen = _put_u64(&ubuf[0], ulen, st.port_h2 as u64)
	ulen = _put_bytes(&ubuf[0], ulen, "/h2", 3)

	client.req_default(&req)
	req.url = &ubuf[0]
	req.url_len = ulen
	req.tls_cfg = &tcfg
	req.proto = client.PROTO_AUTO

	resp.body_buf = &st.body_buf[0]
	resp.body_cap = 8192
	resp.hdr_buf = &st.hdr_buf[0]
	resp.hdr_cap = 4096

	local rc2: i64 = client.fetch(&req, &resp, &st.scratch)
	_join_thr(&t_h2)
	_close_fd(st.lfd_h2)

	if rc2 ~= client.OK then return 32 end
	if st.srv_rc_h2 ~= 0 then return 33 end
	if resp.proto_used ~= client.PROTO_HTTP2 then return 34 end
	if resp.tls_version ~= tls.VERSION_TLS13 then return 35 end
	if resp.status ~= 200 then return 36 end
	if resp.body_len ~= 20 or not _eq(&st.body_buf[0], "HELLO_FROM_H2_SERVER", 20) then return 37 end

	// =========================================================================
	// TEST 3: HTTP/3 over QUIC v1 + UDP (PROTO_HTTP3)
	// =========================================================================
	if udp.bind(&st.udp_h3, 0) ~= udp.OK then return 40 end
	st.port_h3 = udp.local_port(&st.udp_h3)

	local t_h3: thr.Thread
	if thr.spawn_thread(&t_h3, _srv_h3_entry as *const u8, st as *u8, &sd_a) < 0 then return 41 end

	ulen = _put_bytes(&ubuf[0], 0, "https://127.0.0.1:", 18)
	ulen = _put_u64(&ubuf[0], ulen, st.port_h3 as u64)
	ulen = _put_bytes(&ubuf[0], ulen, "/h3", 3)

	client.req_default(&req)
	req.url = &ubuf[0]
	req.url_len = ulen
	req.tls_cfg = &tcfg
	req.proto = client.PROTO_HTTP3
	req.timeout_ms = 5000

	resp.body_buf = &st.body_buf[0]
	resp.body_cap = 8192
	resp.hdr_buf = &st.hdr_buf[0]
	resp.hdr_cap = 4096

	local rc3: i64 = client.fetch(&req, &resp, &st.scratch)
	_join_thr(&t_h3)
	udp.close(&st.udp_h3)

	if rc3 ~= client.OK then return 42 end
	if st.srv_rc_h3 ~= 0 then return 43 end
	if resp.proto_used ~= client.PROTO_HTTP3 then return 44 end
	if resp.tls_version ~= tls.VERSION_TLS13 then return 45 end
	if resp.status ~= 200 then return 46 end
	if resp.body_len ~= 25 or not _eq(&st.body_buf[0], "HELLO_FROM_H3_QUIC_SERVER", 25) then return 47 end

	return 0
end

end
HYDRO_EOF

"$HYDRO" compile --reproducible "$TMP/client_e2e.hydro" -o "$TMP/client_e2e.asm"

cat > "$TMP/e2e_main.asm" <<MAIN_EOF
import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/parse/asn1.asm" as asn1
import "std/parse/pem.asm" as pem
import "std/enc/codec.asm" as codec
import "std/hash/crc32.asm" as crc32
import "std/hash/xxhash.asm" as xxhash
import "std/compress/deflate.asm" as deflate
import "std/compress/gzip.asm" as gzip
import "std/compress/brotli.asm" as brotli
import "std/compress/zstd.asm" as zstd
import "std/crypto/sha256.asm" as sha
import "std/crypto/sha512.asm" as sha512
import "std/crypto/fe25519.asm" as fe
import "std/crypto/aes_gcm.asm" as aes
import "std/crypto/chacha20_poly1305.asm" as cc
import "std/crypto/x25519.asm" as x25519
import "std/crypto/p256.asm" as p256
import "std/crypto/p384.asm" as p384
import "std/crypto/ed25519.asm" as ed25519
import "std/crypto/rsa_verify.asm" as rsa
import "std/crypto/x509.asm" as x509
import "std/crypto/csprng.asm" as csprng
import "std/crypto/random.asm" as rng
import "std/crypto/pki.asm" as pki
import "std/net/url.asm" as url
import "std/net/udp.asm" as udp
import "std/net/tls13_record.asm" as rec
import "std/net/tls13.asm" as tls13
import "std/net/tls12.asm" as tls12
import "std/net/ca_bundle.asm" as ca
import "std/net/tls.asm" as tls
import "std/net/http.asm" as http
import "std/net/http_chunked.asm" as chunked
import "std/net/hpack.asm" as hpack
import "std/net/http2.asm" as http2
import "std/net/quic.asm" as quic
import "std/net/qpack.asm" as qpack
import "std/net/http3.asm" as http3
import "std/net/http_util.asm" as hu
import "std/net/client.asm" as client
import "std/os/fs.asm" as osfs
import "std/os/poll.asm" as poll
import "std/os/net.asm" as net
import "std/os/time.asm" as otime
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "$TMP/client_e2e.asm" as e2e

org 0x400000
ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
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
emit e2e.rodata

align 16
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
emit linux.text
emit e2e.text

align 16
_start:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		addr.near @a0, g_state
		invoke e2e.run_e2e
		a0 = rv
		invoke linux.exit
	end

text_end:
align 4096
rw_start:
file_end:
align 16
g_state:
mem_end = g_state + e2e.E2EState.SIZE
MAIN_EOF

for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/e2e_main.asm" -o "$TMP/e2e_${tgt}"
	chmod +x "$TMP/e2e_${tgt}"
	if [ "$tgt" = "sysv_x64" ]; then
		run_x64 "$TMP/e2e_${tgt}"
	else
		run_a64 "$TMP/e2e_${tgt}"
	fi
	echo "PASS: E2E cURL composition suite (HTTP/1.1+gzip+Alt-Svc, 302+Cookie+Auth-Strip, HTTPS+H2, HTTP/3+QUIC) passed on $tgt!"
done

echo "ALL std/net/client.asm DUAL-ARCH TESTS PASSED!"
