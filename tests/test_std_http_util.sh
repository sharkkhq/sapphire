#!/usr/bin/env bash
# tests/test_std_http_util.sh — Dual-Arch Layer 1 HTTP utilities suite
# (std/net/http_util.hydro + compiled std/net/http_util.hydro)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_http_util.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_http_util.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/net/http_util.hydro" as http_util
EOF

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' std/net/http_util.hydro | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/net/http_util.hydro contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/net/http_util.hydro | grep -qE 'abi\.s5|\br15\b|\bx28\b|\bx18\b'; then
	echo "FAIL: std/net/http_util.hydro touches reserved pin/platform register"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64; Layer 1 freestanding & pin-safe."

echo "=== 2. Strict Contracts / Pin-Safe / Lint / Fmt Check (sysv_x64 & aapcs64) ==="
check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/net/http_util.hydro 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: strict check did not report 0 violated, 0 unproven, 0 findings on both targets"
	exit 1
fi
"$HYDRO" check std/net/http_util.hydro >/dev/null
echo "PASS: sysv_x64 & aapcs64 contracts proven with 0 violated, 0 unproven, 0 findings."

echo "=== 3. Dual-arch runtime tests ==="
cat > "$TMP/test_logic.hydro" <<'EOF'
module_version 1, 0, 0

import "std/net/http_util.hydro" as http_util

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

	function _slen(s: *const u8): usize
		local i: usize = 0
		while s[i] ~= 0 do
			i += 1
		end
		return i
	end

	function _out_eq(dst: *const u8, n: isize, lit: *const u8): bool
		if n < 0 then
			return false
		end
		local ll: usize = _slen(lit)
		if (n as usize) ~= ll then
			return false
		end
		return _eq(dst, lit, ll)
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

	// ---- Cookie Jar helpers ----

	function _store(jar: *http_util.CookieJar, hdr: *const u8, host: *const u8, rpath: *const u8, now: i64): bool
		return http_util.cookie_store(jar, hdr, _slen(hdr), host, _slen(host), rpath, _slen(rpath), now)
	end

	function _fmt_eq(jar: *const http_util.CookieJar, host: *const u8, path: *const u8, is_https: bool, now: i64, exp: *const u8): bool
		local buf: [1024]u8
		local n: isize = http_util.cookie_format(jar, host, _slen(host), path, _slen(path), is_https, now, &buf[0], 1024)
		if n < 0 then
			return false
		end
		local el: usize = _slen(exp)
		if (n as usize) ~= el then
			return false
		end
		return _eq(&buf[0], exp, el)
	end

	function _test_cookies(): u64
		local jar: http_util.CookieJar
		http_util.cookie_jar_init(&jar)
		if jar.count ~= 0 then
			return 101
		end

		// Store basic cookie
		if not _store(&jar, "session=abc123; Path=/; HttpOnly", "example.com", "/index.html", 1000) then
			return 102
		end
		if jar.count ~= 1 then
			return 103
		end
		if not _fmt_eq(&jar, "example.com", "/", false, 1000, "session=abc123") then
			return 104
		end
		if not _fmt_eq(&jar, "example.com", "/index.html", false, 1000, "session=abc123") then
			return 105
		end

		// Malformed / injection rejected
		if _store(&jar, "missing_equals", "example.com", "/", 1000) then
			return 106
		end
		if _store(&jar, "=badvalue", "example.com", "/", 1000) then
			return 107
		end
		if _store(&jar, "evil=1\r\nX-Inject: yes", "example.com", "/", 1000) then
			return 108
		end
		if jar.count ~= 1 then
			return 109
		end

		// Replace existing (name, domain, path)
		if not _store(&jar, "session=newval; Path=/; HttpOnly", "example.com", "/", 1000) then
			return 110
		end
		if jar.count ~= 1 then
			return 111
		end
		if not _fmt_eq(&jar, "example.com", "/", false, 1000, "session=newval") then
			return 112
		end

		// Domain attribute: leading dot stripped, suffix match
		if not _store(&jar, "lang=en; Domain=.example.com; Path=/", "example.com", "/", 1000) then
			return 113
		end
		if jar.count ~= 2 then
			return 114
		end
		if jar.cookies[1].domain_len ~= 11 or jar.cookies[1].domain[0] ~= 101 then
			return 115
		end
		if not _fmt_eq(&jar, "example.com", "/", false, 1000, "session=newval; lang=en") then
			return 116
		end
		if not _fmt_eq(&jar, "sub.example.com", "/", false, 1000, "lang=en") then
			return 117
		end
		if _fmt_eq(&jar, "notexample.com", "/", false, 1000, "lang=en") then
			return 118
		end

		// Cross-domain rejection (unrelated and non-dot-boundary suffix)
		if _store(&jar, "evil=1; Domain=evil.com; Path=/", "example.com", "/", 1000) then
			return 119
		end
		if _store(&jar, "bad=1; Domain=notexample.com; Path=/", "example.com", "/", 1000) then
			return 120
		end
		if jar.count ~= 2 then
			return 121
		end

		// Domain attribute case-insensitive normalization
		if not _store(&jar, "deep=1; Domain=EXAMPLE.COM; Path=/", "example.com", "/", 1000) then
			return 122
		end
		if jar.count ~= 3 then
			return 123
		end
		if jar.cookies[2].domain_len ~= 11 or jar.cookies[2].domain[0] ~= 101 then
			return 124
		end
		if not _fmt_eq(&jar, "sub.example.com", "/", false, 1000, "lang=en; deep=1") then
			return 125
		end

		// Max-Age=0 evicts existing cookie
		if not _store(&jar, "session=newval; Path=/; Max-Age=0; HttpOnly", "example.com", "/", 1000) then
			return 126
		end
		if jar.count ~= 2 then
			return 127
		end
		if not _fmt_eq(&jar, "example.com", "/", false, 1000, "lang=en; deep=1") then
			return 128
		end
		// Deleting a missing cookie succeeds without changing count
		if not _store(&jar, "ghost=1; Path=/; Max-Age=0", "example.com", "/", 1000) then
			return 129
		end
		if jar.count ~= 2 then
			return 130
		end
		// Negative Max-Age evicts
		if not _store(&jar, "deep=1; Domain=example.com; Path=/; Max-Age=-1", "example.com", "/", 1000) then
			return 131
		end
		if jar.count ~= 1 then
			return 132
		end

		// Max-Age positive expiry boundary
		local exp_jar: http_util.CookieJar
		http_util.cookie_jar_init(&exp_jar)
		if not _store(&exp_jar, "temp=1; Path=/; Max-Age=10", "example.com", "/", 1000) then
			return 133
		end
		if not _fmt_eq(&exp_jar, "example.com", "/", false, 1009, "temp=1") then
			return 134
		end
		if not _fmt_eq(&exp_jar, "example.com", "/", false, 1010, "") then
			return 135
		end
		if not _fmt_eq(&exp_jar, "example.com", "/", false, 1011, "") then
			return 136
		end

		// Secure flag enforced over HTTP vs HTTPS
		local sec_jar: http_util.CookieJar
		http_util.cookie_jar_init(&sec_jar)
		if not _store(&sec_jar, "sec=1; Path=/; Secure", "example.com", "/", 1000) then
			return 137
		end
		if not _fmt_eq(&sec_jar, "example.com", "/", false, 1000, "") then
			return 138
		end
		if not _fmt_eq(&sec_jar, "example.com", "/", true, 1000, "sec=1") then
			return 139
		end

		// Path prefix matching and default path
		local pj: http_util.CookieJar
		http_util.cookie_jar_init(&pj)
		if not _store(&pj, "p=1; Path=/app", "example.com", "/app/page", 1000) then
			return 140
		end
		if not _store(&pj, "d=1", "example.com", "/a/b/c", 1000) then
			return 141
		end
		if pj.cookies[1].path_len ~= 4 or pj.cookies[1].path[0] ~= 47 or pj.cookies[1].path[1] ~= 97 or pj.cookies[1].path[2] ~= 47 or pj.cookies[1].path[3] ~= 98 then
			return 142
		end
		if not _fmt_eq(&pj, "example.com", "/app", false, 1000, "p=1") then
			return 143
		end
		if not _fmt_eq(&pj, "example.com", "/app/page", false, 1000, "p=1") then
			return 144
		end
		if not _fmt_eq(&pj, "example.com", "/application", false, 1000, "") then
			return 145
		end
		if not _fmt_eq(&pj, "example.com", "/apple", false, 1000, "") then
			return 146
		end
		if not _fmt_eq(&pj, "example.com", "/", false, 1000, "") then
			return 147
		end
		if not _fmt_eq(&pj, "example.com", "/a/b/d", false, 1000, "d=1") then
			return 148
		end
		if not _fmt_eq(&pj, "example.com", "/a/bc", false, 1000, "") then
			return 149
		end
		if not _fmt_eq(&pj, "example.com", "/a/x", false, 1000, "") then
			return 150
		end
		if not _fmt_eq(&pj, "example.com", "/a/b", false, 1000, "d=1") then
			return 151
		end

		// Multiple cookies formatting + '=' in value + re-init
		local mj: http_util.CookieJar
		http_util.cookie_jar_init(&mj)
		if not _store(&mj, "a=1; Path=/", "example.com", "/", 1000) then
			return 152
		end
		if not _store(&mj, "b=2; Path=/", "example.com", "/", 1000) then
			return 153
		end
		if not _fmt_eq(&mj, "example.com", "/", false, 1000, "a=1; b=2") then
			return 154
		end
		if not _store(&mj, "tok=abc=def; Path=/", "example.com", "/", 1000) then
			return 155
		end
		if not _fmt_eq(&mj, "example.com", "/", false, 1000, "a=1; b=2; tok=abc=def") then
			return 156
		end
		local tiny: [8]u8
		local tn: isize = http_util.cookie_format(&mj, "example.com", 11, "/", 1, false, 1000, &tiny[0], 4)
		if tn >= 0 then
			return 157
		end
		http_util.cookie_jar_init(&mj)
		if mj.count ~= 0 or not _fmt_eq(&mj, "example.com", "/", false, 1000, "") then
			return 158
		end
		return 0
	end

	function _test_auth(): u64
		local buf: [512]u8
		local small: [16]u8
		local n: isize = http_util.build_basic_auth("Aladdin", 7, "open sesame", 11, &buf[0], 512)
		if n ~= 34 then
			return 201
		end
		if not _out_eq(&buf[0], n, "Basic QWxhZGRpbjpvcGVuIHNlc2FtZQ==") then
			return 202
		end
		if http_util.build_basic_auth("Aladdin", 7, "open sesame", 11, &small[0], 10) >= 0 then
			return 203
		end
		if http_util.build_basic_auth("Ala\r\ndin", 8, "x", 1, &buf[0], 512) >= 0 then
			return 204
		end
		if http_util.build_basic_auth("a", 1, "p\nq", 3, &buf[0], 512) >= 0 then
			return 205
		end

		n = http_util.build_bearer_auth("mF_9.B5f-4.1JqM", 15, &buf[0], 512)
		if n ~= 22 then
			return 206
		end
		if not _out_eq(&buf[0], n, "Bearer mF_9.B5f-4.1JqM") then
			return 207
		end
		if http_util.build_bearer_auth("abc\r\nX: 1", 9, &buf[0], 512) >= 0 then
			return 208
		end
		if http_util.build_bearer_auth("ab\ncd", 5, &buf[0], 512) >= 0 then
			return 209
		end
		if http_util.build_bearer_auth("", 0, &buf[0], 512) >= 0 then
			return 210
		end
		if http_util.build_bearer_auth("token", 5, &small[0], 10) >= 0 then
			return 211
		end
		return 0
	end

	function _test_multipart(): u64
		local mb: http_util.MultipartBuilder
		local wire: [1024]u8
		local exp: [512]u8
		local boundary: *const u8 = "----SapphireBoundary7d91"
		local bl: usize = _slen(boundary)
		if bl ~= 24 then
			return 300
		end
		if not http_util.multipart_init(&mb, boundary, bl, &wire[0], 1024) then
			return 301
		end
		if http_util.multipart_init(&mb, "", 0, &wire[0], 1024) then
			return 302
		end
		if http_util.multipart_init(&mb, "bad\r\n", 5, &wire[0], 1024) then
			return 303
		end
		if not http_util.multipart_init(&mb, boundary, bl, &wire[0], 1024) then
			return 304
		end
		if not http_util.multipart_add_field(&mb, "username", 8, "alice", 5) then
			return 305
		end
		if not http_util.multipart_add_field(&mb, "note", 4, "hello world", 11) then
			return 306
		end
		if not http_util.multipart_add_file(&mb, "upload", 6, "hello.txt", 9, "text/plain", 10, "Hello file!", 11) then
			return 307
		end
		local total: isize = http_util.multipart_finish(&mb)
		if total ~= 342 then
			return 308
		end
		local el: usize = _from_hex("2d2d2d2d2d2d5361707068697265426f756e64617279376439310d0a436f6e74656e742d446973706f736974696f6e3a20666f726d2d646174613b206e616d653d22757365726e616d65220d0a0d0a616c6963650d0a2d2d2d2d2d2d5361707068697265426f756e64617279376439310d0a436f6e74656e742d446973706f736974696f6e3a20666f726d2d646174613b206e616d653d226e6f7465220d0a0d0a68656c6c6f20776f726c640d0a2d2d2d2d2d2d5361707068697265426f756e64617279376439310d0a436f6e74656e742d446973706f736974696f6e3a20666f726d2d646174613b206e616d653d2275706c6f6164223b2066696c656e616d653d2268656c6c6f2e747874220d0a436f6e74656e742d547970653a20746578742f706c61696e0d0a0d0a48656c6c6f2066696c65210d0a2d2d2d2d2d2d5361707068697265426f756e64617279376439312d2d0d0a", &exp[0])
		if el ~= 342 then
			return 309
		end
		if not _eq(&wire[0], &exp[0], el) then
			return 310
		end

		local ct: [128]u8
		local ctn: isize = http_util.multipart_content_type(&mb, &ct[0], 128)
		if not _out_eq(&ct[0], ctn, "multipart/form-data; boundary=----SapphireBoundary7d91") then
			return 311
		end
		local ctn_small: isize = http_util.multipart_content_type(&mb, &ct[0], 10)
		if ctn_small >= 0 then
			return 312
		end

		// Capacity overflow is atomic (rollback) and fails cleanly
		local mb2: http_util.MultipartBuilder
		local small: [16]u8
		if not http_util.multipart_init(&mb2, boundary, bl, &small[0], 10) then
			return 313
		end
		if http_util.multipart_add_field(&mb2, "a", 1, "b", 1) then
			return 314
		end
		if mb2.len ~= 0 then
			return 315
		end
		if http_util.multipart_finish(&mb2) >= 0 then
			return 316
		end
		if http_util.multipart_add_field(&mb, "bad\r\nX", 6, "v", 1) then
			return 317
		end
		return 0
	end

	function _test_alt_svc(): u64
		local a: http_util.AltSvc
		local hdr: *const u8 = "h3=\":443\"; ma=2592000, h3-29=\":443\""
		if not http_util.parse_alt_svc(hdr, _slen(hdr), "h3", 2, &a) then
			return 401
		end
		if a.proto_len ~= 2 or not _eq(&a.proto[0], "h3", 2) then
			return 402
		end
		if a.host_len ~= 0 or a.port ~= 443 or a.max_age ~= 2592000 then
			return 403
		end

		hdr = "h3=\"quic.example.com:8443\"; ma=60"
		if not http_util.parse_alt_svc(hdr, _slen(hdr), "h3", 2, &a) then
			return 404
		end
		if a.host_len ~= 16 or not _eq(&a.host[0], "quic.example.com", 16) then
			return 405
		end
		if a.port ~= 8443 or a.max_age ~= 60 then
			return 406
		end

		hdr = "h3-29=\":443\"; ma=10, h3=\"alt.example.com:443\"; ma=30"
		if not http_util.parse_alt_svc(hdr, _slen(hdr), "h3", 2, &a) then
			return 407
		end
		if a.proto_len ~= 2 or not _eq(&a.proto[0], "h3", 2) then
			return 408
		end
		if a.host_len ~= 15 or not _eq(&a.host[0], "alt.example.com", 15) then
			return 409
		end
		if a.port ~= 443 or a.max_age ~= 30 then
			return 410
		end

		hdr = "h3=\"alt.example.com:8443\"; ma=3600"
		if not http_util.parse_alt_svc(hdr, _slen(hdr), "h3", 2, &a) then
			return 411
		end
		if a.host_len ~= 15 or a.port ~= 8443 or a.max_age ~= 3600 then
			return 412
		end

		hdr = "h3=\":443\"; ma=12, h3-29=\"quic.example.com:8443\"; ma=20"
		if not http_util.parse_alt_svc(hdr, _slen(hdr), "h3-29", 5, &a) then
			return 413
		end
		if a.proto_len ~= 5 or not _eq(&a.proto[0], "h3-29", 5) then
			return 414
		end
		if a.host_len ~= 16 or a.port ~= 8443 or a.max_age ~= 20 then
			return 415
		end

		hdr = "clear"
		if http_util.parse_alt_svc(hdr, _slen(hdr), "h3", 2, &a) then
			return 416
		end
		hdr = "h3=\":443\"; ma=2592000"
		if http_util.parse_alt_svc(hdr, _slen(hdr), "h2", 2, &a) then
			return 417
		end
		hdr = "h3=\":0\""
		if http_util.parse_alt_svc(hdr, _slen(hdr), "h3", 2, &a) then
			return 418
		end
		hdr = "h3=\":70000\""
		if http_util.parse_alt_svc(hdr, _slen(hdr), "h3", 2, &a) then
			return 419
		end
		hdr = "h3=\"example.com\""
		if http_util.parse_alt_svc(hdr, _slen(hdr), "h3", 2, &a) then
			return 420
		end
		return 0
	end

	function _decode_check(enc_id: u32, hex: *const u8, payload: *const u8, payload_len: usize): bool
		local src: [512]u8
		local dst: [512]u8
		local slen: usize = _from_hex(hex, &src[0])
		local n: isize = http_util.decompress_body(enc_id, &src[0], slen, &dst[0], 512)
		if n < 0 then
			return false
		end
		if (n as usize) ~= payload_len then
			return false
		end
		return _eq(&dst[0], payload, payload_len)
	end

	function _test_encoding(): u64
		if http_util.parse_content_encoding("gzip", 4) ~= http_util.ENC_GZIP then return 501 end
		if http_util.parse_content_encoding(" GZIP ", 6) ~= http_util.ENC_GZIP then return 502 end
		if http_util.parse_content_encoding("\tx-gzip\t", 8) ~= http_util.ENC_GZIP then return 503 end
		if http_util.parse_content_encoding("deflate", 7) ~= http_util.ENC_DEFLATE then return 504 end
		if http_util.parse_content_encoding("DEFLATE", 7) ~= http_util.ENC_DEFLATE then return 505 end
		if http_util.parse_content_encoding("br", 2) ~= http_util.ENC_BROTLI then return 506 end
		if http_util.parse_content_encoding("BR", 2) ~= http_util.ENC_BROTLI then return 507 end
		if http_util.parse_content_encoding("zstd", 4) ~= http_util.ENC_ZSTD then return 508 end
		if http_util.parse_content_encoding("ZSTD", 4) ~= http_util.ENC_ZSTD then return 509 end
		if http_util.parse_content_encoding("identity", 8) ~= http_util.ENC_IDENTITY then return 510 end
		if http_util.parse_content_encoding("IDENTITY", 8) ~= http_util.ENC_IDENTITY then return 511 end
		if http_util.parse_content_encoding("compress", 8) ~= http_util.ENC_UNKNOWN then return 512 end
		if http_util.parse_content_encoding("gzipx", 5) ~= http_util.ENC_UNKNOWN then return 513 end
		if http_util.parse_content_encoding("", 0) ~= http_util.ENC_UNKNOWN then return 514 end

		local payload: [512]u8
		local plen: usize = _from_hex("485454502f312e3120323030204f4b0d0a436f6e74656e742d456e636f64696e673a20746573740d0a0d0a53617070686972652048545450207574696c697469657320726f756e642d74726970207061796c6f61642120485454502f312e3120323030204f4b0d0a436f6e74656e742d456e636f64696e673a20746573740d0a0d0a53617070686972652048545450207574696c697469657320726f756e642d74726970207061796c6f61642120485454502f312e3120323030204f4b0d0a436f6e74656e742d456e636f64696e673a20746573740d0a0d0a53617070686972652048545450207574696c697469657320726f756e642d74726970207061796c6f6164212000017f80feff", &payload[0])
		if plen ~= 267 then
			return 515
		end

		// Identity
		local dst: [512]u8
		local idn: isize = http_util.decompress_body(http_util.ENC_IDENTITY, &payload[0], plen, &dst[0], 512)
		if idn ~= 267 or not _eq(&dst[0], &payload[0], 267) then
			return 516
		end

		// GZIP (RFC 1952)
		if not _decode_check(http_util.ENC_GZIP, "1f8b08000000000002fff3080909d037d4335430323050f0f7e6e572cecf2b49cd2bd175cd4bce4fc9cc4bb75228492d2ee1e5e2e50a4e2c28c8c82c4a55f000ea51282dc9ccc92cc94c2d5628ca2fcd4bd12d29ca2c502848acccc94f4c51042b193ac63230d637fcfb0f0013b151020b010000", &payload[0], plen) then
			return 517
		end

		// DEFLATE zlib-wrapped (RFC 1950)
		if not _decode_check(http_util.ENC_DEFLATE, "78daf3080909d037d4335430323050f0f7e6e572cecf2b49cd2bd175cd4bce4fc9cc4bb75228492d2ee1e5e2e50a4e2c28c8c82c4a55f000ea51282dc9ccc92cc94c2d5628ca2fcd4bd12d29ca2c502848acccc94f4c51042b193ac63230d637fcfb0f001823572e", &payload[0], plen) then
			return 518
		end

		// DEFLATE raw fallback (RFC 1951, no zlib header/trailer)
		if not _decode_check(http_util.ENC_DEFLATE, "f3080909d037d4335430323050f0f7e6e572cecf2b49cd2bd175cd4bce4fc9cc4bb75228492d2ee1e5e2e50a4e2c28c8c82c4a55f000ea51282dc9ccc92cc94c2d5628ca2fcd4bd12d29ca2c502848acccc94f4c51042b193ac63230d637fcfb0f00", &payload[0], plen) then
			return 519
		end

		// Brotli (RFC 7932)
		if not _decode_check(http_util.ENC_BROTLI, "1f0a0100c4e7bb79a77705fe7b3e358fc6041a6352015339e5803d6c4ba42d69bb8482070f598908de0dd0b4aa2b3ac807cf125964657348c76ac6c096af5bf78ee269a298d0091b10a9f315afe23e54de967ac214dfdd186712ac87d0e7fd7e", &payload[0], plen) then
			return 520
		end

		// Zstandard (RFC 8878)
		if not _decode_check(http_util.ENC_ZSTD, "28b52ffd04583d0300c405485454502f312e3120323030204f4b0d0a436f6e74656e742d456e636f64696e673a20746573740d0a0d0a53617070686972652048545450207574696c697469657320726f756e642d74726970207061796c6f61642100017f80feff0200272d1058a6556620a1f1a8", &payload[0], plen) then
			return 521
		end

		// Negative bounds / unknown encoding
		if http_util.decompress_body(99, &payload[0], plen, &dst[0], 512) >= 0 then
			return 522
		end
		if http_util.decompress_body(http_util.ENC_IDENTITY, &payload[0], plen, &dst[0], 10) >= 0 then
			return 523
		end

		// GZIP truncated input and short dst both fail cleanly
		local bad: [4]u8
		bad[0] = 0x1f
		bad[1] = 0x8b
		bad[2] = 0x08
		bad[3] = 0x00
		if http_util.decompress_body(http_util.ENC_GZIP, &bad[0], 4, &dst[0], 512) >= 0 then
			return 524
		end
		return 0
	end

	function _test_same_origin(): u64
		if not http_util.same_origin("https", 5, "example.com", 11, 443, "HTTPS", 5, "Example.COM", 11, 443) then
			return 601
		end
		if http_util.same_origin("http", 4, "example.com", 11, 443, "https", 5, "example.com", 11, 443) then
			return 602
		end
		if http_util.same_origin("https", 5, "a.example.com", 13, 443, "https", 5, "example.com", 11, 443) then
			return 603
		end
		if http_util.same_origin("https", 5, "example.com", 11, 443, "https", 5, "example.com", 11, 8443) then
			return 604
		end
		if http_util.same_origin("https", 5, "example.com", 11, 443, "https", 5, "example.org", 11, 443) then
			return 605
		end
		return 0
	end

	export function run_tests(): u64
		local r: u64 = _test_cookies()
		if r ~= 0 then
			return r
		end
		r = _test_auth()
		if r ~= 0 then
			return r
		end
		r = _test_multipart()
		if r ~= 0 then
			return r
		end
		r = _test_alt_svc()
		if r ~= 0 then
			return r
		end
		r = _test_encoding()
		if r ~= 0 then
			return r
		end
		r = _test_same_origin()
		if r ~= 0 then
			return r
		end
		return 0
	end
end
EOF

"$HYDRO" check "$TMP/test_logic.hydro" >/dev/null
"$HYDRO" compile --reproducible "$TMP/test_logic.hydro" -o "$TMP/test_logic.asm"

cat > "$TMP/test_exe.asm" <<EOF
import "std/host_exe.asm" as host
import "std/enc/codec.hydro" as codec
import "std/hash/crc32.hydro" as crc32
import "std/compress/deflate.hydro" as deflate
import "std/compress/gzip.hydro" as gzip
import "std/compress/brotli.hydro" as brotli
import "std/compress/zstd.hydro" as zstd
import "std/net/http_util.hydro" as http_util
import "$TMP/test_logic.asm" as logic

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke logic.run_tests
	end

emit codec.rodata
emit codec.text
emit crc32.rodata
emit crc32.text
emit deflate.rodata
emit deflate.text
emit gzip.text
emit brotli.rodata
emit brotli.text
emit zstd.text
emit http_util.rodata
emit http_util.text
emit logic.rodata
emit logic.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_exe.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "  PASS: sysv_x64 runtime (cookies, auth, multipart, alt-svc, gzip/deflate/raw deflate/br/zstd, same_origin)"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_exe.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$TMP/test_a64"
	echo "  PASS: aapcs64 runtime (QEMU)"
else
	echo "  SKIP: aarch64 QEMU not available"
fi

echo "PASS: std/net/http_util dual-arch test suite"
