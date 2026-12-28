#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_http3.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Dual-arch contract/lint/fmt/pin-safe & 0-byte import check (std/net/qpack & std/net/http3) ==="
for m in std/net/qpack.hydro std/net/http3.hydro; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$m" >/dev/null
done

cat > "$TMP/zero.asm" <<'EOF'
import "std/net/qpack.hydro" as qpack
import "std/net/http3.hydro" as http3
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero.asm" -o "$TMP/zero_$tgt.bin"
	sz="$(wc -c < "$TMP/zero_$tgt.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: non-zero import size ($sz bytes) on $tgt"
		exit 1
	fi
done

echo "=== 2. Dual-arch runtime test: RFC 9204 QPACK + RFC 9114 HTTP/3 ==="
cat > "$TMP/test_logic.hydro" <<'EOF'
module_version 1, 0, 0

import "std/net/qpack.hydro" as qpack
import "std/net/http3.hydro" as http3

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

	function _pad(dst: *u8, a: u8, b: u8, c: u8, d: u8)
		dst[0] = a
		dst[1] = b
		dst[2] = c
		dst[3] = d
	end

	function _test_qpack_static(): u64
		local f: qpack.QpackHeader
		if not qpack.static_get(0, &f) then
			return 101
		end
		if f.name_len ~= 10 or f.val_len ~= 0 or not _eq(f.name, ":authority", 10) then
			return 102
		end
		if not qpack.static_get(17, &f) then
			return 103
		end
		if f.name_len ~= 7 or f.val_len ~= 3 or not _eq(f.name, ":method", 7) or not _eq(f.val, "GET", 3) then
			return 104
		end
		if not qpack.static_get(25, &f) then
			return 105
		end
		if f.name_len ~= 7 or f.val_len ~= 3 or not _eq(f.name, ":status", 7) or not _eq(f.val, "200", 3) then
			return 106
		end
		if not qpack.static_get(98, &f) then
			return 107
		end
		if f.name_len ~= 15 or f.val_len ~= 10 or not _eq(f.name, "x-frame-options", 15) or not _eq(f.val, "sameorigin", 10) then
			return 108
		end
		if qpack.static_get(99, &f) then
			return 109
		end
		local i: usize = 0
		local cnt: usize = 0
		while i < qpack.STATIC_TABLE_COUNT do
			if qpack.static_get(i, &f) then
				if f.name_len == 0 then
					return 110
				end
				cnt += 1
			end
			i += 1
		end
		if cnt ~= 99 then
			return 111
		end
		if qpack.STATIC_TABLE_COUNT ~= 99 then
			return 112
		end
		return 0
	end

	function _test_qpack_table_and_streams(): u64
		local et: qpack.QpackTable
		local dt: qpack.QpackTable
		local wire: [256]u8
		local sn: qpack.QpackSlice
		local sv: qpack.QpackSlice

		qpack.table_init(&et, 4096)
		qpack.table_init(&dt, 4096)
		if qpack.table_len(&et) ~= 0 or qpack.table_size(&et) ~= 0 or qpack.table_insert_count(&et) ~= 0 then
			return 121
		end
		if et.capacity ~= 0 or et.max_capacity ~= 4096 then
			return 122
		end

		// Set Dynamic Table Capacity = 220 -> 3f bd 01 (RFC 9204 B.2)
		local n: isize = qpack.enc_set_capacity(&et, 220, &wire[0], 256)
		if n ~= 3 or wire[0] ~= 0x3F or wire[1] ~= 0xBD or wire[2] ~= 0x01 then
			return 123
		end
		local fed: isize = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)
		if fed ~= n or dt.capacity ~= 220 then
			return 124
		end

		// Insert With Name Reference (static 0 :authority = www.example.com)
		n = qpack.enc_insert_name_ref(&et, true, 0, "www.example.com", 15, false, &wire[0], 256)
		if n ~= 17 or wire[0] ~= 0xC0 or wire[1] ~= 0x0F then
			return 125
		end
		fed = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)
		if fed ~= n or qpack.table_len(&dt) ~= 1 or qpack.table_size(&dt) ~= 57 or qpack.table_insert_count(&dt) ~= 1 then
			return 126
		end
		if not qpack.table_get_abs(&dt, 0, &sn, &sv) then
			return 127
		end
		if sn.len ~= 10 or sv.len ~= 15 or not _eq(sn.ptr, ":authority", 10) or not _eq(sv.ptr, "www.example.com", 15) then
			return 128
		end

		// Insert With Name Reference (static 1 :path = /sample/path)
		n = qpack.enc_insert_name_ref(&et, true, 1, "/sample/path", 12, false, &wire[0], 256)
		if n ~= 14 or wire[0] ~= 0xC1 or wire[1] ~= 0x0C then
			return 129
		end
		fed = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)
		if fed ~= n or qpack.table_len(&dt) ~= 2 or qpack.table_size(&dt) ~= 106 or qpack.table_insert_count(&dt) ~= 2 then
			return 130
		end

		// Insert With Literal Name (custom-key = custom-value, RFC 9204 B.3)
		n = qpack.enc_insert_literal(&et, "custom-key", 10, "custom-value", 12, false, &wire[0], 256)
		if n ~= 24 or wire[0] ~= 0x4A or wire[1] ~= 99 or wire[11] ~= 12 then
			return 131
		end
		fed = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)
		if fed ~= n or qpack.table_len(&dt) ~= 3 or qpack.table_size(&dt) ~= 160 or qpack.table_insert_count(&dt) ~= 3 then
			return 132
		end
		if not qpack.table_get_abs(&dt, 2, &sn, &sv) then
			return 133
		end
		if sn.len ~= 10 or sv.len ~= 12 or not _eq(sn.ptr, "custom-key", 10) or not _eq(sv.ptr, "custom-value", 12) then
			return 134
		end

		// Duplicate (relative index 2 -> abs 0 :authority www.example.com, RFC B.4)
		n = qpack.enc_duplicate(&et, 2, &wire[0], 256)
		if n ~= 1 or wire[0] ~= 0x02 then
			return 135
		end
		fed = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)
		if fed ~= n or qpack.table_len(&dt) ~= 4 or qpack.table_size(&dt) ~= 217 or qpack.table_insert_count(&dt) ~= 4 then
			return 136
		end
		if not qpack.table_get_abs(&dt, 3, &sn, &sv) then
			return 137
		end
		if sn.len ~= 10 or sv.len ~= 15 or not _eq(sn.ptr, ":authority", 10) or not _eq(sv.ptr, "www.example.com", 15) then
			return 138
		end

		// Eviction & absolute indexing on a small table
		local ev: qpack.QpackTable
		qpack.table_init(&ev, 64)
		if qpack.table_set_capacity(&ev, 64) ~= qpack.OK then
			return 139
		end
		if qpack.table_insert(&ev, "aaaa", 4, "bbbb", 4) ~= qpack.OK then
			return 140
		end
		if qpack.table_size(&ev) ~= 40 or qpack.table_len(&ev) ~= 1 or qpack.table_insert_count(&ev) ~= 1 then
			return 141
		end
		if qpack.table_insert(&ev, "cc", 2, "dd", 2) ~= qpack.OK then
			return 142
		end
		if qpack.table_size(&ev) ~= 36 or qpack.table_len(&ev) ~= 1 or qpack.table_insert_count(&ev) ~= 2 then
			return 143
		end
		if qpack.table_get_abs(&ev, 0, &sn, &sv) then
			return 144
		end
		if not qpack.table_get_abs(&ev, 1, &sn, &sv) then
			return 145
		end
		if sn.len ~= 2 or sv.len ~= 2 or not _eq(sn.ptr, "cc", 2) or not _eq(sv.ptr, "dd", 2) then
			return 146
		end
		if qpack.table_set_capacity(&ev, 65) ~= qpack.ERR_TABLE_SIZE then
			return 147
		end

		// Invalid encoder stream: capacity exceeds max_capacity (100 > 64)
		local badcap: [2]u8
		badcap[0] = 0x3F
		badcap[1] = 0x45
		local et2: qpack.QpackTable
		qpack.table_init(&et2, 64)
		if qpack.feed_encoder_stream(&et2, &badcap[0], 2) ~= qpack.ERR_ENCODER_STREAM then
			return 148
		end

		// Decoder stream instructions
		n = qpack.dec_section_ack(4, &wire[0], 256)
		if n ~= 1 or wire[0] ~= 0x84 then
			return 149
		end
		fed = qpack.feed_decoder_stream(&et, &wire[0], n as usize)
		if fed ~= n or et.ack_count ~= 1 then
			return 150
		end
		n = qpack.dec_stream_cancel(8, &wire[0], 256)
		if n ~= 1 or wire[0] ~= 0x48 then
			return 151
		end
		fed = qpack.feed_decoder_stream(&et, &wire[0], n as usize)
		if fed ~= n then
			return 152
		end
		n = qpack.dec_insert_count_inc(1, &wire[0], 256)
		if n ~= 1 or wire[0] ~= 0x01 then
			return 153
		end
		fed = qpack.feed_decoder_stream(&et, &wire[0], n as usize)
		if fed ~= n or et.known_received ~= 1 then
			return 154
		end
		if qpack.dec_insert_count_inc(0, &wire[0], 256) ~= qpack.ERR_INVALID then
			return 155
		end
		// Increment beyond inserts sent (5 > 4 - 1)
		n = qpack.dec_insert_count_inc(5, &wire[0], 256)
		if n <= 0 then
			return 156
		end
		if qpack.feed_decoder_stream(&et, &wire[0], n as usize) ~= qpack.ERR_DECODER_STREAM then
			return 157
		end

		return 0
	end

	function _test_qpack_blocks(): u64
		local et: qpack.QpackTable
		local dt: qpack.QpackTable
		local wire: [512]u8
		local pb: [64]u8
		local hdrs: [8]qpack.QpackHeader
		local out: [8]qpack.QpackHeader
		local sbuf: [1024]u8
		local sn: qpack.QpackSlice
		local sv: qpack.QpackSlice

		qpack.table_init(&et, 4096)
		qpack.table_init(&dt, 4096)

		// Indexed static field line: :method GET -> RIC=0, Base=0, static idx 17
		hdrs[0].name = ":method"; hdrs[0].name_len = 7; hdrs[0].val = "GET"; hdrs[0].val_len = 3; hdrs[0].flags = 0; hdrs[0]._pad = 0
		local n: isize = qpack.encode_block(&et, &hdrs[0] as *const qpack.QpackHeader, 1, &wire[0], 512)
		if n ~= 3 or wire[0] ~= 0x00 or wire[1] ~= 0x00 or wire[2] ~= 0xD1 then
			return 201
		end
		local dc: isize = qpack.decode_block(&dt, &wire[0] as *const u8, n as usize, &out[0], 8, &sbuf[0], 1024)
		if dc ~= 1 or out[0].name_len ~= 7 or out[0].val_len ~= 3 then
			return 202
		end
		if not _eq(out[0].name, ":method", 7) or not _eq(out[0].val, "GET", 3) then
			return 203
		end

		// RFC 9204 B.1: Literal Field Line with Name Reference (static :path=/index.html)
		hdrs[0].name = ":path"; hdrs[0].name_len = 5; hdrs[0].val = "/index.html"; hdrs[0].val_len = 11; hdrs[0].flags = 0
		n = qpack.encode_block(&et, &hdrs[0] as *const qpack.QpackHeader, 1, &wire[0], 512)
		if n ~= 15 or wire[0] ~= 0x00 or wire[1] ~= 0x00 or wire[2] ~= 0x51 or wire[3] ~= 0x0B then
			return 204
		end
		if wire[4] ~= 47 or wire[5] ~= 105 then
			return 205
		end
		dc = qpack.decode_block(&dt, &wire[0] as *const u8, n as usize, &out[0], 8, &sbuf[0], 1024)
		if dc ~= 1 or not _eq(out[0].name, ":path", 5) or not _eq(out[0].val, "/index.html", 11) then
			return 206
		end

		// Huffman-encoded literal name + value round-trip
		hdrs[0].name = "x-huff"; hdrs[0].name_len = 6; hdrs[0].val = "www.example.com"; hdrs[0].val_len = 15; hdrs[0].flags = qpack.FLAG_HUFFMAN
		n = qpack.encode_block(&et, &hdrs[0] as *const qpack.QpackHeader, 1, &wire[0], 512)
		if n <= 4 then
			return 207
		end
		// H bit must be set in literal-name representation and value length byte
		if (wire[2] & 0x08) == 0 then
			return 208
		end
		dc = qpack.decode_block(&dt, &wire[0] as *const u8, n as usize, &out[0], 8, &sbuf[0], 1024)
		if dc ~= 1 or not _eq(out[0].name, "x-huff", 6) or not _eq(out[0].val, "www.example.com", 15) then
			return 209
		end

		// RFC 9204 B.2/B.3/B.4: dynamic table + dynamic indexed + post-base decode
		qpack.table_init(&et, 4096)
		qpack.table_init(&dt, 4096)
		n = qpack.enc_set_capacity(&et, 220, &wire[0], 512)
		local _f1: isize = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)
		n = qpack.enc_insert_name_ref(&et, true, 0, "www.example.com", 15, false, &wire[0], 512)
		local _f2: isize = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)
		n = qpack.enc_insert_name_ref(&et, true, 1, "/sample/path", 12, false, &wire[0], 512)
		local _f3: isize = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)

		// Encoder dynamic references: RIC=2, Base=2, enc_ic=3, delta=0, rel idx 1,0
		hdrs[0].name = ":authority"; hdrs[0].name_len = 10; hdrs[0].val = "www.example.com"; hdrs[0].val_len = 15; hdrs[0].flags = 0
		hdrs[1].name = ":path"; hdrs[1].name_len = 5; hdrs[1].val = "/sample/path"; hdrs[1].val_len = 12; hdrs[1].flags = 0; hdrs[1]._pad = 0
		n = qpack.encode_block(&et, &hdrs[0] as *const qpack.QpackHeader, 2, &wire[0], 512)
		if n ~= 4 or wire[0] ~= 0x03 or wire[1] ~= 0x00 or wire[2] ~= 0x81 or wire[3] ~= 0x80 then
			return 210
		end
		dc = qpack.decode_block(&dt, &wire[0] as *const u8, n as usize, &out[0], 8, &sbuf[0], 1024)
		if dc ~= 2 then
			return 211
		end
		if not _eq(out[0].name, ":authority", 10) or not _eq(out[0].val, "www.example.com", 15) then
			return 212
		end
		if not _eq(out[1].name, ":path", 5) or not _eq(out[1].val, "/sample/path", 12) then
			return 213
		end

		// RFC 9204 B.2 post-base indexed wire: 03 81 10 11
		_pad(&pb[0], 0x03, 0x81, 0x10, 0x11)
		dc = qpack.decode_block(&dt, &pb[0] as *const u8, 4, &out[0], 8, &sbuf[0], 1024)
		if dc ~= 2 then
			return 214
		end
		if not _eq(out[0].name, ":authority", 10) or not _eq(out[0].val, "www.example.com", 15) then
			return 215
		end
		if not _eq(out[1].name, ":path", 5) or not _eq(out[1].val, "/sample/path", 12) then
			return 216
		end

		// Dynamic literal name reference + post-base literal name reference
		qpack.table_init(&et, 4096)
		qpack.table_init(&dt, 4096)
		local _sc0: isize = qpack.enc_set_capacity(&et, 4096, &wire[0], 512)
		local _f0: isize = qpack.feed_encoder_stream(&dt, &wire[0], _sc0 as usize)
		n = qpack.enc_insert_literal(&et, "x-custom", 8, "one", 3, false, &wire[0], 512)
		local _f4: isize = qpack.feed_encoder_stream(&dt, &wire[0], n as usize)
		hdrs[0].name = "x-custom"; hdrs[0].name_len = 8; hdrs[0].val = "two"; hdrs[0].val_len = 3; hdrs[0].flags = qpack.FLAG_NEVER_INDEXED
		n = qpack.encode_block(&et, &hdrs[0] as *const qpack.QpackHeader, 1, &wire[0], 512)
		if n ~= 7 or wire[0] ~= 0x02 or wire[1] ~= 0x00 or wire[2] ~= 0x60 or wire[3] ~= 0x03 then
			return 217
		end
		dc = qpack.decode_block(&dt, &wire[0] as *const u8, n as usize, &out[0], 8, &sbuf[0], 1024)
		if dc ~= 1 or not _eq(out[0].name, "x-custom", 8) or not _eq(out[0].val, "two", 3) then
			return 218
		end
		if (out[0].flags & qpack.FLAG_NEVER_INDEXED) == 0 then
			return 219
		end

		// Post-base name reference literal: RIC=1 (enc=2), Base=0 (delta=0 sign=1 -> 80),
		// 0000 N=0 index=0 (00), value "two" (03 74 77 6f)
		local pb2: [8]u8
		pb2[0] = 0x02; pb2[1] = 0x80; pb2[2] = 0x00; pb2[3] = 0x03
		pb2[4] = 116; pb2[5] = 119; pb2[6] = 111
		dc = qpack.decode_block(&dt, &pb2[0] as *const u8, 7, &out[0], 8, &sbuf[0], 1024)
		if dc ~= 1 or not _eq(out[0].name, "x-custom", 8) or not _eq(out[0].val, "two", 3) then
			return 220
		end

		// Negative decode: dynamic index with RIC=0 (00 00 80)
		local bad1: [3]u8
		bad1[0] = 0x00; bad1[1] = 0x00; bad1[2] = 0x80
		if qpack.decode_block(&dt, &bad1[0] as *const u8, 3, &out[0], 8, &sbuf[0], 1024) ~= qpack.ERR_DECOMPRESSION then
			return 221
		end
		// Negative decode: static index 99 (00 00 ff 24 -> 63 + 36)
		local bad2: [4]u8
		bad2[0] = 0x00; bad2[1] = 0x00; bad2[2] = 0xFF; bad2[3] = 0x24
		if qpack.decode_block(&dt, &bad2[0] as *const u8, 4, &out[0], 8, &sbuf[0], 1024) ~= qpack.ERR_DECOMPRESSION then
			return 222
		end
		// Negative decode: truncated prefix
		local bad3: [1]u8
		bad3[0] = 0x00
		if qpack.decode_block(&dt, &bad3[0] as *const u8, 1, &out[0], 8, &sbuf[0], 1024) ~= qpack.ERR_TRUNCATED then
			return 223
		end
		// Dynamic table lookups still valid
		if not qpack.table_get_abs(&dt, 0, &sn, &sv) then
			return 224
		end
		if not _eq(sn.ptr, "x-custom", 8) or not _eq(sv.ptr, "one", 3) then
			return 225
		end
		return 0
	end

	function _test_varint_frames(): u64
		local buf: [16]u8
		local v: u64 = 0
		local n: isize = http3.varint_encode(0, &buf[0], 16)
		if n ~= 1 or buf[0] ~= 0x00 then
			return 301
		end
		if http3.varint_decode(&buf[0] as *const u8, 1, &v) ~= 1 or v ~= 0 then
			return 302
		end
		n = http3.varint_encode(63, &buf[0], 16)
		if n ~= 1 or buf[0] ~= 0x3F then
			return 303
		end
		if http3.varint_decode(&buf[0] as *const u8, 1, &v) ~= 1 or v ~= 63 then
			return 304
		end
		n = http3.varint_encode(64, &buf[0], 16)
		if n ~= 2 or buf[0] ~= 0x40 or buf[1] ~= 0x40 then
			return 305
		end
		if http3.varint_decode(&buf[0] as *const u8, 2, &v) ~= 2 or v ~= 64 then
			return 306
		end
		n = http3.varint_encode(16383, &buf[0], 16)
		if n ~= 2 then
			return 307
		end
		if http3.varint_decode(&buf[0] as *const u8, 2, &v) ~= 2 or v ~= 16383 then
			return 308
		end
		n = http3.varint_encode(16384, &buf[0], 16)
		if n ~= 4 then
			return 309
		end
		if http3.varint_decode(&buf[0] as *const u8, 4, &v) ~= 4 or v ~= 16384 then
			return 310
		end
		n = http3.varint_encode(1073741823, &buf[0], 16)
		if n ~= 4 then
			return 311
		end
		if http3.varint_decode(&buf[0] as *const u8, 4, &v) ~= 4 or v ~= 1073741823 then
			return 312
		end
		n = http3.varint_encode(1073741824, &buf[0], 16)
		if n ~= 8 then
			return 313
		end
		if http3.varint_decode(&buf[0] as *const u8, 8, &v) ~= 8 or v ~= 1073741824 then
			return 314
		end
		n = http3.varint_encode(0x3FFFFFFFFFFFFFFF, &buf[0], 16)
		if n ~= 8 or buf[0] ~= 0xFF then
			return 315
		end
		if http3.varint_decode(&buf[0] as *const u8, 8, &v) ~= 8 or v ~= 0x3FFFFFFFFFFFFFFF then
			return 316
		end
		if http3.varint_encode(0x4000000000000000, &buf[0], 16) ~= http3.ERR_OVERFLOW then
			return 317
		end
		if http3.varint_decode(&buf[0] as *const u8, 0, &v) ~= http3.ERR_TRUNCATED then
			return 318
		end
		buf[0] = 0x40
		if http3.varint_decode(&buf[0] as *const u8, 1, &v) ~= http3.ERR_TRUNCATED then
			return 319
		end
		buf[0] = 0x80
		if http3.varint_decode(&buf[0] as *const u8, 3, &v) ~= http3.ERR_TRUNCATED then
			return 320
		end
		buf[0] = 0xC0
		if http3.varint_decode(&buf[0] as *const u8, 7, &v) ~= http3.ERR_TRUNCATED then
			return 321
		end

		// Frame header encode/decode
		n = http3.encode_frame_header(http3.H3_FRAME_HEADERS, 100, &buf[0], 16)
		if n ~= 3 then
			return 322
		end
		local fr: http3.H3Frame
		local hn: isize = http3.decode_frame_header(&buf[0] as *const u8, 3, &fr)
		if hn ~= 3 or fr.ftype ~= http3.H3_FRAME_HEADERS or fr.flen ~= 100 then
			return 323
		end
		// GOAWAY frame
		n = http3.encode_goaway(4, &buf[0], 16)
		if n ~= 3 or buf[0] ~= http3.H3_FRAME_GOAWAY then
			return 324
		end
		hn = http3.decode_frame_header(&buf[0] as *const u8, n as usize, &fr)
		if hn ~= 2 or fr.ftype ~= http3.H3_FRAME_GOAWAY or fr.flen ~= 1 then
			return 325
		end
		local gid: u64 = 0
		if http3.varint_decode(fr.payload, 1, &gid) ~= 1 or gid ~= 4 then
			return 326
		end

		// GREASE/reserved IDs: 0x1f*N+0x21
		if not http3.is_reserved_id(0x21) or not http3.is_reserved_id(0x40) or not http3.is_reserved_id(0x5F) then
			return 327
		end
		if http3.is_reserved_id(0x20) or http3.is_reserved_id(0x22) or http3.is_reserved_id(0x02) then
			return 328
		end
		return 0
	end

	function _setup_control_pair(cli: *http3.H3Conn, srv: *http3.H3Conn): u64
		local ctrl: [128]u8
		local n: isize = http3.build_control_stream(cli, &ctrl[0], 128)
		if n <= 0 or ctrl[0] ~= http3.H3_STREAM_CONTROL then
			return 401
		end
		if http3.feed_uni_stream(srv, 2, &ctrl[0] as *const u8, n as usize) ~= (n as i64) then
			return 402
		end
		if srv.settings_seen ~= 1 or srv.control_seen ~= 1 or srv.control_stream_id ~= 2 then
			return 403
		end
		if srv.peer_settings.qpack_max_table_capacity ~= 4096 or srv.peer_settings.qpack_blocked_streams ~= 16 then
			return 404
		end
		n = http3.build_control_stream(srv, &ctrl[0], 128)
		if n <= 0 then
			return 405
		end
		if http3.feed_uni_stream(cli, 3, &ctrl[0] as *const u8, n as usize) ~= (n as i64) then
			return 406
		end
		if cli.settings_seen ~= 1 or cli.control_seen ~= 1 or cli.control_stream_id ~= 3 then
			return 407
		end
		return 0
	end

	function _test_h3_loopback(scratch: *u8): u64
		local cli: *http3.H3Conn = scratch as *http3.H3Conn
		local srv: *http3.H3Conn = (&scratch[16384]) as *http3.H3Conn
		local c2s: *u8 = &scratch[32768]
		local s2c: *u8 = &scratch[65536]
		local strbuf: *u8 = &scratch[98304]

		// Part 1: Control streams + QPACK uni streams
		http3.client_init(cli)
		http3.server_init(srv)
		local r1: u64 = _setup_control_pair(cli, srv)
		if r1 ~= 0 then
			return r1
		end
		local qbuf: [128]u8
		qbuf[0] = 0x02
		local sc: isize = qpack.enc_set_capacity(&cli.enc_table, 4096, &qbuf[1], 127)
		if sc <= 0 then
			return 408
		end
		local ins: isize = qpack.enc_insert_literal(&cli.enc_table, "x-one", 5, "1", 1, false, &qbuf[1 + (sc as usize)], 127 - (sc as usize))
		if ins <= 0 then
			return 409
		end
		local qlen: usize = 1 + (sc as usize) + (ins as usize)
		if http3.feed_uni_stream(srv, 6, &qbuf[0] as *const u8, qlen) ~= (qlen as i64) then
			return 410
		end
		if srv.qpack_enc_seen ~= 1 or srv.qpack_enc_stream_id ~= 6 then
			return 411
		end
		if qpack.table_len(&srv.dec_table) ~= 1 or qpack.table_insert_count(&srv.dec_table) ~= 1 then
			return 412
		end
		local sn: qpack.QpackSlice
		local sv: qpack.QpackSlice
		if not qpack.table_get_abs(&srv.dec_table, 0, &sn, &sv) then
			return 413
		end
		if sn.len ~= 5 or sv.len ~= 1 or not _eq(sn.ptr, "x-one", 5) or not _eq(sv.ptr, "1", 1) then
			return 414
		end
		// Builders for QPACK uni stream type bytes
		local qenc: [4]u8
		local qdec: [4]u8
		if http3.build_qpack_enc_stream(&qenc[0], 4) ~= 1 or qenc[0] ~= http3.H3_STREAM_QPACK_ENC then
			return 415
		end
		if http3.build_qpack_dec_stream(&qdec[0], 4) ~= 1 or qdec[0] ~= http3.H3_STREAM_QPACK_DEC then
			return 416
		end
		if http3.feed_uni_stream(srv, 10, &qdec[0] as *const u8, 1) ~= 1 then
			return 417
		end
		if srv.qpack_dec_seen ~= 1 or srv.qpack_dec_stream_id ~= 10 then
			return 418
		end

		// Part 2: GREASE setting + GREASE frame + GOAWAY on control stream
		http3.server_init(srv)
		local sp: [32]u8
		local p: usize = 0
		local vn: isize = http3.varint_encode(0x21, &sp[p], 32 - p)
		p += vn as usize
		vn = http3.varint_encode(0x1234, &sp[p], 32 - p)
		p += vn as usize
		vn = http3.varint_encode(http3.H3_SETTINGS_QPACK_MAX_TABLE_CAPACITY, &sp[p], 32 - p)
		p += vn as usize
		vn = http3.varint_encode(0x100, &sp[p], 32 - p)
		p += vn as usize
		local ctrl2: [256]u8
		local cp: usize = 0
		local tn: isize = http3.varint_encode(http3.H3_STREAM_CONTROL, &ctrl2[cp], 256 - cp)
		cp += tn as usize
		local fh: isize = http3.encode_frame_header(http3.H3_FRAME_SETTINGS, p as u64, &ctrl2[cp], 256 - cp)
		cp += fh as usize
		local i: usize = 0
		while i < p do
			ctrl2[cp + i] = sp[i]
			i += 1
		end
		cp += p
		// GREASE frame type 0x21, length 3, payload skipped
		fh = http3.encode_frame_header(0x21, 3, &ctrl2[cp], 256 - cp)
		cp += fh as usize
		ctrl2[cp] = 0xAA; ctrl2[cp + 1] = 0xBB; ctrl2[cp + 2] = 0xCC
		cp += 3
		// GOAWAY(4)
		local gn: isize = http3.encode_goaway(4, &ctrl2[cp], 256 - cp)
		cp += gn as usize
		if http3.feed_uni_stream(srv, 2, &ctrl2[0] as *const u8, cp) ~= (cp as i64) then
			return 419
		end
		if srv.settings_seen ~= 1 or srv.peer_settings.qpack_max_table_capacity ~= 0x100 then
			return 420
		end
		if srv.peer_settings.qpack_blocked_streams ~= 0 then
			return 421
		end
		if srv.goaway_rcvd ~= 1 or srv.goaway_id ~= 4 then
			return 422
		end

		// Part 3: Bidirectional GET/POST request/response round-trips
		http3.client_init(cli)
		http3.server_init(srv)
		r1 = _setup_control_pair(cli, srv)
		if r1 ~= 0 then
			return r1
		end
		local msg: http3.H3Message
		local hdrs: [16]http3.H3Header
		local xh: http3.H3Header
		xh.name = "x-req"; xh.name_len = 5; xh.val = "abc"; xh.val_len = 3
		local n: isize = http3.encode_request(cli, "GET", 3, "https", 5, "example.test", 12, "/hello", 6, &xh as *const http3.H3Header, 1, 0 as *const u8, 0, c2s, 32768)
		if n <= 0 then
			return 423
		end
		local rc: i64 = http3.decode_request_stream(srv, c2s as *const u8, n as usize, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (n as i64) then
			return 424
		end
		if msg.header_count ~= 5 or msg.trailer_count ~= 0 or msg.body_len ~= 0 then
			return 425
		end
		if not _eq(hdrs[0].name, ":method", 7) or not _eq(hdrs[0].val, "GET", 3) then
			return 426
		end
		if not _eq(hdrs[1].name, ":scheme", 7) or not _eq(hdrs[1].val, "https", 5) then
			return 427
		end
		if not _eq(hdrs[2].name, ":authority", 10) or not _eq(hdrs[2].val, "example.test", 12) then
			return 428
		end
		if not _eq(hdrs[3].name, ":path", 5) or not _eq(hdrs[3].val, "/hello", 6) then
			return 429
		end
		if not _eq(hdrs[4].name, "x-req", 5) or not _eq(hdrs[4].val, "abc", 3) then
			return 430
		end

		// Response with :status 200 + content-type + body
		local rh: http3.H3Header
		rh.name = "content-type"; rh.name_len = 12; rh.val = "text/plain"; rh.val_len = 10
		local rn: isize = http3.encode_response(srv, 200, &rh as *const http3.H3Header, 1, "hello", 5, s2c, 32768)
		if rn <= 0 then
			return 431
		end
		rc = http3.decode_request_stream(cli, s2c as *const u8, rn as usize, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (rn as i64) then
			return 432
		end
		if msg.header_count ~= 2 or msg.trailer_count ~= 0 or msg.body_len ~= 5 then
			return 433
		end
		if not _eq(hdrs[0].name, ":status", 7) or not _eq(hdrs[0].val, "200", 3) then
			return 434
		end
		if not _eq(hdrs[1].name, "content-type", 12) or not _eq(hdrs[1].val, "text/plain", 10) then
			return 435
		end
		if not _eq(msg.body, "hello", 5) then
			return 436
		end

		// POST with body
		local payload: [64]u8
		i = 0
		while i < 64 do
			payload[i] = ((i * 7 + 3) & 0xFF) as u8
			i += 1
		end
		local pn: isize = http3.encode_request(cli, "POST", 4, "https", 5, "example.test", 12, "/upload", 7, 0 as *const http3.H3Header, 0, &payload[0] as *const u8, 64, c2s, 32768)
		if pn <= 0 then
			return 437
		end
		rc = http3.decode_request_stream(srv, c2s as *const u8, pn as usize, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (pn as i64) then
			return 438
		end
		if msg.header_count ~= 4 or msg.body_len ~= 64 then
			return 439
		end
		if not _eq(hdrs[0].val, "POST", 4) or not _eq(hdrs[3].val, "/upload", 7) then
			return 440
		end
		if not _eq(msg.body, &payload[0] as *const u8, 64) then
			return 441
		end

		// Trailers + GREASE frame skip on request stream
		local qh: [8]qpack.QpackHeader
		qh[0].name = ":method"; qh[0].name_len = 7; qh[0].val = "GET"; qh[0].val_len = 3; qh[0].flags = 0; qh[0]._pad = 0
		qh[1].name = ":scheme"; qh[1].name_len = 7; qh[1].val = "https"; qh[1].val_len = 5; qh[1].flags = 0; qh[1]._pad = 0
		qh[2].name = ":path"; qh[2].name_len = 5; qh[2].val = "/tr"; qh[2].val_len = 3; qh[2].flags = 0; qh[2]._pad = 0
		local blk: [256]u8
		local b1: isize = qpack.encode_block(&cli.enc_table, &qh[0] as *const qpack.QpackHeader, 3, &blk[0], 256)
		if b1 <= 0 then
			return 442
		end
		qh[3].name = "x-trailer"; qh[3].name_len = 9; qh[3].val = "done"; qh[3].val_len = 4; qh[3].flags = 0; qh[3]._pad = 0
		local blk2: [128]u8
		local b2: isize = qpack.encode_block(&cli.enc_table, &qh[3] as *const qpack.QpackHeader, 1, &blk2[0], 128)
		if b2 <= 0 then
			return 443
		end
		local tr: [512]u8
		local tp: usize = 0
		// GREASE frame first (type 0x21, len 2)
		local gf: isize = http3.encode_frame_header(0x21, 2, &tr[tp], 512 - tp)
		tp += gf as usize
		tr[tp] = 0x11; tr[tp + 1] = 0x22
		tp += 2
		local hf: isize = http3.encode_frame_header(http3.H3_FRAME_HEADERS, b1 as u64, &tr[tp], 512 - tp)
		tp += hf as usize
		i = 0
		while i < (b1 as usize) do
			tr[tp + i] = blk[i]
			i += 1
		end
		tp += b1 as usize
		hf = http3.encode_frame_header(http3.H3_FRAME_HEADERS, b2 as u64, &tr[tp], 512 - tp)
		tp += hf as usize
		i = 0
		while i < (b2 as usize) do
			tr[tp + i] = blk2[i]
			i += 1
		end
		tp += b2 as usize
		rc = http3.decode_request_stream(srv, &tr[0] as *const u8, tp, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (tp as i64) then
			return 444
		end
		if msg.header_count ~= 3 or msg.trailer_count ~= 1 then
			return 445
		end
		if not _eq(hdrs[3].name, "x-trailer", 9) or not _eq(hdrs[3].val, "done", 4) then
			return 446
		end
		return 0
	end

	function _h3_neg_control(srv: *http3.H3Conn, stream_id: u64, buf: *const u8, len: usize, want: u64): bool
		local rc: i64 = http3.feed_uni_stream(srv, stream_id, buf, len)
		local exp: i64 = 0 - (want as i64)
		return rc == exp and srv.last_error == want
	end

	function _test_h3_negative(scratch: *u8): u64
		local srv: *http3.H3Conn = scratch as *http3.H3Conn
		local c2s: *u8 = &scratch[32768]
		local strbuf: *u8 = &scratch[98304]
		local buf: [256]u8

		// 1) Missing initial SETTINGS: control stream starts with GOAWAY
		http3.server_init(srv)
		local p: usize = 0
		p += http3.varint_encode(http3.H3_STREAM_CONTROL, &buf[p], 256 - p) as usize
		p += http3.encode_goaway(0, &buf[p], 256 - p) as usize
		if not _h3_neg_control(srv, 2, &buf[0] as *const u8, p, http3.H3_MISSING_SETTINGS) then
			return 501
		end

		// 2) Duplicate control stream (second type 0x00)
		http3.server_init(srv)
		local ctrl: [128]u8
		local cn: isize = http3.build_control_stream(srv, &ctrl[0], 128)
		if http3.feed_uni_stream(srv, 2, &ctrl[0] as *const u8, cn as usize) ~= (cn as i64) then
			return 502
		end
		local dup: [2]u8
		dup[0] = 0x00; dup[1] = 0x00
		if not _h3_neg_control(srv, 6, &dup[0] as *const u8, 2, http3.H3_STREAM_CREATION_ERROR) then
			return 503
		end

		// 3) Forbidden HTTP/2 frame type 0x02 on control stream
		http3.server_init(srv)
		p = 0
		p += http3.varint_encode(http3.H3_STREAM_CONTROL, &buf[p], 256 - p) as usize
		p += http3.encode_frame_header(0x02, 0, &buf[p], 256 - p) as usize
		if not _h3_neg_control(srv, 2, &buf[0] as *const u8, p, http3.H3_FRAME_UNEXPECTED) then
			return 504
		end

		// 4) Forbidden HTTP/2 setting 0x03 in SETTINGS frame
		http3.server_init(srv)
		p = 0
		p += http3.varint_encode(http3.H3_STREAM_CONTROL, &buf[p], 256 - p) as usize
		p += http3.encode_frame_header(http3.H3_FRAME_SETTINGS, 2, &buf[p], 256 - p) as usize
		buf[p] = 0x03; buf[p + 1] = 0x00
		p += 2
		if not _h3_neg_control(srv, 2, &buf[0] as *const u8, p, http3.H3_SETTINGS_ERROR) then
			return 505
		end

		// 5) DATA frame on control stream
		http3.server_init(srv)
		p = 0
		p += http3.varint_encode(http3.H3_STREAM_CONTROL, &buf[p], 256 - p) as usize
		p += http3.encode_frame_header(http3.H3_FRAME_DATA, 1, &buf[p], 256 - p) as usize
		buf[p] = 0x78
		p += 1
		if not _h3_neg_control(srv, 2, &buf[0] as *const u8, p, http3.H3_FRAME_UNEXPECTED) then
			return 506
		end

		// 6) Duplicate SETTINGS frame on control stream
		http3.server_init(srv)
		p = 0
		p += http3.varint_encode(http3.H3_STREAM_CONTROL, &buf[p], 256 - p) as usize
		p += http3.encode_frame_header(http3.H3_FRAME_SETTINGS, 0, &buf[p], 256 - p) as usize
		p += http3.encode_frame_header(http3.H3_FRAME_SETTINGS, 0, &buf[p], 256 - p) as usize
		if not _h3_neg_control(srv, 2, &buf[0] as *const u8, p, http3.H3_FRAME_UNEXPECTED) then
			return 507
		end

		// Helper to wrap a QPACK block as a HEADERS frame and decode on server
		local et: qpack.QpackTable
		local qh: [8]qpack.QpackHeader
		local blk: [256]u8
		local msg: http3.H3Message
		local hdrs: [16]http3.H3Header
		local rc: i64

		// 7) Uppercase header name "X-Bad" -> H3_MESSAGE_ERROR
		http3.server_init(srv)
		qpack.table_init(&et, 4096)
		qh[0].name = ":method"; qh[0].name_len = 7; qh[0].val = "GET"; qh[0].val_len = 3; qh[0].flags = 0; qh[0]._pad = 0
		qh[1].name = ":scheme"; qh[1].name_len = 7; qh[1].val = "https"; qh[1].val_len = 5; qh[1].flags = 0; qh[1]._pad = 0
		qh[2].name = ":path"; qh[2].name_len = 5; qh[2].val = "/"; qh[2].val_len = 1; qh[2].flags = 0; qh[2]._pad = 0
		qh[3].name = "X-Bad"; qh[3].name_len = 5; qh[3].val = "1"; qh[3].val_len = 1; qh[3].flags = 0; qh[3]._pad = 0
		local b1: isize = qpack.encode_block(&et, &qh[0] as *const qpack.QpackHeader, 4, &blk[0], 256)
		p = 0
		p += http3.encode_frame_header(http3.H3_FRAME_HEADERS, b1 as u64, &c2s[p], 1024 - p) as usize
		local i: usize = 0
		while i < (b1 as usize) do
			c2s[p + i] = blk[i]
			i += 1
		end
		p += b1 as usize
		rc = http3.decode_request_stream(srv, c2s as *const u8, p, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (0 - (http3.H3_MESSAGE_ERROR as i64)) or srv.last_error ~= http3.H3_MESSAGE_ERROR then
			return 508
		end

		// 8) Forbidden transfer-encoding header -> H3_MESSAGE_ERROR
		http3.server_init(srv)
		qh[3].name = "transfer-encoding"; qh[3].name_len = 17; qh[3].val = "chunked"; qh[3].val_len = 7; qh[3].flags = 0; qh[3]._pad = 0
		b1 = qpack.encode_block(&et, &qh[0] as *const qpack.QpackHeader, 4, &blk[0], 256)
		p = 0
		p += http3.encode_frame_header(http3.H3_FRAME_HEADERS, b1 as u64, &c2s[p], 1024 - p) as usize
		i = 0
		while i < (b1 as usize) do
			c2s[p + i] = blk[i]
			i += 1
		end
		p += b1 as usize
		rc = http3.decode_request_stream(srv, c2s as *const u8, p, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (0 - (http3.H3_MESSAGE_ERROR as i64)) then
			return 509
		end

		// 9) Missing :path pseudo-header -> H3_MESSAGE_ERROR
		http3.server_init(srv)
		qh[0].name = ":method"; qh[0].name_len = 7; qh[0].val = "GET"; qh[0].val_len = 3
		qh[1].name = ":scheme"; qh[1].name_len = 7; qh[1].val = "https"; qh[1].val_len = 5
		qh[2].name = "x-a"; qh[2].name_len = 3; qh[2].val = "1"; qh[2].val_len = 1
		b1 = qpack.encode_block(&et, &qh[0] as *const qpack.QpackHeader, 3, &blk[0], 256)
		p = 0
		p += http3.encode_frame_header(http3.H3_FRAME_HEADERS, b1 as u64, &c2s[p], 1024 - p) as usize
		i = 0
		while i < (b1 as usize) do
			c2s[p + i] = blk[i]
			i += 1
		end
		p += b1 as usize
		rc = http3.decode_request_stream(srv, c2s as *const u8, p, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (0 - (http3.H3_MESSAGE_ERROR as i64)) then
			return 510
		end

		// 10) Duplicate :method pseudo-header -> H3_MESSAGE_ERROR
		http3.server_init(srv)
		qh[0].name = ":method"; qh[0].name_len = 7; qh[0].val = "GET"; qh[0].val_len = 3
		qh[1].name = ":method"; qh[1].name_len = 7; qh[1].val = "POST"; qh[1].val_len = 4
		qh[2].name = ":scheme"; qh[2].name_len = 7; qh[2].val = "https"; qh[2].val_len = 5
		qh[3].name = ":path"; qh[3].name_len = 5; qh[3].val = "/"; qh[3].val_len = 1
		b1 = qpack.encode_block(&et, &qh[0] as *const qpack.QpackHeader, 4, &blk[0], 256)
		p = 0
		p += http3.encode_frame_header(http3.H3_FRAME_HEADERS, b1 as u64, &c2s[p], 1024 - p) as usize
		i = 0
		while i < (b1 as usize) do
			c2s[p + i] = blk[i]
			i += 1
		end
		p += b1 as usize
		rc = http3.decode_request_stream(srv, c2s as *const u8, p, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (0 - (http3.H3_MESSAGE_ERROR as i64)) then
			return 511
		end

		// 11) Misordered pseudo-header after regular header -> H3_MESSAGE_ERROR
		http3.server_init(srv)
		qh[0].name = ":method"; qh[0].name_len = 7; qh[0].val = "GET"; qh[0].val_len = 3
		qh[1].name = ":scheme"; qh[1].name_len = 7; qh[1].val = "https"; qh[1].val_len = 5
		qh[2].name = "x-a"; qh[2].name_len = 3; qh[2].val = "1"; qh[2].val_len = 1
		qh[3].name = ":path"; qh[3].name_len = 5; qh[3].val = "/"; qh[3].val_len = 1
		b1 = qpack.encode_block(&et, &qh[0] as *const qpack.QpackHeader, 4, &blk[0], 256)
		p = 0
		p += http3.encode_frame_header(http3.H3_FRAME_HEADERS, b1 as u64, &c2s[p], 1024 - p) as usize
		i = 0
		while i < (b1 as usize) do
			c2s[p + i] = blk[i]
			i += 1
		end
		p += b1 as usize
		rc = http3.decode_request_stream(srv, c2s as *const u8, p, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (0 - (http3.H3_MESSAGE_ERROR as i64)) then
			return 512
		end

		// 12) te != trailers -> H3_MESSAGE_ERROR
		http3.server_init(srv)
		qh[0].name = ":method"; qh[0].name_len = 7; qh[0].val = "GET"; qh[0].val_len = 3
		qh[1].name = ":scheme"; qh[1].name_len = 7; qh[1].val = "https"; qh[1].val_len = 5
		qh[2].name = ":path"; qh[2].name_len = 5; qh[2].val = "/"; qh[2].val_len = 1
		qh[3].name = "te"; qh[3].name_len = 2; qh[3].val = "gzip"; qh[3].val_len = 4
		b1 = qpack.encode_block(&et, &qh[0] as *const qpack.QpackHeader, 4, &blk[0], 256)
		p = 0
		p += http3.encode_frame_header(http3.H3_FRAME_HEADERS, b1 as u64, &c2s[p], 1024 - p) as usize
		i = 0
		while i < (b1 as usize) do
			c2s[p + i] = blk[i]
			i += 1
		end
		p += b1 as usize
		rc = http3.decode_request_stream(srv, c2s as *const u8, p, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (0 - (http3.H3_MESSAGE_ERROR as i64)) then
			return 513
		end

		// 13) Duplicate QPACK encoder stream -> H3_STREAM_CREATION_ERROR
		http3.server_init(srv)
		p = 0
		p += http3.varint_encode(http3.H3_STREAM_QPACK_ENC, &buf[p], 256 - p) as usize
		if http3.feed_uni_stream(srv, 6, &buf[0] as *const u8, p) ~= (p as i64) then
			return 514
		end
		if not _h3_neg_control(srv, 10, &buf[0] as *const u8, p, http3.H3_STREAM_CREATION_ERROR) then
			return 515
		end

		// 14) SETTINGS on request stream -> H3_FRAME_UNEXPECTED
		http3.server_init(srv)
		local req: [4]u8
		local rn: isize = http3.encode_frame_header(http3.H3_FRAME_SETTINGS, 0, &req[0], 4)
		rc = http3.decode_request_stream(srv, &req[0] as *const u8, rn as usize, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (0 - (http3.H3_FRAME_UNEXPECTED as i64)) then
			return 516
		end

		// 15) Forbidden HTTP/2 frame 0x02 on request stream -> H3_FRAME_UNEXPECTED
		http3.server_init(srv)
		rn = http3.encode_frame_header(0x02, 0, &req[0], 4)
		rc = http3.decode_request_stream(srv, &req[0] as *const u8, rn as usize, &msg, &hdrs[0], 16, strbuf, 16384)
		if rc ~= (0 - (http3.H3_FRAME_UNEXPECTED as i64)) then
			return 517
		end

		return 0
	end

	export function run_tests(scratch: *u8): u64
		local r1: u64 = _test_qpack_static()
		if r1 ~= 0 then
			return r1
		end
		local r2: u64 = _test_qpack_table_and_streams()
		if r2 ~= 0 then
			return r2
		end
		local r3: u64 = _test_qpack_blocks()
		if r3 ~= 0 then
			return r3
		end
		local r4: u64 = _test_varint_frames()
		if r4 ~= 0 then
			return r4
		end
		local r5: u64 = _test_h3_loopback(scratch)
		if r5 ~= 0 then
			return r5
		end
		local r6: u64 = _test_h3_negative(scratch)
		if r6 ~= 0 then
			return r6
		end
		return 0
	end
end
EOF

"$HYDRO" compile --reproducible "$TMP/test_logic.hydro" -o "$TMP/test_logic.asm"
cat > "$TMP/test_exe.asm" <<EOF
import "std/host_exe.asm" as host
import "std/net/hpack.hydro" as hpack
import "std/net/qpack.hydro" as qpack
import "std/net/http3.hydro" as http3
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
emit qpack.rodata
emit qpack.text
emit http3.rodata
emit http3.text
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

echo "PASS: std/net/qpack & std/net/http3 dual-arch test suite"
