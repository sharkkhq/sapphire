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
import "std/net/udp.asm" as udp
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
check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt std/net/udp.asm)
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	echo "FAIL: std/net/udp.asm failed strict contract/pin-safe/fmt check"
	exit 1
fi
echo "PASS: std/net/udp.asm contracts + pin-safe + fmt PROVEN (0 findings on sysv_x64 & aapcs64)."

echo "=== 3. Dual-Arch Runtime Suite (sysv_x64 + aapcs64 QEMU) ==="
cat > "$TMP/udp_test.hydro" <<'EOF'
import "std/net/udp.asm" as udp
import "std/mem.asm" as mem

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
	return 0
end

end
EOF

"$HYDRO" compile "$TMP/udp_test.hydro" -o "$TMP/udp_test.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as host
import "std/mem.asm" as mem
import "std/os/net.asm" as net
import "std/os/poll.asm" as poll
import "std/net/udp.asm" as udp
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
