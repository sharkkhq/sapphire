#!/usr/bin/env bash
# tests/test_std_net_udp.sh — Dual-Arch (sysv_x64 + aapcs64) Cross-OS UDP Networking Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP=$(mktemp -d /tmp/opencode/test_std_net_udp.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import Check (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/net/udp.hydro" as udp
EOF

for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import across all 6 ABIs."

echo "=== 2. Strict Contract, Pin-Safe, Fmt Gate (sysv_x64, aapcs64) ==="
check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt std/net/udp.hydro)
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	echo "FAIL: std/net/udp.hydro failed strict contract/pin-safe/fmt check"
	exit 1
fi
echo "PASS: std/net/udp.hydro contracts + pin-safe + fmt PROVEN (0 findings on sysv_x64 & aapcs64)."

echo "=== 3. Dual-Arch Runtime Suite (sysv_x64 + aapcs64 QEMU) ==="
cat > "$TMP/udp_test.hydro" <<'EOF'
import "std/net/udp.hydro" as udp
import "std/mem.hydro" as mem

region text

function _eq_bytes(a: *const u8, b: *const u8, n: usize): bool
	local i: usize = 0
	while i < n do
		if a[i] ~= b[i] then return false end
		i = i + 1
	end
	return true
end

export function run_tests(): i64
	// 1. Address constructors & u32 roundtrip
	local a1: udp.UdpAddr
	local a2: udp.UdpAddr
	udp.addr_ipv4(127, 0, 0, 1, 8080, &a1)
	udp.addr_loopback(8080, &a2)
	if not udp.addr_eq(&a1, &a2) then return 10 end
	if a1.family ~= udp.AF_IPV4 or a1.port ~= 8080 then return 11 end

	local u: u32 = udp.addr_to_u32(&a1)
	if u ~= 0x0100007F then return 12 end
	local a3: udp.UdpAddr
	udp.addr_from_u32(u, 8080, &a3)
	if not udp.addr_eq(&a1, &a3) then return 13 end

	local any: udp.UdpAddr
	udp.addr_any(5353, &any)
	if udp.addr_to_u32(&any) ~= 0 or any.port ~= 5353 then return 14 end
	if udp.addr_eq(&a1, &any) then return 15 end

	// 2. addr_parse valid cases
	local p: udp.UdpAddr
	if not udp.addr_parse("127.0.0.1:8080", 14, &p) then return 20 end
	if not udp.addr_eq(&p, &a1) then return 21 end
	if not udp.addr_parse("0.0.0.0:0", 9, &p) then return 22 end
	if p.ip[0] ~= 0 or p.ip[3] ~= 0 or p.port ~= 0 then return 23 end
	if not udp.addr_parse("255.255.255.255:65535", 21, &p) then return 24 end
	if p.ip[0] ~= 255 or p.ip[1] ~= 255 or p.ip[2] ~= 255 or p.ip[3] ~= 255 or p.port ~= 65535 then return 25 end

	// 3. addr_parse malformed rejections
	if udp.addr_parse("256.0.0.1:80", 12, &p) then return 30 end
	if udp.addr_parse("01.2.3.4:80", 11, &p) then return 31 end
	if udp.addr_parse("1.2.3.4:080", 11, &p) then return 32 end
	if udp.addr_parse("1.2.3.4:65536", 13, &p) then return 33 end
	if udp.addr_parse("1.2.3.4:999999999", 17, &p) then return 34 end
	if udp.addr_parse("1.2.3.4", 7, &p) then return 35 end
	if udp.addr_parse("1.2.3:80", 8, &p) then return 36 end
	if udp.addr_parse("1.2.3.4:", 8, &p) then return 37 end
	if udp.addr_parse("1.2.3.4:80x", 11, &p) then return 38 end
	if udp.addr_parse("", 0, &p) then return 39 end

	// 4. addr_format
	local fbuf: [32]u8
	local fn1: isize = udp.addr_format(&a1, &fbuf[0], 32)
	if fn1 ~= 14 then return 40 end
	if not _eq_bytes(&fbuf[0], "127.0.0.1:8080", 14) then return 41 end
	// Overflow must return negative
	if udp.addr_format(&a1, &fbuf[0], 13) >= 0 then return 42 end
	local maxa: udp.UdpAddr
	udp.addr_ipv4(255, 255, 255, 255, 65535, &maxa)
	local fn2: isize = udp.addr_format(&maxa, &fbuf[0], 21)
	if fn2 ~= 21 then return 43 end
	if not _eq_bytes(&fbuf[0], "255.255.255.255:65535", 21) then return 44 end

	// 5. resolve("127.0.0.1", ...) and resolve("localhost", ...)
	local res_a: udp.UdpAddr
	if not udp.resolve("127.0.0.1", 4321, &res_a) then return 50 end
	local exp_a: udp.UdpAddr
	udp.addr_loopback(4321, &exp_a)
	if not udp.addr_eq(&res_a, &exp_a) then return 51 end
	if not udp.resolve("localhost", 1234, &res_a) then return 52 end
	if res_a.ip[0] ~= 127 or res_a.ip[3] ~= 1 or res_a.port ~= 1234 then return 53 end

	// 6. Real loopback UDP server bind_addr(127.0.0.1:0) -> ephemeral port > 0
	local srv: udp.UdpSocket
	local bind_a: udp.UdpAddr
	udp.addr_loopback(0, &bind_a)
	if udp.bind_addr(&srv, &bind_a) ~= udp.OK then return 60 end
	local srv_port: u16 = udp.local_port(&srv)
	if srv_port == 0 then
		udp.close(&srv)
		return 61
	end
	local srv_addr: udp.UdpAddr
	udp.addr_loopback(srv_port, &srv_addr)

	// 7. Unconnected client open() -> send_to -> server recv_from -> reply -> client recv_from_timeout
	local cli: udp.UdpSocket
	if udp.open(&cli) ~= udp.OK then
		udp.close(&srv)
		return 70
	end
	local sn: isize = udp.send_to(&cli, &srv_addr, "ping-udp", 8)
	if sn ~= 8 then
		udp.close(&cli)
		udp.close(&srv)
		return 71
	end

	local rbuf: [64]u8
	local src: udp.UdpAddr
	local rn: isize = udp.recv_from(&srv, &rbuf[0], 64, &src)
	if rn ~= 8 then
		udp.close(&cli)
		udp.close(&srv)
		return 72
	end
	if not _eq_bytes(&rbuf[0], "ping-udp", 8) then
		udp.close(&cli)
		udp.close(&srv)
		return 73
	end
	if src.family ~= udp.AF_IPV4 or src.ip[0] ~= 127 or src.ip[1] ~= 0 or src.ip[2] ~= 0 or src.ip[3] ~= 1 or src.port == 0 then
		udp.close(&cli)
		udp.close(&srv)
		return 74
	end

	// Server replies to client's ephemeral source address
	if udp.send_to(&srv, &src, "pong-udp", 8) ~= 8 then
		udp.close(&cli)
		udp.close(&srv)
		return 75
	end
	local rsrc: udp.UdpAddr
	local rn2: isize = udp.recv_from_timeout(&cli, &rbuf[0], 64, &rsrc, 500)
	if rn2 ~= 8 then
		udp.close(&cli)
		udp.close(&srv)
		return 76
	end
	if not _eq_bytes(&rbuf[0], "pong-udp", 8) then
		udp.close(&cli)
		udp.close(&srv)
		return 77
	end
	if not udp.addr_eq(&rsrc, &srv_addr) then
		udp.close(&cli)
		udp.close(&srv)
		return 78
	end
	udp.close(&cli)

	// 8. Real timeout test on idle socket -> ERR_TIMEOUT
	local idle: udp.UdpSocket
	if udp.bind(&idle, 0) ~= udp.OK then
		udp.close(&srv)
		return 80
	end
	if udp.local_port(&idle) == 0 then
		udp.close(&idle)
		udp.close(&srv)
		return 81
	end
	local tr: isize = udp.recv_from_timeout(&idle, &rbuf[0], 64, &rsrc, 20)
	if tr ~= (udp.ERR_TIMEOUT as isize) then
		udp.close(&idle)
		udp.close(&srv)
		return 82
	end

	// 9. Connected UDP client connect_addr -> send -> server recv_from -> reply -> recv_timeout
	local ccli: udp.UdpSocket
	if udp.connect_addr(&ccli, &srv_addr) ~= udp.OK then
		udp.close(&idle)
		udp.close(&srv)
		return 90
	end
	if ccli.connected ~= 1 then
		udp.close(&ccli)
		udp.close(&idle)
		udp.close(&srv)
		return 91
	end
	if udp.send(&ccli, "hello-conn", 10) ~= 10 then
		udp.close(&ccli)
		udp.close(&idle)
		udp.close(&srv)
		return 92
	end
	local crn: isize = udp.recv_from_timeout(&srv, &rbuf[0], 64, &src, 500)
	if crn ~= 10 or not _eq_bytes(&rbuf[0], "hello-conn", 10) then
		udp.close(&ccli)
		udp.close(&idle)
		udp.close(&srv)
		return 93
	end
	if udp.send_to(&srv, &src, "ok-conn", 7) ~= 7 then
		udp.close(&ccli)
		udp.close(&idle)
		udp.close(&srv)
		return 94
	end
	local crn2: isize = udp.recv_timeout(&ccli, &rbuf[0], 64, 500)
	if crn2 ~= 7 or not _eq_bytes(&rbuf[0], "ok-conn", 7) then
		udp.close(&ccli)
		udp.close(&idle)
		udp.close(&srv)
		return 95
	end
	udp.close(&ccli)

	// 10. connect(host_cstr, port) convenience path
	local hcli: udp.UdpSocket
	if udp.connect(&hcli, "127.0.0.1", srv_port) ~= udp.OK then
		udp.close(&idle)
		udp.close(&srv)
		return 100
	end
	if udp.send(&hcli, "hi", 2) ~= 2 then
		udp.close(&hcli)
		udp.close(&idle)
		udp.close(&srv)
		return 101
	end
	if udp.recv_from_timeout(&srv, &rbuf[0], 64, &src, 500) ~= 2 then
		udp.close(&hcli)
		udp.close(&idle)
		udp.close(&srv)
		return 102
	end
	udp.close(&hcli)

	// 11. Socket options: set_broadcast, set_recv_buf, set_send_buf, set_nonblock + ERR_AGAIN
	if udp.set_broadcast(&srv, true) ~= udp.OK then
		udp.close(&idle)
		udp.close(&srv)
		return 110
	end
	if udp.set_broadcast(&srv, false) ~= udp.OK then
		udp.close(&idle)
		udp.close(&srv)
		return 111
	end
	if udp.set_recv_buf(&srv, 65536) ~= udp.OK then
		udp.close(&idle)
		udp.close(&srv)
		return 112
	end
	if udp.set_send_buf(&srv, 65536) ~= udp.OK then
		udp.close(&idle)
		udp.close(&srv)
		return 113
	end
	if udp.set_nonblock(&idle, true) ~= udp.OK then
		udp.close(&idle)
		udp.close(&srv)
		return 114
	end
	if idle.nonblock ~= 1 then
		udp.close(&idle)
		udp.close(&srv)
		return 115
	end
	local nb_r: isize = udp.recv_from(&idle, &rbuf[0], 64, &rsrc)
	if nb_r ~= (udp.ERR_AGAIN as isize) then
		udp.close(&idle)
		udp.close(&srv)
		return 116
	end
	if udp.set_nonblock(&idle, false) ~= udp.OK then
		udp.close(&idle)
		udp.close(&srv)
		return 117
	end

	// Clean close + idempotent double close
	udp.close(&idle)
	udp.close(&idle)
	udp.close(&srv)
	udp.close(&srv)

	// 12. IPv6 address constructors, parse/format, and literal resolution
	local v6loop: udp.UdpAddr
	udp.addr_loopback6(8080, &v6loop)
	if v6loop.family ~= udp.AF_IPV6 or v6loop.port ~= 8080 then return 200 end
	local zi: usize = 0
	while zi < 15 do
		if v6loop.ip[zi] ~= 0 then return 201 end
		zi = zi + 1
	end
	if v6loop.ip[15] ~= 1 then return 201 end

	local v6any: udp.UdpAddr
	udp.addr_any6(5353, &v6any)
	if v6any.family ~= udp.AF_IPV6 or v6any.port ~= 5353 then return 202 end
	zi = 0
	while zi < 16 do
		if v6any.ip[zi] ~= 0 then return 203 end
		zi = zi + 1
	end

	local v6raw: [16]u8
	zi = 0
	while zi < 16 do
		v6raw[zi] = 0
		zi = zi + 1
	end
	v6raw[0] = 0x20
	v6raw[1] = 0x01
	v6raw[2] = 0x0D
	v6raw[3] = 0xB8
	v6raw[15] = 0x01
	local v6a: udp.UdpAddr
	local v6b: udp.UdpAddr
	udp.addr_ipv6(&v6raw[0], 443, &v6a)
	local v6p: udp.UdpAddr
	if not udp.addr_parse("[2001:db8::1]:443", 17, &v6p) then return 204 end
	if not udp.addr_eq(&v6a, &v6p) then return 205 end
	if not udp.addr_parse("[2001:0db8:0000:0000:0000:0000:0000:0001]:80", 44, &v6p) then return 206 end
	if not udp.addr_parse("[2001:DB8::A]:80", 16, &v6p) then return 207 end
	if not udp.addr_parse("[::ffff:192.0.2.128]:80", 23, &v6p) then return 208 end
	if not udp.addr_parse("[0:0:0:0:0:0:0:0]:0", 19, &v6p) then return 209 end
	if v6p.family ~= udp.AF_IPV6 or v6p.port ~= 0 then return 210 end
	if not udp.addr_parse("[::1]:65535", 11, &v6p) then return 211 end
	if not udp.addr_eq(&v6p, &v6loop) then
		// different ports are expected to differ
	end

	// Malformed IPv6 literals
	if udp.addr_parse("[::1]", 5, &v6p) then return 220 end
	if udp.addr_parse("[::1]:", 6, &v6p) then return 221 end
	if udp.addr_parse("[::1]:080", 9, &v6p) then return 222 end
	if udp.addr_parse("[::1]:65536", 11, &v6p) then return 223 end
	if udp.addr_parse("[::1]:80x", 9, &v6p) then return 224 end
	if udp.addr_parse("[2001:db8:::1]:80", 17, &v6p) then return 225 end
	if udp.addr_parse("[2001:db8::1::2]:80", 19, &v6p) then return 226 end
	if udp.addr_parse("[1:2:3:4:5:6:7:8:9]:80", 22, &v6p) then return 227 end
	if udp.addr_parse("[1:2:3:4:5:6:7]:80", 18, &v6p) then return 228 end
	if udp.addr_parse("[12345::1]:80", 13, &v6p) then return 229 end
	if udp.addr_parse("[1:2:3:4:5:6:7:8:]:80", 21, &v6p) then return 230 end
	if udp.addr_parse("[::ffff:999.0.0.1]:80", 21, &v6p) then return 231 end
	if udp.addr_parse("[::ffff:192.0.2]:80", 19, &v6p) then return 232 end
	if udp.addr_parse("::1:80", 6, &v6p) then return 233 end
	if udp.addr_parse("[]:80", 5, &v6p) then return 234 end
	if udp.addr_parse("[:]:80", 6, &v6p) then return 235 end
	if udp.addr_parse("[::1", 4, &v6p) then return 236 end

	// IPv6 formatting (RFC 5952 compression and bracketed port)
	local v6buf: [64]u8
	local vf: isize = udp.addr_format(&v6loop, &v6buf[0], 64)
	if vf ~= 10 then return 240 end
	if not _eq_bytes(&v6buf[0], "[::1]:8080", 10) then return 241 end
	if udp.addr_format(&v6loop, &v6buf[0], 9) >= 0 then return 242 end
	vf = udp.addr_format(&v6any, &v6buf[0], 64)
	if vf ~= 9 or not _eq_bytes(&v6buf[0], "[::]:5353", 9) then return 243 end
	if not udp.addr_parse("[2001:0db8:0000:0000:0000:0000:0000:0001]:80", 44, &v6a) then return 244 end
	vf = udp.addr_format(&v6a, &v6buf[0], 64)
	if vf ~= 16 or not _eq_bytes(&v6buf[0], "[2001:db8::1]:80", 16) then return 245 end
	if not udp.addr_parse("[2001:DB8::A]:80", 16, &v6a) then return 246 end
	vf = udp.addr_format(&v6a, &v6buf[0], 64)
	if vf ~= 16 or not _eq_bytes(&v6buf[0], "[2001:db8::a]:80", 16) then return 247 end
	if not udp.addr_parse("[::ffff:192.0.2.128]:80", 23, &v6a) then return 248 end
	vf = udp.addr_format(&v6a, &v6buf[0], 64)
	if vf ~= 23 or not _eq_bytes(&v6buf[0], "[::ffff:192.0.2.128]:80", 23) then return 249 end
	if not udp.addr_parse("[1:0:0:2:0:0:0:3]:80", 20, &v6a) then return 250 end
	vf = udp.addr_format(&v6a, &v6buf[0], 64)
	if vf ~= 15 or not _eq_bytes(&v6buf[0], "[1:0:0:2::3]:80", 15) then return 251 end
	if not udp.addr_parse("[1:0:2:3:4:5:6:7]:80", 20, &v6a) then return 252 end
	vf = udp.addr_format(&v6a, &v6buf[0], 64)
	if vf ~= 20 or not _eq_bytes(&v6buf[0], "[1:0:2:3:4:5:6:7]:80", 20) then return 253 end

	local res6: udp.UdpAddr
	if not udp.resolve("::1", 4321, &res6) then return 260 end
	local exp6: udp.UdpAddr
	udp.addr_loopback6(4321, &exp6)
	if not udp.addr_eq(&res6, &exp6) then return 261 end
	if not udp.resolve("[::1]", 4321, &res6) then return 262 end
	if not udp.addr_eq(&res6, &exp6) then return 263 end
	if udp.resolve(":::", 80, &res6) then return 264 end
	if not udp.resolve6("localhost", 5555, &res6) then return 265 end
	udp.addr_loopback6(5555, &exp6)
	if not udp.addr_eq(&res6, &exp6) then return 266 end

	// 13. Real IPv6 UDP loopback (IPv6-only socket)
	local srv6: udp.UdpSocket
	local bind6a: udp.UdpAddr
	udp.addr_loopback6(0, &bind6a)
	if udp.bind_addr(&srv6, &bind6a) ~= udp.OK then return 300 end
	if srv6.family ~= udp.AF_IPV6 or srv6._pad ~= 0 then
		udp.close(&srv6)
		return 301
	end
	local port6: u16 = udp.local_port(&srv6)
	if port6 == 0 then
		udp.close(&srv6)
		return 302
	end
	local srv6_addr: udp.UdpAddr
	udp.addr_loopback6(port6, &srv6_addr)

	local cli6: udp.UdpSocket
	if udp.open6(&cli6) ~= udp.OK then
		udp.close(&srv6)
		return 303
	end
	local cli6_bind: udp.UdpAddr
	udp.addr_loopback6(0, &cli6_bind)
	if udp.bind_addr(&cli6, &cli6_bind) ~= udp.OK then
		udp.close(&cli6)
		udp.close(&srv6)
		return 304
	end
	local cli6_port: u16 = udp.local_port(&cli6)
	if cli6_port == 0 then
		udp.close(&cli6)
		udp.close(&srv6)
		return 305
	end
	if udp.send_to(&cli6, &srv6_addr, "v6", 2) ~= 2 then
		udp.close(&cli6)
		udp.close(&srv6)
		return 306
	end
	local v6rx: [64]u8
	local v6src: udp.UdpAddr
	local v6rn: isize = udp.recv_from_timeout(&srv6, &v6rx[0], 64, &v6src, 1000)
	if v6rn ~= 2 or not _eq_bytes(&v6rx[0], "v6", 2) then
		udp.close(&cli6)
		udp.close(&srv6)
		return 307
	end
	if v6src.family ~= udp.AF_IPV6 or v6src.port ~= cli6_port then
		udp.close(&cli6)
		udp.close(&srv6)
		return 308
	end
	local exp6src: udp.UdpAddr
	udp.addr_loopback6(cli6_port, &exp6src)
	if not udp.addr_eq(&v6src, &exp6src) then
		udp.close(&cli6)
		udp.close(&srv6)
		return 309
	end
	if udp.send_to(&srv6, &v6src, "rv6", 3) ~= 3 then
		udp.close(&cli6)
		udp.close(&srv6)
		return 310
	end
	local v6dst: udp.UdpAddr
	v6rn = udp.recv_from_timeout(&cli6, &v6rx[0], 64, &v6dst, 1000)
	if v6rn ~= 3 or not _eq_bytes(&v6rx[0], "rv6", 3) then
		udp.close(&cli6)
		udp.close(&srv6)
		return 311
	end

	// IPv4 destination is invalid on a real IPv6-only socket
	local v4reject: udp.UdpAddr
	udp.addr_loopback(1234, &v4reject)
	if udp.send_to(&cli6, &v4reject, "x", 1) ~= (udp.ERR_INVALID as isize) then
		udp.close(&cli6)
		udp.close(&srv6)
		return 312
	end

	// IPv6 connected send/recv via resolve literal
	local cli6c: udp.UdpSocket
	if udp.connect(&cli6c, "::1", port6) ~= udp.OK then
		udp.close(&cli6)
		udp.close(&srv6)
		return 313
	end
	if udp.send(&cli6c, "c6", 2) ~= 2 then
		udp.close(&cli6c)
		udp.close(&cli6)
		udp.close(&srv6)
		return 314
	end
	v6rn = udp.recv_from_timeout(&srv6, &v6rx[0], 64, &v6src, 1000)
	if v6rn ~= 2 or not _eq_bytes(&v6rx[0], "c6", 2) then
		udp.close(&cli6c)
		udp.close(&cli6)
		udp.close(&srv6)
		return 315
	end
	udp.close(&cli6c)
	udp.close(&cli6)
	udp.close(&srv6)

	// 14. Dual-stack socket: one fd receives IPv6 and IPv4, replies to both
	local dual: udp.UdpSocket
	if udp.open_dual(&dual) ~= udp.OK then return 350 end
	if dual.family ~= udp.AF_IPV6 or dual._pad ~= 1 then
		udp.close(&dual)
		return 351
	end
	local dual_any: udp.UdpAddr
	udp.addr_any6(0, &dual_any)
	if udp.bind_addr(&dual, &dual_any) ~= udp.OK then
		udp.close(&dual)
		return 352
	end
	if dual._pad ~= 1 or dual.family ~= udp.AF_IPV6 then
		udp.close(&dual)
		return 353
	end
	local dport: u16 = udp.local_port(&dual)
	if dport == 0 then
		udp.close(&dual)
		return 354
	end

	local dc6: udp.UdpSocket
	if udp.open6(&dc6) ~= udp.OK then
		udp.close(&dual)
		return 355
	end
	local dc6_bind: udp.UdpAddr
	udp.addr_loopback6(0, &dc6_bind)
	if udp.bind_addr(&dc6, &dc6_bind) ~= udp.OK then
		udp.close(&dc6)
		udp.close(&dual)
		return 356
	end
	local dc6_port: u16 = udp.local_port(&dc6)
	local dst6: udp.UdpAddr
	udp.addr_loopback6(dport, &dst6)
	if udp.send_to(&dc6, &dst6, "d6", 2) ~= 2 then
		udp.close(&dc6)
		udp.close(&dual)
		return 357
	end
	local drx: [64]u8
	local dsrc: udp.UdpAddr
	local drn: isize = udp.recv_from_timeout(&dual, &drx[0], 64, &dsrc, 1000)
	if drn ~= 2 or not _eq_bytes(&drx[0], "d6", 2) then
		udp.close(&dc6)
		udp.close(&dual)
		return 358
	end
	if dsrc.family ~= udp.AF_IPV6 or dsrc.port ~= dc6_port then
		udp.close(&dc6)
		udp.close(&dual)
		return 359
	end
	local exp_d6: udp.UdpAddr
	udp.addr_loopback6(dc6_port, &exp_d6)
	if not udp.addr_eq(&dsrc, &exp_d6) then
		udp.close(&dc6)
		udp.close(&dual)
		return 360
	end
	if udp.send_to(&dual, &dsrc, "r6", 2) ~= 2 then
		udp.close(&dc6)
		udp.close(&dual)
		return 361
	end
	local dtmp: udp.UdpAddr
	drn = udp.recv_from_timeout(&dc6, &drx[0], 64, &dtmp, 1000)
	if drn ~= 2 or not _eq_bytes(&drx[0], "r6", 2) then
		udp.close(&dc6)
		udp.close(&dual)
		return 362
	end

	local dc4: udp.UdpSocket
	local dc4_bind: udp.UdpAddr
	udp.addr_loopback(0, &dc4_bind)
	if udp.bind_addr(&dc4, &dc4_bind) ~= udp.OK then
		udp.close(&dc6)
		udp.close(&dual)
		return 363
	end
	local dc4_port: u16 = udp.local_port(&dc4)
	local dst4: udp.UdpAddr
	udp.addr_loopback(dport, &dst4)
	if udp.send_to(&dc4, &dst4, "d4", 2) ~= 2 then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 364
	end
	drn = udp.recv_from_timeout(&dual, &drx[0], 64, &dsrc, 1000)
	if drn ~= 2 or not _eq_bytes(&drx[0], "d4", 2) then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 365
	end
	if dsrc.family ~= udp.AF_IPV6 or dsrc.port ~= dc4_port then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 366
	end
	if dsrc.ip[10] ~= 0xFF or dsrc.ip[11] ~= 0xFF or dsrc.ip[12] ~= 127 or dsrc.ip[15] ~= 1 then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 367
	end
	if udp.send_to(&dual, &dsrc, "r4", 2) ~= 2 then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 368
	end
	drn = udp.recv_from_timeout(&dc4, &drx[0], 64, &dtmp, 1000)
	if drn ~= 2 or not _eq_bytes(&drx[0], "r4", 2) then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 369
	end
	if dtmp.family ~= udp.AF_IPV4 or dtmp.port ~= dport or dtmp.ip[0] ~= 127 or dtmp.ip[3] ~= 1 then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 370
	end

	// Dual-stack socket can send explicitly to an IPv4 address (mapped)
	local dst4_local: udp.UdpAddr
	udp.addr_loopback(dc4_port, &dst4_local)
	if udp.send_to(&dual, &dst4_local, "m4", 2) ~= 2 then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 371
	end
	drn = udp.recv_from_timeout(&dc4, &drx[0], 64, &dtmp, 1000)
	if drn ~= 2 or not _eq_bytes(&drx[0], "m4", 2) then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 372
	end

	// Dual-stack connected to IPv4 peer
	local dcc: udp.UdpSocket
	if udp.open_dual(&dcc) ~= udp.OK then
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 373
	end
	if udp.connect_addr(&dcc, &dst4_local) ~= udp.OK then
		udp.close(&dcc)
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 374
	end
	if udp.send(&dcc, "mc", 2) ~= 2 then
		udp.close(&dcc)
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 375
	end
	drn = udp.recv_from_timeout(&dc4, &drx[0], 64, &dtmp, 1000)
	if drn ~= 2 or not _eq_bytes(&drx[0], "mc", 2) then
		udp.close(&dcc)
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 376
	end
	if udp.send_to(&dc4, &dtmp, "mr", 2) ~= 2 then
		udp.close(&dcc)
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 377
	end
	drn = udp.recv_timeout(&dcc, &drx[0], 64, 1000)
	if drn ~= 2 or not _eq_bytes(&drx[0], "mr", 2) then
		udp.close(&dcc)
		udp.close(&dc4)
		udp.close(&dc6)
		udp.close(&dual)
		return 378
	end
	udp.close(&dcc)
	udp.close(&dc4)
	udp.close(&dc6)
	udp.close(&dual)

	// bind_dual convenience opens and binds a dual-stack socket
	local bds: udp.UdpSocket
	if udp.bind_dual(&bds, 0) ~= udp.OK then return 380 end
	if bds.family ~= udp.AF_IPV6 or bds._pad ~= 1 then
		udp.close(&bds)
		return 381
	end
	if udp.local_port(&bds) == 0 then
		udp.close(&bds)
		return 382
	end
	udp.close(&bds)

	return 0
end

end
EOF

"$HYDRO" compile "$TMP/udp_test.hydro" -o "$TMP/udp_test.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as host
import "std/mem.hydro" as mem
import "std/os/net.asm" as net
import "std/os/poll.asm" as poll
import "std/net/udp.hydro" as udp
import "$TMP/udp_test.asm" as t

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=t.run_tests)

emit mem.text
emit net.text
emit poll.text
emit udp.text
emit t.text
emit t.rodata

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/udp_x64"
	chmod +x "$TMP/udp_x64"
	run_x64 "$TMP/udp_x64"
	echo "PASS: sysv_x64 UDP runtime suite (exit 0)"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/udp_a64"
	chmod +x "$TMP/udp_a64"
	run_a64 "$TMP/udp_a64"
	echo "PASS: aapcs64 UDP runtime suite (exit 0)"
fi

echo "ALL std/net/udp TESTS PASSED!"
