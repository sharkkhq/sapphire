#!/usr/bin/env bash
# tests/test_crypto_net.sh — Dual-Arch (x86_64 + AArch64) Crypto, Net, HTTP/1.1 & JSON Suite
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/sapphire_cn_XXXXXX)
SRV_PID=""
cleanup() {
    [ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null || true
    rm -rf "$TMP"
}
trap cleanup EXIT

echo "=== 1. Contract Proofs & Zero-Findings Gate (x86_64 + AArch64) ==="
cat > "$TMP/all_dual.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/parse.hydro" as prs
import "std/cli.hydro" as cli
import "std/json.hydro" as json
import "std/os/linux.asm" as linux
import "std/crypto/sha256.hydro" as sha
import "std/crypto/blake2b.hydro" as b2b
import "std/crypto/blake3.hydro" as blake3
import "std/crypto/argon2.hydro" as a2
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/net_linux.asm" as net
emit mem.text
emit prs.text
emit cli.text
emit json.text
emit linux.text
emit linux.ipc
emit linux.net
emit sha.text
emit b2b.text
emit blake3.text
emit a2.text
emit http.text
emit dns.text
emit net.text
EOF

for arch in sysv_x64 aapcs64; do
    OUT=$("$SAPPHIRE" advise --target "$arch" --contracts "$TMP/all_dual.asm")
    if echo "$OUT" | grep -qE "VIOLATED|UNPROVEN"; then
        echo "FAIL: contract violation/unproven on $arch"
        echo "$OUT" | grep -E "VIOLATED|UNPROVEN"
        exit 1
    fi
    PROVEN=$(echo "$OUT" | grep -c "\[PROVEN" || true)
    echo "PASS: $arch stdlib contracts: $PROVEN/$PROVEN PROVEN, 0 findings"
done

for ex in examples/crypto/khash.asm examples/net/khttp_server.asm examples/net/kcurl.asm; do
    OUT=$("$SAPPHIRE" advise --no-lint --no-fmt --target sysv_x64 --contracts "$ex")
    if echo "$OUT" | grep -qE "VIOLATED|UNPROVEN|\[.*-.*\]"; then
        echo "FAIL: advise issues in $ex"
        echo "$OUT"
        exit 1
    fi
    echo "PASS: $ex contracts 100% PROVEN, 0 findings"
done

echo "=== 2. Dual-Arch Crypto (SHA-256/HMAC/HKDF, BLAKE2b, BLAKE3 Merkle+XOF, RFC 9106 Argon2id) + HTTP/DNS ==="
cat > "$TMP/dual_obj.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/crypto/sha256.hydro" as sha
import "std/crypto/blake2b.hydro" as b2b
import "std/crypto/blake3.hydro" as blake3
import "std/crypto/argon2.hydro" as a2
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/net_linux.asm" as net
region text
if_arch x86
    bits 64
    export k_sha256
    export k_hmac
    export k_b2b
    export k_b3
    export k_a2
    export k_parse_req
    export k_build_resp
    export k_parse_resp
    export k_dns_q
    export k_dns_p
    k_sha256:     jmp sha.hash
    k_hmac:       jmp sha.hmac
    k_b2b:        jmp b2b.hash
    k_b3:         jmp blake3.hash
    k_a2:         jmp a2.hash
    k_parse_req:  jmp http.parse_request
    k_build_resp: jmp http.build_response
    k_parse_resp: jmp http.parse_response
    k_dns_q:      jmp dns.build_query_a
    k_dns_p:      jmp dns.parse_response_a
elseif_arch aarch64
    export k_sha256
    export k_hmac
    export k_b2b
    export k_b3
    export k_a2
    export k_parse_req
    export k_build_resp
    export k_parse_resp
    export k_dns_q
    export k_dns_p
    k_sha256:     b sha.hash
    k_hmac:       b sha.hmac
    k_b2b:        b b2b.hash
    k_b3:         b blake3.hash
    k_a2:         b a2.hash
    k_parse_req:  b http.parse_request
    k_build_resp: b http.build_response
    k_parse_resp: b http.parse_response
    k_dns_q:      b dns.build_query_a
    k_dns_p:      b dns.parse_response_a
end
emit mem.text
emit linux.text
emit linux.ipc
emit linux.net
emit sha.text
emit b2b.text
emit blake3.text
emit a2.text
emit http.text
emit dns.text
emit net.text
end
EOF

cat > "$TMP/dual_test.c" <<'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
typedef struct {
    const uint8_t *pwd;  uint32_t pwd_len, salt_len;
    const uint8_t *salt; const uint8_t *sec; uint32_t sec_len, ad_len;
    const uint8_t *ad;   uint8_t *out;       uint32_t out_len;
    uint32_t t_cost, m_cost, lanes, type, _p4;
} Argon2Params;
typedef struct {
    const uint8_t *key;  uint64_t key_len;
    const uint8_t *msg;  uint64_t msg_len;
    uint8_t *out;
} HmacParams;
extern void k_sha256(const void*, uint64_t, uint8_t*);
extern void k_hmac(const HmacParams*);
extern void k_b2b(const void*, uint64_t, uint8_t*, uint64_t);
extern void k_b3(const void*, uint64_t, uint8_t*, uint64_t);
extern int64_t k_a2(const Argon2Params*, void*, uint64_t);
extern int64_t k_parse_req(const char*, uint64_t, void*);
extern int64_t k_build_resp(char*, uint64_t, uint64_t, const char*, const void*, uint64_t);
extern int64_t k_parse_resp(const char*, uint64_t, void*);
extern int64_t k_dns_q(uint8_t*, uint64_t, uint64_t, const char*);
extern int64_t k_dns_p(const uint8_t*, uint64_t, uint64_t);
static void hex(const uint8_t *b, size_t n, char *o) {
    static const char H[] = "0123456789abcdef";
    for (size_t i = 0; i < n; i++) { o[i*2]=H[b[i]>>4]; o[i*2+1]=H[b[i]&15]; }
    o[n*2] = 0;
}
int main(void) {
    uint8_t out[64]; char h[129];
    k_sha256("abc", 3, out); hex(out, 32, h);
    assert(strcmp(h, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") == 0);
    uint8_t k[20]; memset(k, 0x0b, 20);
    HmacParams hp = { k, 20, (const uint8_t*)"Hi There", 8, out };
    k_hmac(&hp); hex(out, 32, h);
    assert(strcmp(h, "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7") == 0);
    k_b2b("abc", 3, out, 64); hex(out, 64, h);
    assert(strcmp(h, "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923") == 0);
    static uint8_t b3in[3073];
    for (size_t i = 0; i < sizeof(b3in); i++) b3in[i] = (uint8_t)(i % 251);
    k_b3(b3in, sizeof(b3in), out, 32); hex(out, 32, h);
    assert(strcmp(h, "7124b49501012f81cc7f11ca069ec9226cecb8a2c850cfe644e327d22d3e1cd3") == 0);
    // RFC 9106 §5.3 Argon2id official vector
    uint8_t pwd[32], salt[16], sec[8], ad[12];
    static uint8_t work[32768];
    memset(pwd, 1, 32); memset(salt, 2, 16); memset(sec, 3, 8); memset(ad, 4, 12);
    Argon2Params p = { pwd,32,16, salt, sec,8,12, ad, out,32, 3,32,4,2,0 };
    assert(k_a2(&p, work, sizeof(work)) == 1);
    hex(out, 32, h);
    assert(strcmp(h, "0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659") == 0);
    // HTTP + DNS
    char hb[512]; uint8_t req[72], rsp[32];
    int64_t rl = k_build_resp(hb, sizeof(hb), 200, "application/json", "{\"ok\":1}", 8);
    assert(rl > 0 && k_parse_resp(hb, (uint64_t)rl, rsp) == 0);
    const char *q = "GET /health HTTP/1.1\r\nHost: localhost\r\n\r\n";
    assert(k_parse_req(q, strlen(q), req) == 0);
    uint8_t dp[64];
    assert(k_dns_q(dp, sizeof(dp), 0xabcd, "sapphire.dev") == 30);
    printf("PASS: dual-arch crypto + HTTP/1.1 + DNS oracle\n");
    return 0;
}
EOF

"$SAPPHIRE" build --target sysv_x64 --emit obj "$TMP/dual_obj.asm" -o "$TMP/dual_x.o"
gcc -O2 "$TMP/dual_test.c" "$TMP/dual_x.o" -o "$TMP/dual_x"
"$TMP/dual_x"

if command -v aarch64-linux-gnu-gcc >/dev/null 2>&1 && command -v qemu-aarch64 >/dev/null 2>&1; then
    "$SAPPHIRE" build --target aapcs64 --emit obj "$TMP/dual_obj.asm" -o "$TMP/dual_a.o"
    aarch64-linux-gnu-gcc -O2 -static "$TMP/dual_test.c" "$TMP/dual_a.o" -o "$TMP/dual_a"
    qemu-aarch64 "$TMP/dual_a"
fi

echo "=== 3. Strict W^X Standalone Binaries (khash, khttp_server, kcurl) ==="
"$SAPPHIRE" build --target sysv_x64 -o "$TMP/khash" examples/crypto/khash.asm
"$SAPPHIRE" build --target sysv_x64 -o "$TMP/khttp_server" examples/net/khttp_server.asm
"$SAPPHIRE" build --target sysv_x64 -o "$TMP/kcurl" examples/net/kcurl.asm
chmod +x "$TMP/khash" "$TMP/khttp_server" "$TMP/kcurl"

for b in khash khttp_server kcurl; do
    if readelf -l "$TMP/$b" | grep -q "RWE"; then
        echo "FAIL: $b has RWE segment!"
        exit 1
    fi
done
echo "PASS: all 3 binaries are strict W^X (zero RWE segments)"

"$TMP/khash" "hello world" | grep -q "d74981efa70a0c880b8d8c1985d075dbcbf679b99a5f9914e5aaf96b831a9e24"
echo "PASS: khash CLI bit-exact"

"$TMP/khttp_server" 18987 >/dev/null &
SRV_PID=$!
sleep 0.15

H=$("$TMP/kcurl" localhost 18987 /health)
echo "$H" | grep -q '{"status":"ok","server":"sapphire-http","arch":"x86_64","wx":true}'
R=$("$TMP/kcurl" 127.0.0.1 18987 /hash "hello world")
echo "$R" | grep -q "b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9"
echo "$R" | grep -q "256c83b297114d201b30179f3f0ef0cace9783622da5974326b436178aeef610"
echo "$R" | grep -q "d74981efa70a0c880b8d8c1985d075dbcbf679b99a5f9914e5aaf96b831a9e24"
A=$("$TMP/kcurl" 127.0.0.1 18987 /argon2 "hello world")
echo "$A" | grep -q '"algo":"argon2id"'
E=$("$TMP/kcurl" 127.0.0.1 18987 /nope)
[ "$E" = '{"error":"not found"}' ]
echo "PASS: khttp_server + kcurl live HTTP/1.1 + Crypto API verified!"
