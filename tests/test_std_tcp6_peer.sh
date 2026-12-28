#!/usr/bin/env bash
# tests/test_std_tcp6_peer.sh — Independent peer-vector test for std/net/tcp6.hydro
# Generates IPv6/TCP wire fixtures with a standalone Python stdlib encoder
# (independent checksums and framing), then drives the Hydro module through a
# Hydro driver on sysv_x64 and aapcs64: passive/active handshakes, duplicate SYN,
# wraparound sequence arithmetic, out-of-order/duplicate data, MSS and window
# clamping, zero-window persist probes, retransmission backoff, partial ACKs,
# FIN/FIN_WAIT/CLOSE_WAIT/LAST_ACK/TIME_WAIT, RST paths, short buffers, malformed
# headers and wrong-flow isolation.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_tcp6_peer.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

sapphire_hydro_parity "$HYDRO" "$SAPPHIRE" std/net/tcp6.hydro std/net/tcp6.hydro "$TMP"
sapphire_zero_import "$SAPPHIRE" std/net/tcp6.hydro "$TMP"
sapphire_six_abi_check "$SAPPHIRE" std/net/tcp6.hydro --contracts --lint

echo "=== 1. Independent IPv6/TCP Wire Fixture Generation (Python stdlib) ==="
python3 - "$TMP/vectors.hydro" <<'PY'
import pathlib
import struct
import sys

SERVER = bytes.fromhex("fd000000000000000000000000000001")
CLIENT = bytes.fromhex("fd000000000000000000000000000002")
OTHER  = bytes.fromhex("fd000000000000000000000000000003")
MULTI  = bytes.fromhex("ff020000000000000000000000000001")
SPORT = 4433
CPORT = 51000

SYN = 0x02
FIN = 0x01
RST = 0x04
PSH = 0x08
ACK = 0x10
M = 0xFFFFFFFF
PAT = bytes(((i * 7 + 3) & 0xFF) for i in range(1500))

def csum(data):
    if len(data) & 1:
        data += b"\x00"
    total = 0
    for i in range(0, len(data), 2):
        total += (data[i] << 8) | data[i + 1]
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    return (~total) & 0xFFFF

def tcp_packet(src, dst, sport, dport, seq, ack, flags, window,
               options=b"", payload=b"", hop=64, version=6, next_header=6,
               payload_len=None, bad_csum=False, doff_override=None):
    hdr_len = 20 + len(options)
    assert hdr_len % 4 == 0
    doff = hdr_len // 4 if doff_override is None else doff_override
    tcp = struct.pack("!HHIIBBHHH", sport, dport, seq & M, ack & M,
                      doff << 4, flags, window, 0, 0) + options + payload
    pseudo = src + dst + struct.pack("!I", len(tcp)) + b"\x00\x00\x00" + bytes([next_header])
    c = csum(pseudo + tcp)
    if bad_csum:
        c ^= 0x1234
    tcp = tcp[:16] + struct.pack("!H", c) + tcp[18:]
    plen = len(tcp) if payload_len is None else payload_len
    ip6 = struct.pack("!IHBB", version << 28, plen, next_header, hop) + src + dst
    return ip6 + tcp

def mss_opt(mss):
    return struct.pack("!BBH", 2, 4, mss)

vectors = []
def add(name, data):
    if isinstance(data, str):
        data = bytes.fromhex(data)
    assert all(0 <= b <= 255 for b in data)
    vectors.append((name, data))

add("server_ip", SERVER)
add("client_ip", CLIENT)
add("other_ip", OTHER)
add("multicast_ip", MULTI)

# ---- Passive open, LISTEN negative vectors, wraparound peer sequence (S1) ----
S1_SERVER_ISN = 0x7FFFFFFE
S1_CLIENT_ISN = 0xFFFFFFFD
S1_SERVER_NEXT = (S1_SERVER_ISN + 1) & M
S1_CLIENT_NEXT = (S1_CLIENT_ISN + 1) & M

p1_syn = tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_ISN, 0, SYN, 4096,
                    options=mss_opt(1300))
add("p1_syn", p1_syn)
add("p1_synack", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S1_SERVER_ISN,
                            S1_CLIENT_NEXT, SYN | ACK, 65535, options=mss_opt(1220)))
add("p1_ack", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_NEXT,
                         S1_SERVER_NEXT, ACK, 4096))
add("p1_wrong_src_ip", tcp_packet(OTHER, SERVER, CPORT, SPORT, S1_CLIENT_NEXT,
                                  S1_SERVER_NEXT, ACK, 4096))
add("p1_wrong_src_port", tcp_packet(CLIENT, SERVER, CPORT + 1, SPORT,
                                    S1_CLIENT_NEXT, S1_SERVER_NEXT, ACK, 4096))
add("p1_noack", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_NEXT,
                           S1_SERVER_NEXT, 0, 4096))
add("p1_ack_ahead", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_NEXT,
                               (S1_SERVER_NEXT + 1) & M, ACK, 4096))
add("p1_ooo", tcp_packet(CLIENT, SERVER, CPORT, SPORT, (S1_CLIENT_NEXT + 5) & M,
                         S1_SERVER_NEXT, ACK | PSH, 4096, payload=b"XY"))
add("p1_ack_initial", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S1_SERVER_NEXT,
                                 S1_CLIENT_NEXT, ACK, 65535))
add("p1_data", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_NEXT,
                          S1_SERVER_NEXT, ACK | PSH, 4096, payload=b"hello"))
add("p1_ack_data", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S1_SERVER_NEXT,
                              (S1_CLIENT_NEXT + 5) & M, ACK, 65535))
add("p1_data_out", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S1_SERVER_NEXT,
                              (S1_CLIENT_NEXT + 5) & M, ACK | PSH, 65535,
                              payload=PAT[0:1220]))
add("p1_ack_out", tcp_packet(CLIENT, SERVER, CPORT, SPORT,
                             (S1_CLIENT_NEXT + 5) & M,
                             (S1_SERVER_NEXT + 1220) & M, ACK, 4096))

add("neg_short", p1_syn[:59])
add("neg_version", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_ISN, 0,
                              SYN, 4096, options=mss_opt(1300), version=4))
add("neg_nexthdr", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_ISN, 0,
                              SYN, 4096, next_header=17))
add("neg_hop", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_ISN, 0,
                          SYN, 4096, hop=0))
neg_syn = tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_ISN, 0, SYN, 4096)
add("neg_plen", neg_syn[:4] + struct.pack("!H", ((neg_syn[4] << 8) | neg_syn[5]) + 4) + neg_syn[6:])
add("neg_csum", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_ISN, 0,
                           SYN, 4096, bad_csum=True))
add("neg_doff", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S1_CLIENT_ISN, 0,
                           SYN, 4096, doff_override=4))
add("neg_sport0", tcp_packet(CLIENT, SERVER, 0, SPORT, S1_CLIENT_ISN, 0,
                             SYN, 4096))
add("neg_multisrc", tcp_packet(bytes([0xFF]) + CLIENT[1:], SERVER, CPORT, SPORT,
                               S1_CLIENT_ISN, 0, SYN, 4096))
add("neg_wrong_port", tcp_packet(CLIENT, SERVER, CPORT, SPORT + 1,
                                 S1_CLIENT_ISN, 0, SYN, 4096))
add("neg_wrong_dst", tcp_packet(CLIENT, OTHER, CPORT, SPORT,
                                S1_CLIENT_ISN, 0, SYN, 4096))

# ---- Active open, MSS option parsing, wrap, partial ACK, retransmit, FIN (S2) ----
S2_ISN = 0xFFFFFFFE
S2_PEER = 0x01020304
S2_SEQ = (S2_ISN + 1) & M
S2_PEER_NEXT = (S2_PEER + 1) & M
S2_FINAL = (S2_SEQ + 1500) & M

add("p2_syn", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S2_ISN, 0, SYN, 65535,
                         options=mss_opt(1220)))
add("p2_synack", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S2_PEER, S2_SEQ,
                            SYN | ACK, 5000,
                            options=mss_opt(1000) + b"\x01\x03\x03\x07"))
add("p2_data1", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S2_SEQ, S2_PEER_NEXT,
                           ACK, 65535, payload=PAT[0:1000]))
add("p2_shrink", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S2_PEER_NEXT, S2_SEQ, ACK, 500))
add("p2_open", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S2_PEER_NEXT, S2_SEQ, ACK, 1500))
add("p2_tail", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S2_SEQ + 1000, S2_PEER_NEXT,
                          ACK | PSH, 65535, payload=PAT[1000:]))
add("p2_ack400", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S2_PEER_NEXT,
                            (S2_SEQ + 400) & M, ACK, 5000))
add("p2_data2", tcp_packet(SERVER, CLIENT, SPORT, CPORT, (S2_SEQ + 400) & M,
                           S2_PEER_NEXT, ACK, 65535, payload=PAT[400:1400]))
add("p2_ack_all", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S2_PEER_NEXT,
                             S2_FINAL, ACK, 5000))
add("p2_fin", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S2_FINAL, S2_PEER_NEXT,
                         FIN | ACK, 65535))
add("p2_peer_fin", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S2_PEER_NEXT,
                              (S2_FINAL + 1) & M, FIN | ACK, 5000))
add("p2_finack", tcp_packet(SERVER, CLIENT, SPORT, CPORT, (S2_FINAL + 1) & M,
                            (S2_PEER_NEXT + 1) & M, ACK, 65535))

# ---- Zero-window persist, backoff, window clamp, CLOSE_WAIT/LAST_ACK (S3) ----
S3_ISN = 0x1000
S3_PEER = 0x2000
S3_SEQ = (S3_ISN + 1) & M
S3_PEER_NEXT = (S3_PEER + 1) & M

add("p3_syn", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S3_ISN, 0, SYN, 65535,
                         options=mss_opt(1220)))
add("p3_synack", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S3_PEER, S3_SEQ,
                            SYN | ACK, 0))
add("p3_probe", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S3_SEQ, S3_PEER_NEXT,
                           ACK | PSH, 65535, payload=PAT[0:1]))
add("p3_ackprobe", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S3_PEER_NEXT,
                              (S3_SEQ + 1) & M, ACK, 5))
add("p3_data5", tcp_packet(SERVER, CLIENT, SPORT, CPORT, (S3_SEQ + 1) & M,
                           S3_PEER_NEXT, ACK | PSH, 65535, payload=PAT[0:5]))
add("p3_ack5", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S3_PEER_NEXT,
                          (S3_SEQ + 6) & M, ACK, 4096))
add("p3_peer_fin", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S3_PEER_NEXT,
                              (S3_SEQ + 6) & M, FIN | ACK, 4096))
add("p3_ack_fin", tcp_packet(SERVER, CLIENT, SPORT, CPORT, (S3_SEQ + 6) & M,
                             (S3_PEER_NEXT + 1) & M, ACK, 65535))
add("p3_data3", tcp_packet(SERVER, CLIENT, SPORT, CPORT, (S3_SEQ + 6) & M,
                           (S3_PEER_NEXT + 1) & M, ACK | PSH, 65535,
                           payload=PAT[0:3]))
add("p3_ack3", tcp_packet(CLIENT, SERVER, CPORT, SPORT, (S3_PEER_NEXT + 1) & M,
                          (S3_SEQ + 9) & M, ACK, 4096))
add("p3_lastack", tcp_packet(SERVER, CLIENT, SPORT, CPORT, (S3_SEQ + 9) & M,
                             (S3_PEER_NEXT + 1) & M, FIN | ACK, 65535))
add("p3_ack_fin2", tcp_packet(CLIENT, SERVER, CPORT, SPORT, (S3_PEER_NEXT + 1) & M,
                              (S3_SEQ + 10) & M, ACK, 4096))

# ---- SYN_SENT reset validation and SYN retransmit (S4) ----
S4_ISN = 0x4000
S4_PEER = 0x5000
S4_PEER_NEXT = (S4_PEER + 1) & M

add("p4_syn", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S4_ISN, 0, SYN, 65535,
                         options=mss_opt(1220)))
add("p4_rst_before", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S4_PEER_NEXT,
                                (S4_ISN + 1) & M, RST | ACK, 4096))
add("p4_rst_badack", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S4_PEER_NEXT,
                                S4_ISN, RST | ACK, 4096))
add("p4_rst_noack", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S4_PEER_NEXT,
                               (S4_ISN + 1) & M, RST, 4096))
add("p4_rst_ok", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S4_PEER_NEXT,
                            (S4_ISN + 1) & M, RST | ACK, 4096))

# ---- Established RST sequence validation (S5) ----
S5_ISN = 0x6000
S5_PEER = 0x7000
S5_PEER_NEXT = (S5_PEER + 1) & M

add("p5_syn", tcp_packet(SERVER, CLIENT, SPORT, CPORT, S5_ISN, 0, SYN, 65535,
                         options=mss_opt(1220)))
add("p5_synack", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S5_PEER,
                            (S5_ISN + 1) & M, SYN | ACK, 4096))
add("p5_rst_bad", tcp_packet(CLIENT, SERVER, CPORT, SPORT, (S5_PEER_NEXT + 1) & M,
                             (S5_ISN + 1) & M, RST | ACK, 4096))
add("p5_rst_ok", tcp_packet(CLIENT, SERVER, CPORT, SPORT, S5_PEER_NEXT,
                            (S5_ISN + 1) & M, RST | ACK, 4096))

names = set()
lines = ["// Generated by tests/test_std_tcp6_peer.sh (Python stdlib wire encoder).", "", "region text", ""]
for name, data in vectors:
    assert name not in names, name
    names.add(name)
    lines.append(f"export function {name}(): *const u8")
    lines.append(f'\treturn "{data.hex()}"')
    lines.append("end")
    lines.append("")
lines.append("end")
pathlib.Path(sys.argv[1]).write_text("\n".join(lines) + "\n")
print(f"generated {len(vectors)} independent IPv6/TCP fixtures")
PY

echo "=== 2. Hydro Driver ==="
cat > "$TMP/driver.hydro" <<'HYDRO'
import "std/net/tcp6.hydro" as tcp6
import "std/mem.hydro" as mem
import "vectors.asm" as vec

region text

function _hexval(c: u8): u8
	if c >= 0x30 and c <= 0x39 then
		return c - 0x30
	end
	if c >= 0x61 and c <= 0x66 then
		return (c - 0x61) + 10
	end
	return 0xFF
end

function _from_hex(hex: *const u8, out: *u8): usize
	local n: usize = 0
	while hex[n * 2] ~= 0 do
		local hi: u8 = _hexval(hex[n * 2])
		local lo: u8 = _hexval(hex[n * 2 + 1])
		local v: u16 = ((hi as u16) << 4) | (lo as u16)
		out[n] = v as u8
		n += 1
	end
	return n
end

function _bytes_eq(a: *const u8, b: *const u8, n: usize): bool
	local i: usize = 0
	while i < n do
		if a[i] ~= b[i] then
			return false
		end
		i += 1
	end
	return true
end

function _ep(ep: *tcp6.Endpoint, ip_hex: *const u8, port: u16)
	local tmp: [16]u8
	_from_hex(ip_hex, &tmp[0])
	mem.copy(&ep.ip[0], &tmp[0], 16)
	ep.port = port
end

function _fill_pat(p: *u8, n: usize)
	local i: usize = 0
	while i < n do
		local v: usize = i * 7 + 3
		p[i] = (v & 0xFF) as u8
		i += 1
	end
end

function _feed(s: *tcp6.Stream, inp: *u8, out: *u8, cap: usize, hex: *const u8): isize
	local n: usize = _from_hex(hex, &inp[0])
	return tcp6.input(s, &inp[0], n, out, cap)
end

function _matches(got: *const u8, got_len: isize, hex: *const u8): bool
	local exp: [1600]u8
	local exp_len: usize = _from_hex(hex, &exp[0])
	if got_len ~= (exp_len as isize) then
		return false
	end
	return _bytes_eq(got, &exp[0], exp_len)
end

function _poll_match(s: *tcp6.Stream, now: u64, out: *u8, cap: usize, hex: *const u8): bool
	local n: isize = tcp6.poll(s, now, out, cap)
	return _matches(out, n, hex)
end

function _test_passive(): i64
	local s: tcp6.Stream
	local own: tcp6.Endpoint
	local inp: [1600]u8
	local out: [1600]u8
	local msg: [8]u8
	local data: [1300]u8
	_ep(&own, vec.server_ip(), 4433)
	if tcp6.listen(&s, &own, 0x7FFFFFFE) ~= 0 then return 10 end
	if s.state ~= tcp6.LISTEN then return 11 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_short()) ~= tcp6.BAD_PACKET then return 12 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_version()) ~= tcp6.BAD_PACKET then return 13 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_nexthdr()) ~= tcp6.BAD_PACKET then return 14 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_hop()) ~= tcp6.BAD_PACKET then return 15 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_plen()) ~= tcp6.BAD_PACKET then return 16 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_csum()) ~= tcp6.BAD_PACKET then return 17 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_doff()) ~= tcp6.BAD_PACKET then return 18 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_sport0()) ~= tcp6.BAD_PACKET then return 19 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_multisrc()) ~= tcp6.BAD_PACKET then return 20 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_wrong_port()) ~= tcp6.OTHER_FLOW then return 21 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.neg_wrong_dst()) ~= tcp6.OTHER_FLOW then return 22 end
	if s.state ~= tcp6.LISTEN then return 23 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_syn()) ~= 0 then return 24 end
	if s.state ~= tcp6.SYN_RECEIVED then return 25 end
	if s.peer.port ~= 51000 then return 26 end
	local peer_ip: [16]u8
	_from_hex(vec.client_ip(), &peer_ip[0])
	if not _bytes_eq(&s.peer.ip[0], &peer_ip[0], 16) then return 27 end
	if not _poll_match(&s, 0, &out[0], 1600, vec.p1_synack()) then return 28 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_syn()) ~= 0 then return 29 end
	if s.state ~= tcp6.SYN_RECEIVED then return 30 end
	if not _poll_match(&s, 500, &out[0], 1600, vec.p1_synack()) then return 31 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_ack()) ~= 0 then return 32 end
	if s.state ~= tcp6.ESTABLISHED then return 33 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_wrong_src_ip()) ~= tcp6.OTHER_FLOW then return 34 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_wrong_src_port()) ~= tcp6.OTHER_FLOW then return 35 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_noack()) ~= tcp6.BAD_PACKET then return 36 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_ack_ahead()) ~= tcp6.BAD_PACKET then return 37 end
	if s.state ~= tcp6.ESTABLISHED then return 38 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_ooo()) ~= 0 then return 39 end
	if not _poll_match(&s, 600, &out[0], 1600, vec.p1_ack_initial()) then return 40 end
	if _feed(&s, &inp[0], &out[0], 4, vec.p1_data()) ~= tcp6.SHORT_BUFFER then return 41 end
	if s.next ~= 0xFFFFFFFE then return 42 end
	if tcp6.poll(&s, 700, &out[0], 1600) ~= 0 then return 43 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_data()) ~= 5 then return 44 end
	_from_hex("68656c6c6f", &msg[0])
	if not _bytes_eq(&out[0], &msg[0], 5) then return 45 end
	if s.next ~= 0x00000003 then return 46 end
	if tcp6.poll(&s, 800, &out[0], 59) ~= tcp6.SHORT_BUFFER then return 47 end
	if not _poll_match(&s, 800, &out[0], 1600, vec.p1_ack_data()) then return 48 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_data()) ~= 0 then return 49 end
	if not _poll_match(&s, 900, &out[0], 1600, vec.p1_ack_data()) then return 50 end
	if s.state ~= tcp6.ESTABLISHED then return 51 end
	if s.limit ~= 1220 then return 52 end
	_fill_pat(&data[0], 1300)
	if tcp6.write(&s, &data[0], 1220) ~= 1220 then return 53 end
	if not _poll_match(&s, 900, &out[0], 1600, vec.p1_data_out()) then return 54 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p1_ack_out()) ~= 0 then return 55 end
	return 0
end

function _test_active(): i64
	local s: tcp6.Stream
	local own: tcp6.Endpoint
	local peer: tcp6.Endpoint
	local inp: [1600]u8
	local out: [1600]u8
	local data: [1500]u8
	_ep(&own, vec.server_ip(), 4433)
	_ep(&peer, vec.client_ip(), 51000)
	_fill_pat(&data[0], 1500)
	if tcp6.dial(&s, &own, &peer, 0xFFFFFFFE) ~= 0 then return 70 end
	if s.state ~= tcp6.SYN_SENT then return 71 end
	if not _poll_match(&s, 0, &out[0], 1600, vec.p2_syn()) then return 72 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_synack()) ~= 0 then return 73 end
	if s.state ~= tcp6.ESTABLISHED then return 74 end
	if s.limit ~= 1000 then return 75 end
	if tcp6.write(&s, &data[0], 1500) ~= 1500 then return 76 end
	if tcp6.poll(&s, 0, &out[0], 100) ~= tcp6.SHORT_BUFFER then return 77 end
	if not _poll_match(&s, 0, &out[0], 1600, vec.p2_data1()) then return 78 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_ack_all()) ~= tcp6.BAD_PACKET then return 95 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_shrink()) ~= 0 then return 96 end
	if tcp6.poll(&s, 500, &out[0], 1600) ~= 0 then return 79 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_open()) ~= 0 then return 97 end
	if tcp6.poll(&s, 500, &out[0], 559) ~= tcp6.SHORT_BUFFER then return 98 end
	if not _poll_match(&s, 500, &out[0], 1600, vec.p2_tail()) or s.retry_at ~= 1000 then return 99 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_ack400()) ~= 0 then return 80 end
	if tcp6.write(&s, &data[0], 10) ~= 0 then return 81 end
	if tcp6.poll(&s, 500, &out[0], 1600) ~= 0 then return 94 end
	if tcp6.poll(&s, 1499, &out[0], 1600) ~= 0 then return 100 end
	if not _poll_match(&s, 1500, &out[0], 1600, vec.p2_data2()) then return 82 end
	// A delayed cumulative ACK can cover more than the retransmitted prefix.
	if tcp6.poll(&s, 1500, &out[0], 1600) ~= 0 then return 101 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_ack_all()) ~= 0 then return 83 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_ack400()) ~= 0 then return 92 end
	if tcp6.shutdown(&s) ~= 0 then return 84 end
	if s.state ~= tcp6.FIN_WAIT then return 85 end
	if not _poll_match(&s, 5000, &out[0], 1600, vec.p2_fin()) then return 86 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_peer_fin()) ~= 0 then return 87 end
	if s.state ~= tcp6.TIME_WAIT then return 88 end
	if not _poll_match(&s, 5000, &out[0], 1600, vec.p2_finack()) then return 89 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p2_peer_fin()) ~= 0 then return 90 end
	if not _poll_match(&s, 5000, &out[0], 1600, vec.p2_finack()) then return 91 end
	if tcp6.poll(&s, 245000, &out[0], 1600) ~= 0 or s.state ~= tcp6.CLOSED then return 93 end
	return 0
end

function _test_zero_window(): i64
	local s: tcp6.Stream
	local own: tcp6.Endpoint
	local peer: tcp6.Endpoint
	local inp: [1600]u8
	local out: [1600]u8
	local data: [24]u8
	_ep(&own, vec.server_ip(), 4433)
	_ep(&peer, vec.client_ip(), 51000)
	_fill_pat(&data[0], 24)
	if tcp6.dial(&s, &own, &peer, 0x1000) ~= 0 then return 110 end
	if not _poll_match(&s, 100, &out[0], 1600, vec.p3_syn()) then return 111 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p3_synack()) ~= 0 then return 112 end
	if s.state ~= tcp6.ESTABLISHED then return 113 end
	if tcp6.write(&s, &data[0], 20) ~= 1 then return 114 end
	if not _poll_match(&s, 200, &out[0], 1600, vec.p3_probe()) then return 115 end
	if tcp6.poll(&s, 1199, &out[0], 1600) ~= 0 then return 116 end
	if not _poll_match(&s, 1200, &out[0], 1600, vec.p3_probe()) then return 117 end
	if tcp6.poll(&s, 3199, &out[0], 1600) ~= 0 then return 118 end
	if not _poll_match(&s, 3200, &out[0], 1600, vec.p3_probe()) then return 119 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p3_ackprobe()) ~= 0 then return 120 end
	if tcp6.write(&s, &data[0], 20) ~= 5 then return 121 end
	if not _poll_match(&s, 4000, &out[0], 1600, vec.p3_data5()) then return 122 end
	if tcp6.write(&s, &data[0], 5) ~= 0 then return 123 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p3_ack5()) ~= 0 then return 124 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p3_peer_fin()) ~= 0 then return 125 end
	if s.state ~= tcp6.CLOSE_WAIT then return 126 end
	if not _poll_match(&s, 4000, &out[0], 1600, vec.p3_ack_fin()) then return 127 end
	if tcp6.write(&s, &data[0], 3) ~= 3 then return 128 end
	if not _poll_match(&s, 5000, &out[0], 1600, vec.p3_data3()) then return 129 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p3_ack3()) ~= 0 then return 130 end
	if tcp6.shutdown(&s) ~= 0 then return 131 end
	if s.state ~= tcp6.LAST_ACK then return 132 end
	if not _poll_match(&s, 6000, &out[0], 1600, vec.p3_lastack()) then return 133 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p3_ack_fin2()) ~= 0 then return 134 end
	if s.state ~= tcp6.CLOSED then return 135 end
	return 0
end

function _test_reset(): i64
	local s: tcp6.Stream
	local own: tcp6.Endpoint
	local peer: tcp6.Endpoint
	local inp: [1600]u8
	local out: [1600]u8
	_ep(&own, vec.server_ip(), 4433)
	_ep(&peer, vec.client_ip(), 51000)
	if tcp6.dial(&s, &own, &peer, 0x4000) ~= 0 then return 150 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p4_rst_before()) ~= 0 then return 151 end
	if s.state ~= tcp6.SYN_SENT then return 152 end
	if not _poll_match(&s, 0, &out[0], 1600, vec.p4_syn()) then return 153 end
	if tcp6.poll(&s, 999, &out[0], 1600) ~= 0 then return 154 end
	if not _poll_match(&s, 1000, &out[0], 1600, vec.p4_syn()) then return 155 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p4_rst_badack()) ~= 0 then return 156 end
	if s.state ~= tcp6.SYN_SENT then return 157 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p4_rst_noack()) ~= 0 then return 158 end
	if s.state ~= tcp6.SYN_SENT then return 159 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p4_rst_ok()) ~= tcp6.RESET then return 160 end
	if s.state ~= tcp6.CLOSED then return 161 end
	return 0
end

function _test_established_reset(): i64
	local s: tcp6.Stream
	local own: tcp6.Endpoint
	local peer: tcp6.Endpoint
	local inp: [1600]u8
	local out: [1600]u8
	_ep(&own, vec.server_ip(), 4433)
	_ep(&peer, vec.client_ip(), 51000)
	if tcp6.dial(&s, &own, &peer, 0x6000) ~= 0 then return 180 end
	if not _poll_match(&s, 0, &out[0], 1600, vec.p5_syn()) then return 181 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p5_synack()) ~= 0 then return 182 end
	if s.state ~= tcp6.ESTABLISHED then return 183 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p5_rst_bad()) ~= 0 then return 184 end
	if s.state ~= tcp6.ESTABLISHED then return 185 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p5_rst_ok()) ~= tcp6.RESET then return 186 end
	if s.state ~= tcp6.CLOSED then return 187 end
	if _feed(&s, &inp[0], &out[0], 1600, vec.p5_synack()) ~= tcp6.WRONG_STATE then return 188 end
	return 0
end

function _test_api(): i64
	local s: tcp6.Stream
	local own: tcp6.Endpoint
	local own_zero: tcp6.Endpoint
	local own_mc: tcp6.Endpoint
	local peer: tcp6.Endpoint
	local peer_zero: tcp6.Endpoint
	local peer_mc: tcp6.Endpoint
	local one: [1]u8
	local out: [1600]u8
	one[0] = 0
	_ep(&own, vec.server_ip(), 4433)
	_ep(&own_zero, vec.server_ip(), 0)
	_ep(&own_mc, vec.multicast_ip(), 4433)
	_ep(&peer, vec.client_ip(), 51000)
	_ep(&peer_zero, vec.client_ip(), 0)
	_ep(&peer_mc, vec.multicast_ip(), 51000)
	if tcp6.listen(&s, &own_zero, 1) ~= tcp6.INVALID then return 200 end
	if tcp6.listen(&s, &own_mc, 1) ~= tcp6.INVALID then return 201 end
	if tcp6.listen(&s, nil, 1) ~= tcp6.INVALID then return 202 end
	if tcp6.listen(nil, &own, 1) ~= tcp6.INVALID then return 203 end
	if tcp6.dial(&s, &own, nil, 1) ~= tcp6.INVALID then return 204 end
	if tcp6.dial(&s, &own, &peer_zero, 1) ~= tcp6.INVALID then return 205 end
	if tcp6.dial(&s, &own, &peer_mc, 1) ~= tcp6.INVALID then return 206 end
	if tcp6.listen(&s, &own, 1) ~= 0 then return 207 end
	if tcp6.write(&s, &one[0], 1) ~= tcp6.WRONG_STATE then return 208 end
	if tcp6.shutdown(&s) ~= tcp6.WRONG_STATE then return 209 end
	if tcp6.input(&s, nil, 0, &out[0], 1600) ~= tcp6.INVALID then return 210 end
	if tcp6.poll(&s, 0, nil, 1600) ~= tcp6.INVALID then return 211 end
	if tcp6.poll(nil, 0, &out[0], 1600) ~= tcp6.INVALID then return 212 end
	if tcp6.write(nil, &one[0], 1) ~= tcp6.INVALID then return 213 end
	if tcp6.write(&s, nil, 1) ~= tcp6.INVALID then return 214 end
	if tcp6.shutdown(nil) ~= tcp6.INVALID then return 215 end
	if tcp6.input(nil, nil, 0, &out[0], 1600) ~= tcp6.INVALID then return 216 end
	return 0
end

function _test_pair(): i64
	local a: tcp6.Stream
	local b: tcp6.Stream
	local client: tcp6.Endpoint
	local server: tcp6.Endpoint
	local packet: [1280]u8
	local data: [65536]u8
	local received: [65535]u8
	_ep(&server, vec.server_ip(), 4433)
	_ep(&client, vec.client_ip(), 51000)
	_fill_pat(&data[0], 65536)
	if tcp6.listen(&b, &server, 99) ~= 0 or tcp6.dial(&a, &client, &server, 0xFFFFF000) ~= 0 then return 220 end
	if tcp6.poll(&a, 0, &packet[0], 1280) ~= 64 or tcp6.input(&b, &packet[0], 64, nil, 0) ~= 0 then return 221 end
	if tcp6.poll(&b, 0, &packet[0], 1280) ~= 64 or tcp6.input(&a, &packet[0], 64, nil, 0) ~= 0 then return 222 end
	// One cumulative ACK per burst. The initial burst crosses sequence zero.
	if tcp6.write(&a, &data[0], 65536) ~= 65535 then return 243 end
	local pos: usize = 0
	local now: u64 = 1
	while a.length > 0 do
		local size = tcp6.poll(&a, now, &packet[0], 1280)
		while size > 60 do
			if tcp6.input(&b, &packet[0], size as usize, &received[pos], 65535 - pos) ~= size - 60 then return 244 end
			pos += (size - 60) as usize
			size = tcp6.poll(&a, now, &packet[0], 1280)
		end
		if size ~= 0 or (now == 1 and pos ~= 12200) then return 245 end
		if tcp6.poll(&b, now, &packet[0], 1280) ~= 60 then return 246 end
		if tcp6.input(&a, &packet[0], 60, nil, 0) ~= 0 then return 247 end
		now += 1
	end
	if now ~= 6 or pos ~= 65535 or not _bytes_eq(&data[0], &received[0], pos) then return 248 end
	// Drop the first packet. Three duplicate ACKs trigger recovery before RTO.
	if tcp6.write(&a, &data[0], 4880) ~= 4880 then return 223 end
	if tcp6.poll(&a, now, &packet[0], 1280) ~= 1280 then return 232 end
	local i: usize = 0
	while i < 3 do
		if tcp6.poll(&a, now, &packet[0], 1280) ~= 1280 then return 233 end
		if tcp6.input(&b, &packet[0], 1280, nil, 0) ~= 0 then return 234 end
		if tcp6.poll(&b, now, &packet[0], 1280) ~= 60 then return 235 end
		if tcp6.input(&a, &packet[0], 60, nil, 0) ~= 0 then return 236 end
		i += 1
	end
	pos = 0
	local n: isize = 1220
	while pos < 4880 do
		if tcp6.poll(&a, now, &packet[0], 1280) ~= n + 60 then return 224 end
		if tcp6.input(&b, &packet[0], (n + 60) as usize, &received[pos], 1220) ~= n then return 225 end
		if tcp6.poll(&b, now, &packet[0], 1280) ~= 60 then return 226 end
		if pos == 3660 then
			now += 1000
			if tcp6.poll(&a, now, &packet[0], 1280) ~= n + 60 then return 227 end
			if tcp6.input(&b, &packet[0], (n + 60) as usize, nil, 0) ~= 0 then return 228 end
			if tcp6.poll(&b, now, &packet[0], 1280) ~= 60 then return 229 end
		end
		if tcp6.input(&a, &packet[0], 60, nil, 0) ~= 0 then return 230 end
		pos += n as usize
	end
	if a.length ~= 0 or not _bytes_eq(&data[0], &received[0], pos) then return 231 end
	return 0
end

export function run(): i64
	local rc: i64 = _test_pair()
	if rc ~= 0 then return rc end
	rc = _test_passive()
	if rc ~= 0 then return rc end
	rc = _test_active()
	if rc ~= 0 then return rc end
	rc = _test_zero_window()
	if rc ~= 0 then return rc end
	rc = _test_reset()
	if rc ~= 0 then return rc end
	rc = _test_established_reset()
	if rc ~= 0 then return rc end
	rc = _test_api()
	return rc
end

end
HYDRO

"$HYDRO" compile --reproducible "$TMP/vectors.hydro" -o "$TMP/vectors.asm"
"$HYDRO" compile --reproducible "$TMP/driver.hydro" -I "$TMP" -o "$TMP/driver.asm"
"$HYDRO" check "$TMP/driver.hydro" -I "$TMP"

cat > "$TMP/root.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/net/checksum.hydro" as sums
import "std/mem.hydro" as mem
import "std/net/wire.hydro" as wire
import "std/net/tcp6.hydro" as tcp6
import "$TMP/driver.asm" as driver
import "$TMP/vectors.asm" as vec

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke driver.run
		a0 := r0
		invoke _exit_code
	end

emit sums.text
emit mem.text
emit wire.text
emit tcp6.text
emit vec.text
emit vec.rodata
emit driver.text
emit driver.rodata

_text_end:
align 4096
_mem_end:
EOF

report_check_ids() {
	local rc="$1" cand
	for cand in "$rc" $((rc + 256)) $((rc + 512)) $((rc + 768)); do
		grep -nE "^[[:space:]]*return ${cand}$" "$TMP/driver.hydro" || true
	done
}

echo "=== 3. Dual-Arch Runtime (sysv_x64 native + aapcs64 QEMU) ==="
"$SAPPHIRE" build --target sysv_x64 "$TMP/root.asm" -o "$TMP/tcp6_x64"
chmod +x "$TMP/tcp6_x64"
set +e
run_x64 "$TMP/tcp6_x64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 0 ]; then
	echo "FAIL: sysv_x64 peer-vector harness returned $rc_x64 (8-bit status; candidate checks below)"
	report_check_ids "$rc_x64"
	exit 1
fi
echo "PASS: sysv_x64 peer vectors."

"$SAPPHIRE" build --target aapcs64 "$TMP/root.asm" -o "$TMP/tcp6_a64"
chmod +x "$TMP/tcp6_a64"
set +e
run_a64 "$TMP/tcp6_a64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 0 ]; then
	echo "FAIL: aapcs64 peer-vector harness returned $rc_a64 (8-bit status; candidate checks below)"
	report_check_ids "$rc_a64"
	exit 1
fi
echo "PASS: aapcs64 peer vectors."

echo "ALL TESTS PASSED: tests/test_std_tcp6_peer.sh"
