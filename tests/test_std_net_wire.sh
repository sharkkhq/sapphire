#!/usr/bin/env bash
# tests/test_std_net_wire.sh — Dual-Arch (sysv_x64 + aapcs64 + darwin_a64) Wire, DHCPv4 & DNS Ext Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_net_wire.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

MODULES=(
    std/net/wire.hydro
    std/net/dhcp4.hydro
    std/net/dns.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/net/wire.hydro" as wire
import "std/net/dhcp4.hydro" as dhcp4
import "std/net/dns.hydro" as dns
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64 win64_a64 darwin_x64; do
    "$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
    sz=$(wc -c < "$TMP/imp_${abi}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
        exit 1
    fi
done

if grep -rnE 'import[[:space:]]+"std/(os|abi/linux)' "${MODULES[@]}"; then
    echo "FAIL: Layer 1 module imports OS/Linux module"
    exit 1
fi
if grep -rnE '(^|[[:space:]])(svc|syscall|sys_trap)([[:space:]]|$)' "${MODULES[@]}"; then
    echo "FAIL: Layer 1 module contains svc/syscall/sys_trap"
    exit 1
fi
if grep -rn 'abi\.s5' "${MODULES[@]}"; then
    echo "FAIL: abi.s5 found in Layer 1 std/ module"
    exit 1
fi
echo "PASS: 0-byte import on all 6 ABIs and 100% Layer 1 freestanding + pin-safe."

echo "=== 2. Contracts, Pin-Safety, --no-simd, --lint, --fmt (all 6 ABIs) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/net/checksum.hydro" as csum
import "std/net/wire.hydro" as wire
import "std/net/dhcp4.hydro" as dhcp4
import "std/net/dns.hydro" as dns

org 0x400000

emit csum.text
emit wire.text
emit dhcp4.text
emit dns.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64,darwin_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm")
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '38 proven, 0 violated, 0 unproven, 0 findings')" -ne 5 ]; then
    echo "FAIL: expected '38 proven, 0 violated, 0 unproven, 0 findings' on 5 non-win64_x64 targets"
    exit 1
fi
if [ "$(printf '%s\n' "$check_out" | grep -c '32 proven, 0 violated, 0 unproven, 0 findings')" -ne 1 ]; then
    echo "FAIL: expected '32 proven, 0 violated, 0 unproven, 0 findings' on win64_x64"
    exit 1
fi
echo "PASS: 38/38 (32/32 win64_x64) contracts PROVEN with 0 violated, 0 unproven, 0 findings on all 6 targets!"

echo "=== 2a. Per-File --no-simd --contracts --lint --fmt --pin-safe Gate ==="
for mod in "${MODULES[@]}"; do
    mod_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64,darwin_x64 --no-simd --contracts --lint --fmt --pin-safe "$mod")
    if [ "$(printf '%s\n' "$mod_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
        echo "$mod_out"
        echo "FAIL: $mod failed per-file --contracts --lint --fmt --pin-safe gate"
        exit 1
    fi
done
echo "PASS: wire.asm, dhcp4.asm, dns.asm all passed per-file --contracts --lint --fmt --pin-safe (0 findings on all 6 targets)!"

if [ -x ./hydro ]; then
    echo "=== 2b. Hydro FFI Check (wire, dhcp4, dns) ==="
    cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/net/wire.hydro" as wire
import "std/net/dhcp4.hydro" as dhcp4
import "std/net/dns.hydro" as dns

region text
export function check_wire_l2_l3(p: *const u8, out: *u8, arp: *const wire.ArpPacket, ip4: *const wire.Ipv4Hdr, ip6: *const wire.Ipv6Hdr, icmp: *const wire.IcmpHdr): usize
	local n1: usize = wire.build_arp(out, 64, arp)
	local n2: usize = wire.build_ipv4(out, 64, ip4)
	local n3: usize = wire.build_ipv6(out, 64, ip6)
	local n4: usize = wire.build_icmp4(out, 64, icmp, p, 0)
	return n1 + n2 + n3 + n4
end

export function check_wire_l4(p: *const u8, out: *u8, ip4: *const wire.Ipv4Hdr, ndp: *const wire.NdpBuildDesc, udp: *const wire.UdpHdr, tcp: *const wire.TcpHdr): usize
	local n5: usize = wire.build_icmp6_ndp(out, 64, p, p, ndp)
	local n6: usize = wire.build_udp_v4(out, 64, ip4, udp, p, 0)
	local n7: usize = wire.build_tcp_syn_v4(out, 64, ip4, tcp)
	return n5 + n6 + n7
end

export function check_dhcp_dns(p: *const u8, out: *u8, dmsg: *dhcp4.Dhcp4Msg, qopts: *const dns.DnsQueryOpts, iter: *dns.DnsRrIter, rr: *dns.DnsRr): usize
	local n8: usize = dhcp4.build_discover(out, 300, 1, p)
	local ok1: bool = dhcp4.parse(p, 240, dmsg)
	local qlen: isize = dns.build_query_ex(out, 128, p, 0, qopts)
	local ok2: bool = dns.rr_iter_init(p, 12, iter)
	local st: i64 = dns.rr_iter_next(p, 12, iter, rr)
	if ok1 and ok2 and qlen >= 0 and st >= 0 then
		return n8
	end
	return 0
end

export function check_wire_desc(out: *u8, eth: *const wire.EthBuildDesc, udp: *const wire.UdpBuildDesc): usize
	local n1: usize = wire.build_eth_desc(out, 64, eth)
	local n2: usize = wire.build_udp_v4_desc(out, 64, udp)
	return n1 + n2
end

export function check_dns_desc(p: *const u8, out: *u8, qd: *const dns.DnsQueryExDesc, nd: *dns.DnsDecodeNameDesc): isize
	local qlen: isize = dns.build_query_desc(out, 128, qd)
	local nlen: isize = dns.decode_name_desc(p, 12, nd)
	if qlen >= 0 and nlen >= 0 then
		return qlen
	end
	return nlen
end
end
EOF
    ./hydro check "$TMP/check_hydro.hydro"
    echo "PASS: ./hydro check succeeded importing wire.asm, dhcp4.asm, and dns.asm!"
fi

echo "=== 3. Dual-Arch Runtime RFC Vector & Negative Bounds Test Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/net/checksum.hydro" as csum
import "std/net/wire.hydro" as wire
import "std/net/dhcp4.hydro" as dhcp4
import "std/net/dns.hydro" as dns

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// ---- Read-Only Test Vectors ----
align 8
v_mac_dst:  byte 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff
v_mac_src:  byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66
v_mac_zero: byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00

// Double-tagged QinQ (0x88A8 outer=0x00C8, 0x8100 inner=0x012C, ethertype=0x86DD) + 4B payload
v_eth_qinq:
	byte 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff
	byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66
	byte 0x88, 0xa8, 0x00, 0xc8
	byte 0x81, 0x00, 0x01, 0x2c
	byte 0x86, 0xdd
	byte 0xde, 0xad, 0xbe, 0xef

// IPv6 addresses: 2001:db8::1, 2001:db8::2, fe80::1
v_ip6_src: byte 0x20, 0x01, 0x0d, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01
v_ip6_dst: byte 0x20, 0x01, 0x0d, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x02
v_ip6_tgt: byte 0xfe, 0x80, 0x00, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01

v_ping_pay: byte "PING"
v_udp_pay:  byte "hello"

// Full TCP header with options: MSS=1460, SACK_PERM, TS(0x12345678, 0x9abcdef0), NOP, WScale=8
v_tcp_full:
	byte 0x13, 0x88, 0x01, 0xbb
	byte 0x01, 0x02, 0x03, 0x04
	byte 0x05, 0x06, 0x07, 0x08
	byte 0xa0, 0x12, 0x72, 0x10
	byte 0x00, 0x00, 0x00, 0x00
	byte 0x02, 0x04, 0x05, 0xb4
	byte 0x04, 0x02
	byte 0x08, 0x0a, 0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0
	byte 0x01, 0x03, 0x03, 0x08
	byte 0xaa, 0xbb

// Malformed TCP header: option kind=2 with len=0 (must reject!)
v_tcp_bad_opt0:
	byte 0x13, 0x88, 0x01, 0xbb
	byte 0, 0, 0, 1, 0, 0, 0, 0
	byte 0x60, 0x02, 0xff, 0xff, 0, 0, 0, 0
	byte 0x02, 0x00, 0x00, 0x00

// Malformed TCP header: option kind=2 with len=10 extending past hdr_len (24B)
v_tcp_bad_oob:
	byte 0x13, 0x88, 0x01, 0xbb
	byte 0, 0, 0, 1, 0, 0, 0, 0
	byte 0x60, 0x02, 0xff, 0xff, 0, 0, 0, 0
	byte 0x02, 0x0a, 0x05, 0xb4

// DNS domain strings
s_dom_ex:  byte "example.com"
s_dom_srv: byte "_sip._tcp.example.com"
s_dom_www: byte "www.example.com"

// Synthetic multi-RR DNS response (102B)
v_dns_resp:
	byte 0x12, 0x34, 0x81, 0x80, 0x00, 0x01, 0x00, 0x02, 0x00, 0x01, 0x00, 0x01
	byte 7, "example", 3, "com", 0, 0x00, 0x01, 0x00, 0x01
	byte 0xc0, 0x0c, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x01, 0x2c, 0x00, 0x04, 93, 184, 216, 34
	byte 3, "www", 0xc0, 0x0c, 0x00, 0x1c, 0x00, 0x01, 0x00, 0x00, 0x02, 0x58, 0x00, 0x10
	byte 0x20, 0x01, 0x0d, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01
	byte 0xc0, 0x0c, 0x00, 0x02, 0x00, 0x01, 0x00, 0x00, 0x00, 0x78, 0x00, 0x02, 0xc0, 0x0c
	byte 0x00, 0x00, 0x29, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
v_dns_resp_len = 102
assert $ - v_dns_resp == v_dns_resp_len

// Malicious DNS packets for decode_name cycle / OOB tests
v_dns_self_loop:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xc0, 0x0c
v_dns_2cycle:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xc0, 0x0e, 0xc0, 0x0c
v_dns_oob_ptr:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xc0, 0xff
v_dns_bad_lbl:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x40, 0x00

emit csum.text
emit wire.text
emit dhcp4.text
emit dns.text

contract fail
	inputs    abi.arg0
	clobbers  abi.syscall_clobbers
	noreturn
end
fail:
	do
		let code @ abi.arg0
		sys_trap lsys.SYS_EXIT_GROUP
	end

contract memeq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
memeq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, len @ abi.arg2
		let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1, out @ abi.ret0

		idx = 0
		while idx <u len do
			ba = mem8[pa + idx]
			bb = mem8[pb + idx]
			if ba ~= bb then
				out = 0
				ret
			end
			idx += 1
		end
		out = 1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pkt @ abi.s0, st @ abi.s1, desc @ abi.s2, desc2 @ abi.s3

		addr.near @pkt, work_pkt
		addr.near @st, work_struct
		addr.near @desc, work_desc
		addr.near @desc2, work_desc2

		// ================================================================
		// Test 1: Ethernet II + Single 802.1Q VLAN + Double 802.1ad QinQ
		// ================================================================
		a0 = pkt
		a1 = 512
		addr.near @a2, v_mac_dst
		addr.near @a3, v_mac_src
		movi @a4, wire.ETH_IPV4
		a5 = 0
		invoke wire.build_eth
		if r0 ~= 14 then
			a0 = 10
			invoke fail
		end
		a0 = pkt
		a1 = 20
		a2 = st
		invoke wire.parse_eth
		if r0 ~= 1 then
			a0 = 11
			invoke fail
		end
		t0 = mem16[st + wire.EthFrame.ethertype]
		t1 = wire.ETH_IPV4
		if t0 ~= t1 then
			a0 = 12
			invoke fail
		end
		t0 = mem8[st + wire.EthFrame.vlan_count]
		if t0 ~= 0 then
			a0 = 13
			invoke fail
		end
		t0 = mem32[st + wire.EthFrame.payload_off]
		t1 = mem32[st + wire.EthFrame.payload_len]
		if t0 ~= 14 then
			a0 = 14
			invoke fail
		end
		if t1 ~= 6 then
			a0 = 15
			invoke fail
		end

		// Single 802.1Q VLAN (18B, TCI=0x0064)
		a0 = pkt
		a1 = 512
		addr.near @a2, v_mac_dst
		addr.near @a3, v_mac_src
		movi @a4, wire.ETH_IPV4
		a5 = 0x0064
		invoke wire.build_eth
		if r0 ~= 18 then
			a0 = 16
			invoke fail
		end
		a0 = pkt
		a1 = 24
		a2 = st
		invoke wire.parse_eth
		if r0 ~= 1 then
			a0 = 17
			invoke fail
		end
		t0 = mem8[st + wire.EthFrame.vlan_count]
		if t0 ~= 1 then
			a0 = 18
			invoke fail
		end
		t0 = mem16[st + wire.EthFrame.outer_vlan]
		if t0 ~= 0x0064 then
			a0 = 19
			invoke fail
		end
		t0 = mem32[st + wire.EthFrame.payload_off]
		if t0 ~= 18 then
			a0 = 20
			invoke fail
		end

		// Double 802.1ad QinQ (22B hdr + 4B payload)
		addr.near @a0, v_eth_qinq
		a1 = 26
		a2 = st
		invoke wire.parse_eth
		if r0 ~= 1 then
			a0 = 21
			invoke fail
		end
		t0 = mem8[st + wire.EthFrame.vlan_count]
		if t0 ~= 2 then
			a0 = 22
			invoke fail
		end
		t0 = mem16[st + wire.EthFrame.outer_vlan]
		if t0 ~= 0x00c8 then
			a0 = 23
			invoke fail
		end
		t0 = mem16[st + wire.EthFrame.inner_vlan]
		if t0 ~= 0x012c then
			a0 = 24
			invoke fail
		end
		t0 = mem16[st + wire.EthFrame.ethertype]
		t1 = wire.ETH_IPV6
		if t0 ~= t1 then
			a0 = 25
			invoke fail
		end
		t0 = mem32[st + wire.EthFrame.payload_off]
		t1 = mem32[st + wire.EthFrame.payload_len]
		if t0 ~= 22 then
			a0 = 26
			invoke fail
		end
		if t1 ~= 4 then
			a0 = 27
			invoke fail
		end

		// Negative: truncated Ethernet & truncated VLAN
		addr.near @a0, v_eth_qinq
		a1 = 13
		a2 = st
		invoke wire.parse_eth
		if r0 ~= 0 then
			a0 = 28
			invoke fail
		end
		addr.near @a0, v_eth_qinq
		a1 = 16
		a2 = st
		invoke wire.parse_eth
		if r0 ~= 0 then
			a0 = 29
			invoke fail
		end

		// ================================================================
		// Test 2: ARP (RFC 826) — 3-arg struct builder
		// ================================================================
		t0 = wire.ARP_REQUEST
		mem16[desc + wire.ArpPacket.oper] = t0
		addr.near @t1, v_mac_src
		t0 = mem32[t1 + 0]
		mem32[desc + wire.ArpPacket.sha + 0] = t0
		t0 = mem16[t1 + 4]
		mem16[desc + wire.ArpPacket.sha + 4] = t0
		movi @t0, 0x0a01a8c0
		mem32[desc + wire.ArpPacket.spa] = t0
		t0 = 0
		mem32[desc + wire.ArpPacket.tha + 0] = t0
		mem16[desc + wire.ArpPacket.tha + 4] = t0
		movi @t0, 0x0101a8c0
		mem32[desc + wire.ArpPacket.tpa] = t0

		a0 = pkt
		a1 = 512
		a2 = desc
		invoke wire.build_arp
		if r0 ~= 28 then
			a0 = 30
			invoke fail
		end
		a0 = pkt
		a1 = 28
		a2 = st
		invoke wire.parse_arp
		if r0 ~= 1 then
			a0 = 31
			invoke fail
		end
		t0 = mem16[st + wire.ArpPacket.oper]
		if t0 ~= wire.ARP_REQUEST then
			a0 = 32
			invoke fail
		end
		t0 = mem32[st + wire.ArpPacket.spa]
		movi @t1, 0x0a01a8c0
		if t0 ~= t1 then
			a0 = 33
			invoke fail
		end
		t0 = mem32[st + wire.ArpPacket.tpa]
		movi @t1, 0x0101a8c0
		if t0 ~= t1 then
			a0 = 34
			invoke fail
		end
		a0 = pkt
		a1 = 27
		a2 = st
		invoke wire.parse_arp
		if r0 ~= 0 then
			a0 = 35
			invoke fail
		end

		// ================================================================
		// Test 3: IPv4 (RFC 791) — 3-arg struct builder + bad checksum rejection
		// ================================================================
		t0 = 0
		mem8[desc + wire.Ipv4Hdr.dscp_ecn] = t0
		mem16[desc + wire.Ipv4Hdr.flags_frag] = t0
		movi @t0, 0x1234
		mem16[desc + wire.Ipv4Hdr.id] = t0
		t0 = 64
		mem8[desc + wire.Ipv4Hdr.ttl] = t0
		t0 = wire.PROTO_UDP
		mem8[desc + wire.Ipv4Hdr.proto] = t0
		movi @t0, 0x0100a8c0
		mem32[desc + wire.Ipv4Hdr.src] = t0
		movi @t0, 0xc700a8c0
		mem32[desc + wire.Ipv4Hdr.dst] = t0
		t0 = 16
		mem32[desc + wire.Ipv4Hdr.payload_len] = t0

		a0 = pkt
		a1 = 512
		a2 = desc
		invoke wire.build_ipv4
		if r0 ~= 20 then
			a0 = 40
			invoke fail
		end
		a0 = pkt
		a1 = 36
		a2 = st
		invoke wire.parse_ipv4
		if r0 ~= 1 then
			a0 = 41
			invoke fail
		end
		t0 = mem8[st + wire.Ipv4Hdr.ihl]
		if t0 ~= 5 then
			a0 = 42
			invoke fail
		end
		t0 = mem16[st + wire.Ipv4Hdr.total_len]
		if t0 ~= 36 then
			a0 = 43
			invoke fail
		end
		t0 = mem16[st + wire.Ipv4Hdr.id]
		movi @t1, 0x1234
		if t0 ~= t1 then
			a0 = 44
			invoke fail
		end
		t0 = mem32[st + wire.Ipv4Hdr.src]
		movi @t1, 0x0100a8c0
		if t0 ~= t1 then
			a0 = 45
			invoke fail
		end
		t0 = mem32[st + wire.Ipv4Hdr.payload_len]
		if t0 ~= 16 then
			a0 = 46
			invoke fail
		end
		// Corrupt TTL byte -> checksum MUST fail!
		t0 = 63
		mem8[pkt + 8] = t0
		a0 = pkt
		a1 = 36
		a2 = st
		invoke wire.parse_ipv4
		if r0 ~= 0 then
			a0 = 47
			invoke fail
		end

		// ================================================================
		// Test 4: IPv6 (RFC 8200) — 3-arg struct builder
		// ================================================================
		t0 = 32
		mem16[desc + wire.Ipv6Hdr.payload_len] = t0
		t0 = wire.PROTO_ICMPV6
		mem8[desc + wire.Ipv6Hdr.next_hdr] = t0
		t0 = 255
		mem8[desc + wire.Ipv6Hdr.hop_limit] = t0
		addr.near @t1, v_ip6_src
		t0 = mem64[t1 + 0]
		mem64[desc + wire.Ipv6Hdr.src + 0] = t0
		t0 = mem64[t1 + 8]
		mem64[desc + wire.Ipv6Hdr.src + 8] = t0
		addr.near @t1, v_ip6_dst
		t0 = mem64[t1 + 0]
		mem64[desc + wire.Ipv6Hdr.dst + 0] = t0
		t0 = mem64[t1 + 8]
		mem64[desc + wire.Ipv6Hdr.dst + 8] = t0

		a0 = pkt
		a1 = 512
		a2 = desc
		invoke wire.build_ipv6
		if r0 ~= 40 then
			a0 = 50
			invoke fail
		end
		a0 = pkt
		a1 = 72
		a2 = st
		invoke wire.parse_ipv6
		if r0 ~= 1 then
			a0 = 51
			invoke fail
		end
		t0 = mem16[st + wire.Ipv6Hdr.payload_len]
		if t0 ~= 32 then
			a0 = 52
			invoke fail
		end
		t0 = mem8[st + wire.Ipv6Hdr.next_hdr]
		if t0 ~= wire.PROTO_ICMPV6 then
			a0 = 53
			invoke fail
		end
		t0 = mem8[st + wire.Ipv6Hdr.hop_limit]
		if t0 ~= 255 then
			a0 = 54
			invoke fail
		end
		a0 = pkt
		a1 = 71
		a2 = st
		invoke wire.parse_ipv6
		if r0 ~= 0 then
			a0 = 55
			invoke fail
		end

		// ================================================================
		// Test 5: ICMPv4 + ICMPv6 NDP NS & NA (5-arg struct builders)
		// ================================================================
		t0 = wire.ICMP4_ECHO_REQ
		mem8[desc + wire.IcmpHdr.type] = t0
		t0 = 0
		mem8[desc + wire.IcmpHdr.code] = t0
		movi @t0, 0x01003412
		mem32[desc + wire.IcmpHdr.rest_u32] = t0

		a0 = pkt
		a1 = 512
		a2 = desc
		addr.near @a3, v_ping_pay
		a4 = 4
		invoke wire.build_icmp4
		if r0 ~= 12 then
			a0 = 60
			invoke fail
		end
		a0 = pkt
		a1 = 12
		invoke csum.checksum
		if r0 ~= 0 then
			a0 = 61
			invoke fail
		end
		a0 = pkt
		a1 = 12
		a2 = st
		invoke wire.parse_icmp
		if r0 ~= 1 then
			a0 = 62
			invoke fail
		end
		t0 = mem8[st + wire.IcmpHdr.type]
		if t0 ~= wire.ICMP4_ECHO_REQ then
			a0 = 63
			invoke fail
		end
		t0 = mem32[st + wire.IcmpHdr.payload_len]
		if t0 ~= 4 then
			a0 = 64
			invoke fail
		end

		// 5b. ICMPv6 NDP Neighbor Solicitation (with SLLA opt_type=1)
		t0 = wire.ICMP6_NDP_NS
		mem8[desc + wire.NdpBuildDesc.type] = t0
		t0 = 1
		mem8[desc + wire.NdpBuildDesc.opt_type] = t0
		t0 = 0
		mem32[desc + wire.NdpBuildDesc.flags_be] = t0
		addr.near @t1, v_ip6_tgt
		t0 = mem64[t1 + 0]
		mem64[desc + wire.NdpBuildDesc.target + 0] = t0
		t0 = mem64[t1 + 8]
		mem64[desc + wire.NdpBuildDesc.target + 8] = t0
		addr.near @t1, v_mac_src
		t0 = mem32[t1 + 0]
		mem32[desc + wire.NdpBuildDesc.mac + 0] = t0
		t0 = mem16[t1 + 4]
		mem16[desc + wire.NdpBuildDesc.mac + 4] = t0

		a0 = pkt
		a1 = 512
		addr.near @a2, v_ip6_src
		addr.near @a3, v_ip6_dst
		a4 = desc
		invoke wire.build_icmp6_ndp
		if r0 ~= 32 then
			a0 = 65
			invoke fail
		end
		addr.near @a0, v_ip6_src
		addr.near @a1, v_ip6_dst
		a2 = wire.PROTO_ICMPV6
		a3 = 32
		invoke csum.pseudo_ipv6
		a0 := r0
		a1 = pkt
		a2 = 32
		invoke csum.sum_update
		a0 := r0
		invoke csum.finish
		if r0 ~= 0 then
			a0 = 66
			invoke fail
		end
		a0 = pkt
		a1 = 32
		a2 = st
		invoke wire.parse_icmp
		if r0 ~= 1 then
			a0 = 67
			invoke fail
		end
		t0 = mem8[st + wire.IcmpHdr.type]
		if t0 ~= wire.ICMP6_NDP_NS then
			a0 = 68
			invoke fail
		end

		// 5c. ICMPv6 NDP Neighbor Advertisement (no option -> 24B)
		t0 = wire.ICMP6_NDP_NA
		mem8[desc + wire.NdpBuildDesc.type] = t0
		t0 = 0
		mem8[desc + wire.NdpBuildDesc.opt_type] = t0
		t0 = 0x60
		mem32[desc + wire.NdpBuildDesc.flags_be] = t0

		a0 = pkt
		a1 = 512
		addr.near @a2, v_ip6_src
		addr.near @a3, v_ip6_dst
		a4 = desc
		invoke wire.build_icmp6_ndp
		if r0 ~= 24 then
			a0 = 69
			invoke fail
		end

		// ================================================================
		// Test 6: UDP (RFC 768) — 6-arg struct builder
		// ================================================================
		movi @t0, 0x0100a8c0
		mem32[desc + wire.Ipv4Hdr.src] = t0
		movi @t0, 0xc700a8c0
		mem32[desc + wire.Ipv4Hdr.dst] = t0
		movi @t0, 5353
		mem16[desc2 + wire.UdpHdr.src_port] = t0
		t0 = 53
		mem16[desc2 + wire.UdpHdr.dst_port] = t0

		a0 = pkt
		a1 = 512
		a2 = desc
		a3 = desc2
		addr.near @a4, v_udp_pay
		a5 = 5
		invoke wire.build_udp_v4
		if r0 ~= 13 then
			a0 = 70
			invoke fail
		end
		movi @a0, 0x0100a8c0
		movi @a1, 0xc700a8c0
		a2 = wire.PROTO_UDP
		a3 = 13
		invoke csum.pseudo_ipv4
		a0 := r0
		a1 = pkt
		a2 = 13
		invoke csum.sum_update
		a0 := r0
		invoke csum.finish
		if r0 ~= 0 then
			a0 = 71
			invoke fail
		end
		a0 = pkt
		a1 = 13
		a2 = st
		invoke wire.parse_udp
		if r0 ~= 1 then
			a0 = 72
			invoke fail
		end
		t0 = mem16[st + wire.UdpHdr.src_port]
		movi @t1, 5353
		if t0 ~= t1 then
			a0 = 73
			invoke fail
		end
		t0 = mem16[st + wire.UdpHdr.dst_port]
		if t0 ~= 53 then
			a0 = 74
			invoke fail
		end
		t0 = mem32[st + wire.UdpHdr.payload_len]
		if t0 ~= 5 then
			a0 = 75
			invoke fail
		end

		// ================================================================
		// Test 7: TCP + Options (MSS/WScale/SACK/TS) + Malformed Rejection
		// ================================================================
		movi @t0, 0x0100000a
		mem32[desc + wire.Ipv4Hdr.src] = t0
		movi @t0, 0x0200000a
		mem32[desc + wire.Ipv4Hdr.dst] = t0
		movi @t0, 49152
		mem16[desc2 + wire.TcpHdr.src_port] = t0
		t0 = 443
		mem16[desc2 + wire.TcpHdr.dst_port] = t0
		movi @t0, 0x11223344
		mem32[desc2 + wire.TcpHdr.seq] = t0
		movi @t0, 1460
		mem16[desc2 + wire.TcpHdr.mss] = t0
		t0 = 7
		mem8[desc2 + wire.TcpHdr.wscale] = t0

		a0 = pkt
		a1 = 512
		a2 = desc
		a3 = desc2
		invoke wire.build_tcp_syn_v4
		if r0 ~= 28 then
			a0 = 80
			invoke fail
		end
		movi @a0, 0x0100000a
		movi @a1, 0x0200000a
		a2 = wire.PROTO_TCP
		a3 = 28
		invoke csum.pseudo_ipv4
		a0 := r0
		a1 = pkt
		a2 = 28
		invoke csum.sum_update
		a0 := r0
		invoke csum.finish
		if r0 ~= 0 then
			a0 = 81
			invoke fail
		end
		a0 = pkt
		a1 = 28
		a2 = st
		invoke wire.parse_tcp
		if r0 ~= 1 then
			a0 = 82
			invoke fail
		end
		t0 = mem32[st + wire.TcpHdr.seq]
		movi @t1, 0x11223344
		if t0 ~= t1 then
			a0 = 83
			invoke fail
		end
		t0 = mem16[st + wire.TcpHdr.mss]
		movi @t1, 1460
		if t0 ~= t1 then
			a0 = 84
			invoke fail
		end
		t0 = mem8[st + wire.TcpHdr.wscale]
		if t0 ~= 7 then
			a0 = 85
			invoke fail
		end

		// 7b. Parse full TCP options (MSS + SACK_PERM + TS + WScale)
		addr.near @a0, v_tcp_full
		a1 = 42
		a2 = st
		invoke wire.parse_tcp
		if r0 ~= 1 then
			a0 = 86
			invoke fail
		end
		t0 = mem8[st + wire.TcpHdr.has_sack_perm]
		t1 = mem8[st + wire.TcpHdr.has_ts]
		if t0 ~= 1 then
			a0 = 87
			invoke fail
		end
		if t1 ~= 1 then
			a0 = 88
			invoke fail
		end
		t0 = mem32[st + wire.TcpHdr.ts_val]
		movi @t1, 0x12345678
		if t0 ~= t1 then
			a0 = 89
			invoke fail
		end
		t0 = mem32[st + wire.TcpHdr.ts_ecr]
		movi @t1, 0x9abcdef0
		if t0 ~= t1 then
			a0 = 90
			invoke fail
		end
		t0 = mem8[st + wire.TcpHdr.wscale]
		if t0 ~= 8 then
			a0 = 91
			invoke fail
		end
		t0 = mem32[st + wire.TcpHdr.payload_len]
		if t0 ~= 2 then
			a0 = 92
			invoke fail
		end

		// 7c. Malformed TCP option rejection (len < 2 and OOB len)
		addr.near @a0, v_tcp_bad_opt0
		a1 = 24
		a2 = st
		invoke wire.parse_tcp
		if r0 ~= 0 then
			a0 = 93
			invoke fail
		end
		addr.near @a0, v_tcp_bad_oob
		a1 = 24
		a2 = st
		invoke wire.parse_tcp
		if r0 ~= 0 then
			a0 = 94
			invoke fail
		end

		// ================================================================
		// Test 8: DHCPv4 (DISCOVER / REQUEST / ACK + Negative)
		// ================================================================
		a0 = pkt
		a1 = 512
		movi @a2, 0x3903f326
		addr.near @a3, v_mac_src
		invoke dhcp4.build_discover
		if r0 ~= 249 then
			a0 = 100
			invoke fail
		end
		a0 = pkt
		a1 = 249
		a2 = st
		invoke dhcp4.parse
		if r0 ~= 1 then
			a0 = 101
			invoke fail
		end
		t0 = mem8[st + dhcp4.Dhcp4Msg.msg_type]
		if t0 ~= dhcp4.DHCP_DISCOVER then
			a0 = 102
			invoke fail
		end
		t0 = mem32[st + dhcp4.Dhcp4Msg.xid]
		movi @t1, 0x3903f326
		if t0 ~= t1 then
			a0 = 103
			invoke fail
		end

		a0 = pkt
		a1 = 512
		movi @a2, 0x3903f326
		addr.near @a3, v_mac_src
		movi @a4, 0x3201a8c0
		movi @a5, 0x0101a8c0
		invoke dhcp4.build_request
		if r0 ~= 261 then
			a0 = 104
			invoke fail
		end
		a0 = pkt
		a1 = 261
		a2 = st
		invoke dhcp4.parse
		if r0 ~= 1 then
			a0 = 105
			invoke fail
		end
		t0 = mem8[st + dhcp4.Dhcp4Msg.msg_type]
		if t0 ~= dhcp4.DHCP_REQUEST then
			a0 = 106
			invoke fail
		end
		t0 = mem32[st + dhcp4.Dhcp4Msg.req_ip]
		movi @t1, 0x3201a8c0
		if t0 ~= t1 then
			a0 = 107
			invoke fail
		end
		t0 = mem32[st + dhcp4.Dhcp4Msg.server_id]
		movi @t1, 0x0101a8c0
		if t0 ~= t1 then
			a0 = 108
			invoke fail
		end

		// 8c. Synthesize DHCPv4 ACK with Pad + Subnet + Router + DNS + LeaseTime + End
		t0 = dhcp4.DHCP_OP_REPLY
		mem8[pkt + 0] = t0
		movi @t0, 0x3201a8c0
		mem32[pkt + 16] = t0
		desc2 = pkt
		desc2 += 240
		t0 = dhcp4.DHCP_OPT_PAD
		mem8[desc2 + 0] = t0
		t0 = dhcp4.DHCP_OPT_MSG_TYPE
		mem8[desc2 + 1] = t0
		t0 = 1
		mem8[desc2 + 2] = t0
		t0 = dhcp4.DHCP_ACK
		mem8[desc2 + 3] = t0
		t0 = dhcp4.DHCP_OPT_SUBNET_MASK
		mem8[desc2 + 4] = t0
		t0 = 4
		mem8[desc2 + 5] = t0
		movi @t0, 0x00ffffff
		mem32[desc2 + 6] = t0
		t0 = dhcp4.DHCP_OPT_ROUTER
		mem8[desc2 + 10] = t0
		t0 = 4
		mem8[desc2 + 11] = t0
		movi @t0, 0x0101a8c0
		mem32[desc2 + 12] = t0
		t0 = dhcp4.DHCP_OPT_DNS
		mem8[desc2 + 16] = t0
		t0 = 4
		mem8[desc2 + 17] = t0
		movi @t0, 0x08080808
		mem32[desc2 + 18] = t0
		t0 = dhcp4.DHCP_OPT_LEASE_TIME
		mem8[desc2 + 22] = t0
		t0 = 4
		mem8[desc2 + 23] = t0
		t0 = 0x00
		mem8[desc2 + 24] = t0
		t0 = 0x01
		mem8[desc2 + 25] = t0
		t0 = 0x51
		mem8[desc2 + 26] = t0
		t0 = 0x80
		mem8[desc2 + 27] = t0
		t0 = dhcp4.DHCP_OPT_END
		mem8[desc2 + 28] = t0

		a0 = pkt
		a1 = 269
		a2 = st
		invoke dhcp4.parse
		if r0 ~= 1 then
			a0 = 109
			invoke fail
		end
		t0 = mem8[st + dhcp4.Dhcp4Msg.msg_type]
		if t0 ~= dhcp4.DHCP_ACK then
			a0 = 110
			invoke fail
		end
		t0 = mem32[st + dhcp4.Dhcp4Msg.subnet_mask]
		movi @t1, 0x00ffffff
		if t0 ~= t1 then
			a0 = 111
			invoke fail
		end
		t0 = mem32[st + dhcp4.Dhcp4Msg.dns]
		movi @t1, 0x08080808
		if t0 ~= t1 then
			a0 = 112
			invoke fail
		end
		t0 = mem32[st + dhcp4.Dhcp4Msg.lease_time]
		movi @t1, 86400
		if t0 ~= t1 then
			a0 = 113
			invoke fail
		end
		t0 = 0x00
		mem8[pkt + 236] = t0
		a0 = pkt
		a1 = 269
		a2 = st
		invoke dhcp4.parse
		if r0 ~= 0 then
			a0 = 114
			invoke fail
		end

		// ================================================================
		// Test 9: DNS build_query_ex (5-arg), rr_iter_*, & Loop-Safe decode_name
		// ================================================================
		movi @t0, 0xabcd
		mem16[desc + dns.DnsQueryOpts.txid] = t0
		t0 = dns.QTYPE_AAAA
		mem16[desc + dns.DnsQueryOpts.qtype] = t0
		movi @t0, 4096
		mem16[desc + dns.DnsQueryOpts.edns_udp_size] = t0

		a0 = pkt
		a1 = 512
		addr.near @a2, s_dom_ex
		a3 = 11
		a4 = desc
		invoke dns.build_query_ex
		if r0 ~= 40 then
			a0 = 120
			invoke fail
		end
		a0 = pkt
		a1 = 40
		addr.near @a2, dns_iter
		invoke dns.rr_iter_init
		if r0 ~= 1 then
			a0 = 121
			invoke fail
		end
		a0 = pkt
		a1 = 40
		addr.near @a2, dns_iter
		a3 = st
		invoke dns.rr_iter_next
		if r0 ~= 1 then
			a0 = 122
			invoke fail
		end
		t0 = mem16[st + dns.DnsRr.rtype]
		if t0 ~= dns.QTYPE_OPT then
			a0 = 123
			invoke fail
		end
		t0 = mem16[st + dns.DnsRr.rclass]
		movi @t1, 4096
		if t0 ~= t1 then
			a0 = 124
			invoke fail
		end
		a0 = pkt
		a1 = 40
		addr.near @a2, dns_iter
		a3 = st
		invoke dns.rr_iter_next
		if r0 ~= 0 then
			a0 = 125
			invoke fail
		end

		// 9b. build_query_ex(SRV, no EDNS)
		t0 = 0x0042
		mem16[desc + dns.DnsQueryOpts.txid] = t0
		t0 = dns.QTYPE_SRV
		mem16[desc + dns.DnsQueryOpts.qtype] = t0
		t0 = 0
		mem16[desc + dns.DnsQueryOpts.edns_udp_size] = t0

		a0 = pkt
		a1 = 512
		addr.near @a2, s_dom_srv
		a3 = 21
		a4 = desc
		invoke dns.build_query_ex
		if r0 ~= 39 then
			a0 = 126
			invoke fail
		end

		// 9c. Multi-RR DNS response iteration + compressed decode_name
		addr.near @a0, v_dns_resp
		a1 = v_dns_resp_len
		addr.near @a2, dns_iter
		invoke dns.rr_iter_init
		if r0 ~= 1 then
			a0 = 127
			invoke fail
		end

		// RR 1: A record
		addr.near @a0, v_dns_resp
		a1 = v_dns_resp_len
		addr.near @a2, dns_iter
		a3 = st
		invoke dns.rr_iter_next
		if r0 ~= 1 then
			a0 = 128
			invoke fail
		end
		t0 = mem16[st + dns.DnsRr.rtype]
		if t0 ~= dns.QTYPE_A then
			a0 = 129
			invoke fail
		end
		t0 = mem32[st + dns.DnsRr.ttl]
		if t0 ~= 300 then
			a0 = 130
			invoke fail
		end

		// RR 2: AAAA record with compressed name "www.example.com"
		addr.near @a0, v_dns_resp
		a1 = v_dns_resp_len
		addr.near @a2, dns_iter
		a3 = st
		invoke dns.rr_iter_next
		if r0 ~= 1 then
			a0 = 131
			invoke fail
		end
		t0 = mem16[st + dns.DnsRr.rtype]
		if t0 ~= dns.QTYPE_AAAA then
			a0 = 132
			invoke fail
		end
		t0 = mem16[st + dns.DnsRr.rdlen]
		if t0 ~= 16 then
			a0 = 133
			invoke fail
		end
		addr.near @a0, v_dns_resp
		a1 = v_dns_resp_len
		a2 = mem32[st + dns.DnsRr.name_off]
		a3 = pkt
		a4 = 256
		addr.near @a5, dns_next_off
		invoke dns.decode_name
		if r0 ~= 15 then
			a0 = 134
			invoke fail
		end
		a0 = pkt
		addr.near @a1, s_dom_www
		a2 = 15
		invoke memeq
		if r0 ~= 1 then
			a0 = 135
			invoke fail
		end
		addr.near @desc2, dns_next_off
		t0 = mem64[desc2]
		if t0 ~= 51 then
			a0 = 136
			invoke fail
		end

		// RR 3: NS, RR 4: OPT, then EOF
		addr.near @a0, v_dns_resp
		a1 = v_dns_resp_len
		addr.near @a2, dns_iter
		a3 = st
		invoke dns.rr_iter_next
		if r0 ~= 1 then
			a0 = 137
			invoke fail
		end
		t0 = mem16[st + dns.DnsRr.rtype]
		if t0 ~= dns.QTYPE_NS then
			a0 = 138
			invoke fail
		end
		addr.near @a0, v_dns_resp
		a1 = v_dns_resp_len
		addr.near @a2, dns_iter
		a3 = st
		invoke dns.rr_iter_next
		if r0 ~= 1 then
			a0 = 139
			invoke fail
		end
		t0 = mem16[st + dns.DnsRr.rtype]
		if t0 ~= dns.QTYPE_OPT then
			a0 = 140
			invoke fail
		end
		addr.near @a0, v_dns_resp
		a1 = v_dns_resp_len
		addr.near @a2, dns_iter
		a3 = st
		invoke dns.rr_iter_next
		if r0 ~= 0 then
			a0 = 141
			invoke fail
		end

		// 9d. Security: decode_name MUST reject self-loop, 2-cycle, OOB ptr, reserved label
		addr.near @a0, v_dns_self_loop
		a1 = 14
		a2 = 12
		a3 = pkt
		a4 = 256
		a5 = 0
		invoke dns.decode_name
		t0 = -1
		if r0 ~= t0 then
			a0 = 142
			invoke fail
		end

		addr.near @a0, v_dns_2cycle
		a1 = 16
		a2 = 12
		a3 = pkt
		a4 = 256
		a5 = 0
		invoke dns.decode_name
		t0 = -1
		if r0 ~= t0 then
			a0 = 143
			invoke fail
		end

		addr.near @a0, v_dns_oob_ptr
		a1 = 14
		a2 = 12
		a3 = pkt
		a4 = 256
		a5 = 0
		invoke dns.decode_name
		t0 = -1
		if r0 ~= t0 then
			a0 = 144
			invoke fail
		end

		addr.near @a0, v_dns_bad_lbl
		a1 = 14
		a2 = 12
		a3 = pkt
		a4 = 256
		a5 = 0
		invoke dns.decode_name
		t0 = -1
		if r0 ~= t0 then
			a0 = 145
			invoke fail
		end

		// ================================================================
		// Test 10: wire.build_tcp_v4, dhcp4.build_reply, dns.parse_query & dns.build_response_a
		// ================================================================
		// 10a. wire.build_tcp_v4 (PSH+ACK with 4-byte payload)
		movi @t0, 0x0202000a // 10.0.2.2
		mem32[desc + wire.Ipv4Hdr.src] = t0
		movi @t0, 0x0f02000a // 10.0.2.15
		mem32[desc + wire.Ipv4Hdr.dst] = t0

		movi @t0, 80
		mem16[desc2 + wire.TcpHdr.src_port] = t0
		movi @t0, 49152
		mem16[desc2 + wire.TcpHdr.dst_port] = t0
		movi @t0, 0x11223344
		mem32[desc2 + wire.TcpHdr.seq] = t0
		movi @t0, 0x55667788
		mem32[desc2 + wire.TcpHdr.ack] = t0
		t0 = wire.TCP_PSH | wire.TCP_ACK
		mem8[desc2 + wire.TcpHdr.flags] = t0
		movi @t0, 32768
		mem16[desc2 + wire.TcpHdr.window] = t0
		t0 = 0
		mem16[desc2 + wire.TcpHdr.urgent] = t0
		mem16[desc2 + wire.TcpHdr.mss] = t0
		mem8[desc2 + wire.TcpHdr.wscale] = t0

		mem64[st + wire.TcpBuildDesc.ip] = desc
		mem64[st + wire.TcpBuildDesc.tcp] = desc2
		addr.near @t0, v_ping_pay
		mem64[st + wire.TcpBuildDesc.payload] = t0
		t0 = 4
		mem64[st + wire.TcpBuildDesc.payload_len] = t0

		a0 = pkt
		a1 = 512
		a2 = st
		invoke wire.build_tcp_v4
		if r0 ~= 24 then
			a0 = 150
			invoke fail
		end
		// Verify IPv4 TCP checksum == 0
		movi @a0, 0x0202000a
		movi @a1, 0x0f02000a
		a2 = wire.PROTO_TCP
		a3 = 24
		invoke csum.pseudo_ipv4
		a0 := r0
		a1 = pkt
		a2 = 24
		invoke csum.sum_update
		a0 := r0
		invoke csum.finish
		if r0 ~= 0 then
			a0 = 151
			invoke fail
		end
		a0 = pkt
		a1 = 24
		a2 = st
		invoke wire.parse_tcp
		if r0 ~= 1 then
			a0 = 152
			invoke fail
		end
		t0 = mem32[st + wire.TcpHdr.payload_len]
		if t0 ~= 4 then
			a0 = 153
			invoke fail
		end
		t0 = mem8[st + wire.TcpHdr.flags]
		if t0 ~= (wire.TCP_PSH | wire.TCP_ACK) then
			a0 = 154
			invoke fail
		end

		// 10b. dhcp4.build_reply (OFFER round-trip via dhcp4.parse)
		t0 = 0
		mem64[desc + 0] = t0
		mem64[desc + 8] = t0
		mem64[desc + 16] = t0
		mem64[desc + 24] = t0
		mem64[desc + 32] = t0
		mem64[desc + 40] = t0
		mem64[desc + 48] = t0
		mem32[desc + 56] = t0
		t0 = dhcp4.DHCP_OFFER
		mem8[desc + dhcp4.Dhcp4Msg.msg_type] = t0
		movi @t0, 0x12345678
		mem32[desc + dhcp4.Dhcp4Msg.xid] = t0
		movi @t0, 0x0f02000a
		mem32[desc + dhcp4.Dhcp4Msg.yiaddr] = t0
		movi @t0, 0x0202000a
		mem32[desc + dhcp4.Dhcp4Msg.siaddr] = t0
		mem32[desc + dhcp4.Dhcp4Msg.server_id] = t0
		mem32[desc + dhcp4.Dhcp4Msg.router] = t0
		movi @t0, 0x00ffffff
		mem32[desc + dhcp4.Dhcp4Msg.subnet_mask] = t0
		movi @t0, 0x0302000a
		mem32[desc + dhcp4.Dhcp4Msg.dns] = t0
		movi @t0, 86400
		mem32[desc + dhcp4.Dhcp4Msg.lease_time] = t0

		a0 = pkt
		a1 = 512
		a2 = desc
		invoke dhcp4.build_reply
		if r0 ~= 274 then
			a0 = 155
			invoke fail
		end
		a0 = pkt
		a1 = 274
		a2 = st
		invoke dhcp4.parse
		if r0 ~= 1 then
			a0 = 156
			invoke fail
		end
		t0 = mem8[st + dhcp4.Dhcp4Msg.msg_type]
		if t0 ~= dhcp4.DHCP_OFFER then
			a0 = 157
			invoke fail
		end
		t0 = mem32[st + dhcp4.Dhcp4Msg.yiaddr]
		movi @t1, 0x0f02000a
		if t0 ~= t1 then
			a0 = 158
			invoke fail
		end
		t0 = mem32[st + dhcp4.Dhcp4Msg.dns]
		movi @t1, 0x0302000a
		if t0 ~= t1 then
			a0 = 159
			invoke fail
		end

		// 10c. dns.parse_query + dns.build_response_a round-trip via dns.parse_response_a
		movi @t0, 0x55aa
		mem16[desc + dns.DnsQueryOpts.txid] = t0
		t0 = dns.QTYPE_A
		mem16[desc + dns.DnsQueryOpts.qtype] = t0
		t0 = 0
		mem16[desc + dns.DnsQueryOpts.edns_udp_size] = t0
		a0 = pkt
		a1 = 512
		addr.near @a2, s_dom_ex
		a3 = 11
		a4 = desc
		invoke dns.build_query_ex
		if r0 ~= 29 then
			a0 = 160
			invoke fail
		end
		a0 = pkt
		a1 = 29
		a2 = st
		invoke dns.parse_query
		if r0 ~= 1 then
			a0 = 161
			invoke fail
		end
		t0 = mem16[st + dns.DnsQuery.txid]
		movi @t1, 0x55aa
		if t0 ~= t1 then
			a0 = 162
			invoke fail
		end
		t0 = mem16[st + dns.DnsQuery.qtype]
		if t0 ~= dns.QTYPE_A then
			a0 = 163
			invoke fail
		end
		t0 = mem32[st + dns.DnsQuery.qend_off]
		if t0 ~= 29 then
			a0 = 164
			invoke fail
		end

		mem64[desc + dns.DnsReplyDesc.req_pkt] = pkt
		t0 = 29
		mem64[desc + dns.DnsReplyDesc.req_len] = t0
		movi @t0, 0x04030201 // 1.2.3.4
		mem32[desc + dns.DnsReplyDesc.ipv4_net] = t0
		t0 = 60
		mem32[desc + dns.DnsReplyDesc.ttl] = t0
		t0 = 0
		mem8[desc + dns.DnsReplyDesc.rcode] = t0
		t0 = 1
		mem8[desc + dns.DnsReplyDesc.has_answer] = t0
		a0 = desc2
		a1 = 128
		a2 = desc
		invoke dns.build_response_a
		if r0 ~= 45 then
			a0 = 165
			invoke fail
		end
		a0 = desc2
		a1 = 45
		movi @a2, 0x55aa
		invoke dns.parse_response_a
		movi @t1, 0x04030201
		if r0 ~= t1 then
			a0 = 166
			invoke fail
		end

		// ================================================================
		// Test 11: Portable 6-ABI Descriptor Builders & Decoders
		// ================================================================

		// 11a. wire.build_eth_desc (VLAN + non-VLAN + negative cap)
		addr.near @t0, v_mac_dst
		mem64[desc + wire.EthBuildDesc.dst_mac] = t0
		addr.near @t0, v_mac_src
		mem64[desc + wire.EthBuildDesc.src_mac] = t0
		movi @t0, wire.ETH_IPV4
		mem16[desc + wire.EthBuildDesc.ethertype] = t0
		t0 = 0x0064
		mem16[desc + wire.EthBuildDesc.vlan_tci] = t0
		a0 = pkt
		a1 = 512
		a2 = desc
		invoke wire.build_eth_desc
		if r0 ~= 18 then
			a0 = 170
			invoke fail
		end
		a0 = pkt
		a1 = 24
		a2 = st
		invoke wire.parse_eth
		if r0 ~= 1 then
			a0 = 171
			invoke fail
		end
		t0 = mem8[st + wire.EthFrame.vlan_count]
		if t0 ~= 1 then
			a0 = 172
			invoke fail
		end
		t0 = mem16[st + wire.EthFrame.outer_vlan]
		if t0 ~= 0x0064 then
			a0 = 173
			invoke fail
		end
		// Non-VLAN descriptor path
		t0 = 0
		mem16[desc + wire.EthBuildDesc.vlan_tci] = t0
		a0 = pkt
		a1 = 14
		a2 = desc
		invoke wire.build_eth_desc
		if r0 ~= 14 then
			a0 = 174
			invoke fail
		end
		// Negative: VLAN needs 18 bytes
		t0 = 0x0064
		mem16[desc + wire.EthBuildDesc.vlan_tci] = t0
		a0 = pkt
		a1 = 17
		a2 = desc
		invoke wire.build_eth_desc
		if r0 ~= 0 then
			a0 = 175
			invoke fail
		end

		// 11b. wire.build_udp_v4_desc
		movi @t0, 0x0100a8c0
		mem32[desc + wire.Ipv4Hdr.src] = t0
		movi @t0, 0xc700a8c0
		mem32[desc + wire.Ipv4Hdr.dst] = t0
		movi @t0, 5353
		mem16[desc2 + wire.UdpHdr.src_port] = t0
		t0 = 53
		mem16[desc2 + wire.UdpHdr.dst_port] = t0
		mem64[st + wire.UdpBuildDesc.ip] = desc
		mem64[st + wire.UdpBuildDesc.udp] = desc2
		addr.near @t0, v_udp_pay
		mem64[st + wire.UdpBuildDesc.payload] = t0
		t0 = 5
		mem64[st + wire.UdpBuildDesc.payload_len] = t0
		a0 = pkt
		a1 = 512
		a2 = st
		invoke wire.build_udp_v4_desc
		if r0 ~= 13 then
			a0 = 176
			invoke fail
		end
		movi @a0, 0x0100a8c0
		movi @a1, 0xc700a8c0
		a2 = wire.PROTO_UDP
		a3 = 13
		invoke csum.pseudo_ipv4
		a0 := r0
		a1 = pkt
		a2 = 13
		invoke csum.sum_update
		a0 := r0
		invoke csum.finish
		if r0 ~= 0 then
			a0 = 177
			invoke fail
		end
		a0 = pkt
		a1 = 13
		a2 = desc
		invoke wire.parse_udp
		if r0 ~= 1 then
			a0 = 178
			invoke fail
		end
		t0 = mem16[desc + wire.UdpHdr.dst_port]
		if t0 ~= 53 then
			a0 = 179
			invoke fail
		end

		// 11c. dns.build_query_desc (with EDNS + negative NULL opts)
		movi @t0, 0xabcd
		mem16[desc + dns.DnsQueryOpts.txid] = t0
		t0 = dns.QTYPE_AAAA
		mem16[desc + dns.DnsQueryOpts.qtype] = t0
		movi @t0, 4096
		mem16[desc + dns.DnsQueryOpts.edns_udp_size] = t0
		addr.near @t0, s_dom_ex
		mem64[st + dns.DnsQueryExDesc.name] = t0
		t0 = 11
		mem64[st + dns.DnsQueryExDesc.name_len] = t0
		mem64[st + dns.DnsQueryExDesc.opts] = desc
		a0 = pkt
		a1 = 512
		a2 = st
		invoke dns.build_query_desc
		if r0 ~= 40 then
			a0 = 180
			invoke fail
		end
		a0 = pkt
		a1 = 40
		a2 = desc2
		invoke dns.parse_query
		if r0 ~= 1 then
			a0 = 181
			invoke fail
		end
		t0 = mem16[desc2 + dns.DnsQuery.txid]
		movi @t1, 0xabcd
		if t0 ~= t1 then
			a0 = 182
			invoke fail
		end
		t0 = mem16[desc2 + dns.DnsQuery.qtype]
		if t0 ~= dns.QTYPE_AAAA then
			a0 = 183
			invoke fail
		end
		t0 = mem32[desc2 + dns.DnsQuery.qend_off]
		if t0 ~= 29 then
			a0 = 184
			invoke fail
		end
		// Negative: NULL opts pointer in descriptor
		t0 = 0
		mem64[st + dns.DnsQueryExDesc.opts] = t0
		a0 = pkt
		a1 = 512
		a2 = st
		invoke dns.build_query_desc
		t0 = -1
		if r0 ~= t0 then
			a0 = 185
			invoke fail
		end

		// 11d. dns.decode_name_desc (compressed name + next_off)
		t0 = 45
		mem64[st + dns.DnsDecodeNameDesc.off] = t0
		mem64[st + dns.DnsDecodeNameDesc.out_buf] = pkt
		t0 = 256
		mem64[st + dns.DnsDecodeNameDesc.out_cap] = t0
		t0 = 0
		mem64[st + dns.DnsDecodeNameDesc.next_off] = t0
		addr.near @a0, v_dns_resp
		a1 = v_dns_resp_len
		a2 = st
		invoke dns.decode_name_desc
		if r0 ~= 15 then
			a0 = 186
			invoke fail
		end
		a0 = pkt
		addr.near @a1, s_dom_www
		a2 = 15
		invoke memeq
		if r0 ~= 1 then
			a0 = 187
			invoke fail
		end
		t0 = mem64[st + dns.DnsDecodeNameDesc.next_off]
		t1 = 51
		if t0 ~= t1 then
			a0 = 188
			invoke fail
		end
		// Negative: self-loop compression pointer rejected
		t0 = 12
		mem64[st + dns.DnsDecodeNameDesc.off] = t0
		addr.near @a0, v_dns_self_loop
		a1 = 14
		a2 = st
		invoke dns.decode_name_desc
		t0 = -1
		if r0 ~= t0 then
			a0 = 189
			invoke fail
		end

		// All tests passed!
		a0 = 0
		sys_trap lsys.SYS_EXIT_GROUP
	end

text_end:

align 4096
rw_start:
file_end:

region bss, nobits
work_pkt:
	reserve u8[512]
work_struct:
	reserve u8[128]
work_desc:
	reserve u8[128]
work_desc2:
	reserve u8[128]
dns_iter:
	reserve u8[32]
dns_next_off:
	reserve u8[8]
end
emit bss

mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 native runtime tests passed (exit 0)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$TMP/test_a64"
	echo "PASS: aapcs64 runtime tests passed (exit 0)!"
else
	echo "SKIP: aapcs64 runtime execution (qemu-aarch64 not on PATH; build verified)"
fi

echo "ALL std/net/{wire,dhcp4,dns} TESTS PASSED!"
