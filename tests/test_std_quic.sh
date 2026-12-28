#!/usr/bin/env bash
# tests/test_std_quic.sh — Dual-Arch (sysv_x64 + aapcs64) RFC 9000 + RFC 9001 + RFC 9002 QUIC v1 Test Suite
set -euo pipefail

source tests/test_common.sh

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/sapphire_quic_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_quic_XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (sysv_x64 & aapcs64) ==="
cat > "$TMP/import_only_quic.asm" <<'EOF'
import "std/net/quic.hydro" as quic
EOF

for tgt in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only_quic.asm" -o "$TMP/imp_quic_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_quic_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: std/net/quic.hydro import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

if sed 's://.*::' std/net/quic.hydro | grep -qE 'std/os/|linux|win32|\bsys_trap\b|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/net/quic.hydro contains OS dependency or syscall/svc"
    exit 1
fi
echo "PASS: std/net/quic.hydro Layer 1 freestanding (0 OS imports, 0 sys_trap/syscall/svc)"

echo "=== 2. Strict Dual-Target Contracts / Pin-Safe / Lint / Fmt Check ==="
OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt std/net/quic.hydro)
echo "$OUT"
SUM_COUNT=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUM_COUNT" -ne 2 ]; then
    echo "FAIL: expected 0 violated, 0 unproven, 0 findings on both sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: strict contracts, pin-safe, lint, fmt clean on sysv_x64 & aapcs64"

echo "=== 3. Generate Real Test PKI (Root CA + Ed25519 Server Leaf Cert for localhost) ==="
mkdir -p "$TMP/pki"
cat > "$TMP/pki/ext_leaf.cnf" <<'EOF'
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = serverAuth
subjectAltName = DNS:localhost
EOF

openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/root.key" 2>/dev/null
openssl req -new -x509 -sha256 -key "$TMP/pki/root.key" -days 30 \
    -subj "/CN=Sapphire QUIC Test Root CA" -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" -out "$TMP/pki/root.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/root.pem" -outform DER -out "$TMP/pki/root.der"

openssl genpkey -algorithm ED25519 -out "$TMP/pki/leaf_ed.key" 2>/dev/null
openssl req -new -key "$TMP/pki/leaf_ed.key" -subj "/CN=localhost" -out "$TMP/pki/leaf_ed.csr" 2>/dev/null
openssl x509 -req -in "$TMP/pki/leaf_ed.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
    -CAcreateserial -days 30 -extfile "$TMP/pki/ext_leaf.cnf" -out "$TMP/pki/leaf_ed.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_ed.pem" -outform DER -out "$TMP/pki/leaf_ed.der"

openssl pkey -in "$TMP/pki/leaf_ed.key" -outform DER 2>/dev/null | tail -c 32 > "$TMP/pki/leaf_ed_priv.bin"
openssl pkey -in "$TMP/pki/leaf_ed.key" -pubout -outform DER 2>/dev/null | tail -c 32 > "$TMP/pki/leaf_ed_pub.bin"

NOW_UNIX="$(date +%s)"
ROOT_LEN="$(wc -c < "$TMP/pki/root.der" | tr -d ' ')"
LEAF_LEN="$(wc -c < "$TMP/pki/leaf_ed.der" | tr -d ' ')"

echo "=== 4. Build Dual-Arch QUIC v1 Test Harness (RFC 9001 A.1/A.2 + Live Loopback UDP + PTO Loss) ==="
cat > "$TMP/test_quic_logic.hydro" <<EOF
module_version 1, 0, 0

import "std/mem.hydro" as mem
import "std/net/tls13_record.hydro" as rec
import "std/net/tls13.hydro" as tls
import "std/net/quic.hydro" as quic
import "std/net/udp.hydro" as udp

const NOW_UNIX: i64 = ${NOW_UNIX}

region text

function _pump_one(
	src_conn: *quic.QuicConn,
	src_sock: *const udp.UdpSocket,
	dst_addr: *const udp.UdpAddr,
	dst_conn: *quic.QuicConn,
	dst_sock: *const udp.UdpSocket,
	now_ms: u64,
	out_from: *udp.UdpAddr,
	got_from: *u8,
	min_initial_checked: *u8
): i64
	local tx_buf: [2048]u8
	local rx_buf: [2048]u8
	local n_tx: isize = quic.poll_tx(src_conn, now_ms, &tx_buf[0], 2048)
	if n_tx < 0 then return -100 end
	if n_tx == 0 then return 0 end

	// Verify Client Initial packet >= 1200 bytes (RFC 9000 §14.1)
	if (min_initial_checked as usize) ~= 0 and min_initial_checked[0] == 0 then
		if n_tx < 1200 then return -101 end
		min_initial_checked[0] = 1
	end

	local sent: isize = udp.send_to(src_sock, dst_addr, &tx_buf[0], n_tx as usize)
	if sent ~= n_tx then return -102 end

	local from_addr: udp.UdpAddr
	local n_rx: isize = udp.recv_from_timeout(dst_sock, &rx_buf[0], 2048, &from_addr, 2000)
	if n_rx ~= n_tx then return -103 end
	if (out_from as usize) ~= 0 and (got_from as usize) ~= 0 and got_from[0] == 0 then
		mem.copy(out_from as *u8, (&from_addr) as *const u8, sizeof(udp.UdpAddr))
		got_from[0] = 1
	end

	local rc: i64 = quic.feed_rx(dst_conn, now_ms + 5, &rx_buf[0], n_rx as usize)
	if rc < 0 then return -104 end
	return 1
end

function _test_varint_pn_tp(): i64
	local buf: [16]u8
	local vals: [8]u64
	vals[0] = 0
	vals[1] = 63
	vals[2] = 64
	vals[3] = 16383
	vals[4] = 16384
	vals[5] = 1073741823
	vals[6] = 1073741824
	vals[7] = 0x3FFFFFFFFFFFFFFF

	local lens: [8]isize
	lens[0] = 1; lens[1] = 1; lens[2] = 2; lens[3] = 2
	lens[4] = 4; lens[5] = 4; lens[6] = 8; lens[7] = 8

	local i: usize = 0
	while i < 8 do
		local n: isize = quic.varint_encode(vals[i], &buf[0], 16)
		if n ~= lens[i] then return 10 end
		local dv, dn = quic.varint_decode(&buf[0], n as usize)
		if dn ~= n or dv ~= vals[i] then return 11 end
		// Truncated buffer negative check
		local _dv2, dn2 = quic.varint_decode(&buf[0], (n as usize) - 1)
		if dn2 >= 0 then return 12 end
		i = i + 1
	end
	// Overflow value (> 2^62 - 1) must fail
	if quic.varint_encode(0x4000000000000000, &buf[0], 16) >= 0 then return 13 end

	// RFC 9000 Appendix A.3 exact test vector
	local pn1: u64 = quic.pn_decode(0xa82f30ea, 0x9b32, 16)
	if pn1 ~= 0xa82f9b32 then return 14 end
	local pn2: u64 = quic.pn_decode(0xa82fefff, 0x0001, 16)
	if pn2 ~= 0xa8300001 then return 15 end

	// Transport Parameters round-trip
	local tp_in: quic.QuicTransportParams
	quic.tp_default(&tp_in)
	tp_in.initial_scid[0] = 0x11; tp_in.initial_scid[1] = 0x22; tp_in.initial_scid_len = 2
	tp_in.orig_dcid[0] = 0xaa; tp_in.orig_dcid[1] = 0xbb; tp_in.orig_dcid_len = 2; tp_in.has_orig_dcid = 1
	local tp_buf: [160]u8
	local tp_len: isize = quic.tp_encode(&tp_in, &tp_buf[0], 160)
	if tp_len <= 0 then return 16 end
	local tp_out: quic.QuicTransportParams
	if not quic.tp_decode(&tp_buf[0], tp_len as usize, &tp_out) then return 17 end
	if tp_out.initial_max_data ~= tp_in.initial_max_data then return 18 end
	if tp_out.initial_scid_len ~= 2 or tp_out.initial_scid[0] ~= 0x11 then return 19 end
	if tp_out.has_orig_dcid == 0 or tp_out.orig_dcid_len ~= 2 or tp_out.orig_dcid[1] ~= 0xbb then return 20 end
	return 0
end

function _test_rfc9001_vectors(): i64
	// RFC 9001 Appendix A.1 DCID = 8394c8f03e515708
	local dcid: [8]u8
	dcid[0] = 0x83; dcid[1] = 0x94; dcid[2] = 0xc8; dcid[3] = 0xf0
	dcid[4] = 0x3e; dcid[5] = 0x51; dcid[6] = 0x57; dcid[7] = 0x08

	local c_keys: quic.QuicKeys
	local s_keys: quic.QuicKeys
	if not quic.derive_initial_keys(&dcid[0], 8, true, &c_keys, &s_keys) then
		return 30
	end

	// Expected client_in key: 1f369613dd76d5467730efcbe3b1a22d
	local exp_ckey: [16]u8
	exp_ckey[0] = 0x1f; exp_ckey[1] = 0x36; exp_ckey[2] = 0x96; exp_ckey[3] = 0x13
	exp_ckey[4] = 0xdd; exp_ckey[5] = 0x76; exp_ckey[6] = 0xd5; exp_ckey[7] = 0x46
	exp_ckey[8] = 0x77; exp_ckey[9] = 0x30; exp_ckey[10] = 0xef; exp_ckey[11] = 0xcb
	exp_ckey[12] = 0xe3; exp_ckey[13] = 0xb1; exp_ckey[14] = 0xa2; exp_ckey[15] = 0x2d
	if not mem.eq(&c_keys.key[0], &exp_ckey[0], 16) then return 31 end

	// Expected client_in iv: fa044b2f42a3fd3b46fb255c
	local exp_civ: [12]u8
	exp_civ[0] = 0xfa; exp_civ[1] = 0x04; exp_civ[2] = 0x4b; exp_civ[3] = 0x2f
	exp_civ[4] = 0x42; exp_civ[5] = 0xa3; exp_civ[6] = 0xfd; exp_civ[7] = 0x3b
	exp_civ[8] = 0x46; exp_civ[9] = 0xfb; exp_civ[10] = 0x25; exp_civ[11] = 0x5c
	if not mem.eq(&c_keys.iv[0], &exp_civ[0], 12) then return 32 end

	// Expected client_in hp: 9f50449e04a0e810283a1e9933adedd2
	local exp_chp: [16]u8
	exp_chp[0] = 0x9f; exp_chp[1] = 0x50; exp_chp[2] = 0x44; exp_chp[3] = 0x9e
	exp_chp[4] = 0x04; exp_chp[5] = 0xa0; exp_chp[6] = 0xe8; exp_chp[7] = 0x10
	exp_chp[8] = 0x28; exp_chp[9] = 0x3a; exp_chp[10] = 0x1e; exp_chp[11] = 0x99
	exp_chp[12] = 0x33; exp_chp[13] = 0xad; exp_chp[14] = 0xed; exp_chp[15] = 0xd2
	if not mem.eq(&c_keys.hp[0], &exp_chp[0], 16) then return 33 end

	// Expected server_in key: cf3a5331653c364c88f0f379b6067e37
	local exp_skey: [16]u8
	exp_skey[0] = 0xcf; exp_skey[1] = 0x3a; exp_skey[2] = 0x53; exp_skey[3] = 0x31
	exp_skey[4] = 0x65; exp_skey[5] = 0x3c; exp_skey[6] = 0x36; exp_skey[7] = 0x4c
	exp_skey[8] = 0x88; exp_skey[9] = 0xf0; exp_skey[10] = 0xf3; exp_skey[11] = 0x79
	exp_skey[12] = 0xb6; exp_skey[13] = 0x06; exp_skey[14] = 0x7e; exp_skey[15] = 0x37
	if not mem.eq(&s_keys.key[0], &exp_skey[0], 16) then return 34 end

	// RFC 9001 Appendix A.2 exact Client Initial packet protection
	local pkt: [1200]u8
	mem.zero(&pkt[0], 1200)
	// Unprotected header (22 bytes, pn_offset = 18, pn_len = 4, pn = 2)
	pkt[0] = 0xc3; pkt[1] = 0x00; pkt[2] = 0x00; pkt[3] = 0x00; pkt[4] = 0x01
	pkt[5] = 0x08
	mem.copy(&pkt[6], &dcid[0], 8)
	pkt[14] = 0x00; pkt[15] = 0x00; pkt[16] = 0x44; pkt[17] = 0x9e
	pkt[18] = 0x00; pkt[19] = 0x00; pkt[20] = 0x00; pkt[21] = 0x02

	// RFC 9001 A.2 CRYPTO frame (245 bytes at pkt[22..267]) + PADDING to 1162B plaintext
	local ch: [245]u8
	ch[0]  = 0x06; ch[1]  = 0x00; ch[2]  = 0x40; ch[3]  = 0xf1; ch[4]  = 0x01; ch[5]  = 0x00; ch[6]  = 0x00; ch[7]  = 0xed
	ch[8]  = 0x03; ch[9]  = 0x03; ch[10] = 0xeb; ch[11] = 0xf8; ch[12] = 0xfa; ch[13] = 0x56; ch[14] = 0xf1; ch[15] = 0x29
	ch[16] = 0x39; ch[17] = 0xb9; ch[18] = 0x58; ch[19] = 0x4a; ch[20] = 0x38; ch[21] = 0x96; ch[22] = 0x47; ch[23] = 0x2e
	ch[24] = 0xc4; ch[25] = 0x0b; ch[26] = 0xb8; ch[27] = 0x63; ch[28] = 0xcf; ch[29] = 0xd3; ch[30] = 0xe8; ch[31] = 0x68
	ch[32] = 0x04; ch[33] = 0xfe; ch[34] = 0x3a; ch[35] = 0x47; ch[36] = 0xf0; ch[37] = 0x6a; ch[38] = 0x2b; ch[39] = 0x69
	ch[40] = 0x48; ch[41] = 0x4c; ch[42] = 0x00; ch[43] = 0x00; ch[44] = 0x04; ch[45] = 0x13; ch[46] = 0x01; ch[47] = 0x13
	ch[48] = 0x02; ch[49] = 0x01; ch[50] = 0x00; ch[51] = 0x00; ch[52] = 0xc0; ch[53] = 0x00; ch[54] = 0x00; ch[55] = 0x00
	ch[56] = 0x10; ch[57] = 0x00; ch[58] = 0x0e; ch[59] = 0x00; ch[60] = 0x00; ch[61] = 0x0b; ch[62] = 0x65; ch[63] = 0x78
	ch[64] = 0x61; ch[65] = 0x6d; ch[66] = 0x70; ch[67] = 0x6c; ch[68] = 0x65; ch[69] = 0x2e; ch[70] = 0x63; ch[71] = 0x6f
	ch[72] = 0x6d; ch[73] = 0xff; ch[74] = 0x01; ch[75] = 0x00; ch[76] = 0x01; ch[77] = 0x00; ch[78] = 0x00; ch[79] = 0x0a
	ch[80] = 0x00; ch[81] = 0x08; ch[82] = 0x00; ch[83] = 0x06; ch[84] = 0x00; ch[85] = 0x1d; ch[86] = 0x00; ch[87] = 0x17
	ch[88] = 0x00; ch[89] = 0x18; ch[90] = 0x00; ch[91] = 0x10; ch[92] = 0x00; ch[93] = 0x07; ch[94] = 0x00; ch[95] = 0x05
	ch[96] = 0x04; ch[97] = 0x61; ch[98] = 0x6c; ch[99] = 0x70; ch[100] = 0x6e; ch[101] = 0x00; ch[102] = 0x05; ch[103] = 0x00
	ch[104] = 0x05; ch[105] = 0x01; ch[106] = 0x00; ch[107] = 0x00; ch[108] = 0x00; ch[109] = 0x00; ch[110] = 0x00; ch[111] = 0x33
	ch[112] = 0x00; ch[113] = 0x26; ch[114] = 0x00; ch[115] = 0x24; ch[116] = 0x00; ch[117] = 0x1d; ch[118] = 0x00; ch[119] = 0x20
	ch[120] = 0x93; ch[121] = 0x70; ch[122] = 0xb2; ch[123] = 0xc9; ch[124] = 0xca; ch[125] = 0xa4; ch[126] = 0x7f; ch[127] = 0xba
	ch[128] = 0xba; ch[129] = 0xf4; ch[130] = 0x55; ch[131] = 0x9f; ch[132] = 0xed; ch[133] = 0xba; ch[134] = 0x75; ch[135] = 0x3d
	ch[136] = 0xe1; ch[137] = 0x71; ch[138] = 0xfa; ch[139] = 0x71; ch[140] = 0xf5; ch[141] = 0x0f; ch[142] = 0x1c; ch[143] = 0xe1
	ch[144] = 0x5d; ch[145] = 0x43; ch[146] = 0xe9; ch[147] = 0x94; ch[148] = 0xec; ch[149] = 0x74; ch[150] = 0xd7; ch[151] = 0x48
	ch[152] = 0x00; ch[153] = 0x2b; ch[154] = 0x00; ch[155] = 0x03; ch[156] = 0x02; ch[157] = 0x03; ch[158] = 0x04; ch[159] = 0x00
	ch[160] = 0x0d; ch[161] = 0x00; ch[162] = 0x10; ch[163] = 0x00; ch[164] = 0x0e; ch[165] = 0x04; ch[166] = 0x03; ch[167] = 0x05
	ch[168] = 0x03; ch[169] = 0x06; ch[170] = 0x03; ch[171] = 0x02; ch[172] = 0x03; ch[173] = 0x08; ch[174] = 0x04; ch[175] = 0x08
	ch[176] = 0x05; ch[177] = 0x08; ch[178] = 0x06; ch[179] = 0x00; ch[180] = 0x2d; ch[181] = 0x00; ch[182] = 0x02; ch[183] = 0x01
	ch[184] = 0x01; ch[185] = 0x00; ch[186] = 0x1c; ch[187] = 0x00; ch[188] = 0x02; ch[189] = 0x40; ch[190] = 0x01; ch[191] = 0x00
	ch[192] = 0x39; ch[193] = 0x00; ch[194] = 0x32; ch[195] = 0x04; ch[196] = 0x08; ch[197] = 0xff; ch[198] = 0xff; ch[199] = 0xff
	ch[200] = 0xff; ch[201] = 0xff; ch[202] = 0xff; ch[203] = 0xff; ch[204] = 0xff; ch[205] = 0x05; ch[206] = 0x04; ch[207] = 0x80
	ch[208] = 0x00; ch[209] = 0xff; ch[210] = 0xff; ch[211] = 0x07; ch[212] = 0x04; ch[213] = 0x80; ch[214] = 0x00; ch[215] = 0xff
	ch[216] = 0xff; ch[217] = 0x08; ch[218] = 0x01; ch[219] = 0x10; ch[220] = 0x01; ch[221] = 0x04; ch[222] = 0x80; ch[223] = 0x00
	ch[224] = 0x75; ch[225] = 0x30; ch[226] = 0x09; ch[227] = 0x01; ch[228] = 0x10; ch[229] = 0x0f; ch[230] = 0x08; ch[231] = 0x83
	ch[232] = 0x94; ch[233] = 0xc8; ch[234] = 0xf0; ch[235] = 0x3e; ch[236] = 0x51; ch[237] = 0x57; ch[238] = 0x08; ch[239] = 0x06
	ch[240] = 0x04; ch[241] = 0x80; ch[242] = 0x00; ch[243] = 0xff; ch[244] = 0xff
	mem.copy(&pkt[22], &ch[0], 245)

	local plen: isize = quic.protect_packet(&c_keys, 2, &pkt[0], 22, 18, 1162)
	if plen ~= 1200 then return 35 end

	// Expected RFC 9001 A.2 protected Client Initial first 32 bytes:
	// c000000001088394c8f03e5157080000449e7b9aec34d1b1c98dd7689fb8ec11
	local exp_head: [32]u8
	exp_head[0]  = 0xc0; exp_head[1]  = 0x00; exp_head[2]  = 0x00; exp_head[3]  = 0x00
	exp_head[4]  = 0x01; exp_head[5]  = 0x08; exp_head[6]  = 0x83; exp_head[7]  = 0x94
	exp_head[8]  = 0xc8; exp_head[9]  = 0xf0; exp_head[10] = 0x3e; exp_head[11] = 0x51
	exp_head[12] = 0x57; exp_head[13] = 0x08; exp_head[14] = 0x00; exp_head[15] = 0x00
	exp_head[16] = 0x44; exp_head[17] = 0x9e; exp_head[18] = 0x7b; exp_head[19] = 0x9a
	exp_head[20] = 0xec; exp_head[21] = 0x34; exp_head[22] = 0xd1; exp_head[23] = 0xb1
	exp_head[24] = 0xc9; exp_head[25] = 0x8d; exp_head[26] = 0xd7; exp_head[27] = 0x68
	exp_head[28] = 0x9f; exp_head[29] = 0xb8; exp_head[30] = 0xec; exp_head[31] = 0x11
	if not mem.eq(&pkt[0], &exp_head[0], 32) then return 36 end

	// Unprotect round-trip
	local dec_pn: u64 = 0
	local pt_len: isize = quic.unprotect_packet(&c_keys, 0xFFFFFFFFFFFFFFFF, &pkt[0], 1200, 18, &dec_pn)
	if pt_len ~= 1162 or dec_pn ~= 2 then return 37 end
	if not mem.eq(&pkt[22], &ch[0], 245) then return 38 end

	// Also verify AES-256-GCM (0x1302) and ChaCha20-Poly1305 (0x1303) key derivation + protect/unprotect
	local sec48: [48]u8
	local i: usize = 0
	while i < 48 do sec48[i] = (i + 7) as u8; i = i + 1 end
	local k256: quic.QuicKeys
	local kcc: quic.QuicKeys
	if not quic.derive_keys_from_secret(rec.TLS_AES_256_GCM_SHA384, &sec48[0], &k256) then return 39 end
	if not quic.derive_keys_from_secret(rec.TLS_CHACHA20_POLY1305_SHA256, &sec48[0], &kcc) then return 40 end

	local spkt: [64]u8
	mem.zero(&spkt[0], 64)
	spkt[0] = 0x41; spkt[1] = 0xaa; spkt[2] = 0xbb; spkt[3] = 0x00; spkt[4] = 0x05
	spkt[5] = 0x01; spkt[6] = 0x02; spkt[7] = 0x03; spkt[8] = 0x04
	if quic.protect_packet(&kcc, 5, &spkt[0], 5, 3, 4) ~= 25 then return 41 end
	local pn_cc: u64 = 0
	if quic.unprotect_packet(&kcc, 4, &spkt[0], 25, 3, &pn_cc) ~= 4 or pn_cc ~= 5 then return 42 end
	if spkt[5] ~= 0x01 or spkt[8] ~= 0x04 then return 43 end
	return 0
end

export function run_all_tests(
	c_conn: *quic.QuicConn,
	s_conn: *quic.QuicConn,
	root_der: *const u8,
	root_len: usize,
	leaf_der: *const u8,
	leaf_len: usize,
	ed_priv: *const u8,
	ed_pub: *const u8
): i64
	local rc: i64 = _test_varint_pn_tp()
	if rc ~= 0 then return rc end

	rc = _test_rfc9001_vectors()
	if rc ~= 0 then return rc end

	// === Live Loopback UDP QUIC v1 Handshake + Streams + PTO Loss + Tamper + Close ===
	local s_sock: udp.UdpSocket
	local c_sock: udp.UdpSocket
	local s_bind_addr: udp.UdpAddr
	udp.addr_loopback(0, &s_bind_addr)
	if udp.bind_addr(&s_sock, &s_bind_addr) < 0 then return 50 end
	local s_port: u16 = udp.local_port(&s_sock)
	if s_port == 0 then return 51 end

	local s_addr: udp.UdpAddr
	udp.addr_loopback(s_port, &s_addr)
	local c_bind_addr: udp.UdpAddr
	udp.addr_loopback(0, &c_bind_addr)
	if udp.bind_addr(&c_sock, &c_bind_addr) < 0 then return 52 end

	// ALPN wire format: "\x02h3"
	local alpn_wire: [3]u8
	alpn_wire[0] = 2; alpn_wire[1] = 104; alpn_wire[2] = 51
	// SNI: "localhost"
	local sni: [9]u8
	sni[0] = 108; sni[1] = 111; sni[2] = 99; sni[3] = 97; sni[4] = 108
	sni[5] = 104; sni[6] = 111; sni[7] = 115; sni[8] = 116

	local c_seed: [32]u8
	local s_seed: [32]u8
	local i: usize = 0
	while i < 32 do
		c_seed[i] = (0x10 + i) as u8
		s_seed[i] = (0x80 + i) as u8
		i = i + 1
	end

	local roots_ders: [1]u64
	local roots_lens: [1]u64
	roots_ders[0] = root_der as u64
	roots_lens[0] = root_len as u64

	local c_cfg: quic.QuicClientCfg
	mem.zero((&c_cfg) as *u8, sizeof(quic.QuicClientCfg))
	c_cfg.tls_cfg.sni_ptr = (&sni[0]) as u64
	c_cfg.tls_cfg.sni_len = 9
	c_cfg.tls_cfg.roots_ders = (&roots_ders[0]) as u64
	c_cfg.tls_cfg.roots_lens = (&roots_lens[0]) as u64
	c_cfg.tls_cfg.roots_count = 1
	c_cfg.tls_cfg.now_unix = NOW_UNIX
	c_cfg.tls_cfg.seed32 = (&c_seed[0]) as u64
	c_cfg.tls_cfg.cipher_pref = 0
	c_cfg.tls_cfg.verify_flags = 0
	c_cfg.tls_cfg.alpn_ptr = (&alpn_wire[0]) as u64
	c_cfg.tls_cfg.alpn_len = 3

	local s_cfg: quic.QuicServerCfg
	mem.zero((&s_cfg) as *u8, sizeof(quic.QuicServerCfg))
	s_cfg.tls_cfg.cert_der = leaf_der as u64
	s_cfg.tls_cfg.cert_len = leaf_len as u64
	s_cfg.tls_cfg.priv32 = ed_priv as u64
	s_cfg.tls_cfg.pub_ptr = ed_pub as u64
	s_cfg.tls_cfg.seed32 = (&s_seed[0]) as u64
	s_cfg.tls_cfg.key_type = 3 // X509_KEY_ED25519
	s_cfg.tls_cfg.cipher_pref = 0
	s_cfg.tls_cfg.alpn_ptr = (&alpn_wire[0]) as u64
	s_cfg.tls_cfg.alpn_len = 3

	if not quic.client_init(c_conn, &c_cfg) then return 53 end
	if not quic.server_init(s_conn, &s_cfg) then return 54 end

	// CVE-2026-35189: verify initial addr_validated & anti-amplification invariants
	if c_conn.addr_validated ~= 1 or s_conn.addr_validated ~= 0 then return 150 end
	if s_conn.amplif_rx_bytes ~= 0 or s_conn.amplif_tx_bytes ~= 0 then return 151 end

	// Forged/unauthenticated Initial datagram must NOT credit amplif_rx_bytes
	local forged: [1200]u8
	mem.zero(&forged[0], 1200)
	forged[0] = 0xC0
	forged[1] = 0x00; forged[2] = 0x00; forged[3] = 0x00; forged[4] = 0x01
	forged[5] = 8; forged[14] = 8; forged[23] = 0; forged[24] = 0x44; forged[25] = 0x80
	if quic.feed_rx(s_conn, 900, &forged[0], 1200) >= 0 then return 152 end
	if s_conn.amplif_rx_bytes ~= 0 or s_conn.addr_validated ~= 0 then return 153 end

	// Server with 0 rx bytes must NOT transmit anything while unvalidated
	local dummy_tx: [2048]u8
	if quic.poll_tx(s_conn, 900, &dummy_tx[0], 2048) ~= 0 then return 154 end

	local c_addr: udp.UdpAddr
	local got_c_addr: u8 = 0
	local init_checked: u8 = 0
	local now_ms: u64 = 1000

	// Pump Client Initial -> Server: verify amplif_rx_bytes credited ONCE and 3x limit enforced
	local r_init: i64 = _pump_one(c_conn, &c_sock, &s_addr, s_conn, &s_sock, now_ms, &c_addr, &got_c_addr, &init_checked)
	if r_init <= 0 then return 155 end
	if s_conn.amplif_rx_bytes ~= 1200 or s_conn.addr_validated ~= 0 then return 156 end
	// When 3x budget (3600B) is exhausted while unvalidated, poll_tx MUST return 0 without mutating TX state
	s_conn.amplif_tx_bytes = 3600
	if quic.poll_tx(s_conn, now_ms, &dummy_tx[0], 2048) ~= 0 then return 158 end
	s_conn.amplif_tx_bytes = 0
	now_ms = now_ms + 10

	// Pump handshake to completion (including HANDSHAKE_DONE)
	local round: usize = 0
	while round < 32 do
		local moved: bool = false
		local r1: i64 = _pump_one(c_conn, &c_sock, &s_addr, s_conn, &s_sock, now_ms, &c_addr, &got_c_addr, &init_checked)
		if r1 < 0 then return r1 end
		if r1 > 0 then moved = true; now_ms = now_ms + 10 end
		if got_c_addr ~= 0 then
			local r2: i64 = _pump_one(s_conn, &s_sock, &c_addr, c_conn, &c_sock, now_ms, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
			if r2 < 0 then return r2 end
			if r2 > 0 then moved = true; now_ms = now_ms + 10 end
		end
		if (not moved) and quic.is_established(c_conn) and quic.is_established(s_conn) and c_conn.handshake_confirmed ~= 0 then
			break
		end
		round = round + 1
	end

	if init_checked == 0 then return 55 end
	if (not quic.is_established(c_conn)) or (not quic.is_established(s_conn)) then return 56 end
	if c_conn.handshake_confirmed == 0 or s_conn.handshake_confirmed == 0 then return 57 end
	if c_conn.peer_tp_parsed == 0 or s_conn.peer_tp_parsed == 0 then return 58 end
	if s_conn.addr_validated ~= 1 then return 157 end

	// Verify ALPN == "h3" on both sides
	local c_alpn: [16]u8
	local s_alpn: [16]u8
	if quic.get_alpn(c_conn, &c_alpn[0], 16) ~= 2 or c_alpn[0] ~= 104 or c_alpn[1] ~= 51 then return 59 end
	if quic.get_alpn(s_conn, &s_alpn[0], 16) ~= 2 or s_alpn[0] ~= 104 or s_alpn[1] ~= 51 then return 60 end

	// Bidirectional stream request/response (stream 0)
	local sid0: i64 = quic.open_stream(c_conn, true)
	if sid0 ~= 0 then return 61 end
	local req: [16]u8
	req[0] = 71; req[1] = 69; req[2] = 84; req[3] = 32; req[4] = 47; req[5] = 113; req[6] = 117; req[7] = 105
	req[8] = 99; req[9] = 32; req[10] = 72; req[11] = 84; req[12] = 84; req[13] = 80; req[14] = 47; req[15] = 51
	if quic.stream_write(c_conn, 0, &req[0], 16, true) ~= 16 then return 62 end

	local r_req: i64 = _pump_one(c_conn, &c_sock, &s_addr, s_conn, &s_sock, now_ms, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
	if r_req <= 0 then return 63 end
	now_ms = now_ms + 10
	if not quic.stream_has_data(s_conn, 0) then return 64 end
	local s_rx: [64]u8
	local s_fin: u8 = 0
	if quic.stream_read(s_conn, 0, &s_rx[0], 64, &s_fin) ~= 16 or s_fin ~= 1 then return 65 end
	if not mem.eq(&s_rx[0], &req[0], 16) then return 66 end

	// Server writes response on stream 0 + unidirectional push on stream 3
	local resp: [11]u8
	resp[0] = 50; resp[1] = 48; resp[2] = 48; resp[3] = 32; resp[4] = 79; resp[5] = 75
	resp[6] = 32; resp[7] = 81; resp[8] = 85; resp[9] = 73; resp[10] = 67
	if quic.stream_write(s_conn, 0, &resp[0], 11, true) ~= 11 then return 67 end
	local sid_uni: i64 = quic.open_stream(s_conn, false)
	if sid_uni ~= 3 then return 68 end
	local push_msg: [13]u8
	push_msg[0] = 80; push_msg[1] = 85; push_msg[2] = 83; push_msg[3] = 72; push_msg[4] = 95
	push_msg[5] = 85; push_msg[6] = 78; push_msg[7] = 73; push_msg[8] = 95; push_msg[9] = 68
	push_msg[10] = 65; push_msg[11] = 84; push_msg[12] = 65
	if quic.stream_write(s_conn, 3, &push_msg[0], 13, true) ~= 13 then return 69 end

	local p_i: usize = 0
	while p_i < 6 do
		local r_s: i64 = _pump_one(s_conn, &s_sock, &c_addr, c_conn, &c_sock, now_ms, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
		if r_s < 0 then return r_s end
		now_ms = now_ms + 10
		local r_c: i64 = _pump_one(c_conn, &c_sock, &s_addr, s_conn, &s_sock, now_ms, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
		if r_c < 0 then return r_c end
		now_ms = now_ms + 10
		p_i = p_i + 1
	end

	local c_rx: [64]u8
	local c_fin: u8 = 0
	if quic.stream_read(c_conn, 0, &c_rx[0], 64, &c_fin) ~= 11 or c_fin ~= 1 then return 70 end
	if not mem.eq(&c_rx[0], &resp[0], 11) then return 71 end

	c_fin = 0
	if quic.stream_read(c_conn, 3, &c_rx[0], 64, &c_fin) ~= 13 or c_fin ~= 1 then return 72 end
	if not mem.eq(&c_rx[0], &push_msg[0], 13) then return 73 end

	// === Simulated Packet Drop + RFC 9002 PTO Retransmission ===
	local sid4: i64 = quic.open_stream(c_conn, true)
	if sid4 ~= 4 then return 74 end
	local rtx_msg: [13]u8
	rtx_msg[0] = 82; rtx_msg[1] = 69; rtx_msg[2] = 84; rtx_msg[3] = 82; rtx_msg[4] = 65
	rtx_msg[5] = 78; rtx_msg[6] = 83; rtx_msg[7] = 77; rtx_msg[8] = 73; rtx_msg[9] = 84
	rtx_msg[10] = 95; rtx_msg[11] = 77; rtx_msg[12] = 69
	if quic.stream_write(c_conn, 4, &rtx_msg[0], 13, true) ~= 13 then return 75 end

	// Emit packet and DROP it (do NOT send to server!)
	local dropped: [2048]u8
	local drop_len: isize = quic.poll_tx(c_conn, now_ms, &dropped[0], 2048)
	if drop_len <= 0 then return 76 end
	if quic.stream_has_data(s_conn, 4) then return 77 end

	// Tampered ciphertext / HP negative rejection using a copy of dropped packet
	local tampered: [2048]u8
	mem.copy(&tampered[0], &dropped[0], drop_len as usize)
	tampered[(drop_len as usize) - 1] = tampered[(drop_len as usize) - 1] ^ 0x55
	if quic.feed_rx(s_conn, now_ms + 5, &tampered[0], drop_len as usize) ~= quic.ERR_CRYPTO then
		return 78
	end

	// Trigger RFC 9002 PTO timeout on client -> retransmit stream 4!
	local dl: u64 = quic.next_timeout_ms(c_conn)
	if dl <= now_ms then return 79 end
	now_ms = dl
	quic.on_timeout(c_conn, now_ms)

	local r_rtx: i64 = _pump_one(c_conn, &c_sock, &s_addr, s_conn, &s_sock, now_ms, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
	if r_rtx <= 0 then return 80 end
	if not quic.stream_has_data(s_conn, 4) then return 81 end
	s_fin = 0
	if quic.stream_read(s_conn, 4, &s_rx[0], 64, &s_fin) ~= 13 or s_fin ~= 1 then return 82 end
	if not mem.eq(&s_rx[0], &rtx_msg[0], 13) then return 83 end

	// === CVE-2026-95690: Bounded Stream Reclamation (> MAX_STREAMS sequential streams) ===
	local rec_i: usize = 0
	while rec_i < 20 do
		local sid_r: i64 = quic.open_stream(c_conn, true)
		if sid_r < 0 then return 160 end
		local ping_b: [4]u8
		ping_b[0] = 80; ping_b[1] = 73; ping_b[2] = 78; ping_b[3] = 71
		if quic.stream_write(c_conn, sid_r as u64, &ping_b[0], 4, true) ~= 4 then return 161 end
		local r_a: i64 = _pump_one(c_conn, &c_sock, &s_addr, s_conn, &s_sock, now_ms, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
		if r_a <= 0 then return 162 end
		now_ms = now_ms + 10
		s_fin = 0
		if quic.stream_read(s_conn, sid_r as u64, &s_rx[0], 64, &s_fin) ~= 4 or s_fin ~= 1 then return 163 end
		if quic.stream_write(s_conn, sid_r as u64, &ping_b[0], 4, true) ~= 4 then return 164 end
		local r_b: i64 = _pump_one(s_conn, &s_sock, &c_addr, c_conn, &c_sock, now_ms, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
		if r_b <= 0 then return 165 end
		now_ms = now_ms + 10
		c_fin = 0
		if quic.stream_read(c_conn, sid_r as u64, &c_rx[0], 64, &c_fin) ~= 4 or c_fin ~= 1 then return 166 end
		// Deliver client ACK back to server so server's TX is ACKed and reclaimed
		local r_c2: i64 = _pump_one(c_conn, &c_sock, &s_addr, s_conn, &s_sock, now_ms, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
		if r_c2 < 0 then return 167 end
		now_ms = now_ms + 10
		rec_i = rec_i + 1
	end

	// === Clean CONNECTION_CLOSE ===
	quic.close(c_conn, true, 0)
	local r_cls: i64 = _pump_one(c_conn, &c_sock, &s_addr, s_conn, &s_sock, now_ms + 10, 0 as *udp.UdpAddr, 0 as *u8, 0 as *u8)
	if r_cls <= 0 then return 84 end
	if (not quic.is_closed(c_conn)) or (not quic.is_closed(s_conn)) then return 85 end

	udp.close(&c_sock)
	udp.close(&s_sock)
	return 0
end

end
EOF

"$HYDRO" compile "$TMP/test_quic_logic.hydro" -o "$TMP/test_quic_logic.asm"

cat > "$TMP/test_quic_main.asm" <<EOF
import "std/host_exe.asm" as host
import "std/mem.hydro" as mem
import "std/os/net.asm" as net
import "std/os/poll.asm" as poll
import "std/net/udp.hydro" as udp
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
import "std/net/quic.hydro" as quic
import "$TMP/test_quic_logic.asm" as tlogic

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, rv @ abi.ret0
		frame save abi.lr, locals(xargs: u64[4]), align 16
			addr.near @a0, g_client_conn
			addr.near @a1, g_server_conn
			addr.near @a2, d_root_der
			a3 = ${ROOT_LEN}
			addr.near @a4, d_leaf_der
			a5 = ${LEAF_LEN}
			mem64[stack + frame.xargs + 0] = a5
			addr.near @a5, d_ed_priv
			mem64[stack + frame.xargs + 8] = a5
			addr.near @a5, d_ed_pub
			mem64[stack + frame.xargs + 16] = a5
			addr_stack @a5, frame.xargs
			invoke tlogic.run_all_tests
		end
		ret
	end

emit mem.text
emit net.text
emit poll.text
emit udp.text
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
emit quic.text
emit tlogic.text

emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls.rodata

align 16
d_root_der:
	incbin "$TMP/pki/root.der"
d_root_der_end:

align 16
d_leaf_der:
	incbin "$TMP/pki/leaf_ed.der"
d_leaf_der_end:

align 16
d_ed_priv:
	incbin "$TMP/pki/leaf_ed_priv.bin"

align 16
d_ed_pub:
	incbin "$TMP/pki/leaf_ed_pub.bin"

align host.PAGE_SIZE
text_end:
emit host.footer

region bss, nobits, align=16
g_client_conn:
	reserve quic.QuicConn
align 16
g_server_conn:
	reserve quic.QuicConn
end
emit bss
mem_end:
EOF

echo "=== 5. Run Dual-Arch Runtime Tests (sysv_x64 & aapcs64) ==="
if [ "$X64_CAN_RUN" -eq 1 ]; then
    "$SAPPHIRE" build --target sysv_x64 "$TMP/test_quic_main.asm" -o "$TMP/test_quic_x64"
    chmod +x "$TMP/test_quic_x64"
    run_x64 "$TMP/test_quic_x64"
    echo "PASS: sysv_x64 runtime suite (RFC 9001 A.1/A.2 + Live Loopback UDP + Streams + PTO Retransmit + Tamper + Close)"
else
    echo "SKIP: sysv_x64 runtime (cannot execute x86_64)"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
    "$SAPPHIRE" build --target aapcs64 "$TMP/test_quic_main.asm" -o "$TMP/test_quic_a64"
    chmod +x "$TMP/test_quic_a64"
    run_a64 "$TMP/test_quic_a64"
    echo "PASS: aapcs64 runtime suite (RFC 9001 A.1/A.2 + Live Loopback UDP + Streams + PTO Retransmit + Tamper + Close)"
else
    echo "SKIP: aapcs64 runtime (cannot execute aarch64)"
fi

echo "ALL QUIC v1 TESTS PASSED"
