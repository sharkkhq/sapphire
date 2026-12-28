#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_pki_http1.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'IMPORT_EOF'
import "std/net/http.hydro" as http
import "std/crypto/pki.hydro" as pki
IMPORT_EOF

for abi in aapcs64 sysv_x64; do
    ./sapphire build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
    sz=$(wc -c < "$TMP/imp_${abi}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
        exit 1
    fi
done
if grep -rnE 'import[[:space:]]+"std/(os|abi/linux)' std/net/http.hydro std/crypto/pki.hydro std/crypto/pki.hydro; then
    echo "FAIL: Layer 1 module imports OS/Linux module"
    exit 1
fi
if grep -rnE '(^|[[:space:]])(svc|syscall|sys_trap)([[:space:]]|$)' std/net/http.hydro std/crypto/pki.hydro std/crypto/pki.hydro; then
    echo "FAIL: Layer 1 module contains svc/syscall/sys_trap"
    exit 1
fi
echo "PASS: import-only emits 0 bytes on both targets; http.asm and pki.asm are Layer 1 freestanding."

echo "=== 2. Strict Contracts / Pin-Safe / Format Check (sysv_x64 & aapcs64) ==="
for f in std/net/http.hydro std/crypto/pki.hydro; do
    if ! OUT=$(./sapphire check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt "$f" 2>&1); then
        echo "$OUT"
        echo "FAIL: sapphire check rejected $f"
        exit 1
    fi
    echo "--- $f ---"
    echo "$OUT"
    if echo "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)|[1-9][0-9]* findings'; then
        echo "FAIL: $f strict check reported findings"
        exit 1
    fi
    n=$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
    if [ "$n" -ne 2 ]; then
        echo "FAIL: $f expected clean summaries for both targets (got $n)"
        exit 1
    fi
done
echo "PASS: http.asm and pki.asm have 0 violated, 0 unproven, 0 findings on sysv_x64 & aapcs64."

echo "=== 3. Dual-Arch Runtime: HTTP/1.x Hardening + Native PKI Minting/Verification ==="
cat > "$TMP/runtime.tmpl.asm" <<'ASM_EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/enc/codec.hydro" as codec
import "std/parse/asn1.hydro" as asn1
import "std/net/http.hydro" as http
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/fe25519.hydro" as fe25519
import "std/crypto/p256.hydro" as p256
import "std/crypto/p384.hydro" as p384
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/rsa_verify.hydro" as rsa_verify
import "std/crypto/x509.hydro" as x509
import "std/crypto/pki.hydro" as pki

org 0x400000
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit sha512.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa_verify.rodata
emit x509.rodata
emit codec.rodata
emit pki.rodata

align 8
s_req11:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x65, 0x78, 0x61, 0x6d, 0x70, 0x6c, 0x65, 0x2e, 0x63, 0x6f
	byte 0x6d, 0x0d, 0x0a, 0x0d, 0x0a
s_req11_len = 37
assert $ - s_req11 == s_req11_len

s_req10:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x30, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x65, 0x78, 0x61, 0x6d, 0x70, 0x6c, 0x65, 0x2e, 0x63, 0x6f
	byte 0x6d, 0x0d, 0x0a, 0x0d, 0x0a
s_req10_len = 37
assert $ - s_req10 == s_req10_len

s_req10ka:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x30, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x65, 0x78, 0x61, 0x6d, 0x70, 0x6c, 0x65, 0x2e, 0x63, 0x6f
	byte 0x6d, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x6e, 0x65, 0x63, 0x74, 0x69, 0x6f, 0x6e, 0x3a, 0x20, 0x6b
	byte 0x65, 0x65, 0x70, 0x2d, 0x61, 0x6c, 0x69, 0x76, 0x65, 0x0d, 0x0a, 0x0d, 0x0a
s_req10ka_len = 61
assert $ - s_req10ka == s_req10ka_len

s_req11close:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x65, 0x78, 0x61, 0x6d, 0x70, 0x6c, 0x65, 0x2e, 0x63, 0x6f
	byte 0x6d, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x6e, 0x65, 0x63, 0x74, 0x69, 0x6f, 0x6e, 0x3a, 0x20, 0x63
	byte 0x6c, 0x6f, 0x73, 0x65, 0x0d, 0x0a, 0x0d, 0x0a
s_req11close_len = 56
assert $ - s_req11close == s_req11close_len

s_req_cl_te:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e
	byte 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x35, 0x0d, 0x0a, 0x54, 0x72, 0x61
	byte 0x6e, 0x73, 0x66, 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x69, 0x6e, 0x67, 0x3a, 0x20
	byte 0x63, 0x68, 0x75, 0x6e, 0x6b, 0x65, 0x64, 0x0d, 0x0a, 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f
s_req_cl_te_len = 80
assert $ - s_req_cl_te == s_req_cl_te_len

s_req_te_ok:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66
	byte 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x69, 0x6e, 0x67, 0x3a, 0x20, 0x63, 0x68, 0x75
	byte 0x6e, 0x6b, 0x65, 0x64, 0x0d, 0x0a, 0x0d, 0x0a
s_req_te_ok_len = 56
assert $ - s_req_te_ok == s_req_te_ok_len

s_req_te_gzip:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66
	byte 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x69, 0x6e, 0x67, 0x3a, 0x20, 0x67, 0x7a, 0x69
	byte 0x70, 0x0d, 0x0a, 0x0d, 0x0a
s_req_te_gzip_len = 53
assert $ - s_req_te_gzip == s_req_te_gzip_len

s_req_te_empty:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66
	byte 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x69, 0x6e, 0x67, 0x3a, 0x20, 0x0d, 0x0a, 0x0d
	byte 0x0a
s_req_te_empty_len = 49
assert $ - s_req_te_empty == s_req_te_empty_len

s_req_te_multi:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66
	byte 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x69, 0x6e, 0x67, 0x3a, 0x20, 0x67, 0x7a, 0x69
	byte 0x70, 0x2c, 0x20, 0x63, 0x68, 0x75, 0x6e, 0x6b, 0x65, 0x64, 0x0d, 0x0a, 0x0d, 0x0a
s_req_te_multi_len = 62
assert $ - s_req_te_multi == s_req_te_multi_len

s_req_te_dup:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66
	byte 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x69, 0x6e, 0x67, 0x3a, 0x20, 0x63, 0x68, 0x75
	byte 0x6e, 0x6b, 0x65, 0x64, 0x0d, 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66, 0x65, 0x72, 0x2d, 0x45
	byte 0x6e, 0x63, 0x6f, 0x64, 0x69, 0x6e, 0x67, 0x3a, 0x20, 0x63, 0x68, 0x75, 0x6e, 0x6b, 0x65, 0x64
	byte 0x0d, 0x0a, 0x0d, 0x0a
s_req_te_dup_len = 84
assert $ - s_req_te_dup == s_req_te_dup_len

s_req_cl_dup_bad:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e
	byte 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x35, 0x0d, 0x0a, 0x43, 0x6f, 0x6e
	byte 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x36, 0x0d, 0x0a
	byte 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f
s_req_cl_dup_bad_len = 71
assert $ - s_req_cl_dup_bad == s_req_cl_dup_bad_len

s_req_cl_dup_ok:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e
	byte 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x35, 0x0d, 0x0a, 0x43, 0x6f, 0x6e
	byte 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x35, 0x0d, 0x0a
	byte 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f
s_req_cl_dup_ok_len = 71
assert $ - s_req_cl_dup_ok == s_req_cl_dup_ok_len

s_req_cl_empty:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e
	byte 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x0d, 0x0a, 0x0d, 0x0a
s_req_cl_empty_len = 46
assert $ - s_req_cl_empty == s_req_cl_empty_len

s_req_cl_nondigit:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e
	byte 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x31, 0x32, 0x78, 0x0d, 0x0a, 0x0d
	byte 0x0a
s_req_cl_nondigit_len = 49
assert $ - s_req_cl_nondigit == s_req_cl_nondigit_len

s_req_cl_overflow:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e
	byte 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x31, 0x38, 0x34, 0x34, 0x36, 0x37
	byte 0x34, 0x34, 0x30, 0x37, 0x33, 0x37, 0x30, 0x39, 0x35, 0x35, 0x31, 0x36, 0x31, 0x36, 0x0d, 0x0a
	byte 0x0d, 0x0a
s_req_cl_overflow_len = 66
assert $ - s_req_cl_overflow == s_req_cl_overflow_len

s_req_cl_overcap:
	byte 0x50, 0x4f, 0x53, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d
	byte 0x0a, 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e
	byte 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a, 0x20, 0x32, 0x36, 0x38, 0x34, 0x33, 0x35
	byte 0x34, 0x35, 0x37, 0x0d, 0x0a, 0x0d, 0x0a
s_req_cl_overcap_len = 55
assert $ - s_req_cl_overcap == s_req_cl_overcap_len

s_req_bare_lf:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0a, 0x58, 0x2d, 0x41, 0x3a, 0x20, 0x31, 0x0d, 0x0a
	byte 0x0d, 0x0a
s_req_bare_lf_len = 34
assert $ - s_req_bare_lf == s_req_bare_lf_len

s_req_bare_cr:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x58, 0x2d, 0x41, 0x3a, 0x20, 0x31, 0x0d, 0x0a
	byte 0x0d, 0x0a
s_req_bare_cr_len = 34
assert $ - s_req_bare_cr == s_req_bare_cr_len

s_req_obs_fold:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x20, 0x63, 0x6f, 0x6e, 0x74, 0x69, 0x6e
	byte 0x75, 0x65, 0x64, 0x0d, 0x0a, 0x0d, 0x0a
s_req_obs_fold_len = 39
assert $ - s_req_obs_fold == s_req_obs_fold_len

s_req_sp_colon:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x20, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x0d, 0x0a
s_req_sp_colon_len = 28
assert $ - s_req_sp_colon == s_req_sp_colon_len

s_req_ht_colon:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x09, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x0d, 0x0a
s_req_ht_colon_len = 28
assert $ - s_req_ht_colon == s_req_ht_colon_len

s_req_empty_name:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x0d, 0x0a
	byte 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x0d, 0x0a
s_req_empty_name_len = 23
assert $ - s_req_empty_name == s_req_empty_name_len

s_req_bad_ver:
	byte 0x47, 0x45, 0x54, 0x20, 0x2f, 0x20, 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x32, 0x0d, 0x0a
	byte 0x48, 0x6f, 0x73, 0x74, 0x3a, 0x20, 0x78, 0x0d, 0x0a, 0x0d, 0x0a
s_req_bad_ver_len = 27
assert $ - s_req_bad_ver == s_req_bad_ver_len

s_rsp_ok:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x35, 0x0d, 0x0a, 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f
s_rsp_ok_len = 43
assert $ - s_rsp_ok == s_rsp_ok_len

s_rsp_10:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x30, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x35, 0x0d, 0x0a, 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f
s_rsp_10_len = 43
assert $ - s_rsp_10 == s_rsp_10_len

s_rsp_cl_te:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x35, 0x0d, 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66, 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63
	byte 0x6f, 0x64, 0x69, 0x6e, 0x67, 0x3a, 0x20, 0x63, 0x68, 0x75, 0x6e, 0x6b, 0x65, 0x64, 0x0d, 0x0a
	byte 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f
s_rsp_cl_te_len = 71
assert $ - s_rsp_cl_te == s_rsp_cl_te_len

s_rsp_te_ok:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66, 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x69
	byte 0x6e, 0x67, 0x3a, 0x20, 0x63, 0x68, 0x75, 0x6e, 0x6b, 0x65, 0x64, 0x0d, 0x0a, 0x0d, 0x0a, 0x35
	byte 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f, 0x0d, 0x0a, 0x30, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_te_ok_len = 62
assert $ - s_rsp_te_ok == s_rsp_te_ok_len

s_rsp_te_gzip:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x54, 0x72, 0x61, 0x6e, 0x73, 0x66, 0x65, 0x72, 0x2d, 0x45, 0x6e, 0x63, 0x6f, 0x64, 0x69
	byte 0x6e, 0x67, 0x3a, 0x20, 0x67, 0x7a, 0x69, 0x70, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_te_gzip_len = 44
assert $ - s_rsp_te_gzip == s_rsp_te_gzip_len

s_rsp_cl_dup_bad:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x35, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67
	byte 0x74, 0x68, 0x3a, 0x20, 0x36, 0x0d, 0x0a, 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f
s_rsp_cl_dup_bad_len = 62
assert $ - s_rsp_cl_dup_bad == s_rsp_cl_dup_bad_len

s_rsp_cl_dup_ok:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x35, 0x0d, 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67
	byte 0x74, 0x68, 0x3a, 0x20, 0x35, 0x0d, 0x0a, 0x0d, 0x0a, 0x68, 0x65, 0x6c, 0x6c, 0x6f
s_rsp_cl_dup_ok_len = 62
assert $ - s_rsp_cl_dup_ok == s_rsp_cl_dup_ok_len

s_rsp_cl_empty:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_cl_empty_len = 37
assert $ - s_rsp_cl_empty == s_rsp_cl_empty_len

s_rsp_cl_nondigit:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x31, 0x78, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_cl_nondigit_len = 39
assert $ - s_rsp_cl_nondigit == s_rsp_cl_nondigit_len

s_rsp_cl_overflow:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x31, 0x38, 0x34, 0x34, 0x36, 0x37, 0x34, 0x34, 0x30, 0x37, 0x33, 0x37, 0x30, 0x39, 0x35
	byte 0x35, 0x31, 0x36, 0x31, 0x36, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_cl_overflow_len = 57
assert $ - s_rsp_cl_overflow == s_rsp_cl_overflow_len

s_rsp_cl_overcap:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x32, 0x36, 0x38, 0x34, 0x33, 0x35, 0x34, 0x35, 0x37, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_cl_overcap_len = 46
assert $ - s_rsp_cl_overcap == s_rsp_cl_overcap_len

s_rsp_bare_lf:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x58, 0x2d, 0x41, 0x3a, 0x20, 0x31, 0x0a, 0x58, 0x2d, 0x42, 0x3a, 0x20, 0x32, 0x0d, 0x0a
	byte 0x0d, 0x0a
s_rsp_bare_lf_len = 34
assert $ - s_rsp_bare_lf == s_rsp_bare_lf_len

s_rsp_bare_cr:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x58, 0x2d, 0x41, 0x3a, 0x20, 0x31, 0x0d, 0x58, 0x2d, 0x42, 0x3a, 0x20, 0x32, 0x0d, 0x0a
	byte 0x0d, 0x0a
s_rsp_bare_cr_len = 34
assert $ - s_rsp_bare_cr == s_rsp_bare_cr_len

s_rsp_obs_fold:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x58, 0x2d, 0x41, 0x3a, 0x20, 0x31, 0x0d, 0x0a, 0x20, 0x63, 0x6f, 0x6e, 0x74, 0x0d, 0x0a
	byte 0x0d, 0x0a
s_rsp_obs_fold_len = 34
assert $ - s_rsp_obs_fold == s_rsp_obs_fold_len

s_rsp_sp_colon:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x58, 0x2d, 0x41, 0x20, 0x3a, 0x20, 0x31, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_sp_colon_len = 28
assert $ - s_rsp_sp_colon == s_rsp_sp_colon_len

s_rsp_empty_name:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x31, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x3a, 0x20, 0x31, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_empty_name_len = 24
assert $ - s_rsp_empty_name == s_rsp_empty_name_len

s_rsp_bad_ver:
	byte 0x48, 0x54, 0x54, 0x50, 0x2f, 0x31, 0x2e, 0x32, 0x20, 0x32, 0x30, 0x30, 0x20, 0x4f, 0x4b, 0x0d
	byte 0x0a, 0x43, 0x6f, 0x6e, 0x74, 0x65, 0x6e, 0x74, 0x2d, 0x4c, 0x65, 0x6e, 0x67, 0x74, 0x68, 0x3a
	byte 0x20, 0x30, 0x0d, 0x0a, 0x0d, 0x0a
s_rsp_bad_ver_len = 38
assert $ - s_rsp_bad_ver == s_rsp_bad_ver_len

cn_ca:
	byte 0x53, 0x61, 0x70, 0x70, 0x68, 0x69, 0x72, 0x65, 0x20, 0x54, 0x65, 0x73, 0x74, 0x20, 0x43, 0x41
cn_ca_len = 16
assert $ - cn_ca == cn_ca_len
cn_leaf:
	byte 0x65, 0x78, 0x61, 0x6d, 0x70, 0x6c, 0x65, 0x2e, 0x63, 0x6f, 0x6d
cn_leaf_len = 11
assert $ - cn_leaf == cn_leaf_len
san_dns:
	byte 0x65, 0x78, 0x61, 0x6d, 0x70, 0x6c, 0x65, 0x2e, 0x63, 0x6f, 0x6d
san_dns_len = 11
assert $ - san_dns == san_dns_len
host_ip:
	byte 0x31, 0x32, 0x37, 0x2e, 0x30, 0x2e, 0x30, 0x2e, 0x31
host_ip_len = 9
assert $ - host_ip == host_ip_len
host_bad:
	byte 0x65, 0x76, 0x69, 0x6c, 0x2e, 0x63, 0x6f, 0x6d
host_bad_len = 8
assert $ - host_bad == host_bad_len
seed_ed_ca:
	byte 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f, 0x10
	byte 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x20
seed_ed_ca_len = 32
assert $ - seed_ed_ca == seed_ed_ca_len
seed_ed_leaf:
	byte 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f, 0x30
	byte 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0x40
seed_ed_leaf_len = 32
assert $ - seed_ed_leaf == seed_ed_leaf_len
priv_p256_ca:
	byte 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11
	byte 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11
priv_p256_ca_len = 32
assert $ - priv_p256_ca == priv_p256_ca_len
priv_p256_leaf:
	byte 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22
	byte 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22
priv_p256_leaf_len = 32
assert $ - priv_p256_leaf == priv_p256_leaf_len

s_m_get: byte "GET", 0
s_h_ok: byte "example.com", 0
s_p_ok: byte "/x", 0
s_b_body: byte "hi", 0
s_ct_ok: byte "text/plain", 0
lbl_key: byte "PRIVATE KEY", 0
lbl_cert: byte "CERTIFICATE", 0
lbl_csr: byte "CERTIFICATE REQUEST", 0
p_ed_ca_key: byte "@OUTDIR@/ed_ca_key.pem", 0
p_ed_leaf_key: byte "@OUTDIR@/ed_leaf_key.pem", 0
p_ed_ca_pub: byte "@OUTDIR@/ed_ca_pub.pem", 0
p_ed_ca: byte "@OUTDIR@/ed_ca.pem", 0
p_ed_leaf: byte "@OUTDIR@/ed_leaf.pem", 0
p_ed_csr: byte "@OUTDIR@/ed_csr.pem", 0
p_p256_ca_key: byte "@OUTDIR@/p256_ca_key.pem", 0
p_p256_leaf_key: byte "@OUTDIR@/p256_leaf_key.pem", 0
p_p256_ca_pub: byte "@OUTDIR@/p256_ca_pub.pem", 0
p_p256_ca: byte "@OUTDIR@/p256_ca.pem", 0
p_p256_leaf: byte "@OUTDIR@/p256_leaf.pem", 0
p_p256_csr: byte "@OUTDIR@/p256_csr.pem", 0
s_m_bad: byte "GE", 13, "T", 0
s_h_bad: byte "example.com", 13, 10, "X: y", 0
s_p_bad: byte "/x", 10, "y", 0
s_ct_bad: byte "text/plain", 13, 10, "X: y", 0

emit asn1.text
emit sha256.text
emit sha512.text
emit fe25519.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa_verify.text
emit codec.text
emit x509.text
emit http.text
emit pki.text

contract fail
    inputs abi.arg0
    clobbers abi.syscall_clobbers
    noreturn
end
fail:
    do
        let code @ abi.arg0
        if_arch aarch64
            sys_trap lsys.SYS_EXIT_GROUP
        elseif_arch x86
            sys_trap lsys.SYS_EXIT_GROUP
        end
    end

contract write_file
    inputs abi.arg0, abi.arg1, abi.arg2
    clobbers abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end
write_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            movi @a0, lsys.AT_FDCWD
            a1 = sv0
            movi @a2, lsys.O_WRCREAT
            if_arch x86
                mov r10d, 0x1a4
                sys_trap lsys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0x1a4
                sys_trap lsys.SYS_OPENAT
            end
            if r0 <s 0 then
                a0 = 900
                invoke fail
            end
            sv3 = r0
            a0 = sv3
            a1 = sv1
            a2 = sv2
            sys_trap lsys.SYS_WRITE
            if r0 ~= sv2 then
                a0 = 901
                invoke fail
            end
            a0 = sv3
            sys_trap lsys.SYS_CLOSE
        end
        ret
    end

contract emit_pem_file
    inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    clobbers abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end
emit_pem_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            sv4 = a4
            a0 = sv0
            a1 = sv1
            a2 = sv2
            addr.near @a3, pem_buf
            a4 = 4096
            invoke pki.encode_pem
            if r0 <=s 0 then
                a0 = sv4
                invoke fail
            end
            sv0 = r0
            a0 = sv3
            addr.near @a1, pem_buf
            a2 = sv0
            invoke write_file
        end
        ret
    end

contract expect_req
    inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
    clobbers abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end
expect_req:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            a0 = sv0
            a1 = sv1
            addr.near @a2, http_req_slot
            invoke http.parse_request
            if r0 ~= sv2 then
                a0 = sv3
                invoke fail
            end
        end
        ret
    end

contract expect_resp
    inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
    clobbers abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end
expect_resp:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            a0 = sv0
            a1 = sv1
            addr.near @a2, http_resp_slot
            invoke http.parse_response
            if r0 ~= sv2 then
                a0 = sv3
                invoke fail
            end
        end
        ret
    end

contract fill_params_common
    inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    clobbers abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end
fill_params_common:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        addr.near @t1, cp
        movi @t0, 1700000000
        mem64[t1 + pki.CertParams.not_before] = t0
        movi @t0, 2000000000
        mem64[t1 + pki.CertParams.not_after] = t0
        mem64[t1 + pki.CertParams.subject_cn] = a0
        mem64[t1 + pki.CertParams.subject_cn_len] = a1
        mem64[t1 + pki.CertParams.issuer_cn] = a2
        mem64[t1 + pki.CertParams.issuer_cn_len] = a3
        t0 = 0
        mem64[t1 + pki.CertParams.san_dns] = t0
        mem64[t1 + pki.CertParams.san_dns_len] = t0
        mem32[t1 + pki.CertParams.san_ip4] = t0:32
        mem8[t1 + pki.CertParams.has_san_ip4] = t0
        mem8[t1 + pki.CertParams.is_ca] = a4
        mem8[t1 + pki.CertParams.has_pathlen] = t0
        mem8[t1 + pki.CertParams.pathlen] = t0
    end
    ret

contract verify_with_x509
    inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs abi.ret0
    clobbers abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end
verify_with_x509:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            addr.near @t0, chain_ders
            mem64[t0] = a0
            addr.near @t0, chain_lens
            mem64[t0] = a1
            addr.near @t0, root_ders
            mem64[t0] = a2
            addr.near @t0, root_lens
            mem64[t0] = a3
            addr.near @t0, x509_req_slot
            addr.near @t1, chain_ders
            mem64[t0 + x509.X509VerifyReq.chain_ders] = t1
            addr.near @t1, chain_lens
            mem64[t0 + x509.X509VerifyReq.chain_lens] = t1
            t1 = 1
            mem64[t0 + x509.X509VerifyReq.chain_count] = t1
            addr.near @t1, root_ders
            mem64[t0 + x509.X509VerifyReq.root_ders] = t1
            addr.near @t1, root_lens
            mem64[t0 + x509.X509VerifyReq.root_lens] = t1
            t1 = 1
            mem64[t0 + x509.X509VerifyReq.root_count] = t1
            movi @t1, 1800000000
            mem64[t0 + x509.X509VerifyReq.now_unix] = t1
            mem64[t0 + x509.X509VerifyReq.host] = a4
            mem64[t0 + x509.X509VerifyReq.host_len] = a5
            t1 = 0
            mem64[t0 + x509.X509VerifyReq.flags] = t1
            a0 = t0
            invoke x509.verify_chain
        end
        ret
    end

contract test_http_parse
    inputs none
    outputs none
    clobbers abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end
test_http_parse:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        frame save abi.lr, align 16
            // Valid requests & HTTP/1.0 keep-alive semantics
            addr.near @a0, s_req11
            a1 = s_req11_len
            a2 = 0
            a3 = 100
            invoke expect_req
            addr.near @t1, http_req_slot
            t0 = mem32[t1 + http.HttpRequest.keep_alive]
            if t0 ~= 1 then
                a0 = 101
                invoke fail
            end

            addr.near @a0, s_req10
            a1 = s_req10_len
            a2 = 0
            a3 = 102
            invoke expect_req
            addr.near @t1, http_req_slot
            t0 = mem32[t1 + http.HttpRequest.keep_alive]
            if t0 ~= 0 then
                a0 = 103
                invoke fail
            end

            addr.near @a0, s_req10ka
            a1 = s_req10ka_len
            a2 = 0
            a3 = 104
            invoke expect_req
            addr.near @t1, http_req_slot
            t0 = mem32[t1 + http.HttpRequest.keep_alive]
            if t0 ~= 1 then
                a0 = 105
                invoke fail
            end

            addr.near @a0, s_req11close
            a1 = s_req11close_len
            a2 = 0
            a3 = 106
            invoke expect_req
            addr.near @t1, http_req_slot
            t0 = mem32[t1 + http.HttpRequest.keep_alive]
            if t0 ~= 0 then
                a0 = 107
                invoke fail
            end

            // Valid Transfer-Encoding: chunked request
            addr.near @a0, s_req_te_ok
            a1 = s_req_te_ok_len
            a2 = 0
            a3 = 108
            invoke expect_req
            addr.near @t1, http_req_slot
            t0 = mem32[t1 + http.HttpRequest.is_chunked]
            if t0 ~= 1 then
                a0 = 109
                invoke fail
            end

            // Duplicate identical Content-Length accepted
            addr.near @a0, s_req_cl_dup_ok
            a1 = s_req_cl_dup_ok_len
            a2 = 0
            a3 = 110
            invoke expect_req

            // Request smuggling & hardening rejections (HTTP_ERR = -1)
            addr.near @a0, s_req_cl_te
            a1 = s_req_cl_te_len
            a2 = -1
            a3 = 111
            invoke expect_req

            addr.near @a0, s_req_te_gzip
            a1 = s_req_te_gzip_len
            a2 = -1
            a3 = 112
            invoke expect_req

            addr.near @a0, s_req_te_empty
            a1 = s_req_te_empty_len
            a2 = -1
            a3 = 113
            invoke expect_req

            addr.near @a0, s_req_te_multi
            a1 = s_req_te_multi_len
            a2 = -1
            a3 = 114
            invoke expect_req

            addr.near @a0, s_req_te_dup
            a1 = s_req_te_dup_len
            a2 = -1
            a3 = 115
            invoke expect_req

            addr.near @a0, s_req_cl_dup_bad
            a1 = s_req_cl_dup_bad_len
            a2 = -1
            a3 = 116
            invoke expect_req

            addr.near @a0, s_req_cl_empty
            a1 = s_req_cl_empty_len
            a2 = -1
            a3 = 117
            invoke expect_req

            addr.near @a0, s_req_cl_nondigit
            a1 = s_req_cl_nondigit_len
            a2 = -1
            a3 = 118
            invoke expect_req

            addr.near @a0, s_req_cl_overflow
            a1 = s_req_cl_overflow_len
            a2 = -1
            a3 = 119
            invoke expect_req

            addr.near @a0, s_req_cl_overcap
            a1 = s_req_cl_overcap_len
            a2 = -1
            a3 = 120
            invoke expect_req

            addr.near @a0, s_req_bare_lf
            a1 = s_req_bare_lf_len
            a2 = -1
            a3 = 121
            invoke expect_req

            addr.near @a0, s_req_bare_cr
            a1 = s_req_bare_cr_len
            a2 = -1
            a3 = 122
            invoke expect_req

            addr.near @a0, s_req_obs_fold
            a1 = s_req_obs_fold_len
            a2 = -1
            a3 = 123
            invoke expect_req

            addr.near @a0, s_req_sp_colon
            a1 = s_req_sp_colon_len
            a2 = -1
            a3 = 124
            invoke expect_req

            addr.near @a0, s_req_ht_colon
            a1 = s_req_ht_colon_len
            a2 = -1
            a3 = 125
            invoke expect_req

            addr.near @a0, s_req_empty_name
            a1 = s_req_empty_name_len
            a2 = -1
            a3 = 126
            invoke expect_req

            addr.near @a0, s_req_bad_ver
            a1 = s_req_bad_ver_len
            a2 = -1
            a3 = 127
            invoke expect_req

            // Valid responses (HTTP/1.1 + HTTP/1.0 + chunked)
            addr.near @a0, s_rsp_ok
            a1 = s_rsp_ok_len
            a2 = 0
            a3 = 200
            invoke expect_resp
            addr.near @t1, http_resp_slot
            t0 = mem32[t1 + http.HttpResponse.status_code]
            if t0 ~= 200 then
                a0 = 201
                invoke fail
            end
            addr.near @t1, http_resp_slot
            t0 = mem32[t1 + http.HttpResponse.body_len]
            if t0 ~= 5 then
                a0 = 202
                invoke fail
            end

            addr.near @a0, s_rsp_10
            a1 = s_rsp_10_len
            a2 = 0
            a3 = 203
            invoke expect_resp
            addr.near @t1, http_resp_slot
            t0 = mem32[t1 + http.HttpResponse.status_code]
            if t0 ~= 200 then
                a0 = 204
                invoke fail
            end
            addr.near @t1, http_resp_slot
            t0 = mem32[t1 + http.HttpResponse.body_len]
            if t0 ~= 5 then
                a0 = 205
                invoke fail
            end

            addr.near @a0, s_rsp_te_ok
            a1 = s_rsp_te_ok_len
            a2 = 0
            a3 = 206
            invoke expect_resp
            addr.near @t1, http_resp_slot
            t0 = mem32[t1 + http.HttpResponse.is_chunked]
            if t0 ~= 1 then
                a0 = 207
                invoke fail
            end

            addr.near @a0, s_rsp_cl_dup_ok
            a1 = s_rsp_cl_dup_ok_len
            a2 = 0
            a3 = 208
            invoke expect_resp

            // Response smuggling & hardening rejections
            addr.near @a0, s_rsp_cl_te
            a1 = s_rsp_cl_te_len
            a2 = -1
            a3 = 211
            invoke expect_resp

            addr.near @a0, s_rsp_te_gzip
            a1 = s_rsp_te_gzip_len
            a2 = -1
            a3 = 212
            invoke expect_resp

            addr.near @a0, s_rsp_cl_dup_bad
            a1 = s_rsp_cl_dup_bad_len
            a2 = -1
            a3 = 213
            invoke expect_resp

            addr.near @a0, s_rsp_cl_empty
            a1 = s_rsp_cl_empty_len
            a2 = -1
            a3 = 214
            invoke expect_resp

            addr.near @a0, s_rsp_cl_nondigit
            a1 = s_rsp_cl_nondigit_len
            a2 = -1
            a3 = 215
            invoke expect_resp

            addr.near @a0, s_rsp_cl_overflow
            a1 = s_rsp_cl_overflow_len
            a2 = -1
            a3 = 216
            invoke expect_resp

            addr.near @a0, s_rsp_cl_overcap
            a1 = s_rsp_cl_overcap_len
            a2 = -1
            a3 = 217
            invoke expect_resp

            addr.near @a0, s_rsp_bare_lf
            a1 = s_rsp_bare_lf_len
            a2 = -1
            a3 = 218
            invoke expect_resp

            addr.near @a0, s_rsp_bare_cr
            a1 = s_rsp_bare_cr_len
            a2 = -1
            a3 = 219
            invoke expect_resp

            addr.near @a0, s_rsp_obs_fold
            a1 = s_rsp_obs_fold_len
            a2 = -1
            a3 = 220
            invoke expect_resp

            addr.near @a0, s_rsp_sp_colon
            a1 = s_rsp_sp_colon_len
            a2 = -1
            a3 = 221
            invoke expect_resp

            addr.near @a0, s_rsp_empty_name
            a1 = s_rsp_empty_name_len
            a2 = -1
            a3 = 222
            invoke expect_resp

            addr.near @a0, s_rsp_bad_ver
            a1 = s_rsp_bad_ver_len
            a2 = -1
            a3 = 223
            invoke expect_resp
        end
        ret
    end

contract test_http_build
    inputs none
    outputs none
    clobbers abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end
test_http_build:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        frame save abi.lr, align 16
            // Valid build_request
            addr.near @a0, work_buf
            a1 = 1024
            addr.near @a2, s_m_get
            addr.near @a3, s_h_ok
            addr.near @a4, s_p_ok
            addr.near @a5, s_b_body
            invoke http.build_request
            if r0 <=s 0 then
                a0 = 300
                invoke fail
            end

            // CRLF injection in method
            addr.near @a0, work_buf
            a1 = 1024
            addr.near @a2, s_m_bad
            addr.near @a3, s_h_ok
            addr.near @a4, s_p_ok
            a5 = 0
            invoke http.build_request
            t0 = -1
            if r0 ~= t0 then
                a0 = 301
                invoke fail
            end

            // CRLF injection in host
            addr.near @a0, work_buf
            a1 = 1024
            addr.near @a2, s_m_get
            addr.near @a3, s_h_bad
            addr.near @a4, s_p_ok
            a5 = 0
            invoke http.build_request
            t0 = -1
            if r0 ~= t0 then
                a0 = 302
                invoke fail
            end

            // CRLF injection in path
            addr.near @a0, work_buf
            a1 = 1024
            addr.near @a2, s_m_get
            addr.near @a3, s_h_ok
            addr.near @a4, s_p_bad
            a5 = 0
            invoke http.build_request
            t0 = -1
            if r0 ~= t0 then
                a0 = 303
                invoke fail
            end

            // Valid build_response
            addr.near @a0, work_buf
            a1 = 1024
            a2 = 200
            addr.near @a3, s_ct_ok
            addr.near @a4, s_b_body
            a5 = 2
            invoke http.build_response
            if r0 <=s 0 then
                a0 = 304
                invoke fail
            end

            // CRLF injection in Content-Type
            addr.near @a0, work_buf
            a1 = 1024
            a2 = 200
            addr.near @a3, s_ct_bad
            addr.near @a4, s_b_body
            a5 = 2
            invoke http.build_response
            t0 = -1
            if r0 ~= t0 then
                a0 = 305
                invoke fail
            end
        end
        ret
    end

contract test_pki_mint
    inputs none
    outputs none
    clobbers abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end
test_pki_mint:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            // ---- Key generation ----
            addr.near @a0, seed_ed_ca
            addr.near @a1, pub_ed_ca
            invoke pki.keygen_ed25519
            addr.near @a0, seed_ed_leaf
            addr.near @a1, pub_ed_leaf
            invoke pki.keygen_ed25519

            addr.near @a0, priv_p256_ca
            addr.near @a1, pub_p256_ca
            invoke pki.keygen_p256
            if r0 ~= 1 then
                a0 = 400
                invoke fail
            end
            addr.near @a0, priv_p256_leaf
            addr.near @a1, pub_p256_leaf
            invoke pki.keygen_p256
            if r0 ~= 1 then
                a0 = 401
                invoke fail
            end

            // ---- Ed25519 CA SPKI + PKCS#8 + PEM ----
            movi @a0, pki.KEY_ED25519
            addr.near @a1, pub_ed_ca
            addr.near @a2, der_pub
            a3 = 256
            invoke pki.encode_spki_der
            if r0 <=s 0 then
                a0 = 410
                invoke fail
            end
            sv0 = r0
            addr.near @a0, lbl_key
            addr.near @a1, der_pub
            a2 = sv0
            addr.near @a3, p_ed_ca_pub
            a4 = 411
            invoke emit_pem_file

            movi @a0, pki.KEY_ED25519
            addr.near @a1, seed_ed_ca
            addr.near @a2, pub_ed_ca
            addr.near @a3, der_key
            a4 = 512
            invoke pki.encode_pkcs8_der
            if r0 <=s 0 then
                a0 = 412
                invoke fail
            end
            sv0 = r0
            addr.near @a0, lbl_key
            addr.near @a1, der_key
            a2 = sv0
            addr.near @a3, p_ed_ca_key
            a4 = 413
            invoke emit_pem_file

            movi @a0, pki.KEY_ED25519
            addr.near @a1, seed_ed_leaf
            addr.near @a2, pub_ed_leaf
            addr.near @a3, der_key
            a4 = 512
            invoke pki.encode_pkcs8_der
            if r0 <=s 0 then
                a0 = 414
                invoke fail
            end
            sv0 = r0
            addr.near @a0, lbl_key
            addr.near @a1, der_key
            a2 = sv0
            addr.near @a3, p_ed_leaf_key
            a4 = 415
            invoke emit_pem_file

            // ---- Ed25519 CA cert (self-signed CA, pathlen 1) ----
            addr.near @a0, cn_ca
            a1 = cn_ca_len
            addr.near @a2, cn_ca
            a3 = cn_ca_len
            a4 = 1
            invoke fill_params_common
            addr.near @a0, cp
            movi @t0, 0x1001
            mem64[a0 + pki.CertParams.serial] = t0
            movi @t0, 1
            mem8[a0 + pki.CertParams.has_pathlen] = t0
            mem8[a0 + pki.CertParams.pathlen] = t0
            movi @t0, pki.KEY_ED25519
            mem32[a0 + pki.CertParams.key_type] = t0:32
            mem32[a0 + pki.CertParams.issuer_key_type] = t0:32
            addr.near @t0, pub_ed_ca
            mem64[a0 + pki.CertParams.subject_pub] = t0
            addr.near @t0, seed_ed_ca
            mem64[a0 + pki.CertParams.issuer_priv32] = t0
            addr.near @t0, pub_ed_ca
            mem64[a0 + pki.CertParams.issuer_pub] = t0
            addr.near @a1, der_ca_ed
            a2 = 1024
            invoke pki.sign_cert_der
            if r0 <=s 0 then
                a0 = 420
                invoke fail
            end
            sv0 = r0
            addr.near @t0, len_ca_ed
            mem64[t0] = sv0
            addr.near @a0, lbl_cert
            addr.near @a1, der_ca_ed
            a2 = sv0
            addr.near @a3, p_ed_ca
            a4 = 421
            invoke emit_pem_file

            // ---- Ed25519 leaf cert (signed by Ed CA, SAN DNS+IPv4) ----
            addr.near @a0, cn_leaf
            a1 = cn_leaf_len
            addr.near @a2, cn_ca
            a3 = cn_ca_len
            a4 = 0
            invoke fill_params_common
            addr.near @a0, cp
            movi @t0, 0x1002
            mem64[a0 + pki.CertParams.serial] = t0
            addr.near @t0, san_dns
            mem64[a0 + pki.CertParams.san_dns] = t0
            movi @t0, san_dns_len
            mem64[a0 + pki.CertParams.san_dns_len] = t0
            movi @t1, 0x7f000001
            mem32[a0 + pki.CertParams.san_ip4] = t1:32
            movi @t1, 1
            mem8[a0 + pki.CertParams.has_san_ip4] = t1
            movi @t0, pki.KEY_ED25519
            mem32[a0 + pki.CertParams.key_type] = t0:32
            mem32[a0 + pki.CertParams.issuer_key_type] = t0:32
            addr.near @t0, pub_ed_leaf
            mem64[a0 + pki.CertParams.subject_pub] = t0
            addr.near @t0, seed_ed_ca
            mem64[a0 + pki.CertParams.issuer_priv32] = t0
            addr.near @t0, pub_ed_ca
            mem64[a0 + pki.CertParams.issuer_pub] = t0
            addr.near @a1, der_leaf_ed
            a2 = 1024
            invoke pki.sign_cert_der
            if r0 <=s 0 then
                a0 = 422
                invoke fail
            end
            sv0 = r0
            addr.near @t0, len_leaf_ed
            mem64[t0] = sv0
            addr.near @a0, lbl_cert
            addr.near @a1, der_leaf_ed
            a2 = sv0
            addr.near @a3, p_ed_leaf
            a4 = 423
            invoke emit_pem_file

            // ---- Ed25519 CSR (via xargs pack: a5 -> [dst, cap]) ----
            addr.near @t1, xargs_slot
            addr.near @t0, der_csr
            mem64[t1 + 0] = t0
            movi @t0, 1024
            mem64[t1 + 8] = t0
            movi @a0, pki.KEY_ED25519
            addr.near @a1, cn_leaf
            a2 = cn_leaf_len
            addr.near @a3, seed_ed_leaf
            addr.near @a4, pub_ed_leaf
            a5 = t1
            invoke pki.sign_csr_der
            if r0 <=s 0 then
                a0 = 424
                invoke fail
            end
            sv0 = r0
            addr.near @t0, len_csr_ed
            mem64[t0] = sv0
            addr.near @a0, lbl_csr
            addr.near @a1, der_csr
            a2 = sv0
            addr.near @a3, p_ed_csr
            a4 = 425
            invoke emit_pem_file

            // ---- P-256 CA SPKI + PKCS#8 + PEM ----
            movi @a0, pki.KEY_P256
            addr.near @a1, pub_p256_ca
            addr.near @a2, der_pub
            a3 = 256
            invoke pki.encode_spki_der
            if r0 <=s 0 then
                a0 = 430
                invoke fail
            end
            sv0 = r0
            addr.near @a0, lbl_key
            addr.near @a1, der_pub
            a2 = sv0
            addr.near @a3, p_p256_ca_pub
            a4 = 431
            invoke emit_pem_file

            movi @a0, pki.KEY_P256
            addr.near @a1, priv_p256_ca
            addr.near @a2, pub_p256_ca
            addr.near @a3, der_key
            a4 = 512
            invoke pki.encode_pkcs8_der
            if r0 <=s 0 then
                a0 = 432
                invoke fail
            end
            sv0 = r0
            addr.near @a0, lbl_key
            addr.near @a1, der_key
            a2 = sv0
            addr.near @a3, p_p256_ca_key
            a4 = 433
            invoke emit_pem_file

            movi @a0, pki.KEY_P256
            addr.near @a1, priv_p256_leaf
            addr.near @a2, pub_p256_leaf
            addr.near @a3, der_key
            a4 = 512
            invoke pki.encode_pkcs8_der
            if r0 <=s 0 then
                a0 = 434
                invoke fail
            end
            sv0 = r0
            addr.near @a0, lbl_key
            addr.near @a1, der_key
            a2 = sv0
            addr.near @a3, p_p256_leaf_key
            a4 = 435
            invoke emit_pem_file

            // ---- P-256 CA cert ----
            addr.near @a0, cn_ca
            a1 = cn_ca_len
            addr.near @a2, cn_ca
            a3 = cn_ca_len
            a4 = 1
            invoke fill_params_common
            addr.near @a0, cp
            movi @t0, 0x2001
            mem64[a0 + pki.CertParams.serial] = t0
            movi @t0, 1
            mem8[a0 + pki.CertParams.has_pathlen] = t0
            mem8[a0 + pki.CertParams.pathlen] = t0
            movi @t0, pki.KEY_P256
            mem32[a0 + pki.CertParams.key_type] = t0:32
            mem32[a0 + pki.CertParams.issuer_key_type] = t0:32
            addr.near @t0, pub_p256_ca
            mem64[a0 + pki.CertParams.subject_pub] = t0
            addr.near @t0, priv_p256_ca
            mem64[a0 + pki.CertParams.issuer_priv32] = t0
            addr.near @t0, pub_p256_ca
            mem64[a0 + pki.CertParams.issuer_pub] = t0
            addr.near @a1, der_ca_p256
            a2 = 1024
            invoke pki.sign_cert_der
            if r0 <=s 0 then
                a0 = 440
                invoke fail
            end
            sv0 = r0
            addr.near @t0, len_ca_p256
            mem64[t0] = sv0
            addr.near @a0, lbl_cert
            addr.near @a1, der_ca_p256
            a2 = sv0
            addr.near @a3, p_p256_ca
            a4 = 441
            invoke emit_pem_file

            // ---- P-256 leaf cert (SAN DNS+IPv4) ----
            addr.near @a0, cn_leaf
            a1 = cn_leaf_len
            addr.near @a2, cn_ca
            a3 = cn_ca_len
            a4 = 0
            invoke fill_params_common
            addr.near @a0, cp
            movi @t0, 0x2002
            mem64[a0 + pki.CertParams.serial] = t0
            addr.near @t0, san_dns
            mem64[a0 + pki.CertParams.san_dns] = t0
            movi @t0, san_dns_len
            mem64[a0 + pki.CertParams.san_dns_len] = t0
            movi @t1, 0x7f000001
            mem32[a0 + pki.CertParams.san_ip4] = t1:32
            movi @t1, 1
            mem8[a0 + pki.CertParams.has_san_ip4] = t1
            movi @t0, pki.KEY_P256
            mem32[a0 + pki.CertParams.key_type] = t0:32
            mem32[a0 + pki.CertParams.issuer_key_type] = t0:32
            addr.near @t0, pub_p256_leaf
            mem64[a0 + pki.CertParams.subject_pub] = t0
            addr.near @t0, priv_p256_ca
            mem64[a0 + pki.CertParams.issuer_priv32] = t0
            addr.near @t0, pub_p256_ca
            mem64[a0 + pki.CertParams.issuer_pub] = t0
            addr.near @a1, der_leaf_p256
            a2 = 1024
            invoke pki.sign_cert_der
            if r0 <=s 0 then
                a0 = 442
                invoke fail
            end
            sv0 = r0
            addr.near @t0, len_leaf_p256
            mem64[t0] = sv0
            addr.near @a0, lbl_cert
            addr.near @a1, der_leaf_p256
            a2 = sv0
            addr.near @a3, p_p256_leaf
            a4 = 443
            invoke emit_pem_file

            // ---- P-256 CSR ----
            addr.near @t1, xargs_slot
            addr.near @t0, der_csr
            mem64[t1 + 0] = t0
            movi @t0, 1024
            mem64[t1 + 8] = t0
            movi @a0, pki.KEY_P256
            addr.near @a1, cn_leaf
            a2 = cn_leaf_len
            addr.near @a3, priv_p256_leaf
            addr.near @a4, pub_p256_leaf
            a5 = t1
            invoke pki.sign_csr_der
            if r0 <=s 0 then
                a0 = 444
                invoke fail
            end
            sv0 = r0
            addr.near @t0, len_csr_p256
            mem64[t0] = sv0
            addr.near @a0, lbl_csr
            addr.near @a1, der_csr
            a2 = sv0
            addr.near @a3, p_p256_csr
            a4 = 445
            invoke emit_pem_file
        end
        ret
    end

contract test_pki_verify
    inputs none
    outputs none
    clobbers abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end
test_pki_verify:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            // Ed25519 chain verify: DNS SAN + IP SAN + bad host deny
            addr.near @a0, der_leaf_ed
            addr.near @t0, len_leaf_ed
            a1 = mem64[t0]
            addr.near @a2, der_ca_ed
            addr.near @t0, len_ca_ed
            a3 = mem64[t0]
            addr.near @a4, cn_leaf
            a5 = cn_leaf_len
            invoke verify_with_x509
            if r0 ~= 1 then
                a0 = 500
                invoke fail
            end

            addr.near @a0, der_leaf_ed
            addr.near @t0, len_leaf_ed
            a1 = mem64[t0]
            addr.near @a2, der_ca_ed
            addr.near @t0, len_ca_ed
            a3 = mem64[t0]
            addr.near @a4, host_ip
            a5 = host_ip_len
            invoke verify_with_x509
            if r0 ~= 1 then
                a0 = 501
                invoke fail
            end

            addr.near @a0, der_leaf_ed
            addr.near @t0, len_leaf_ed
            a1 = mem64[t0]
            addr.near @a2, der_ca_ed
            addr.near @t0, len_ca_ed
            a3 = mem64[t0]
            addr.near @a4, host_bad
            a5 = host_bad_len
            invoke verify_with_x509
            if r0 ~= 0 then
                a0 = 502
                invoke fail
            end

            // P-256 chain verify: DNS SAN + IP SAN + bad host deny
            addr.near @a0, der_leaf_p256
            addr.near @t0, len_leaf_p256
            a1 = mem64[t0]
            addr.near @a2, der_ca_p256
            addr.near @t0, len_ca_p256
            a3 = mem64[t0]
            addr.near @a4, cn_leaf
            a5 = cn_leaf_len
            invoke verify_with_x509
            if r0 ~= 1 then
                a0 = 503
                invoke fail
            end

            addr.near @a0, der_leaf_p256
            addr.near @t0, len_leaf_p256
            a1 = mem64[t0]
            addr.near @a2, der_ca_p256
            addr.near @t0, len_ca_p256
            a3 = mem64[t0]
            addr.near @a4, host_ip
            a5 = host_ip_len
            invoke verify_with_x509
            if r0 ~= 1 then
                a0 = 504
                invoke fail
            end

            addr.near @a0, der_leaf_p256
            addr.near @t0, len_leaf_p256
            a1 = mem64[t0]
            addr.near @a2, der_ca_p256
            addr.near @t0, len_ca_p256
            a3 = mem64[t0]
            addr.near @a4, host_bad
            a5 = host_bad_len
            invoke verify_with_x509
            if r0 ~= 0 then
                a0 = 505
                invoke fail
            end

            // x509.parse structural/extensions assertions on Ed CA + leaf
            addr.near @a0, der_ca_ed
            addr.near @t0, len_ca_ed
            a1 = mem64[t0]
            addr.near @a2, x509_cert_slot
            invoke x509.parse
            if r0 ~= 1 then
                a0 = 510
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem8[t1 + x509.X509Cert.is_ca]
            if t0 ~= 1 then
                a0 = 511
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem8[t1 + x509.X509Cert.has_key_usage]
            if t0 ~= 1 then
                a0 = 512
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem16[t1 + x509.X509Cert.key_usage]
            t1 = 4
            t0 &= t1
            if t0 == 0 then
                a0 = 513
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem8[t1 + x509.X509Cert.has_pathlen]
            if t0 ~= 1 then
                a0 = 514
                invoke fail
            end

            addr.near @a0, der_leaf_ed
            addr.near @t0, len_leaf_ed
            a1 = mem64[t0]
            addr.near @a2, x509_cert_slot
            invoke x509.parse
            if r0 ~= 1 then
                a0 = 515
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem8[t1 + x509.X509Cert.version]
            if t0 ~= 2 then
                a0 = 516
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem8[t1 + x509.X509Cert.is_ca]
            if t0 ~= 0 then
                a0 = 517
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem8[t1 + x509.X509Cert.has_eku]
            if t0 ~= 1 then
                a0 = 518
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem8[t1 + x509.X509Cert.eku_server_auth]
            if t0 ~= 1 then
                a0 = 519
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem32[t1 + x509.X509Cert.key_type]
            t1 = 3
            if t0 ~= t1 then
                a0 = 520
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem64[t1 + x509.X509Cert.cn_len]
            t1 = 11
            if t0 ~= t1 then
                a0 = 521
                invoke fail
            end

            addr.near @a0, der_leaf_p256
            addr.near @t0, len_leaf_p256
            a1 = mem64[t0]
            addr.near @a2, x509_cert_slot
            invoke x509.parse
            if r0 ~= 1 then
                a0 = 522
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem32[t1 + x509.X509Cert.key_type]
            t1 = 2
            if t0 ~= t1 then
                a0 = 523
                invoke fail
            end
            addr.near @t1, x509_cert_slot
            t0 = mem8[t1 + x509.X509Cert.eku_server_auth]
            if t0 ~= 1 then
                a0 = 524
                invoke fail
            end
        end
        ret
    end

_start:
    do
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            invoke test_http_parse
            invoke test_http_build
            invoke test_pki_mint
            invoke test_pki_verify
            a0 = 0
            invoke fail
        end
    end

align 0x1000
text_end:
rw_start:
file_end:

align 16
http_req_slot: fill 80, 0
http_resp_slot: fill 32, 0
work_buf: fill 1024, 0
cp: fill 112, 0
xargs_slot: fill 16, 0
x509_req_slot: fill 80, 0
x509_cert_slot: fill 160, 0
chain_ders: fill 8, 0
chain_lens: fill 8, 0
root_ders: fill 8, 0
root_lens: fill 8, 0
len_ca_ed: fill 8, 0
len_leaf_ed: fill 8, 0
len_csr_ed: fill 8, 0
len_ca_p256: fill 8, 0
len_leaf_p256: fill 8, 0
len_csr_p256: fill 8, 0
pub_ed_ca: fill 32, 0
pub_ed_leaf: fill 32, 0
pub_p256_ca: fill 65, 0
pub_p256_leaf: fill 65, 0
der_ca_ed: fill 1024, 0
der_leaf_ed: fill 1024, 0
der_ca_p256: fill 1024, 0
der_leaf_p256: fill 1024, 0
der_key: fill 512, 0
der_pub: fill 256, 0
der_csr: fill 1024, 0
pem_buf: fill 4096, 0
mem_end:
ASM_EOF

for abi in aapcs64 sysv_x64; do
    mkdir -p "$TMP/out_${abi}"
    sed "s|@OUTDIR@|$TMP/out_${abi}|g" "$TMP/runtime.tmpl.asm" > "$TMP/runtime_${abi}.asm"
    ./sapphire build --target "$abi" "$TMP/runtime_${abi}.asm" -o "$TMP/test_${abi}"
    chmod +x "$TMP/test_${abi}"
done

run_a64 "$TMP/test_aapcs64"
echo "PASS: aapcs64 runtime suite passed (exit 0)"
run_x64 "$TMP/test_sysv_x64"
echo "PASS: sysv_x64 runtime suite passed (exit 0)"

echo "=== 4. Host OpenSSL Interop Verification (both architectures' minted artifacts) ==="
if ! command -v openssl >/dev/null 2>&1; then
    echo "FAIL: openssl not found"
    exit 1
fi
for abi in aapcs64 sysv_x64; do
    D="$TMP/out_${abi}"
    openssl verify -CAfile "$D/ed_ca.pem" "$D/ed_leaf.pem"
    openssl verify -CAfile "$D/p256_ca.pem" "$D/p256_leaf.pem"
    for k in ed_ca_key ed_leaf_key p256_ca_key p256_leaf_key; do
        openssl pkey -in "$D/${k}.pem" -check -noout
    done
    for pub in ed_ca_pub p256_ca_pub; do
        openssl pkey -pubin -in "$D/${pub}.pem" -noout
    done
    openssl req -in "$D/ed_csr.pem" -verify -noout
    openssl req -in "$D/p256_csr.pem" -verify -noout
    # Extension assertions (critical BC/KU, EKU, DNS + IP SAN)
    CA_TXT=$(openssl x509 -in "$D/ed_ca.pem" -noout -text)
    grep -Fq "CA:TRUE" <<< "$CA_TXT"
    grep -Fq "X509v3 Basic Constraints: critical" <<< "$CA_TXT"
    grep -Fq "Certificate Sign, CRL Sign" <<< "$CA_TXT"
    LEAF_TXT=$(openssl x509 -in "$D/ed_leaf.pem" -noout -text)
    grep -Fq "CA:FALSE" <<< "$LEAF_TXT"
    grep -Fq "Digital Signature" <<< "$LEAF_TXT"
    grep -Fq "TLS Web Server Authentication" <<< "$LEAF_TXT"
    grep -Fq "TLS Web Client Authentication" <<< "$LEAF_TXT"
    grep -Fq "DNS:example.com" <<< "$LEAF_TXT"
    grep -Fq "IP Address:127.0.0.1" <<< "$LEAF_TXT"
    P256_TXT=$(openssl x509 -in "$D/p256_leaf.pem" -noout -text)
    grep -Fq "ecdsa-with-SHA256" <<< "$P256_TXT"
    grep -Fq "DNS:example.com" <<< "$P256_TXT"
    grep -Fq "IP Address:127.0.0.1" <<< "$P256_TXT"
    echo "PASS: $abi artifacts verified by OpenSSL (verify, pkey -check, req -verify, extensions)"
done

echo "=== ALL PKI + HTTP/1.X HARDENING TESTS PASSED ==="
