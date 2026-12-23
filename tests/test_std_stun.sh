#!/usr/bin/env bash
# tests/test_std_stun.sh — Dual-Arch Verification Suite for std/net/stun
# Verifies:
#   1. Co-located .hydro/.asm reproducibility, 0-byte import across all 6 ABIs,
#      Layer-1 freestanding boundary, and strict pin-safe/no-SIMD/contract/lint/
#      format proofs.
#   2. Hydro FFI surface of every exported symbol.
#   3. Dual-arch runtime (sysv_x64 native + aapcs64 QEMU) against the pinned
#      RFC 5769 test vectors and the project fixtures in tests/fixtures/net/stun:
#      header framing, attribute iteration, MAPPED-ADDRESS / XOR-MAPPED-ADDRESS
#      for IPv4 and IPv6, ERROR-CODE, USERNAME/SOFTWARE, FINGERPRINT CRC-32
#      verification, Binding transaction matching, exact re-encode identity, and
#      negative/bounds/malformed-input rejection.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_stun.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

SRC_H="std/net/stun.hydro"
SRC_A="std/net/stun.asm"
FIXTURES="tests/fixtures/net/stun"

echo "=== 1. Reproducibility, 0-Byte Import, Freestanding & 6-ABI Proofs ==="
sapphire_hydro_parity "$HYDRO" "$SAPPHIRE" "$SRC_H" "$SRC_A" "$TMP" || exit 1

if grep -nE '(std/os/|std/io\.asm|\bsys_trap\b|\bsyscall\b|\bsvc\b|abi\.s5|x28|r15)' "$SRC_A"; then
	echo "FAIL: $SRC_A violates the Layer-1 freestanding or pin-safety boundary"
	exit 1
fi
if ! grep -qE '^[[:space:]]*module_version[[:space:]]+1,[[:space:]]*0,[[:space:]]*0$' "$SRC_A"; then
	echo "FAIL: $SRC_A missing module_version 1, 0, 0"
	exit 1
fi
if ! grep -q '// hydro: function decode(data: \*const u8, length: usize, out: \*Message): isize' "$SRC_A"; then
	echo "FAIL: $SRC_A missing accurate Hydro FFI annotation for decode"
	exit 1
fi

sapphire_zero_import "$SAPPHIRE" "$SRC_A" "$TMP" || exit 1
echo "PASS: 0-byte import across all 6 ABIs."

sapphire_six_abi_check "$SAPPHIRE" "$SRC_A" --contracts --lint || exit 1
echo "PASS: reproducible, freestanding, all contracts proven, 0 findings across all 6 ABIs."

echo "=== 2. Hydro FFI Surface Check ==="
cat > "$TMP/ffi.hydro" <<'HYDRO'
import "std/net/stun.asm" as stun

region text

export function ffi_surface(
	data: *const u8, length: usize, out: *u8, capacity: usize,
	hdr: *stun.Header, msg: *const stun.Message, decoded: *stun.Message,
	addr: *stun.Address, attr: *stun.Attribute, iter: *stun.AttrIter,
	txid: *const u8, kind: u16, value: *const u8, value_len: usize,
	code: *u16, reason: *const u8, reason_len: usize,
	req: *const u8, req_len: usize, resp: *const u8, resp_len: usize): isize
	local total: isize = 0
	total += stun.decode_header(data, length, hdr)
	total += stun.init_header(hdr, stun.MSG_BINDING_REQUEST, 0, txid)
	total += stun.encode_header(out, capacity, hdr)
	total += stun.method_of(stun.MSG_BINDING_REQUEST) as isize
	if stun.is_request(stun.MSG_BINDING_REQUEST) and stun.is_indication(stun.MSG_BINDING_INDICATION) then
		total += 1
	end
	if stun.is_success_response(stun.MSG_BINDING_SUCCESS) and stun.is_error_response(stun.MSG_BINDING_ERROR) then
		total += 1
	end
	if stun.txid_equal(txid, txid) then
		total += 1
	end
	if stun.matches_transaction(data, length, txid) then
		total += 1
	end
	if stun.matches_response(req, req_len, resp, resp_len) then
		total += 1
	end
	total += stun.decode_address(value, value_len, addr)
	total += stun.decode_xor_address(value, value_len, txid, addr)
	total += stun.encode_mapped(out, capacity, addr)
	total += stun.encode_xor_mapped(out, capacity, addr, txid)
	total += stun.decode_error_code(value, value_len, code)
	total += stun.encode_error_code(out, capacity, 400, reason, reason_len)
	total += stun.encode_attr(out, capacity, kind, value, value_len)
	total += stun.encode_fingerprint(out, capacity, length)
	total += stun.attr_iter_init(data, length, iter)
	total += stun.attr_next(iter, attr)
	total += stun.decode(data, length, decoded)
	total += stun.encode(out, capacity, msg)
	total += stun.encode_binding_request(out, capacity, txid)
	total += stun.encode_binding_response(out, capacity, txid, addr)
	return total
end

end
HYDRO
"$HYDRO" check "$TMP/ffi.hydro"
echo "PASS: every exported symbol is callable from Hydro with its declared FFI types."

echo "=== 3. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 QEMU) ==="
python3 - "$FIXTURES" "$TMP/stun_vectors.hydro" <<'PY'
import pathlib, sys

src = pathlib.Path(sys.argv[1])
dst = pathlib.Path(sys.argv[2])

vectors = [
    ("rfc5769_request.hex", "rfc5769_request", 108),
    ("rfc5769_ipv4_response.hex", "rfc5769_ipv4_response", 80),
    ("rfc5769_ipv6_response.hex", "rfc5769_ipv6_response", 92),
    ("rfc5769_long_term_request.hex", "rfc5769_long_term_request", 116),
    ("sapphire_ipv4_response.hex", "sapphire_ipv4_response", 60),
    ("sapphire_ipv6_response.hex", "sapphire_ipv6_response", 44),
    ("sapphire_error_response.hex", "sapphire_error_response", 40),
    ("sapphire_request_username.hex", "sapphire_request_username", 52),
    ("sapphire_mapped_response.hex", "sapphire_mapped_response", 32),
]

lines = [
    "// Generated from tests/fixtures/net/stun/*.hex — ASCII hex, decoded by the driver.",
    "",
    "region text",
    "",
]
for name, fn, expect in vectors:
    hexstr = "".join((src / name).read_text().split())
    if len(hexstr) != expect * 2:
        raise SystemExit(f"FAIL: {name} has {len(hexstr) // 2} bytes, expected {expect}")
    lines.append(f"\t// {name}: {expect} bytes")
    lines.append(f"\texport function {fn}(): *const u8")
    lines.append(f'\t\treturn "{hexstr}"')
    lines.append("\tend")
    lines.append("")
lines.append("end")
dst.write_text("\n".join(lines) + "\n")
PY

"$HYDRO" compile --reproducible "$TMP/stun_vectors.hydro" -o "$TMP/stun_vectors.asm"

cat > "$TMP/driver.hydro" <<'HYDRO'
import "std/net/stun.asm" as stun
import "stun_vectors.asm" as vec

region text

function _hexval(c: u8): u8
	if c >= 0x30 and c <= 0x39 then
		return c - 0x30
	end
	if c >= 0x61 and c <= 0x66 then
		return (c - 0x61) + 10
	end
	if c >= 0x41 and c <= 0x46 then
		return (c - 0x41) + 10
	end
	return 0xFF
end

// Decodes an ASCII hex literal into `out`; returns the byte count.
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

function _slice_eq(a: *const u8, a_len: usize, b: *const u8, b_len: usize): bool
	if a_len ~= b_len then
		return false
	end
	return _bytes_eq(a, b, a_len)
end

function _fill(p: *u8, n: usize, v: u8)
	local i: usize = 0
	while i < n do
		p[i] = v
		i += 1
	end
end

function _all_eq(p: *const u8, n: usize, v: u8): bool
	local i: usize = 0
	while i < n do
		if p[i] ~= v then
			return false
		end
		i += 1
	end
	return true
end

// Decodes `hex` into `raw`, then encodes the decoded message back into `out`
// and requires a byte-identical match with the fixture.
function _roundtrip(hex: *const u8, out: *u8, msg: *stun.Message, raw: *u8): isize
	local n: usize = _from_hex(hex, raw)
	if stun.decode(raw, n, msg) ~= stun.OK then
		return -1
	end
	local w: isize = stun.encode(out, 600, msg)
	if w ~= (n as isize) then
		return -2
	end
	if not _bytes_eq(out, raw, n) then
		return -3
	end
	return n as isize
end

export function run(): i64
	local raw: [600]u8
	local out: [600]u8
	local msg: stun.Message
	local hdr: stun.Header
	local addr: stun.Address
	local attr: stun.Attribute
	local iter: stun.AttrIter
	local txid: [12]u8
	local exp: [32]u8
	local i: usize = 0

	// ------------------------------------------------------------------
	// RFC 5769 section 2.1: Sample Request (108 bytes, no mapped address)
	// ------------------------------------------------------------------
	if _from_hex("b7e7a701bc34d686fa87dfae", &txid[0]) ~= 12 then
		return 1
	end
	local rlen: usize = _from_hex(vec.rfc5769_request(), &raw[0])
	if rlen ~= 108 then
		return 100
	end
	if stun.decode_header(&raw[0], rlen, &hdr) ~= stun.OK then
		return 101
	end
	if hdr.message_type ~= stun.MSG_BINDING_REQUEST then
		return 102
	end
	if hdr.length ~= 88 then
		return 103
	end
	if hdr.cookie ~= stun.MAGIC_COOKIE then
		return 104
	end
	if not stun.txid_equal(&hdr.txid[0], &txid[0]) then
		return 105
	end
	if not stun.is_request(hdr.message_type) then
		return 106
	end
	if stun.is_indication(hdr.message_type) then
		return 107
	end
	if stun.is_success_response(hdr.message_type) then
		return 108
	end
	if stun.is_error_response(hdr.message_type) then
		return 109
	end
	if stun.method_of(hdr.message_type) ~= 1 then
		return 110
	end
	if stun.decode(&raw[0], rlen, &msg) ~= stun.OK then
		return 111
	end
	if msg.header.message_type ~= stun.MSG_BINDING_REQUEST or msg.header.length ~= 88 then
		return 112
	end
	if msg.attribute_count ~= 6 then
		return 113
	end
	if msg.has_address then
		return 114
	end
	if not msg.has_username then
		return 115
	end
	if msg.username_length ~= 9 then
		return 116
	end
	if not _slice_eq(msg.username, 9, "evtj:h6vY", 9) then
		return 117
	end
	if not msg.has_software or msg.software_length ~= 16 then
		return 118
	end
	if not _slice_eq(msg.software, 16, "STUN test client", 16) then
		return 119
	end
	if not msg.has_integrity then
		return 120
	end
	if not msg.has_fingerprint or not msg.fingerprint_valid then
		return 121
	end
	if msg.fingerprint ~= 0xe57a3bcf then
		return 122
	end
	if msg.has_error or msg.has_reason then
		return 123
	end
	if msg.unknown_required then
		return 124
	end
	// PRIORITY and ICE-CONTROLLED are comprehension-required but recognised,
	// and the trailing USERNAME padding is a space, not a zero byte: both must
	// be accepted by the attribute walk.
	if not stun.matches_transaction(&raw[0], rlen, &txid[0]) then
		return 130
	end
	if stun.matches_transaction(&raw[0], rlen, &exp[0]) then
		return 131
	end
	if stun.matches_transaction(&raw[0], 107, &txid[0]) then
		return 132
	end
	if stun.matches_transaction(&raw[0], 0, &txid[0]) then
		return 133
	end
	// Trailing bytes after the declared message are ignored.
	if stun.decode(&raw[0], rlen + 4, &msg) ~= stun.OK then
		return 134
	end
	if msg.attribute_count ~= 6 then
		return 135
	end

	// attribute iterator
	if stun.attr_iter_init(&raw[0], rlen, &iter) ~= stun.OK then
		return 140
	end
	if stun.attr_next(&iter, &attr) ~= 1 then
		return 141
	end
	if attr.kind ~= stun.ATTR_SOFTWARE or attr.length ~= 16 then
		return 142
	end
	if not _slice_eq(attr.value, 16, "STUN test client", 16) then
		return 143
	end
	if stun.attr_next(&iter, &attr) ~= 1 or attr.kind ~= stun.ATTR_PRIORITY or attr.length ~= 4 then
		return 144
	end
	if stun.attr_next(&iter, &attr) ~= 1 or attr.kind ~= stun.ATTR_ICE_CONTROLLED or attr.length ~= 8 then
		return 145
	end
	if stun.attr_next(&iter, &attr) ~= 1 or attr.kind ~= stun.ATTR_USERNAME or attr.length ~= 9 then
		return 146
	end
	if not _slice_eq(attr.value, 9, "evtj:h6vY", 9) then
		return 147
	end
	if stun.attr_next(&iter, &attr) ~= 1 then
		return 148
	end
	if attr.kind ~= stun.ATTR_MESSAGE_INTEGRITY then
		return 151
	end
	if attr.length ~= 20 then
		return 152
	end
	if stun.attr_next(&iter, &attr) ~= 1 then
		return 149
	end
	if attr.kind ~= stun.ATTR_FINGERPRINT then
		return 153
	end
	if attr.length ~= 4 then
		return 154
	end
	if stun.attr_next(&iter, &attr) ~= 0 then
		return 150
	end

	// ------------------------------------------------------------------
	// RFC 5769 section 2.2: Sample IPv4 Response (192.0.2.1:32853)
	// ------------------------------------------------------------------
	local l4: usize = _from_hex(vec.rfc5769_ipv4_response(), &raw[0])
	if l4 ~= 80 then
		return 200
	end
	if stun.decode(&raw[0], l4, &msg) ~= stun.OK then
		return 201
	end
	if msg.header.message_type ~= stun.MSG_BINDING_SUCCESS then
		return 202
	end
	if not stun.is_success_response(msg.header.message_type) then
		return 203
	end
	if stun.method_of(msg.header.message_type) ~= 1 then
		return 204
	end
	if msg.attribute_count ~= 4 then
		return 205
	end
	if not msg.has_address or not msg.address_xored then
		return 206
	end
	if msg.address.family ~= stun.FAMILY_IPV4 then
		return 207
	end
	if msg.address.port ~= 32853 then
		return 208
	end
	if msg.address.addr[0] ~= 192 or msg.address.addr[1] ~= 0 or msg.address.addr[2] ~= 2 or msg.address.addr[3] ~= 1 then
		return 209
	end
	if msg.address.addr[4] ~= 0 or msg.address.addr[15] ~= 0 then
		return 210
	end
	if not msg.has_software or msg.software_length ~= 11 then
		return 211
	end
	if not _slice_eq(msg.software, 11, "test vector", 11) then
		return 212
	end
	if not msg.has_integrity then
		return 213
	end
	if not msg.has_fingerprint or not msg.fingerprint_valid then
		return 214
	end
	if msg.fingerprint ~= 0xc07d4c96 then
		return 215
	end
	if msg.unknown_required or msg.has_error then
		return 216
	end
	// transactional match against the section 2.1 request (shared transaction ID)
	if _from_hex(vec.rfc5769_request(), &out[0]) ~= 108 then
		return 217
	end
	if not stun.matches_response(&out[0], 108, &raw[0], 80) then
		return 218
	end
	if stun.matches_response(&raw[0], 80, &out[0], 108) then
		return 219
	end
	// direct XOR-MAPPED-ADDRESS value decode at offset 40
	if stun.decode_xor_address(&raw[40], 8, &txid[0], &addr) ~= stun.OK then
		return 220
	end
	if addr.family ~= stun.FAMILY_IPV4 or addr.port ~= 32853 then
		return 221
	end
	if addr.addr[0] ~= 192 or addr.addr[1] ~= 0 or addr.addr[2] ~= 2 or addr.addr[3] ~= 1 then
		return 222
	end
	// our XOR-MAPPED-ADDRESS encoder must reproduce the RFC's attribute bytes
	local w4: isize = stun.encode_binding_response(&out[0], 600, &txid[0], &addr)
	if w4 ~= 32 then
		return 230
	end
	if out[0] ~= 0x01 or out[1] ~= 0x01 or out[2] ~= 0x00 or out[3] ~= 0x0c then
		return 231
	end
	if not _bytes_eq(&out[4], &raw[4], 16) then
		return 232
	end
	if not _bytes_eq(&out[20], &raw[36], 12) then
		return 233
	end
	if stun.decode(&out[0], 32, &msg) ~= stun.OK then
		return 234
	end
	if not msg.has_address or not msg.address_xored or msg.address.port ~= 32853 then
		return 235
	end
	if msg.address.addr[0] ~= 192 or msg.address.addr[3] ~= 1 then
		return 236
	end
	if msg.has_software or msg.has_fingerprint or msg.attribute_count ~= 1 then
		return 237
	end

	// ------------------------------------------------------------------
	// RFC 5769 section 2.3: Sample IPv6 Response
	//    2001:db8:1234:5678:11:2233:4455:6677 port 32853
	// ------------------------------------------------------------------
	local l6: usize = _from_hex(vec.rfc5769_ipv6_response(), &raw[0])
	if l6 ~= 92 then
		return 300
	end
	if stun.decode(&raw[0], l6, &msg) ~= stun.OK then
		return 301
	end
	if msg.attribute_count ~= 4 then
		return 302
	end
	if not msg.has_address or not msg.address_xored then
		return 303
	end
	if msg.address.family ~= stun.FAMILY_IPV6 then
		return 304
	end
	if msg.address.port ~= 32853 then
		return 305
	end
	if _from_hex("20010db8123456780011223344556677", &exp[0]) ~= 16 then
		return 306
	end
	if not _bytes_eq(&msg.address.addr[0], &exp[0], 16) then
		return 307
	end
	if not msg.fingerprint_valid or msg.fingerprint ~= 0xc8fb0b4c then
		return 308
	end
	if not _slice_eq(msg.software, 11, "test vector", 11) then
		return 309
	end
	if stun.decode_xor_address(&raw[40], 20, &txid[0], &addr) ~= stun.OK then
		return 310
	end
	if not _bytes_eq(&addr.addr[0], &exp[0], 16) then
		return 311
	end
	local w6: isize = stun.encode_binding_response(&out[0], 600, &txid[0], &addr)
	if w6 ~= 44 then
		return 320
	end
	if out[2] ~= 0x00 or out[3] ~= 0x18 then
		return 321
	end
	if not _bytes_eq(&out[4], &raw[4], 16) then
		return 322
	end
	if not _bytes_eq(&out[20], &raw[36], 24) then
		return 323
	end

	// ------------------------------------------------------------------
	// RFC 5769 section 2.4: Long-Term Authentication Request
	//   USERNAME (18 bytes), NONCE, REALM, MESSAGE-INTEGRITY, no FINGERPRINT
	// ------------------------------------------------------------------
	local lltc: usize = _from_hex(vec.rfc5769_long_term_request(), &raw[0])
	if lltc ~= 116 then
		return 400
	end
	if stun.decode(&raw[0], lltc, &msg) ~= stun.OK then
		return 401
	end
	if msg.header.length ~= 96 or msg.attribute_count ~= 4 then
		return 402
	end
	if not msg.has_username or msg.username_length ~= 18 then
		return 403
	end
	if msg.username[0] ~= 0xe3 or msg.username[1] ~= 0x83 or msg.username[17] ~= 0xb9 then
		return 404
	end
	if not msg.has_integrity then
		return 405
	end
	if msg.has_fingerprint or msg.has_software or msg.has_address then
		return 406
	end
	if msg.unknown_required then
		return 407
	end
	if not stun.matches_transaction(&raw[0], lltc, &msg.header.txid[0]) then
		return 408
	end

	// ------------------------------------------------------------------
	// Project fixtures: decode + byte-identical re-encode
	// ------------------------------------------------------------------
	// A: IPv4 response with XOR-MAPPED, SOFTWARE and FINGERPRINT
	local rt: isize = _roundtrip(vec.sapphire_ipv4_response(), &out[0], &msg, &raw[0])
	if rt ~= 60 then
		return 500
	end
	if msg.header.message_type ~= stun.MSG_BINDING_SUCCESS or msg.header.length ~= 40 then
		return 502
	end
	if msg.attribute_count ~= 3 then
		return 503
	end
	if not msg.has_address or not msg.address_xored or msg.address.port ~= 4444 then
		return 504
	end
	if msg.address.addr[0] ~= 203 or msg.address.addr[1] ~= 0 or msg.address.addr[2] ~= 113 or msg.address.addr[3] ~= 7 then
		return 505
	end
	if not msg.has_software or msg.software_length ~= 13 then
		return 506
	end
	if not _slice_eq(msg.software, 13, "sapphire-stun", 13) then
		return 507
	end
	if not msg.has_fingerprint or not msg.fingerprint_valid or msg.fingerprint ~= 0x4b3dc580 then
		return 508
	end
	i = 0
	while i < 12 do
		if msg.header.txid[i] ~= out[8 + i] then
			return 509
		end
		i += 1
	end
	if msg.header.txid[0] ~= 0x5a or msg.header.txid[1] ~= 0x1b or msg.header.txid[11] ~= 0xb5 then
		return 510
	end

	// B: IPv6 response, XOR-MAPPED only
	rt = _roundtrip(vec.sapphire_ipv6_response(), &out[0], &msg, &raw[0])
	if rt ~= 44 then
		return 520
	end
	if not msg.has_address or not msg.address_xored or msg.address.family ~= stun.FAMILY_IPV6 then
		return 522
	end
	if msg.address.port ~= 3478 then
		return 523
	end
	if _from_hex("20010db8000000000000000000000042", &exp[0]) ~= 16 then
		return 524
	end
	if not _bytes_eq(&msg.address.addr[0], &exp[0], 16) then
		return 525
	end
	if msg.has_fingerprint or msg.has_software then
		return 526
	end

	// C: error response, ERROR-CODE 400 "Bad Request"
	rt = _roundtrip(vec.sapphire_error_response(), &out[0], &msg, &raw[0])
	if rt ~= 40 then
		return 540
	end
	if msg.header.message_type ~= stun.MSG_BINDING_ERROR then
		return 542
	end
	if not stun.is_error_response(msg.header.message_type) then
		return 543
	end
	if not msg.has_error or msg.error_code ~= 400 then
		return 544
	end
	if not msg.has_reason or msg.reason_length ~= 11 then
		return 545
	end
	if not _slice_eq(msg.reason, 11, "Bad Request", 11) then
		return 546
	end
	if msg.has_address or msg.has_fingerprint then
		return 547
	end

	// D: request with USERNAME, SOFTWARE and FINGERPRINT
	rt = _roundtrip(vec.sapphire_request_username(), &out[0], &msg, &raw[0])
	if rt ~= 52 then
		return 560
	end
	if not stun.is_request(msg.header.message_type) then
		return 562
	end
	if not msg.has_username or msg.username_length ~= 9 then
		return 563
	end
	if not _slice_eq(msg.username, 9, "silphroad", 9) then
		return 564
	end
	if not msg.has_software or msg.software_length ~= 4 then
		return 565
	end
	if not _slice_eq(msg.software, 4, "stun", 4) then
		return 566
	end
	if not msg.has_fingerprint or not msg.fingerprint_valid or msg.fingerprint ~= 0xd66bda0b then
		return 567
	end
	if msg.has_address or msg.attribute_count ~= 3 then
		return 568
	end

	// E: MAPPED-ADDRESS only (un-XORed, RFC 3489 style)
	rt = _roundtrip(vec.sapphire_mapped_response(), &out[0], &msg, &raw[0])
	if rt ~= 32 then
		return 580
	end
	if not msg.has_address or msg.address_xored then
		return 582
	end
	if msg.address.family ~= stun.FAMILY_IPV4 or msg.address.port ~= 8080 then
		return 583
	end
	if msg.address.addr[0] ~= 192 or msg.address.addr[1] ~= 168 or msg.address.addr[2] ~= 1 or msg.address.addr[3] ~= 9 then
		return 584
	end
	if stun.decode_address(&raw[24], 8, &addr) ~= stun.OK then
		return 585
	end
	if addr.port ~= 8080 or addr.addr[0] ~= 192 or addr.addr[3] ~= 9 then
		return 586
	end

	// ------------------------------------------------------------------
	// Encoders: header, request, attributes, error code, fingerprint
	// ------------------------------------------------------------------
	if _from_hex("000100002112a442b7e7a701bc34d686fa87dfae", &raw[0]) ~= 20 then
		return 600
	end
	local wr: isize = stun.encode_binding_request(&out[0], 600, &txid[0])
	if wr ~= 20 then
		return 601
	end
	if not _bytes_eq(&out[0], &raw[0], 20) then
		return 602
	end
	if stun.init_header(&hdr, stun.MSG_BINDING_REQUEST, 0, &txid[0]) ~= stun.OK then
		return 603
	end
	if hdr.cookie ~= stun.MAGIC_COOKIE or hdr.length ~= 0 then
		return 604
	end
	if stun.encode_header(&out[0], 20, &hdr) ~= 20 then
		return 605
	end
	if not _bytes_eq(&out[0], &raw[0], 20) then
		return 606
	end
	if stun.encode_header(&out[0], 19, &hdr) ~= stun.ERR_BUFFER then
		return 607
	end
	hdr.cookie = 0x2112A443
	if stun.encode_header(&out[0], 20, &hdr) ~= stun.ERR_COOKIE then
		return 608
	end
	if stun.init_header(&hdr, 0xC001, 0, &txid[0]) ~= stun.ERR_TYPE then
		return 609
	end
	if stun.init_header(&hdr, stun.MSG_BINDING_REQUEST, 3, &txid[0]) ~= stun.ERR_LENGTH then
		return 610
	end
	if stun.init_header(nil, stun.MSG_BINDING_REQUEST, 0, &txid[0]) ~= stun.ERR_ARGUMENT then
		return 611
	end

	// generic attribute writer: USERNAME "silphroad" pads to 12 bytes
	local wa: isize = stun.encode_attr(&out[0], 600, stun.ATTR_USERNAME, "silphroad", 9)
	if wa ~= 16 then
		return 620
	end
	if out[0] ~= 0x00 or out[1] ~= 0x06 or out[2] ~= 0x00 or out[3] ~= 0x09 then
		return 621
	end
	if not _bytes_eq(&out[4], "silphroad", 9) then
		return 622
	end
	if out[13] ~= 0 or out[14] ~= 0 or out[15] ~= 0 then
		return 623
	end
	if stun.encode_attr(&out[0], 15, stun.ATTR_USERNAME, "silphroad", 9) ~= stun.ERR_BUFFER then
		return 624
	end
	if stun.encode_attr(&out[0], 600, stun.ATTR_USERNAME, nil, 1) ~= stun.ERR_ARGUMENT then
		return 625
	end
	// empty attribute value is legal
	if stun.encode_attr(&out[0], 600, stun.ATTR_USE_CANDIDATE, nil, 0) ~= 4 then
		return 626
	end
	if out[0] ~= 0x00 or out[1] ~= 0x25 or out[2] ~= 0 or out[3] ~= 0 then
		return 627
	end

	// ERROR-CODE attribute: 420 "Unknown Attribute"
	local we: isize = stun.encode_error_code(&out[0], 600, 420, "Unknown Attribute", 17)
	if we ~= 28 then
		return 630
	end
	if out[0] ~= 0x00 or out[1] ~= 0x09 or out[2] ~= 0x00 or out[3] ~= 0x15 then
		return 631
	end
	if out[4] ~= 0 or out[5] ~= 0 or out[6] ~= 4 or out[7] ~= 20 then
		return 632
	end
	if not _bytes_eq(&out[8], "Unknown Attribute", 17) then
		return 633
	end
	if out[25] ~= 0 or out[26] ~= 0 or out[27] ~= 0 then
		return 634
	end
	local code: u16 = 0
	if stun.decode_error_code(&out[4], 21, &code) ~= stun.OK then
		return 635
	end
	if code ~= 420 then
		return 636
	end
	if stun.encode_error_code(&out[0], 600, 200, nil, 0) ~= stun.ERR_ERROR_CODE then
		return 637
	end
	if stun.encode_error_code(&out[0], 600, 700, nil, 0) ~= stun.ERR_ERROR_CODE then
		return 638
	end
	if stun.encode_error_code(&out[0], 600, 699, nil, 0) ~= 8 then
		return 639
	end
	if stun.encode_error_code(&out[0], 600, 300, nil, 0) ~= 8 then
		return 640
	end
	if stun.encode_error_code(&out[0], 600, 420, nil, 4) ~= stun.ERR_ARGUMENT then
		return 641
	end
	if stun.encode_error_code(&out[0], 7, 420, nil, 0) ~= stun.ERR_BUFFER then
		return 642
	end

	// FINGERPRINT: capacity and framing rules
	if stun.encode_fingerprint(&out[0], 48, 47) ~= stun.ERR_LENGTH then
		return 650
	end
	if stun.encode_fingerprint(&out[0], 48, 46) ~= stun.ERR_LENGTH then
		return 651
	end
	if stun.encode_fingerprint(&out[0], 48, 24) ~= stun.ERR_LENGTH then
		return 652
	end
	if stun.encode_fingerprint(&out[0], 47, 48) ~= stun.ERR_BUFFER then
		return 653
	end
	if stun.encode_fingerprint(nil, 48, 48) ~= stun.ERR_ARGUMENT then
		return 654
	end

	// encode() rejects bad field combinations before writing any byte
	_fill(&out[0], 64, 0xAA)
	if _from_hex(vec.sapphire_ipv4_response(), &raw[0]) ~= 60 then
		return 660
	end
	if stun.decode(&raw[0], 60, &msg) ~= stun.OK then
		return 681
	end
	if stun.encode(&out[0], 59, &msg) ~= stun.ERR_BUFFER then
		return 661
	end
	if not _all_eq(&out[0], 64, 0xAA) then
		return 662
	end
	msg.has_username = true
	msg.username = "x"
	msg.username_length = 513
	if stun.encode(&out[0], 600, &msg) ~= stun.ERR_ATTRIBUTE then
		return 663
	end
	if not _all_eq(&out[0], 64, 0xAA) then
		return 664
	end
	msg.has_username = false
	msg.has_software = true
	msg.software = "x"
	msg.software_length = ~(0 as usize)
	if stun.encode(&out[0], 600, &msg) ~= stun.ERR_LENGTH then return 201 end
	msg.has_software = false
	msg.has_error = true
	msg.error_code = 400
	msg.has_reason = true
	msg.reason = "x"
	msg.reason_length = ~(0 as usize)
	if stun.encode(&out[0], 600, &msg) ~= stun.ERR_LENGTH then return 202 end
	if stun.encode_error_code(&out[0], 600, 400, "x", 65532) ~= stun.ERR_LENGTH then return 203 end
	msg.has_reason = false
	msg.error_code = 200
	if stun.encode(&out[0], 600, &msg) ~= stun.ERR_ERROR_CODE then
		return 665
	end
	if not _all_eq(&out[0], 64, 0xAA) then
		return 666
	end
	msg.has_error = false
	msg.address.family = 9
	if stun.encode(&out[0], 600, &msg) ~= stun.ERR_ADDRESS then
		return 667
	end
	msg.address.family = stun.FAMILY_IPV4
	msg.header.cookie = 0x2112A443
	if stun.encode(&out[0], 600, &msg) ~= stun.ERR_COOKIE then
		return 668
	end
	if stun.encode(nil, 600, &msg) ~= stun.ERR_ARGUMENT then
		return 669
	end
	if stun.encode(&out[0], 600, nil) ~= stun.ERR_ARGUMENT then
		return 670
	end
	if stun.encode_binding_response(&out[0], 600, &txid[0], nil) ~= stun.ERR_ARGUMENT then
		return 671
	end
	addr.family = 7
	if stun.encode_binding_response(&out[0], 600, &txid[0], &addr) ~= stun.ERR_ADDRESS then
		return 672
	end
	if stun.encode_binding_request(&out[0], 19, &txid[0]) ~= stun.ERR_BUFFER then
		return 673
	end
	if stun.encode_binding_request(&out[0], 600, nil) ~= stun.ERR_ARGUMENT then
		return 674
	end
	if stun.encode_mapped(nil, 600, &addr) ~= stun.ERR_ARGUMENT then
		return 675
	end
	if stun.encode_xor_mapped(&out[0], 600, &addr, nil) ~= stun.ERR_ARGUMENT then
		return 676
	end
	// a MAPPED-ADDRESS encode needs 12 bytes for IPv4, 24 for IPv6
	addr.family = stun.FAMILY_IPV4
	addr.port = 1
	i = 0
	while i < 16 do
		addr.addr[i] = 0
		i += 1
	end
	addr.addr[0] = 10
	if stun.encode_mapped(&out[0], 11, &addr) ~= stun.ERR_BUFFER then
		return 677
	end
	if stun.encode_mapped(&out[0], 12, &addr) ~= 12 then
		return 678
	end
	addr.family = stun.FAMILY_IPV6
	if stun.encode_mapped(&out[0], 23, &addr) ~= stun.ERR_BUFFER then
		return 679
	end
	if stun.encode_mapped(&out[0], 24, &addr) ~= 24 then
		return 680
	end

	// ------------------------------------------------------------------
	// Malformed input rejection
	// ------------------------------------------------------------------
	// short header
	if _from_hex("000100582112a442", &raw[0]) ~= 8 then
		return 700
	end
	if stun.decode_header(&raw[0], 0, &hdr) ~= stun.ERR_HEADER then
		return 701
	end
	if stun.decode_header(&raw[0], 19, &hdr) ~= stun.ERR_HEADER then
		return 702
	end
	if stun.decode_header(&raw[0], 20, &hdr) ~= stun.ERR_LENGTH then
		return 703
	end
	if stun.decode_header(nil, 20, &hdr) ~= stun.ERR_ARGUMENT then
		return 704
	end
	if stun.decode_header(&raw[0], 20, nil) ~= stun.ERR_ARGUMENT then
		return 705
	end
	if stun.decode(&raw[0], 20, nil) ~= stun.ERR_ARGUMENT then
		return 706
	end
	// unaligned body length
	if _from_hex("000100032112a442b7e7a701bc34d686fa87dfae", &raw[0]) ~= 20 then
		return 710
	end
	if stun.decode_header(&raw[0], 20, &hdr) ~= stun.ERR_LENGTH then
		return 711
	end
	// reserved message type bits
	if _from_hex("c00100002112a442b7e7a701bc34d686fa87dfae", &raw[0]) ~= 20 then
		return 720
	end
	if stun.decode_header(&raw[0], 20, &hdr) ~= stun.ERR_TYPE then
		return 721
	end
	if stun.decode(&raw[0], 20, &msg) ~= stun.ERR_TYPE then
		return 722
	end
	// wrong magic cookie
	if _from_hex("000100002112a443b7e7a701bc34d686fa87dfae", &raw[0]) ~= 20 then
		return 730
	end
	if stun.decode_header(&raw[0], 20, &hdr) ~= stun.ERR_COOKIE then
		return 731
	end
	// declared body longer than the buffer
	if _from_hex(vec.rfc5769_request(), &raw[0]) ~= 108 then
		return 740
	end
	if stun.decode(&raw[0], 104, &msg) ~= stun.ERR_LENGTH then
		return 741
	end
	if stun.attr_iter_init(&raw[0], 104, &iter) ~= stun.ERR_LENGTH then
		return 742
	end
	// attribute value overruns the message body
	if _from_hex("000100042112a442b7e7a701bc34d686fa87dfae00060004", &raw[0]) ~= 24 then
		return 750
	end
	if stun.decode(&raw[0], 24, &msg) ~= stun.ERR_ATTRIBUTE then
		return 751
	end
	if stun.attr_iter_init(&raw[0], 24, &iter) ~= stun.OK then
		return 752
	end
	if stun.attr_next(&iter, &attr) ~= stun.ERR_ATTRIBUTE then
		return 753
	end
	// XOR-MAPPED-ADDRESS with a 4-byte value
	if _from_hex("000100082112a442b7e7a701bc34d686fa87dfae002000040001a147", &raw[0]) ~= 28 then
		return 760
	end
	if stun.decode(&raw[0], 28, &msg) ~= stun.ERR_ADDRESS then
		return 761
	end
	// unknown address family
	if _from_hex("0001000c2112a442b7e7a701bc34d686fa87dfae002000080003a147e112a643", &raw[0]) ~= 32 then
		return 770
	end
	if stun.decode(&raw[0], 32, &msg) ~= stun.ERR_ADDRESS then
		return 771
	end
	// IPv6 family with an IPv4-sized value
	if _from_hex("0001000c2112a442b7e7a701bc34d686fa87dfae002000080002a147e112a643", &raw[0]) ~= 32 then
		return 772
	end
	if stun.decode(&raw[0], 32, &msg) ~= stun.ERR_ADDRESS then
		return 773
	end
	if stun.decode_xor_address(&raw[24], 8, &txid[0], &addr) ~= stun.ERR_ADDRESS then
		return 774
	end
	if stun.decode_xor_address(&raw[24], 8, nil, &addr) ~= stun.ERR_ARGUMENT then
		return 775
	end
	// ERROR-CODE with class 2, reserved bits set, and number > 99
	if _from_hex("000100082112a442b7e7a701bc34d686fa87dfae0009000400020214", &raw[0]) ~= 28 then
		return 780
	end
	if stun.decode(&raw[0], 28, &msg) ~= stun.ERR_ERROR_CODE then
		return 781
	end
	if _from_hex("000100082112a442b7e7a701bc34d686fa87dfae0009000400010c14", &raw[0]) ~= 28 then
		return 782
	end
	if stun.decode(&raw[0], 28, &msg) ~= stun.ERR_ERROR_CODE then
		return 783
	end
	if _from_hex("000100082112a442b7e7a701bc34d686fa87dfae0009000400000464", &raw[0]) ~= 28 then
		return 784
	end
	if stun.decode(&raw[0], 28, &msg) ~= stun.ERR_ERROR_CODE then
		return 785
	end
	if _from_hex("000100082112a442b7e7a701bc34d686fa87dfae0009000300041400", &raw[0]) ~= 28 then
		return 786
	end
	if stun.decode(&raw[0], 28, &msg) ~= stun.ERR_ERROR_CODE then
		return 787
	end
	// MESSAGE-INTEGRITY with a 16-byte value
	if _from_hex("000100142112a442b7e7a701bc34d686fa87dfae0008001000000000000000000000000000000000", &raw[0]) ~= 40 then
		return 790
	end
	if stun.decode(&raw[0], 40, &msg) ~= stun.ERR_ATTRIBUTE then
		return 791
	end

	// comprehension-required unknown attribute is flagged, optional is ignored
	if _from_hex("000100042112a442b7e7a701bc34d686fa87dfae00330000", &raw[0]) ~= 24 then
		return 800
	end
	if stun.decode(&raw[0], 24, &msg) ~= stun.OK then
		return 801
	end
	if not msg.unknown_required or msg.attribute_count ~= 1 then
		return 802
	end
	if _from_hex("000100042112a442b7e7a701bc34d686fa87dfae80330000", &raw[0]) ~= 24 then
		return 803
	end
	if stun.decode(&raw[0], 24, &msg) ~= stun.OK then
		return 804
	end
	if msg.unknown_required then
		return 805
	end

	// FINGERPRINT integrity and position
	if _from_hex(vec.rfc5769_ipv4_response(), &raw[0]) ~= 80 then
		return 810
	end
	raw[79] = raw[79] ^ 0x01
	if stun.decode(&raw[0], 80, &msg) ~= stun.ERR_FINGERPRINT then
		return 811
	end
	if _from_hex(vec.sapphire_ipv4_response(), &raw[0]) ~= 60 then
		return 812
	end
	// FINGERPRINT that is not the last attribute
	raw[2] = 0x00
	raw[3] = 0x2c
	raw[60] = 0x00
	raw[61] = 0x25
	raw[62] = 0x00
	raw[63] = 0x00
	if stun.decode(&raw[0], 64, &msg) ~= stun.ERR_FINGERPRINT then
		return 813
	end
	// FINGERPRINT with a 3-byte value
	if _from_hex("000100082112a442b7e7a701bc34d686fa87dfae80280003c8fb0b00", &raw[0]) ~= 28 then
		return 814
	end
	if stun.decode(&raw[0], 28, &msg) ~= stun.ERR_FINGERPRINT then
		return 815
	end
	// XOR-MAPPED-ADDRESS wins over MAPPED-ADDRESS in either order
	addr.family = stun.FAMILY_IPV4
	addr.port = 1111
	addr.addr[0] = 10
	addr.addr[1] = 0
	addr.addr[2] = 0
	addr.addr[3] = 1
	if stun.init_header(&hdr, stun.MSG_BINDING_SUCCESS, 24, &txid[0]) ~= stun.OK then
		return 830
	end
	if stun.encode_header(&raw[0], 600, &hdr) ~= 20 then
		return 831
	end
	if stun.encode_mapped(&raw[20], 580, &addr) ~= 12 then
		return 832
	end
	addr.port = 2222
	addr.addr[3] = 2
	if stun.encode_xor_mapped(&raw[32], 568, &addr, &txid[0]) ~= 12 then
		return 833
	end
	if stun.decode(&raw[0], 44, &msg) ~= stun.OK then
		return 834
	end
	if not msg.has_address or not msg.address_xored then
		return 835
	end
	if msg.address.port ~= 2222 or msg.address.addr[3] ~= 2 or msg.attribute_count ~= 2 then
		return 836
	end
	// reversed order: XOR-MAPPED-ADDRESS first, MAPPED-ADDRESS second
	if stun.encode_xor_mapped(&raw[20], 580, &addr, &txid[0]) ~= 12 then
		return 837
	end
	addr.port = 3333
	addr.addr[3] = 3
	if stun.encode_mapped(&raw[32], 568, &addr) ~= 12 then
		return 838
	end
	if stun.decode(&raw[0], 44, &msg) ~= stun.OK then
		return 839
	end
	if not msg.address_xored or msg.address.port ~= 2222 or msg.address.addr[3] ~= 2 then
		return 840
	end

	// USERNAME longer than 512 bytes is rejected on decode; 512 bytes is accepted
	if stun.init_header(&hdr, stun.MSG_BINDING_REQUEST, 520, &txid[0]) ~= stun.OK then
		return 820
	end
	if stun.encode_header(&raw[0], 600, &hdr) ~= 20 then
		return 821
	end
	_fill(&raw[20], 520, 0x41)
	raw[20] = 0x00
	raw[21] = 0x06
	raw[22] = 0x02
	raw[23] = 0x01
	if stun.decode(&raw[0], 540, &msg) ~= stun.ERR_ATTRIBUTE then
		return 822
	end
	raw[2] = 0x02
	raw[3] = 0x04
	raw[23] = 0x00
	if stun.decode(&raw[0], 536, &msg) ~= stun.OK then
		return 823
	end
	if not msg.has_username or msg.username_length ~= 512 then
		return 824
	end
	if msg.attribute_count ~= 1 then
		return 841
	end
	// the encoder enforces the same limit
	msg.username_length = 513
	if stun.encode(&out[0], 600, &msg) ~= stun.ERR_ATTRIBUTE then
		return 842
	end

	// ------------------------------------------------------------------
	// Transaction matching
	// ------------------------------------------------------------------
	// RFC 5769 request <-> both responses share transaction b7e7...dfae
	if _from_hex(vec.rfc5769_request(), &raw[0]) ~= 108 then
		return 900
	end
	if _from_hex(vec.rfc5769_ipv4_response(), &out[0]) ~= 80 then
		return 901
	end
	if not stun.matches_response(&raw[0], 108, &out[0], 80) then
		return 902
	end
	if _from_hex(vec.rfc5769_ipv6_response(), &out[0]) ~= 92 then
		return 903
	end
	if not stun.matches_response(&raw[0], 108, &out[0], 92) then
		return 904
	end
	// reversed roles must not match
	if stun.matches_response(&out[0], 92, &raw[0], 108) then
		return 905
	end
	// a response never matches another response
	if _from_hex(vec.rfc5769_ipv4_response(), &out[0]) ~= 80 then
		return 906
	end
	if stun.matches_response(&out[0], 80, &raw[0], 108) then
		return 907
	end
	if stun.matches_response(&out[0], 80, &out[0], 80) then
		return 908
	end
	// mismatched transaction ID
	if _from_hex(vec.sapphire_ipv4_response(), &out[0]) ~= 60 then
		return 910
	end
	if stun.matches_response(&raw[0], 108, &out[0], 60) then
		return 911
	end
	// matching request/response pair built by our own encoders
	if stun.init_header(&hdr, stun.MSG_BINDING_REQUEST, 0, &txid[0]) ~= stun.OK then
		return 920
	end
	if stun.encode_header(&raw[0], 600, &hdr) ~= 20 then
		return 921
	end
	addr.family = stun.FAMILY_IPV6
	addr.port = 1234
	i = 0
	while i < 16 do
		addr.addr[i] = i as u8
		i += 1
	end
	if stun.encode_binding_response(&out[0], 600, &txid[0], &addr) ~= 44 then
		return 922
	end
	if not stun.matches_response(&raw[0], 20, &out[0], 44) then
		return 923
	end
	// same method encoded with a higher method number (0x123) matches, 0x122 does not
	if _from_hex("044300002112a442b7e7a701bc34d686fa87dfae", &raw[0]) ~= 20 then
		return 930
	end
	if _from_hex("055300002112a442b7e7a701bc34d686fa87dfae", &out[0]) ~= 20 then
		return 931
	end
	if stun.method_of(0x0443) ~= 0x123 then
		return 932
	end
	if not stun.matches_response(&raw[0], 20, &out[0], 20) then
		return 933
	end
	if _from_hex("055200002112a442b7e7a701bc34d686fa87dfae", &out[0]) ~= 20 then
		return 934
	end
	if stun.method_of(0x0552) ~= 0x122 then
		return 935
	end
	if stun.matches_response(&raw[0], 20, &out[0], 20) then
		return 936
	end
	// indication, not a request
	if _from_hex("001100002112a442b7e7a701bc34d686fa87dfae", &raw[0]) ~= 20 then
		return 940
	end
	if not stun.is_indication(0x0011) then
		return 941
	end
	if stun.matches_response(&raw[0], 20, &out[0], 20) then
		return 942
	end
	if stun.txid_equal(nil, &txid[0]) then
		return 943
	end
	return 0
end

end
HYDRO

"$HYDRO" compile --reproducible "$TMP/driver.hydro" -I "$TMP" -o "$TMP/driver.asm"
"$HYDRO" check "$TMP/driver.hydro" -I "$TMP"

gen_driver() {
	local drv_path="$1" out_path="$2"
	cat > "$out_path" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/net/stun.asm" as stun
import "std/hash/crc32.asm" as crc32
import "$drv_path" as driver
import "$TMP/stun_vectors.asm" as vec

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

emit crc32.rodata
emit crc32.text
emit stun.text
emit vec.text
emit vec.rodata
emit driver.text
emit driver.rodata

_text_end:
align 4096
_mem_end:
EOF
}

gen_driver "$TMP/driver.asm" "$TMP/root.asm"

# Exit statuses are 8-bit, so an id N is observed as N mod 256; list every
# driver check that could have produced the observed status.
report_check_ids() {
	local rc="$1" cand
	for cand in "$rc" $((rc + 256)) $((rc + 512)) $((rc + 768)) $((rc + 1024)) $((rc + 1280)); do
		grep -nE "^[[:space:]]*return ${cand}$" "$TMP/driver.hydro" || true
	done
}

"$SAPPHIRE" build --target sysv_x64 "$TMP/root.asm" -o "$TMP/stun_x64"
chmod +x "$TMP/stun_x64"
set +e
run_x64 "$TMP/stun_x64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 0 ]; then
	echo "FAIL: sysv_x64 runtime harness returned $rc_x64 (8-bit status; candidate checks below)"
	report_check_ids "$rc_x64"
	exit 1
fi
echo "PASS: sysv_x64 runtime (RFC 5769 vectors, fixtures, encoders, malformed input, transaction matching)."

"$SAPPHIRE" build --target aapcs64 "$TMP/root.asm" -o "$TMP/stun_a64"
chmod +x "$TMP/stun_a64"
set +e
run_a64 "$TMP/stun_a64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 0 ]; then
	echo "FAIL: aapcs64 runtime harness returned $rc_a64 (8-bit status; candidate checks below)"
	report_check_ids "$rc_a64"
	exit 1
fi
echo "PASS: aapcs64 runtime (RFC 5769 vectors, fixtures, encoders, malformed input, transaction matching)."

echo "ALL TESTS PASSED: tests/test_std_stun.sh"
