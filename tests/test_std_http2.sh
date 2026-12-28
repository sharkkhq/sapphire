#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_http2.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Dual-arch contract/lint/fmt/pin-safe & 0-byte import check (std/net/hpack & std/net/http2) ==="
for m in std/net/hpack.hydro std/net/http2.hydro; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$m" >/dev/null
done

cat > "$TMP/zero.asm" <<'EOF'
import "std/net/hpack.hydro" as hpack
import "std/net/http2.hydro" as http2
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero.asm" -o "$TMP/zero_$tgt.bin"
	sz="$(wc -c < "$TMP/zero_$tgt.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: non-zero import size ($sz bytes) on $tgt"
		exit 1
	fi
done

echo "=== 2. Dual-arch runtime test: RFC 7541 HPACK + RFC 9113 HTTP/2 client/server & negative checks ==="
cat > "$TMP/test_logic.hydro" <<'EOF'
module_version 1, 0, 0

import "std/net/hpack.hydro" as hpack
import "std/net/http2.hydro" as http2

region text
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

	function _hex_nibble(c: u8): u8
		if c >= 48 and c <= 57 then
			return c - 48
		end
		if c >= 97 and c <= 102 then
			return c - 87
		end
		if c >= 65 and c <= 70 then
			return c - 55
		end
		return 0
	end

	function _from_hex(hex: *const u8, dst: *u8): usize
		local i: usize = 0
		local out: usize = 0
		while hex[i] ~= 0 and hex[i + 1] ~= 0 do
			local hi: u8 = _hex_nibble(hex[i])
			local lo: u8 = _hex_nibble(hex[i + 1])
			dst[out] = (hi << 4) | lo
			out += 1
			i += 2
		end
		return out
	end

	function _test_hpack_rfc7541(): u64
		local tbl_enc: hpack.HpackTable
		local tbl_dec: hpack.HpackTable
		local wire: [512]u8
		local expect: [512]u8
		local sbuf: [1024]u8
		local hdrs: [16]hpack.HpackHeader

		// ---- C.2.1: Literal Header Field with Indexing ----
		hpack.table_init(&tbl_enc, 4096)
		hpack.table_init(&tbl_dec, 4096)
		local n: isize = hpack.encode_header(&tbl_enc, "custom-key", 10, "custom-header", 13, hpack.INDEX_INCREMENTAL, false, &wire[0], 512)
		local elen: usize = _from_hex("400a637573746f6d2d6b65790d637573746f6d2d686561646572", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 101
		end
		local dc, _su = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		if dc ~= 1 or hdrs[0].name_len ~= 10 or hdrs[0].val_len ~= 13 then
			return 102
		end
		if not _eq(hdrs[0].name, "custom-key", 10) or not _eq(hdrs[0].val, "custom-header", 13) then
			return 103
		end
		if hpack.table_size(&tbl_dec) ~= 55 or hpack.table_len(&tbl_dec) ~= 1 then
			return 104
		end

		// ---- C.2.2: Literal Header Field without Indexing ----
		hpack.table_init(&tbl_enc, 4096)
		hpack.table_init(&tbl_dec, 4096)
		n = hpack.encode_header(&tbl_enc, ":path", 5, "/sample/path", 12, hpack.INDEX_NONE, false, &wire[0], 512)
		elen = _from_hex("040c2f73616d706c652f70617468", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 105
		end
		local _t1_1, _t2_1 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_1
		if dc ~= 1 or not _eq(hdrs[0].name, ":path", 5) or not _eq(hdrs[0].val, "/sample/path", 12) or hpack.table_len(&tbl_dec) ~= 0 then
			return 106
		end

		// ---- C.2.3: Literal Header Field Never Indexed ----
		n = hpack.encode_header(&tbl_enc, "password", 8, "secret", 6, hpack.INDEX_NEVER, false, &wire[0], 512)
		elen = _from_hex("100870617373776f726406736563726574", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 107
		end
		local _t1_2, _t2_2 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_2
		if dc ~= 1 or (hdrs[0].flags & hpack.FLAG_NEVER_INDEXED) == 0 or not _eq(hdrs[0].val, "secret", 6) then
			return 108
		end

		// ---- C.2.4: Indexed Header Field ----
		n = hpack.encode_header(&tbl_enc, ":method", 7, "GET", 3, hpack.INDEX_INCREMENTAL, false, &wire[0], 512)
		if n ~= 1 or wire[0] ~= 0x82 then
			return 109
		end
		local _t1_3, _t2_3 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, 1, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_3
		if dc ~= 1 or not _eq(hdrs[0].name, ":method", 7) or not _eq(hdrs[0].val, "GET", 3) then
			return 110
		end

		// ---- C.3.1, C.3.2, C.3.3: Dynamic Table Persistence (No Huffman) ----
		hpack.table_init(&tbl_enc, 4096)
		hpack.table_init(&tbl_dec, 4096)
		local in_hdrs: [5]hpack.HpackHeader
		// C.3.1
		in_hdrs[0].name = ":method";    in_hdrs[0].name_len = 7;  in_hdrs[0].val = "GET";             in_hdrs[0].val_len = 3;  in_hdrs[0].flags = 0
		in_hdrs[1].name = ":scheme";    in_hdrs[1].name_len = 7;  in_hdrs[1].val = "http";            in_hdrs[1].val_len = 4;  in_hdrs[1].flags = 0
		in_hdrs[2].name = ":path";      in_hdrs[2].name_len = 5;  in_hdrs[2].val = "/";               in_hdrs[2].val_len = 1;  in_hdrs[2].flags = 0
		in_hdrs[3].name = ":authority"; in_hdrs[3].name_len = 10; in_hdrs[3].val = "www.example.com"; in_hdrs[3].val_len = 15; in_hdrs[3].flags = 0
		n = hpack.encode_block(&tbl_enc, &in_hdrs[0] as *const hpack.HpackHeader, 4, false, &wire[0], 512)
		elen = _from_hex("828684410f7777772e6578616d706c652e636f6d", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 111
		end
		local _t1_4, _t2_4 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_4
		if dc ~= 4 or hpack.table_size(&tbl_dec) ~= 57 then
			return 112
		end
		// C.3.2
		in_hdrs[4].name = "cache-control"; in_hdrs[4].name_len = 13; in_hdrs[4].val = "no-cache"; in_hdrs[4].val_len = 8; in_hdrs[4].flags = 0
		n = hpack.encode_block(&tbl_enc, &in_hdrs[0] as *const hpack.HpackHeader, 5, false, &wire[0], 512)
		elen = _from_hex("828684be58086e6f2d6361636865", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 113
		end
		local _t1_5, _t2_5 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_5
		if dc ~= 5 or hpack.table_size(&tbl_dec) ~= 110 then
			return 114
		end
		// C.3.3
		in_hdrs[1].val = "https"; in_hdrs[1].val_len = 5
		in_hdrs[2].val = "/index.html"; in_hdrs[2].val_len = 11
		in_hdrs[4].name = "custom-key"; in_hdrs[4].name_len = 10; in_hdrs[4].val = "custom-value"; in_hdrs[4].val_len = 12
		n = hpack.encode_block(&tbl_enc, &in_hdrs[0] as *const hpack.HpackHeader, 5, false, &wire[0], 512)
		elen = _from_hex("828785bf400a637573746f6d2d6b65790c637573746f6d2d76616c7565", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 115
		end
		local _t1_6, _t2_6 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_6
		if dc ~= 5 or hpack.table_size(&tbl_dec) ~= 164 or not _eq(hdrs[4].val, "custom-value", 12) then
			return 116
		end

		// ---- C.4.1, C.4.2, C.4.3: Dynamic Table Persistence (WITH Huffman) ----
		hpack.table_init(&tbl_enc, 4096)
		hpack.table_init(&tbl_dec, 4096)
		in_hdrs[1].val = "http"; in_hdrs[1].val_len = 4
		in_hdrs[2].val = "/"; in_hdrs[2].val_len = 1
		// C.4.1
		n = hpack.encode_block(&tbl_enc, &in_hdrs[0] as *const hpack.HpackHeader, 4, true, &wire[0], 512)
		elen = _from_hex("828684418cf1e3c2e5f23a6ba0ab90f4ff", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 117
		end
		local _t1_7, _t2_7 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_7
		if dc ~= 4 or not _eq(hdrs[3].val, "www.example.com", 15) then
			return 118
		end
		// C.4.2
		in_hdrs[4].name = "cache-control"; in_hdrs[4].name_len = 13; in_hdrs[4].val = "no-cache"; in_hdrs[4].val_len = 8
		n = hpack.encode_block(&tbl_enc, &in_hdrs[0] as *const hpack.HpackHeader, 5, true, &wire[0], 512)
		elen = _from_hex("828684be5886a8eb10649cbf", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 119
		end
		local _t1_8, _t2_8 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_8
		if dc ~= 5 or not _eq(hdrs[4].val, "no-cache", 8) then
			return 120
		end
		// C.4.3
		in_hdrs[1].val = "https"; in_hdrs[1].val_len = 5
		in_hdrs[2].val = "/index.html"; in_hdrs[2].val_len = 11
		in_hdrs[4].name = "custom-key"; in_hdrs[4].name_len = 10; in_hdrs[4].val = "custom-value"; in_hdrs[4].val_len = 12
		n = hpack.encode_block(&tbl_enc, &in_hdrs[0] as *const hpack.HpackHeader, 5, true, &wire[0], 512)
		elen = _from_hex("828785bf408825a849e95ba97d7f8925a849e95bb8e8b4bf", &expect[0])
		if n ~= (elen as isize) or not _eq(&wire[0] as *const u8, &expect[0] as *const u8, elen) then
			return 121
		end
		local _t1_9, _t2_9 = hpack.decode_block(&tbl_dec, &wire[0] as *const u8, elen, &hdrs[0], 16, &sbuf[0], 1024)
		dc = _t1_9
		if dc ~= 5 or not _eq(hdrs[4].name, "custom-key", 10) or not _eq(hdrs[4].val, "custom-value", 12) then
			return 122
		end

		// ---- Huffman round-trip of all 256 byte values ----
		local all256: [256]u8
		local dec256: [256]u8
		local enc1024: [1024]u8
		local k: usize = 0
		while k < 256 do
			all256[k] = k as u8
			k += 1
		end
		local hen: isize = hpack.huffman_encode(&all256[0] as *const u8, 256, &enc1024[0], 1024)
		if hen <= 0 then
			return 123
		end
		local hdn: isize = hpack.huffman_decode(&enc1024[0] as *const u8, hen as usize, &dec256[0], 256)
		if hdn ~= 256 or not _eq(&all256[0] as *const u8, &dec256[0] as *const u8, 256) then
			return 124
		end

		// ---- Negative HPACK tests ----
		// 1) Non-1 padding bits ('0' = 00000 + 000 pad -> 0x00)
		local bad_pad: [1]u8
		bad_pad[0] = 0x00
		if hpack.huffman_decode(&bad_pad[0] as *const u8, 1, &dec256[0], 256) ~= hpack.ERR_HUFFMAN then
			return 125
		end
		// 2) >7 padding bits (0xFF = 8 ones)
		bad_pad[0] = 0xFF
		if hpack.huffman_decode(&bad_pad[0] as *const u8, 1, &dec256[0], 256) ~= hpack.ERR_HUFFMAN then
			return 126
		end
		// 3) Explicit EOS symbol (30+ ones)
		local bad_eos: [4]u8
		bad_eos[0] = 0xFF; bad_eos[1] = 0xFF; bad_eos[2] = 0xFF; bad_eos[3] = 0xFF
		if hpack.huffman_decode(&bad_eos[0] as *const u8, 4, &dec256[0], 256) ~= hpack.ERR_HUFFMAN then
			return 127
		end
		// 4) 64-bit integer overflow
		local ovf: [12]u8
		ovf[0] = 0x1F
		local m: usize = 1
		while m < 11 do
			ovf[m] = 0xFF
			m += 1
		end
		ovf[11] = 0x01
		local di_rc, _di_val = hpack.decode_int(&ovf[0] as *const u8, 12, 5)
		if di_rc ~= hpack.ERR_OVERFLOW then
			return 128
		end
		// 5) Dynamic table size update AFTER header field
		local bad_su: [2]u8
		bad_su[0] = 0x82 // :method GET
		bad_su[1] = 0x20 // size update 0 (forbidden after header!)
		local bdc, _bsu = hpack.decode_block(&tbl_dec, &bad_su[0] as *const u8, 2, &hdrs[0], 16, &sbuf[0], 1024)
		if bdc ~= hpack.ERR_SIZE_UPDATE_ORDER then
			return 129
		end
		// 6) Dynamic table size update > protocol_max_size
		hpack.table_init(&tbl_dec, 64)
		local big_su: [3]u8
		big_su[0] = 0x3F; big_su[1] = 0xE1; big_su[2] = 0x01 // > 64
		local _t1_10, _t2_10 = hpack.decode_block(&tbl_dec, &big_su[0] as *const u8, 3, &hdrs[0], 16, &sbuf[0], 1024)
		bdc = _t1_10
		if bdc ~= hpack.ERR_TABLE_SIZE then
			return 130
		end
		return 0
	end

	function _test_http2_loopback(scratch: *u8): u64
		// Carve H2Conn structs and large I/O buffers from caller scratch (256 KB)
		local cli: *http2.H2Conn = scratch as *http2.H2Conn
		local srv: *http2.H2Conn = (&scratch[65536]) as *http2.H2Conn
		local c2s: *u8 = &scratch[131072]   // 32 KB
		local s2c: *u8 = &scratch[163840]   // 32 KB
		local body: *u8 = &scratch[196608]  // 24 KB
		local rcv_body: *u8 = &scratch[221184] // 24 KB

		http2.client_init(cli)
		http2.server_init(srv)

		local ev: http2.H2Event

		// 1) Client preface + SETTINGS -> Server
		local c_len: isize = http2.start(cli, c2s, 32768)
		if c_len ~= (24 + 27) then
			return 201
		end
		local pos: usize = 0
		local s2c_len: usize = 0
		local got_srv_settings: bool = false
		while pos < (c_len as usize) do
			local cons, txw = http2.feed(srv, &c2s[pos] as *const u8, (c_len as usize) - pos, &s2c[s2c_len], 32768 - s2c_len, &ev)
			if cons <= 0 then
				return 202
			end
			pos += cons as usize
			s2c_len += txw as usize
			if ev.kind == http2.EV_SETTINGS and ev.flags == 0 then
				got_srv_settings = true
			end
		end
		if not got_srv_settings or srv.preface_done ~= 1 or s2c_len ~= 9 then
			return 203
		end

		// Server sends its initial SETTINGS (append to s2c)
		local sn: isize = http2.start(srv, &s2c[s2c_len], 32768 - s2c_len)
		if sn ~= 27 then
			return 204
		end
		s2c_len += sn as usize

		// Client processes Server's SETTINGS ACK + SETTINGS -> emits SETTINGS ACK
		pos = 0
		local c_ack_len: usize = 0
		local got_cli_ack: bool = false
		local got_cli_settings: bool = false
		while pos < s2c_len do
			local cons, txw = http2.feed(cli, &s2c[pos] as *const u8, s2c_len - pos, &c2s[c_ack_len], 32768 - c_ack_len, &ev)
			if cons <= 0 then
				return 205
			end
			pos += cons as usize
			c_ack_len += txw as usize
			if ev.kind == http2.EV_SETTINGS and ev.flags == (http2.FLAG_ACK as u32) then
				got_cli_ack = true
			elseif ev.kind == http2.EV_SETTINGS and ev.flags == 0 then
				got_cli_settings = true
			end
		end
		if not got_cli_ack or not got_cli_settings or c_ack_len ~= 9 then
			return 206
		end
		// Server receives Client's SETTINGS ACK
		local cons0, _tx0 = http2.feed(srv, c2s as *const u8, c_ack_len, s2c, 32768, &ev)
		if cons0 ~= 9 or ev.kind ~= http2.EV_SETTINGS or ev.flags ~= (http2.FLAG_ACK as u32) then
			return 207
		end

		// 2) PING / PING ACK
		local ping_data: [8]u8
		ping_data[0] = 0x11; ping_data[1] = 0x22; ping_data[2] = 0x33; ping_data[3] = 0x44
		ping_data[4] = 0x55; ping_data[5] = 0x66; ping_data[6] = 0x77; ping_data[7] = 0x88
		local pn: isize = http2.send_ping(cli, &ping_data[0] as *const u8, c2s, 32768)
		if pn ~= 17 then
			return 208
		end
		local p_cons, p_txw = http2.feed(srv, c2s as *const u8, 17, s2c, 32768, &ev)
		if p_cons ~= 17 or p_txw ~= 17 or ev.kind ~= http2.EV_PING then
			return 209
		end
		local pa_cons, pa_txw = http2.feed(cli, s2c as *const u8, 17, c2s, 32768, &ev)
		if pa_cons ~= 17 or pa_txw ~= 0 or ev.kind ~= http2.EV_PING_ACK then
			return 210
		end
		if not _eq(&ev.opaque[0] as *const u8, &ping_data[0] as *const u8, 8) then
			return 211
		end

		// 3) 3 Concurrent Multiplexed Streams:
		//    Stream 1: GET /alpha
		//    Stream 3: POST /upload with 20,000-byte body (> 16384 max_frame_size -> multi-frame DATA + auto WINDOW_UPDATE)
		//    Stream 5: GET /beta with extra header x-req: third
		local bi: usize = 0
		while bi < 20000 do
			body[bi] = ((bi * 37 + 13) & 0xFF) as u8
			bi += 1
		end

		local c2s_total: usize = 0
		local sid1, n1 = http2.send_request(cli, "GET", 3, "https", 5, "example.test", 12, "/alpha", 6, 0 as *const http2.H2Header, 0, 0 as *const u8, 0, &c2s[c2s_total], 32768 - c2s_total)
		if sid1 ~= 1 or n1 <= 0 then
			return 212
		end
		c2s_total += n1 as usize

		local sid3, n3 = http2.send_request(cli, "POST", 4, "https", 5, "example.test", 12, "/upload", 7, 0 as *const http2.H2Header, 0, body as *const u8, 20000, &c2s[c2s_total], 32768 - c2s_total)
		if sid3 ~= 3 or n3 <= 20000 then
			return 213
		end
		c2s_total += n3 as usize

		local xhdr: http2.H2Header
		xhdr.name = "x-req"; xhdr.name_len = 5; xhdr.val = "third"; xhdr.val_len = 5
		local sid5, n5 = http2.send_request(cli, "GET", 3, "https", 5, "example.test", 12, "/beta", 5, &xhdr as *const http2.H2Header, 1, 0 as *const u8, 0, &c2s[c2s_total], 32768 - c2s_total)
		if sid5 ~= 5 or n5 <= 0 then
			return 214
		end
		c2s_total += n5 as usize

		// Server consumes all 3 multiplexed streams, collecting 20,000-byte body & auto WINDOW_UPDATEs
		pos = 0
		s2c_len = 0
		local got_s1: bool = false
		local got_s3_hdr: bool = false
		local got_s5: bool = false
		local s3_data_frames: u32 = 0
		local s3_bytes: usize = 0
		while pos < c2s_total do
			local cons, txw = http2.feed(srv, &c2s[pos] as *const u8, c2s_total - pos, &s2c[s2c_len], 32768 - s2c_len, &ev)
			if cons <= 0 then
				return 215
			end
			pos += cons as usize
			s2c_len += txw as usize
			if ev.kind == http2.EV_HEADERS then
				if ev.stream_id == 1 then
					got_s1 = true
				elseif ev.stream_id == 3 then
					got_s3_hdr = true
				elseif ev.stream_id == 5 then
					got_s5 = true
				end
			elseif ev.kind == http2.EV_DATA and ev.stream_id == 3 then
				s3_data_frames += 1
				local j: usize = 0
				while j < ev.data_len do
					rcv_body[s3_bytes + j] = ev.data[j]
					j += 1
				end
				s3_bytes += ev.data_len
			end
		end
		if not got_s1 or not got_s3_hdr or not got_s5 or s3_data_frames < 2 or s3_bytes ~= 20000 then
			return 216
		end
		if not _eq(body as *const u8, rcv_body as *const u8, 20000) then
			return 217
		end
		// Server MUST have emitted at least 1 WINDOW_UPDATE (>= 13 bytes)
		if s2c_len < 13 then
			return 218
		end

		// 4) Out-of-order Server Responses: Stream 5 -> Stream 1 -> Stream 3
		local r5: isize = http2.send_response(srv, 5, 200, 0 as *const http2.H2Header, 0, "beta-ok", 7, &s2c[s2c_len], 32768 - s2c_len)
		if r5 <= 0 then
			return 219
		end
		s2c_len += r5 as usize
		local r1: isize = http2.send_response(srv, 1, 200, 0 as *const http2.H2Header, 0, "alpha-ok", 8, &s2c[s2c_len], 32768 - s2c_len)
		if r1 <= 0 then
			return 220
		end
		s2c_len += r1 as usize
		local r3: isize = http2.send_response(srv, 3, 201, 0 as *const http2.H2Header, 0, "uploaded-20000", 14, &s2c[s2c_len], 32768 - s2c_len)
		if r3 <= 0 then
			return 221
		end
		s2c_len += r3 as usize

		// Client processes WINDOW_UPDATEs + all 3 out-of-order responses
		pos = 0
		local wu_cnt: u32 = 0
		local resp_order: u32 = 0
		local ok_r1: bool = false
		local ok_r3: bool = false
		local ok_r5: bool = false
		while pos < s2c_len do
			local cons, _txw = http2.feed(cli, &s2c[pos] as *const u8, s2c_len - pos, c2s, 32768, &ev)
			if cons <= 0 then
				return 222
			end
			pos += cons as usize
			if ev.kind == http2.EV_WINDOW_UPDATE then
				wu_cnt += 1
			elseif ev.kind == http2.EV_HEADERS then
				resp_order = resp_order * 10 + ev.stream_id
			elseif ev.kind == http2.EV_DATA then
				if ev.stream_id == 5 and ev.data_len == 7 and _eq(ev.data, "beta-ok", 7) then
					ok_r5 = true
				elseif ev.stream_id == 1 and ev.data_len == 8 and _eq(ev.data, "alpha-ok", 8) then
					ok_r1 = true
				elseif ev.stream_id == 3 and ev.data_len == 14 and _eq(ev.data, "uploaded-20000", 14) then
					ok_r3 = true
				end
			end
		end
		if wu_cnt == 0 or resp_order ~= 513 or not ok_r1 or not ok_r3 or not ok_r5 then
			return 223
		end

		// 5) CONTINUATION frame reassembly on Stream 7
		local cblk: [128]u8
		local cpos: usize = 0
		local hn1: isize = hpack.encode_header(&cli.enc_table, ":method", 7, "GET", 3, hpack.INDEX_NONE, false, &cblk[cpos], 128 - cpos)
		cpos += hn1 as usize
		local hn2: isize = hpack.encode_header(&cli.enc_table, ":scheme", 7, "https", 5, hpack.INDEX_NONE, false, &cblk[cpos], 128 - cpos)
		cpos += hn2 as usize
		local hn3: isize = hpack.encode_header(&cli.enc_table, ":path", 5, "/cont", 5, hpack.INDEX_NONE, false, &cblk[cpos], 128 - cpos)
		cpos += hn3 as usize
		local split: usize = cpos / 2
		// Frame 1: HEADERS without END_HEADERS, with END_STREAM
		local _fh1 = http2.write_frame_header(c2s, 32768, split as u32, http2.FRAME_HEADERS, http2.FLAG_END_STREAM, 7)
		local ci: usize = 0
		while ci < split do
			c2s[9 + ci] = cblk[ci]
			ci += 1
		end
		local rem: usize = cpos - split
		local f2_off: usize = 9 + split
		// Frame 2: CONTINUATION with END_HEADERS
		local _fh2 = http2.write_frame_header(&c2s[f2_off], 32768 - f2_off, rem as u32, http2.FRAME_CONTINUATION, http2.FLAG_END_HEADERS, 7)
		ci = 0
		while ci < rem do
			c2s[f2_off + 9 + ci] = cblk[split + ci]
			ci += 1
		end
		local c1, _t1 = http2.feed(srv, c2s as *const u8, f2_off, s2c, 32768, &ev)
		if c1 ~= (f2_off as isize) or ev.kind ~= http2.EV_NONE or srv.expect_cont_sid ~= 7 then
			return 224
		end
		local c2, _t2 = http2.feed(srv, &c2s[f2_off] as *const u8, 9 + rem, s2c, 32768, &ev)
		if c2 ~= ((9 + rem) as isize) or ev.kind ~= http2.EV_HEADERS or ev.stream_id ~= 7 or ev.header_count ~= 3 then
			return 225
		end

		// 6) GOAWAY
		local gn: isize = http2.send_goaway(srv, 7, http2.ERR_NO_ERROR, s2c, 32768)
		if gn ~= 17 then
			return 226
		end
		local gcons, _gtx = http2.feed(cli, s2c as *const u8, 17, c2s, 32768, &ev)
		if gcons ~= 17 or ev.kind ~= http2.EV_GOAWAY or ev.last_stream_id ~= 7 or ev.error_code ~= 0 or cli.goaway_rcvd ~= 1 then
			return 227
		end

		return 0
	end

	function _setup_ready_server(srv: *http2.H2Conn, buf: *u8)
		http2.server_init(srv)
		local pref: *const u8 = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
		local ev: http2.H2Event
		local _c, _t = http2.feed(srv, pref, 24, buf, 1024, &ev)
	end

	function _test_http2_negative(scratch: *u8): u64
		local srv: *http2.H2Conn = scratch as *http2.H2Conn
		local rx: *u8 = &scratch[65536]
		local tx: *u8 = &scratch[98304]
		local ev: http2.H2Event
		local enc: hpack.HpackTable

		// 1) Invalid client preface -> ERR_PROTOCOL_ERROR
		http2.server_init(srv)
		local bad_pref: *const u8 = "GET / HTTP/1.1\r\n\r\n123456"
		local rc, _txw = http2.feed(srv, bad_pref, 24, tx, 1024, &ev)
		if rc >= 0 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_PROTOCOL_ERROR then
			return 301
		end

		// 2) Uppercase header name -> ERR_PROTOCOL_ERROR
		_setup_ready_server(srv, tx)
		hpack.table_init(&enc, 4096)
		local hbuf: [256]u8
		local hp: usize = 0
		hp += hpack.encode_header(&enc, ":method", 7, "GET", 3, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, ":scheme", 7, "https", 5, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, ":path", 5, "/", 1, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, "X-Upper", 7, "bad", 3, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		local _fh = http2.write_frame_header(rx, 1024, hp as u32, http2.FRAME_HEADERS, http2.FLAG_END_HEADERS | http2.FLAG_END_STREAM, 1)
		local i: usize = 0
		while i < hp do
			rx[9 + i] = hbuf[i]
			i += 1
		end
		local _t1_11, _t2_11 = http2.feed(srv, rx as *const u8, 9 + hp, tx, 1024, &ev)
		rc = _t1_11
		if rc >= 0 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_PROTOCOL_ERROR then
			return 302
		end

		// 3) Forbidden transfer-encoding header -> ERR_PROTOCOL_ERROR
		_setup_ready_server(srv, tx)
		hp = 0
		hp += hpack.encode_header(&enc, ":method", 7, "GET", 3, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, ":scheme", 7, "https", 5, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, ":path", 5, "/", 1, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, "transfer-encoding", 17, "chunked", 7, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		_fh = http2.write_frame_header(rx, 1024, hp as u32, http2.FRAME_HEADERS, http2.FLAG_END_HEADERS | http2.FLAG_END_STREAM, 1)
		i = 0
		while i < hp do
			rx[9 + i] = hbuf[i]
			i += 1
		end
		local _t1_12, _t2_12 = http2.feed(srv, rx as *const u8, 9 + hp, tx, 1024, &ev)
		rc = _t1_12
		if rc >= 0 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_PROTOCOL_ERROR then
			return 303
		end

		// 4) Forbidden connection header -> ERR_PROTOCOL_ERROR
		_setup_ready_server(srv, tx)
		hp = 0
		hp += hpack.encode_header(&enc, ":method", 7, "GET", 3, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, ":scheme", 7, "https", 5, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, ":path", 5, "/", 1, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, "connection", 10, "keep-alive", 10, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		_fh = http2.write_frame_header(rx, 1024, hp as u32, http2.FRAME_HEADERS, http2.FLAG_END_HEADERS | http2.FLAG_END_STREAM, 1)
		i = 0
		while i < hp do
			rx[9 + i] = hbuf[i]
			i += 1
		end
		local _t1_13, _t2_13 = http2.feed(srv, rx as *const u8, 9 + hp, tx, 1024, &ev)
		rc = _t1_13
		if rc >= 0 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_PROTOCOL_ERROR then
			return 304
		end

		// 5) Interleaved PING frame while expecting CONTINUATION -> ERR_PROTOCOL_ERROR
		_setup_ready_server(srv, tx)
		_fh = http2.write_frame_header(rx, 1024, 1, http2.FRAME_HEADERS, 0, 1) // no END_HEADERS
		rx[9] = 0x82
		local _t1_14, _t2_14 = http2.feed(srv, rx as *const u8, 10, tx, 1024, &ev)
		rc = _t1_14
		if rc ~= 10 or srv.expect_cont_sid ~= 1 then
			return 305
		end
		_fh = http2.write_frame_header(rx, 1024, 8, http2.FRAME_PING, 0, 0)
		local _t1_15, _t2_15 = http2.feed(srv, rx as *const u8, 17, tx, 1024, &ev)
		rc = _t1_15
		if rc >= 0 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_PROTOCOL_ERROR then
			return 306
		end

		// 6) WINDOW_UPDATE(0) -> ERR_PROTOCOL_ERROR
		_setup_ready_server(srv, tx)
		_fh = http2.write_frame_header(rx, 1024, 4, http2.FRAME_WINDOW_UPDATE, 0, 0)
		rx[9] = 0; rx[10] = 0; rx[11] = 0; rx[12] = 0
		local _t1_16, _t2_16 = http2.feed(srv, rx as *const u8, 13, tx, 1024, &ev)
		rc = _t1_16
		if rc >= 0 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_PROTOCOL_ERROR then
			return 307
		end

		// 7) WINDOW_UPDATE overflow > 2^31-1 -> ERR_FLOW_CONTROL_ERROR
		_setup_ready_server(srv, tx)
		_fh = http2.write_frame_header(rx, 1024, 4, http2.FRAME_WINDOW_UPDATE, 0, 0)
		rx[9] = 0x7F; rx[10] = 0xFF; rx[11] = 0xFF; rx[12] = 0xFF
		local _t1_17, _t2_17 = http2.feed(srv, rx as *const u8, 13, tx, 1024, &ev)
		rc = _t1_17
		if rc >= 0 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_FLOW_CONTROL_ERROR then
			return 308
		end

		// 8) Frame size > local_max_frame_size -> ERR_FRAME_SIZE_ERROR
		_setup_ready_server(srv, tx)
		_fh = http2.write_frame_header(rx, 1024, 16385, http2.FRAME_DATA, 0, 1)
		local _t1_18, _t2_18 = http2.feed(srv, rx as *const u8, 9, tx, 1024, &ev)
		rc = _t1_18
		if rc >= 0 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_FRAME_SIZE_ERROR then
			return 309
		end

		// 9) CVE-2023-44487 (Rapid Reset): incoming RST_STREAM flood -> ERR_ENHANCE_YOUR_CALM (-11) + GOAWAY(0x0b)
		_setup_ready_server(srv, tx)
		http2.set_dos_limits(srv, 4, 3, 3)
		local ri: u32 = 0
		while ri < 4 do
			_fh = http2.write_frame_header(rx, 1024, 4, http2.FRAME_RST_STREAM, 0, 1 + ri * 2)
			rx[9] = 0; rx[10] = 0; rx[11] = 0; rx[12] = 8 // CANCEL
			local r_c, _r_t = http2.feed(srv, rx as *const u8, 13, tx, 1024, &ev)
			if r_c ~= 13 or ev.kind ~= http2.EV_RST_STREAM then
				return 310
			end
			ri += 1
		end
		_fh = http2.write_frame_header(rx, 1024, 4, http2.FRAME_RST_STREAM, 0, 9)
		rx[9] = 0; rx[10] = 0; rx[11] = 0; rx[12] = 8
		local rr_c, rr_t = http2.feed(srv, rx as *const u8, 13, tx, 1024, &ev)
		if rr_c ~= -11 or rr_t ~= 17 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_ENHANCE_YOUR_CALM or srv.goaway_sent ~= 1 then
			return 311
		end

		// 10) CVE-2025-8671 (MadeYouReset): server send_rst_stream flood -> ERR_ENHANCE_YOUR_CALM (-11) + GOAWAY(0x0b)
		_setup_ready_server(srv, tx)
		http2.set_dos_limits(srv, 3, 3, 3)
		ri = 0
		while ri < 3 do
			local sn: isize = http2.send_rst_stream(srv, 1 + ri * 2, http2.ERR_PROTOCOL_ERROR, tx, 1024)
			if sn ~= 13 then
				return 312
			end
			ri += 1
		end
		local myr_rc: isize = http2.send_rst_stream(srv, 7, http2.ERR_PROTOCOL_ERROR, tx, 1024)
		if myr_rc ~= -11 or srv.goaway_sent ~= 1 then
			return 313
		end

		// 11) CVE-2024-27316 (CONTINUATION Flood): excessive empty CONTINUATION frames -> ERR_ENHANCE_YOUR_CALM (-11)
		_setup_ready_server(srv, tx)
		http2.set_dos_limits(srv, 4, 3, 3)
		_fh = http2.write_frame_header(rx, 1024, 1, http2.FRAME_HEADERS, 0, 1) // no END_HEADERS
		rx[9] = 0x82
		local cf_c, _cf_t = http2.feed(srv, rx as *const u8, 10, tx, 1024, &ev)
		if cf_c ~= 10 or srv.cont_frames ~= 0 then
			return 314
		end
		ri = 0
		while ri < 3 do
			_fh = http2.write_frame_header(rx, 1024, 0, http2.FRAME_CONTINUATION, 0, 1)
			local cc_c, _cc_t = http2.feed(srv, rx as *const u8, 9, tx, 1024, &ev)
			if cc_c ~= 9 or ev.kind ~= http2.EV_NONE then
				return 315
			end
			ri += 1
		end
		_fh = http2.write_frame_header(rx, 1024, 0, http2.FRAME_CONTINUATION, 0, 1)
		local cf_err, cf_txw = http2.feed(srv, rx as *const u8, 9, tx, 1024, &ev)
		if cf_err ~= -11 or cf_txw ~= 17 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_ENHANCE_YOUR_CALM then
			return 316
		end

		// 12) Empty/control frame flood (empty SETTINGS + PING + 0-byte DATA without END_STREAM) -> ERR_ENHANCE_YOUR_CALM (-11)
		_setup_ready_server(srv, tx)
		http2.set_dos_limits(srv, 4, 3, 3)
		// Open stream 1 with valid request headers (without END_STREAM)
		hp = 0
		hp += hpack.encode_header(&enc, ":method", 7, "POST", 4, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, ":scheme", 7, "https", 5, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		hp += hpack.encode_header(&enc, ":path", 5, "/", 1, hpack.INDEX_NONE, false, &hbuf[hp], 256 - hp) as usize
		_fh = http2.write_frame_header(rx, 1024, hp as u32, http2.FRAME_HEADERS, http2.FLAG_END_HEADERS, 1)
		i = 0
		while i < hp do
			rx[9 + i] = hbuf[i]
			i += 1
		end
		local op_c, _op_t = http2.feed(srv, rx as *const u8, 9 + hp, tx, 1024, &ev)
		if op_c <= 0 or ev.kind ~= http2.EV_HEADERS then
			return 317
		end
		// 1) Empty SETTINGS (non-ACK)
		_fh = http2.write_frame_header(rx, 1024, 0, http2.FRAME_SETTINGS, 0, 0)
		local ec1, _et1 = http2.feed(srv, rx as *const u8, 9, tx, 1024, &ev)
		if ec1 ~= 9 then return 318 end
		// 2) PING (non-ACK)
		_fh = http2.write_frame_header(rx, 1024, 8, http2.FRAME_PING, 0, 0)
		local ec2, _et2 = http2.feed(srv, rx as *const u8, 17, tx, 1024, &ev)
		if ec2 ~= 17 then return 319 end
		// 3) 0-byte DATA without END_STREAM
		_fh = http2.write_frame_header(rx, 1024, 0, http2.FRAME_DATA, 0, 1)
		local ec3, _et3 = http2.feed(srv, rx as *const u8, 9, tx, 1024, &ev)
		if ec3 ~= 9 then return 320 end
		// 4) 4th empty control frame (0-byte DATA without END_STREAM) -> ERR_ENHANCE_YOUR_CALM (-11)
		_fh = http2.write_frame_header(rx, 1024, 0, http2.FRAME_DATA, 0, 1)
		local ec4, et4 = http2.feed(srv, rx as *const u8, 9, tx, 1024, &ev)
		if ec4 ~= -11 or et4 ~= 17 or ev.kind ~= http2.EV_ERROR or ev.error_code ~= http2.ERR_ENHANCE_YOUR_CALM then
			return 321
		end

		return 0
	end

	export function run_tests(scratch: *u8): u64
		local r1: u64 = _test_hpack_rfc7541()
		if r1 ~= 0 then
			return r1
		end
		local r2: u64 = _test_http2_loopback(scratch)
		if r2 ~= 0 then
			return r2
		end
		local r3: u64 = _test_http2_negative(scratch)
		if r3 ~= 0 then
			return r3
		end
		return 0
	end
end
EOF

"$HYDRO" compile --reproducible "$TMP/test_logic.hydro" -o "$TMP/test_logic.asm"
cat > "$TMP/test_exe.asm" <<EOF
import "std/host_exe.asm" as host
import "std/net/hpack.hydro" as hpack
import "std/net/http2.hydro" as http2
import "$TMP/test_logic.asm" as logic

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0
		addr.near @a0, scratch_buf
		tail_invoke logic.run_tests
	end

emit hpack.rodata
emit hpack.text
emit http2.rodata
emit http2.text
emit logic.rodata
emit logic.text

align host.PAGE_SIZE
text_end:
emit host.footer
region bss, nobits, align=16
scratch_buf: reserve u8[262144]
end
emit bss
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_exe.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_exe.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$TMP/test_a64"
fi

echo "PASS: std/net/hpack & std/net/http2 dual-arch test suite"
