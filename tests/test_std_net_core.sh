#!/usr/bin/env bash
# tests/test_std_net_core.sh — Dual-Arch (sysv_x64 + aapcs64 + darwin_a64) Net Core & CRC32 Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_net_core.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_net_core.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

MODULES=(
    std/hash/crc32.hydro
    std/net/checksum.hydro
    std/net/ip.hydro
    std/net/rss.hydro
    std/net/pcap.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hash/crc32.hydro" as crc32
import "std/net/checksum.hydro" as csum
import "std/net/ip.hydro" as ip
import "std/net/rss.hydro" as rss
import "std/net/pcap.hydro" as pcap
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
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
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64 and 100% Layer 1 freestanding + pin-safe."

echo "=== 2. Direct Per-Module & Combined Contracts, Pin-Safety, --no-simd, --lint, --fmt ==="
for mod_f in "${MODULES[@]}"; do
    mod_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$mod_f")
    if [ "$(printf '%s\n' "$mod_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
        echo "$mod_out"
        echo "FAIL: direct check failed for $mod_f"
        exit 1
    fi
done
echo "PASS: all 5 modules passed direct --no-simd --contracts --lint --fmt --pin-safe on all 3 targets!"

cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/hash/crc32.hydro" as crc32
import "std/net/checksum.hydro" as csum
import "std/net/ip.hydro" as ip
import "std/net/rss.hydro" as rss
import "std/net/pcap.hydro" as pcap

org 0x400000

emit crc32.rodata
emit ip.rodata

emit crc32.text
emit csum.text
emit ip.text
emit rss.text
emit pcap.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm")
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '30 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
    echo "FAIL: expected '30 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
    exit 1
fi
echo "PASS: 30/30 contracts PROVEN with 0 violated, 0 unproven, 0 findings on all 3 targets!"

if [ -x ./hydro ]; then
    echo "=== 2b. Hydro FFI Check (All 5 Modules) ==="
    cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/hash/crc32.hydro" as crc32
import "std/net/checksum.hydro" as csum
import "std/net/ip.hydro" as ip
import "std/net/rss.hydro" as rss
import "std/net/pcap.hydro" as pcap

region text
export function check_all(p: *const u8, out: *u8, ph: *const pcap.PcapPacketHdr, eh: *const pcap.PcapngEpbHdr): u32
	local c: u32 = crc32.hash(p, 0)
	local s: u16 = csum.checksum(p, 0)
	local r: u32 = rss.hash(p, p, 0)
	local m: bool = ip.match_cidr_v4(0, 0, 24)
	local w1: usize = pcap.write_packet(out, 64, ph, p)
	local w2: usize = pcap.write_epb(out, 64, eh, p)
	if m then
		return c + (s as u32) + r + (w1 as u32) + (w2 as u32)
	end
	return 0
end
end
EOF
    ./hydro check "$TMP/check_hydro.hydro"
    echo "PASS: ./hydro check succeeded importing all 5 modules!"
fi

echo "=== 3. Dual-Arch Runtime RFC Vector & Negative Bounds Test Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/hash/crc32.hydro" as crc32
import "std/net/checksum.hydro" as csum
import "std/net/ip.hydro" as ip
import "std/net/rss.hydro" as rss
import "std/net/pcap.hydro" as pcap

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit crc32.rodata
emit ip.rodata

// ---- Test Vectors (Read-Only) ----
align 8
v_crc_123:      byte "123456789"
v_rfc1071:      byte 0x00, 0x01, 0xf2, 0x03, 0xf4, 0xf5, 0xf6, 0xf7
v_rfc1071_odd:  byte 0x00, 0x01, 0xf2, 0x03, 0xf4, 0xf5, 0xf6, 0xf7, 0x01
// Real IPv4 header: src=192.168.0.1, dst=192.168.0.199, proto=17, ttl=64, csum=0xb861
v_ipv4_hdr_z:   byte 0x45, 0x00, 0x00, 0x73, 0x00, 0x00, 0x40, 0x00, 0x40, 0x11, 0x00, 0x00, 0xc0, 0xa8, 0x00, 0x01, 0xc0, 0xa8, 0x00, 0xc7
v_ipv4_hdr_ok:  byte 0x45, 0x00, 0x00, 0x73, 0x00, 0x00, 0x40, 0x00, 0x40, 0x11, 0xb8, 0x61, 0xc0, 0xa8, 0x00, 0x01, 0xc0, 0xa8, 0x00, 0xc7
// Same IPv4 header with TTL decremented 64->63 (word 0x4011 -> 0x3f11) and checksum zeroed
v_ipv4_hdr_ttl: byte 0x45, 0x00, 0x00, 0x73, 0x00, 0x00, 0x40, 0x00, 0x3f, 0x11, 0x00, 0x00, 0xc0, 0xa8, 0x00, 0x01, 0xc0, 0xa8, 0x00, 0xc7
// IPv4 pseudo-header (12B) + 4B payload
v_p4_full:      byte 0xc0, 0xa8, 0x00, 0x01, 0xc0, 0xa8, 0x00, 0xc7, 0x00, 0x11, 0x00, 0x04, 0xde, 0xad, 0xbe, 0xef
// IPv6 pseudo-header (40B) + 4B payload
v_p6_full:      byte 0x20, 0x01, 0x0d, 0xb8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01
                byte 0x20, 0x01, 0x0d, 0xb8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02
                byte 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x06, 0xca, 0xfe, 0xba, 0xbe

// IP / CIDR / MAC strings
s_v4_1:         byte "192.168.1.1"
s_v4_0:         byte "0.0.0.0"
s_v4_bad_lz:    byte "01.2.3.4"
s_v4_bad_hi:    byte "1.2.3.256"
s_v4_bad_short: byte "1.2.3"
s_v4_bad_trail: byte "1.2.3.4 "

s_v6_zero:      byte "::"
s_v6_loop:      byte "::1"
s_v6_fe80:      byte "fe80::"
s_v6_doc:       byte "2001:db8::1:2"
s_v6_v4map:     byte "::ffff:192.0.2.128"
s_v6_bad_2dc:   byte "1::2::3"
s_v6_bad_3c:    byte ":::"
s_v6_bad_9g:    byte "1:2:3:4:5:6:7:8:9"
s_v6_bad_5d:    byte "12345::1"
s_v6_bad_8dc:   byte "1:2:3:4:5:6:7:8::"
s_v6_bad_7g:    byte "1:2:3:4:5:6:7"

// RFC 5952 canonical expected outputs
v6_single_zero: byte 0x20, 0x01, 0x0d, 0xb8, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x01, 0x00, 0x01, 0x00, 0x01
s_v6_single_z:  byte "2001:db8:0:1:1:1:1:1"
v6_long_run:    byte 0x20, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01
s_v6_long_run:  byte "2001:0:0:1::1"
v6_tie_run:     byte 0x20, 0x01, 0x0d, 0xb8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01
s_v6_tie_run:   byte "2001:db8::1:0:0:1"

s_cidr4_ok:     byte "192.168.1.0/24"
s_cidr4_bad:    byte "192.168.1.0/08"
s_cidr6_ok:     byte "2001:db8::/32"
s_cidr6_35:     byte "2001:db8:e000::/35"
s_v6_in35:      byte "2001:db8:ffff::1"
s_v6_out35:     byte "2001:db8:c000::1"

s_mac_colon:    byte "aa:bb:cc:dd:ee:ff"
s_mac_dash:     byte "AA-BB-CC-DD-EE-FF"
s_mac_bad_mix:  byte "aa:bb-cc:dd:ee:ff"
s_mac_bad_hex:  byte "gg:bb:cc:dd:ee:ff"

// Microsoft official 40-byte Toeplitz RSS key
v_rss_key:      byte 0x6d, 0x5a, 0x56, 0xda, 0x25, 0x5b, 0x0e, 0xc2
                byte 0x41, 0x67, 0x25, 0x3d, 0x43, 0xa3, 0x8f, 0xb0
                byte 0xd0, 0xca, 0x2b, 0xcb, 0xae, 0x7b, 0x30, 0xb4
                byte 0x77, 0xcb, 0x2d, 0xa3, 0x80, 0x30, 0xf2, 0x0c
                byte 0x6a, 0x42, 0xb7, 0x3b, 0xbe, 0xac, 0x01, 0xfa
s_rss_v6_src:   byte "3ffe:2501:200:1fff::7"
s_rss_v6_dst:   byte "3ffe:2501:200:3::1"

// PCAP sample payloads
v_pkt1:         byte 0xde, 0xad, 0xbe, 0xef, 0x42
v_pkt2:         byte 0x01, 0x02, 0x03

emit crc32.text
emit csum.text
emit ip.text
emit rss.text
emit pcap.text

// Helper: exit_code(code: arg0)
exit_code:
	do
		sys_trap lsys.SYS_EXIT
	end

// Helper: mem_eq(a: arg0, b: arg1, len: arg2) -> ret0 (1 if eq, 0 if neq)
mem_eq:
	do
		let p1 @ abi.arg0, p2 @ abi.arg1, n @ abi.arg2
		let c1 @ abi.t0, c2 @ abi.t1, rv @ abi.ret0
		while n ~= 0 do
			c1 = mem8[p1]
			c2 = mem8[p2]
			if c1 ~= c2 then
				rv = 0
				ret
			end
			p1 += 1
			p2 += 1
			n -= 1
		end
		rv = 1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let r_s0 @ abi.s0, r_s1 @ abi.s1, r_s2 @ abi.s2, r_s3 @ abi.s3, r_s4 @ abi.s4

		// ================================================================
		// 1. CRC32 (IEEE 802.3 0xEDB88320)
		// ================================================================
		// 1a. hash("123456789", 9) == 0xCBF43926
		addr.near @a0, v_crc_123
		a1 = 9
		invoke crc32.hash
		movi @t0, 0xcbf43926
		if rv ~= t0 then
			a0 = 1
			invoke exit_code
		end

		// 1b. hash("", 0) == 0
		addr.near @a0, v_crc_123
		a1 = 0
		invoke crc32.hash
		if rv ~= 0 then
			a0 = 2
			invoke exit_code
		end

		// 1c. streaming update(update(0, "1234", 4), "56789", 5) == 0xCBF43926
		a0 = 0
		addr.near @a1, v_crc_123
		a2 = 4
		invoke crc32.update
		a0 := rv
		addr.near @a1, v_crc_123
		a1 += 4
		a2 = 5
		invoke crc32.update
		movi @t0, 0xcbf43926
		if rv ~= t0 then
			a0 = 3
			invoke exit_code
		end

		// ================================================================
		// 2. RFC 1071 Checksum & RFC 1624 Incremental Update
		// ================================================================
		// 2a. RFC 1071 §3 example: 00 01 f2 03 f4 f5 f6 f7 -> checksum 0x220d
		addr.near @a0, v_rfc1071
		a1 = 8
		invoke csum.checksum
		movi @t0, 0x220d
		if rv ~= t0 then
			a0 = 10
			invoke exit_code
		end

		// 2b. Odd trailing byte: 00 01 f2 03 f4 f5 f6 f7 01 -> sum 0xddf2 + 0x0100 = 0xdef2 -> ~ = 0x210d
		addr.near @a0, v_rfc1071_odd
		a1 = 9
		invoke csum.checksum
		movi @t0, 0x210d
		if rv ~= t0 then
			a0 = 11
			invoke exit_code
		end

		// 2b2. Streaming odd chunks: (3 + 1) == 4, (1 + 1 + 1 + 1) == 4, (3 + 5) == 8 (0x220d)
		addr.near @a0, v_rfc1071
		a1 = 4
		invoke csum.checksum
		r_s0 = rv

		a0 = 0
		addr.near @a1, v_rfc1071
		a2 = 3
		invoke csum.sum_update
		a0 := rv
		addr.near @a1, v_rfc1071
		a1 += 3
		a2 = 1
		invoke csum.sum_update
		a0 := rv
		invoke csum.finish
		if rv ~= r_s0 then
			a0 = 18
			invoke exit_code
		end

		a0 = 0
		addr.near @a1, v_rfc1071
		a2 = 1
		invoke csum.sum_update
		a0 := rv
		addr.near @a1, v_rfc1071
		a1 += 1
		a2 = 1
		invoke csum.sum_update
		a0 := rv
		addr.near @a1, v_rfc1071
		a1 += 2
		a2 = 1
		invoke csum.sum_update
		a0 := rv
		addr.near @a1, v_rfc1071
		a1 += 3
		a2 = 1
		invoke csum.sum_update
		a0 := rv
		invoke csum.finish
		if rv ~= r_s0 then
			a0 = 19
			invoke exit_code
		end

		a0 = 0
		addr.near @a1, v_rfc1071
		a2 = 3
		invoke csum.sum_update
		a0 := rv
		addr.near @a1, v_rfc1071
		a1 += 3
		a2 = 5
		invoke csum.sum_update
		a0 := rv
		invoke csum.finish
		movi @t0, 0x220d
		if rv ~= t0 then
			a0 = 19
			invoke exit_code
		end

		// 2c. Real IPv4 header checksum -> 0xb861; verify with checksum set -> 0
		addr.near @a0, v_ipv4_hdr_z
		a1 = 20
		invoke csum.checksum
		movi @t0, 0xb861
		if rv ~= t0 then
			a0 = 12
			invoke exit_code
		end
		addr.near @a0, v_ipv4_hdr_ok
		a1 = 20
		invoke csum.checksum
		if rv ~= 0 then
			a0 = 13
			invoke exit_code
		end

		// 2d. RFC 1624 Eq. 3 edge case: old=0x0000, m=0x5555, m'=0x3285 -> 0x22d0
		a0 = 0x0000
		movi @a1, 0x5555
		movi @a2, 0x3285
		invoke csum.incremental_update
		movi @t0, 0x22d0
		if rv ~= t0 then
			a0 = 14
			invoke exit_code
		end

		// 2e. RFC 1624 incremental update on IPv4 TTL decrement (0x4011 -> 0x3f11) == full recompute
		movi @a0, 0xb861
		movi @a1, 0x4011
		movi @a2, 0x3f11
		invoke csum.incremental_update
		r_s0 = rv
		addr.near @a0, v_ipv4_hdr_ttl
		a1 = 20
		invoke csum.checksum
		if rv ~= r_s0 then
			a0 = 15
			invoke exit_code
		end

		// 2f. pseudo_ipv4 + 4B payload == checksum(v_p4_full, 16)
		movi @a0, 0x0100a8c0
		movi @a1, 0xc700a8c0
		a2 = 17
		a3 = 4
		invoke csum.pseudo_ipv4
		a0 := rv
		addr.near @a1, v_p4_full
		a1 += 12
		a2 = 4
		invoke csum.sum_update
		a0 := rv
		invoke csum.finish
		r_s0 = rv
		addr.near @a0, v_p4_full
		a1 = 16
		invoke csum.checksum
		if rv ~= r_s0 then
			a0 = 16
			invoke exit_code
		end

		// 2g. pseudo_ipv6 + 4B payload == checksum(v_p6_full, 44)
		addr.near @a0, v_p6_full
		addr.near @a1, v_p6_full
		a1 += 16
		a2 = 6
		a3 = 4
		invoke csum.pseudo_ipv6
		a0 := rv
		addr.near @a1, v_p6_full
		a1 += 40
		a2 = 4
		invoke csum.sum_update
		a0 := rv
		invoke csum.finish
		r_s0 = rv
		addr.near @a0, v_p6_full
		a1 = 44
		invoke csum.checksum
		if rv ~= r_s0 then
			a0 = 17
			invoke exit_code
		end

		// ================================================================
		// 3. IP / CIDR / MAC Parsing & Formatting
		// ================================================================
		// 3a. parse_ipv4("192.168.1.1") -> 0x0101a8c0
		addr.near @a0, s_v4_1
		a1 = 11
		addr.near @a2, g_u32
		invoke ip.parse_ipv4
		if rv ~= 1 then
			a0 = 20
			invoke exit_code
		end
		addr.near @t0, g_u32
		t1:32 = mem32[t0]
		movi @t0, 0x0101a8c0
		if t1 ~= t0 then
			a0 = 21
			invoke exit_code
		end

		// 3b. parse_ipv4("0.0.0.0") -> 0
		addr.near @a0, s_v4_0
		a1 = 7
		addr.near @a2, g_u32
		invoke ip.parse_ipv4
		if rv ~= 1 then
			a0 = 22
			invoke exit_code
		end
		addr.near @t0, g_u32
		t1:32 = mem32[t0]
		if t1 ~= 0 then
			a0 = 23
			invoke exit_code
		end

		// 3c. parse_ipv4 negative tests (leading zero, >255, 3 octets, trailing space)
		addr.near @a0, s_v4_bad_lz
		a1 = 8
		addr.near @a2, g_u32
		invoke ip.parse_ipv4
		if rv ~= 0 then
			a0 = 24
			invoke exit_code
		end
		addr.near @a0, s_v4_bad_hi
		a1 = 9
		addr.near @a2, g_u32
		invoke ip.parse_ipv4
		if rv ~= 0 then
			a0 = 25
			invoke exit_code
		end
		addr.near @a0, s_v4_bad_short
		a1 = 5
		addr.near @a2, g_u32
		invoke ip.parse_ipv4
		if rv ~= 0 then
			a0 = 26
			invoke exit_code
		end
		addr.near @a0, s_v4_bad_trail
		a1 = 8
		addr.near @a2, g_u32
		invoke ip.parse_ipv4
		if rv ~= 0 then
			a0 = 27
			invoke exit_code
		end

		// 3d. format_ipv4(0x0101a8c0) -> "192.168.1.1" (len 11), cap=10 -> 0
		movi @a0, 0x0101a8c0
		addr.near @a1, g_fmt_buf
		a2 = 10
		invoke ip.format_ipv4
		if rv ~= 0 then
			a0 = 28
			invoke exit_code
		end
		movi @a0, 0x0101a8c0
		addr.near @a1, g_fmt_buf
		a2 = 64
		invoke ip.format_ipv4
		if rv ~= 11 then
			a0 = 29
			invoke exit_code
		end
		addr.near @a0, g_fmt_buf
		addr.near @a1, s_v4_1
		a2 = 11
		invoke mem_eq
		if rv ~= 1 then
			a0 = 30
			invoke exit_code
		end

		// 3e. parse_ipv6 valid cases & format_ipv6 round-trip
		addr.near @a0, s_v6_zero
		a1 = 2
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 1 then
			a0 = 31
			invoke exit_code
		end
		addr.near @a0, g_ip6_a
		addr.near @a1, g_fmt_buf
		a2 = 64
		invoke ip.format_ipv6
		if rv ~= 2 then
			a0 = 32
			invoke exit_code
		end
		addr.near @a0, g_fmt_buf
		addr.near @a1, s_v6_zero
		a2 = 2
		invoke mem_eq
		if rv ~= 1 then
			a0 = 33
			invoke exit_code
		end

		addr.near @a0, s_v6_loop
		a1 = 3
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 1 then
			a0 = 34
			invoke exit_code
		end
		addr.near @t0, g_ip6_a
		t1 = mem8[t0 + 15]
		if t1 ~= 1 then
			a0 = 35
			invoke exit_code
		end

		addr.near @a0, s_v6_fe80
		a1 = 6
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 1 then
			a0 = 36
			invoke exit_code
		end
		addr.near @a0, g_ip6_a
		addr.near @a1, g_fmt_buf
		a2 = 64
		invoke ip.format_ipv6
		if rv ~= 6 then
			a0 = 37
			invoke exit_code
		end
		addr.near @a0, g_fmt_buf
		addr.near @a1, s_v6_fe80
		a2 = 6
		invoke mem_eq
		if rv ~= 1 then
			a0 = 38
			invoke exit_code
		end

		addr.near @a0, s_v6_doc
		a1 = 13
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 1 then
			a0 = 39
			invoke exit_code
		end
		addr.near @a0, g_ip6_a
		addr.near @a1, g_fmt_buf
		a2 = 64
		invoke ip.format_ipv6
		if rv ~= 13 then
			a0 = 40
			invoke exit_code
		end
		addr.near @a0, g_fmt_buf
		addr.near @a1, s_v6_doc
		a2 = 13
		invoke mem_eq
		if rv ~= 1 then
			a0 = 41
			invoke exit_code
		end

		// IPv4-mapped IPv6 "::ffff:192.0.2.128"
		addr.near @a0, s_v6_v4map
		a1 = 18
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 1 then
			a0 = 42
			invoke exit_code
		end
		addr.near @t0, g_ip6_a
		t1 = mem8[t0 + 12]
		if t1 ~= 192 then
			a0 = 43
			invoke exit_code
		end
		t1 = mem8[t0 + 15]
		if t1 ~= 128 then
			a0 = 44
			invoke exit_code
		end

		// 3f. parse_ipv6 negative cases
		addr.near @a0, s_v6_bad_2dc
		a1 = 7
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 0 then
			a0 = 45
			invoke exit_code
		end
		addr.near @a0, s_v6_bad_3c
		a1 = 3
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 0 then
			a0 = 46
			invoke exit_code
		end
		addr.near @a0, s_v6_bad_9g
		a1 = 17
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 0 then
			a0 = 47
			invoke exit_code
		end
		addr.near @a0, s_v6_bad_5d
		a1 = 8
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 0 then
			a0 = 48
			invoke exit_code
		end
		addr.near @a0, s_v6_bad_8dc
		a1 = 17
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 0 then
			a0 = 49
			invoke exit_code
		end
		addr.near @a0, s_v6_bad_7g
		a1 = 13
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 0 then
			a0 = 50
			invoke exit_code
		end

		// 3g. RFC 5952 canonical formatting (single zero, longest run, tie-break leftmost)
		addr.near @a0, v6_single_zero
		addr.near @a1, g_fmt_buf
		a2 = 64
		invoke ip.format_ipv6
		if rv ~= 20 then
			a0 = 51
			invoke exit_code
		end
		addr.near @a0, g_fmt_buf
		addr.near @a1, s_v6_single_z
		a2 = 20
		invoke mem_eq
		if rv ~= 1 then
			a0 = 52
			invoke exit_code
		end

		addr.near @a0, v6_long_run
		addr.near @a1, g_fmt_buf
		a2 = 64
		invoke ip.format_ipv6
		if rv ~= 13 then
			a0 = 53
			invoke exit_code
		end
		addr.near @a0, g_fmt_buf
		addr.near @a1, s_v6_long_run
		a2 = 13
		invoke mem_eq
		if rv ~= 1 then
			a0 = 54
			invoke exit_code
		end

		addr.near @a0, v6_tie_run
		addr.near @a1, g_fmt_buf
		a2 = 64
		invoke ip.format_ipv6
		if rv ~= 17 then
			a0 = 55
			invoke exit_code
		end
		addr.near @a0, g_fmt_buf
		addr.near @a1, s_v6_tie_run
		a2 = 17
		invoke mem_eq
		if rv ~= 1 then
			a0 = 56
			invoke exit_code
		end

		// 3h. CIDR v4 & v6
		addr.near @a0, s_cidr4_ok
		a1 = 14
		addr.near @a2, g_u32
		addr.near @a3, g_pfx
		invoke ip.parse_cidr_v4
		if rv ~= 1 then
			a0 = 57
			invoke exit_code
		end
		addr.near @t0, g_pfx
		t1 = mem8[t0]
		if t1 ~= 24 then
			a0 = 58
			invoke exit_code
		end

		// match_cidr_v4: 192.168.1.42 in 192.168.1.0/24 -> 1; 192.168.2.1 -> 0; /33 -> 0
		movi @a0, 0x2a01a8c0
		movi @a1, 0x0001a8c0
		a2 = 24
		invoke ip.match_cidr_v4
		if rv ~= 1 then
			a0 = 59
			invoke exit_code
		end
		movi @a0, 0x0102a8c0
		movi @a1, 0x0001a8c0
		a2 = 24
		invoke ip.match_cidr_v4
		if rv ~= 0 then
			a0 = 60
			invoke exit_code
		end
		movi @a0, 0x0102a8c0
		movi @a1, 0x0001a8c0
		a2 = 33
		invoke ip.match_cidr_v4
		if rv ~= 0 then
			a0 = 61
			invoke exit_code
		end

		// parse_cidr_v4 leading zero prefix rejected
		addr.near @a0, s_cidr4_bad
		a1 = 14
		addr.near @a2, g_u32
		addr.near @a3, g_pfx
		invoke ip.parse_cidr_v4
		if rv ~= 0 then
			a0 = 62
			invoke exit_code
		end

		// CIDR v6 non-byte-aligned /35
		addr.near @a0, s_cidr6_35
		a1 = 18
		addr.near @a2, g_ip6_a
		addr.near @a3, g_pfx
		invoke ip.parse_cidr_v6
		if rv ~= 1 then
			a0 = 63
			invoke exit_code
		end
		addr.near @a0, s_v6_in35
		a1 = 16
		addr.near @a2, g_ip6_b
		invoke ip.parse_ipv6
		addr.near @a0, g_ip6_b
		addr.near @a1, g_ip6_a
		a2 = 35
		invoke ip.match_cidr_v6
		if rv ~= 1 then
			a0 = 64
			invoke exit_code
		end
		addr.near @a0, s_v6_out35
		a1 = 16
		addr.near @a2, g_ip6_b
		invoke ip.parse_ipv6
		addr.near @a0, g_ip6_b
		addr.near @a1, g_ip6_a
		a2 = 35
		invoke ip.match_cidr_v6
		if rv ~= 0 then
			a0 = 65
			invoke exit_code
		end

		// 3i. MAC parse & format
		addr.near @a0, s_mac_dash
		a1 = 17
		addr.near @a2, g_mac
		invoke ip.parse_mac
		if rv ~= 1 then
			a0 = 66
			invoke exit_code
		end
		addr.near @a0, g_mac
		addr.near @a1, g_fmt_buf
		a2 = 16
		invoke ip.format_mac
		if rv ~= 0 then
			a0 = 67
			invoke exit_code
		end
		addr.near @a0, g_mac
		addr.near @a1, g_fmt_buf
		a2 = 64
		invoke ip.format_mac
		if rv ~= 17 then
			a0 = 68
			invoke exit_code
		end
		addr.near @a0, g_fmt_buf
		addr.near @a1, s_mac_colon
		a2 = 17
		invoke mem_eq
		if rv ~= 1 then
			a0 = 69
			invoke exit_code
		end
		addr.near @a0, s_mac_bad_mix
		a1 = 17
		addr.near @a2, g_mac
		invoke ip.parse_mac
		if rv ~= 0 then
			a0 = 70
			invoke exit_code
		end
		addr.near @a0, s_mac_bad_hex
		a1 = 17
		addr.near @a2, g_mac
		invoke ip.parse_mac
		if rv ~= 0 then
			a0 = 71
			invoke exit_code
		end

		// ================================================================
		// 4. Microsoft Official Toeplitz RSS Test Vectors
		// ================================================================
		// 4a. IPv4 4-tuple: 66.9.149.187:2794 -> 161.142.100.80:1766 == 0x51ccc178
		// 66.9.149.187 = [0x42, 0x09, 0x95, 0xbb] -> net u32 = 0xbb950942
		// 161.142.100.80 = [0xa1, 0x8e, 0x64, 0x50] -> net u32 = 0x50648ea1
		// port 2794 = 0x0aea -> net u16 = 0xea0a; port 1766 = 0x06e6 -> net u16 = 0xe606
		addr.near @a0, v_rss_key
		movi @a1, 0xbb950942
		movi @a2, 0x50648ea1
		a3 = 0xea0a
		a4 = 0xe606
		a5 = 1
		invoke rss.hash_ipv4
		movi @t0, 0x51ccc178
		if rv ~= t0 then
			a0 = 80
			invoke exit_code
		end

		// 4b. IPv4 2-tuple == 0x323e8fc2
		addr.near @a0, v_rss_key
		movi @a1, 0xbb950942
		movi @a2, 0x50648ea1
		a3 = 0
		a4 = 0
		a5 = 0
		invoke rss.hash_ipv4
		movi @t0, 0x323e8fc2
		if rv ~= t0 then
			a0 = 81
			invoke exit_code
		end

		// 4c. IPv6 4-tuple: 3ffe:2501:200:1fff::7:2794 -> 3ffe:2501:200:3::1:1766 == 0x40207d3d
		addr.near @a0, s_rss_v6_src
		a1 = 21
		addr.near @a2, g_ip6_a
		invoke ip.parse_ipv6
		if rv ~= 1 then
			a0 = 82
			invoke exit_code
		end
		addr.near @a0, s_rss_v6_dst
		a1 = 18
		addr.near @a2, g_ip6_b
		invoke ip.parse_ipv6
		if rv ~= 1 then
			a0 = 83
			invoke exit_code
		end

		addr.near @a0, v_rss_key
		addr.near @a1, g_ip6_a
		addr.near @a2, g_ip6_b
		a3 = 0xea0a
		a4 = 0xe606
		a5 = 1
		invoke rss.hash_ipv6
		movi @t0, 0x40207d3d
		if rv ~= t0 then
			a0 = 84
			invoke exit_code
		end

		// 4d. IPv6 2-tuple == 0x2cc18cd5 (also tests upper-byte garbage on bool param = 0x100 -> false!)
		addr.near @a0, v_rss_key
		addr.near @a1, g_ip6_a
		addr.near @a2, g_ip6_b
		a3 = 0
		a4 = 0
		a5 = 0x100
		invoke rss.hash_ipv6
		movi @t0, 0x2cc18cd5
		if rv ~= t0 then
			a0 = 85
			invoke exit_code
		end

		// 4e. RSS null-pointer guards
		a0 = 0
		addr.near @a1, v_pkt1
		a2 = 5
		invoke rss.hash
		if rv ~= 0 then
			a0 = 86
			invoke exit_code
		end
		addr.near @a0, v_rss_key
		a1 = 0
		addr.near @a2, g_ip6_b
		a3 = 0
		a4 = 0
		a5 = 0
		invoke rss.hash_ipv6
		if rv ~= 0 then
			a0 = 87
			invoke exit_code
		end

		// ================================================================
		// 5. Classic PCAP & PCAPNG Reader / Writer
		// ================================================================
		// 5a. Classic PCAP nanosecond write + read
		addr.near @a0, g_pcap_buf
		a1 = 23
		a2 = 65535
		a3 = 1
		a4 = 1
		invoke pcap.write_global_hdr
		if rv ~= 0 then
			a0 = 90
			invoke exit_code
		end

		addr.near @a0, g_pcap_buf
		a1 = 512
		a2 = 65535
		a3 = pcap.LINKTYPE_ETHERNET
		a4 = 1
		invoke pcap.write_global_hdr
		if rv ~= 24 then
			a0 = 91
			invoke exit_code
		end
		r_s2 = rv

		// Packet 1 (len 5, orig_len 64) via portable 4-arg struct API
		addr.near @t0, g_in_pkt_hdr
		movi @t1, 1700000000
		mem32[t0 + pcap.PcapPacketHdr.ts_sec] = t1:32
		movi @t1, 123456789
		mem32[t0 + pcap.PcapPacketHdr.ts_sub] = t1:32
		t1 = 5
		mem32[t0 + pcap.PcapPacketHdr.incl_len] = t1:32
		t1 = 64
		mem32[t0 + pcap.PcapPacketHdr.orig_len] = t1:32

		addr.near @a0, g_pcap_buf
		a0 += r_s2
		a1 = 512
		a1 -= r_s2
		addr.near @a2, g_in_pkt_hdr
		addr.near @a3, v_pkt1
		invoke pcap.write_packet
		if rv ~= 21 then
			a0 = 92
			invoke exit_code
		end
		r_s2 += rv

		// Packet 2 (len 3, orig_len 3)
		addr.near @t0, g_in_pkt_hdr
		movi @t1, 1700000001
		mem32[t0 + pcap.PcapPacketHdr.ts_sec] = t1:32
		movi @t1, 987654321
		mem32[t0 + pcap.PcapPacketHdr.ts_sub] = t1:32
		t1 = 3
		mem32[t0 + pcap.PcapPacketHdr.incl_len] = t1:32
		mem32[t0 + pcap.PcapPacketHdr.orig_len] = t1:32

		addr.near @a0, g_pcap_buf
		a0 += r_s2
		a1 = 512
		a1 -= r_s2
		addr.near @a2, g_in_pkt_hdr
		addr.near @a3, v_pkt2
		invoke pcap.write_packet
		if rv ~= 19 then
			a0 = 93
			invoke exit_code
		end
		r_s2 += rv

		// Negative: incl_len > orig_len rejected
		addr.near @t0, g_in_pkt_hdr
		t1 = 10
		mem32[t0 + pcap.PcapPacketHdr.incl_len] = t1:32
		t1 = 5
		mem32[t0 + pcap.PcapPacketHdr.orig_len] = t1:32
		addr.near @a0, g_pcap_buf
		a0 += r_s2
		a1 = 512
		a1 -= r_s2
		addr.near @a2, g_in_pkt_hdr
		addr.near @a3, v_pkt1
		invoke pcap.write_packet
		if rv ~= 0 then
			a0 = 103
			invoke exit_code
		end

		// Init reader & verify metadata
		addr.near @a0, g_pcap_rdr
		addr.near @a1, g_pcap_buf
		a2 = r_s2
		invoke pcap.reader_init
		if rv ~= 1 then
			a0 = 94
			invoke exit_code
		end
		addr.near @t0, g_pcap_rdr
		t1:32 = mem32[t0 + pcap.PcapReader.is_nano]
		if t1 ~= 1 then
			a0 = 95
			invoke exit_code
		end

		// Read packet 1
		addr.near @a0, g_pcap_rdr
		addr.near @a1, g_pkt_hdr
		addr.near @a2, g_pkt_ptr
		invoke pcap.reader_next
		if rv ~= 1 then
			a0 = 96
			invoke exit_code
		end
		addr.near @t0, g_pkt_hdr
		t1:32 = mem32[t0 + pcap.PcapPacketHdr.orig_len]
		if t1 ~= 64 then
			a0 = 97
			invoke exit_code
		end
		addr.near @t0, g_pkt_ptr
		a0 = mem64[t0]
		addr.near @a1, v_pkt1
		a2 = 5
		invoke mem_eq
		if rv ~= 1 then
			a0 = 98
			invoke exit_code
		end

		// Read packet 2
		addr.near @a0, g_pcap_rdr
		addr.near @a1, g_pkt_hdr
		addr.near @a2, g_pkt_ptr
		invoke pcap.reader_next
		if rv ~= 1 then
			a0 = 99
			invoke exit_code
		end
		addr.near @t0, g_pkt_ptr
		a0 = mem64[t0]
		addr.near @a1, v_pkt2
		a2 = 3
		invoke mem_eq
		if rv ~= 1 then
			a0 = 100
			invoke exit_code
		end

		// EOF
		addr.near @a0, g_pcap_rdr
		addr.near @a1, g_pkt_hdr
		addr.near @a2, g_pkt_ptr
		invoke pcap.reader_next
		if rv ~= 0 then
			a0 = 101
			invoke exit_code
		end

		// Truncated classic PCAP -> -1
		addr.near @a0, g_pcap_rdr
		addr.near @a1, g_pcap_buf
		a2 = r_s2
		a2 -= 1
		invoke pcap.reader_init
		addr.near @a0, g_pcap_rdr
		a1 = 0
		a2 = 0
		invoke pcap.reader_next
		addr.near @a0, g_pcap_rdr
		a1 = 0
		a2 = 0
		invoke pcap.reader_next
		movi @t0, -1
		if rv ~= t0 then
			a0 = 102
			invoke exit_code
		end

		// 5b. PCAPNG write SHB + IDB + EPB (len 5 -> padded to 8 -> 40B) + read
		addr.near @a0, g_pcap_buf
		a1 = 512
		invoke pcap.write_shb
		if rv ~= 28 then
			a0 = 110
			invoke exit_code
		end
		r_s2 = rv

		addr.near @a0, g_pcap_buf
		a0 += r_s2
		a1 = 512
		a1 -= r_s2
		a2 = pcap.LINKTYPE_ETHERNET
		movi @a3, 65535
		invoke pcap.write_idb
		if rv ~= 20 then
			a0 = 111
			invoke exit_code
		end
		r_s2 += rv

		// EPB via portable 4-arg struct API
		addr.near @t0, g_in_epb_hdr
		t1 = 0
		mem32[t0 + pcap.PcapngEpbHdr.interface_id] = t1:32
		movi @t1, 0x00010002
		mem32[t0 + pcap.PcapngEpbHdr.ts_high] = t1:32
		movi @t1, 0x00030004
		mem32[t0 + pcap.PcapngEpbHdr.ts_low] = t1:32
		t1 = 5
		mem32[t0 + pcap.PcapngEpbHdr.captured_len] = t1:32
		t1 = 64
		mem32[t0 + pcap.PcapngEpbHdr.original_len] = t1:32

		addr.near @a0, g_pcap_buf
		a0 += r_s2
		a1 = 512
		a1 -= r_s2
		addr.near @a2, g_in_epb_hdr
		addr.near @a3, v_pkt1
		invoke pcap.write_epb
		if rv ~= 40 then
			a0 = 112
			invoke exit_code
		end
		r_s2 += rv

		// Negative: captured_len > 0xffffffdc rejected (u32 overflow guard)
		addr.near @t0, g_in_epb_hdr
		movi @t1, 0xffffffdd
		mem32[t0 + pcap.PcapngEpbHdr.captured_len] = t1:32
		addr.near @a0, g_pcap_buf
		a0 += r_s2
		a1 = 512
		a1 -= r_s2
		addr.near @a2, g_in_epb_hdr
		addr.near @a3, v_pkt1
		invoke pcap.write_epb
		if rv ~= 0 then
			a0 = 123
			invoke exit_code
		end

		// Read back 3 blocks + EOF
		addr.near @t0, g_off
		t1 = 0
		mem64[t0] = t1

		// Block 1: SHB
		addr.near @a0, g_pcap_buf
		a1 = r_s2
		addr.near @a2, g_off
		addr.near @a3, g_btype
		addr.near @a4, g_bbody
		addr.near @a5, g_bblen
		invoke pcap.pcapng_next_block
		if rv ~= 1 then
			a0 = 113
			invoke exit_code
		end
		addr.near @t0, g_btype
		t1:32 = mem32[t0]
		movi @t0, pcap.BLOCK_SHB
		if t1 ~= t0 then
			a0 = 114
			invoke exit_code
		end

		// Block 2: IDB
		addr.near @a0, g_pcap_buf
		a1 = r_s2
		addr.near @a2, g_off
		addr.near @a3, g_btype
		addr.near @a4, g_bbody
		addr.near @a5, g_bblen
		invoke pcap.pcapng_next_block
		if rv ~= 1 then
			a0 = 115
			invoke exit_code
		end
		addr.near @t0, g_btype
		t1:32 = mem32[t0]
		if t1 ~= pcap.BLOCK_IDB then
			a0 = 116
			invoke exit_code
		end

		// Block 3: EPB (body_len = 28, payload at body + 20)
		addr.near @a0, g_pcap_buf
		a1 = r_s2
		addr.near @a2, g_off
		addr.near @a3, g_btype
		addr.near @a4, g_bbody
		addr.near @a5, g_bblen
		invoke pcap.pcapng_next_block
		if rv ~= 1 then
			a0 = 117
			invoke exit_code
		end
		addr.near @t0, g_btype
		t1:32 = mem32[t0]
		if t1 ~= pcap.BLOCK_EPB then
			a0 = 118
			invoke exit_code
		end
		addr.near @t0, g_bblen
		t1 = mem64[t0]
		if t1 ~= 28 then
			a0 = 119
			invoke exit_code
		end
		addr.near @t0, g_bbody
		a0 = mem64[t0]
		a0 += 20
		addr.near @a1, v_pkt1
		a2 = 5
		invoke mem_eq
		if rv ~= 1 then
			a0 = 120
			invoke exit_code
		end

		// EOF
		addr.near @a0, g_pcap_buf
		a1 = r_s2
		addr.near @a2, g_off
		addr.near @a3, g_btype
		addr.near @a4, g_bbody
		addr.near @a5, g_bblen
		invoke pcap.pcapng_next_block
		if rv ~= 0 then
			a0 = 121
			invoke exit_code
		end

		// Corrupt trailing block_total_length of SHB -> must return -1
		addr.near @t0, g_pcap_buf
		t1 = 99
		mem32[t0 + 24] = t1:32
		addr.near @t0, g_off
		t1 = 0
		mem64[t0] = t1
		addr.near @a0, g_pcap_buf
		a1 = r_s2
		addr.near @a2, g_off
		addr.near @a3, g_btype
		addr.near @a4, g_bbody
		addr.near @a5, g_bblen
		invoke pcap.pcapng_next_block
		movi @t0, -1
		if rv ~= t0 then
			a0 = 122
			invoke exit_code
		end

		// All checks passed!
		a0 = 0
		invoke exit_code
	end

text_end:
region bss, nobits, align=0x1000
g_u32:
	reserve u8[8]
g_pfx:
	reserve u8[8]
g_ip6_a:
	reserve u8[16]
g_ip6_b:
	reserve u8[16]
g_mac:
	reserve u8[8]
g_fmt_buf:
	reserve u8[64]
g_pcap_buf:
	reserve u8[512]
g_pcap_rdr:
	reserve u8[48]
g_pkt_hdr:
	reserve u8[16]
g_in_pkt_hdr:
	reserve u8[16]
g_in_epb_hdr:
	reserve u8[32]
g_pkt_ptr:
	reserve u8[8]
g_off:
	reserve u8[8]
g_btype:
	reserve u8[8]
g_bbody:
	reserve u8[8]
g_bblen:
	reserve u8[8]
end
emit bss
mem_end:
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
    "$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
    chmod +x "$TMP/test_x64"
    run_x64 "$TMP/test_x64"
    echo "PASS: sysv_x64 runtime suite (all RFC vectors + negative bounds)!"
else
    echo "SKIP: sysv_x64 runtime (no x86_64 runner)"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
    "$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
    chmod +x "$TMP/test_a64"
    run_a64 "$TMP/test_a64"
    echo "PASS: aapcs64 runtime suite (all RFC vectors + negative bounds)!"
else
    echo "SKIP: aapcs64 runtime (no aarch64 runner)"
fi

echo "ALL NET CORE TESTS PASSED!"
