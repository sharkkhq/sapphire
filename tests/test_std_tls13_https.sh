#!/usr/bin/env bash
# tests/test_std_tls13_https.sh — Dual-Arch (aapcs64 + sysv_x64) RFC 8446 TLS 1.3 + HTTPS + Live OpenSSL 3.5.8 Interop Suite
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HOST_ARCH="$(uname -m)"
QEMU_X64="${QEMU_X64:-$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)}"
QEMU_A64="${QEMU_A64:-$(command -v qemu-aarch64 || ([ -x /usr/local/bin/qemu-aarch64 ] && echo /usr/local/bin/qemu-aarch64) || true)}"
TMP=$(mktemp -d /tmp/opencode/sapphire_tls13_https_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_tls13_https_XXXXXX)
BG_PIDS=()

cleanup() {
    for p in "${BG_PIDS[@]:-}"; do
        kill "$p" 2>/dev/null || true
        wait "$p" 2>/dev/null || true
    done
    rm -rf "$TMP"
}
trap cleanup EXIT

stop_bg() {
    local p="$1"
    kill "$p" 2>/dev/null || true
    wait "$p" 2>/dev/null || true
}

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only_tls13.asm" <<'EOF'
import "std/net/tls13.hydro" as tls
EOF
cat > "$TMP/import_only_https.asm" <<'EOF'
import "std/net/https.asm" as https
EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only_tls13.asm" -o "$TMP/imp_tls_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_tls_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: tls13.asm import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only_https.asm" -o "$TMP/imp_https_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_https_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: https.asm import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt (tls13.asm & https.asm)"
done

if sed 's://.*::' std/net/tls13.hydro | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/net/tls13.hydro contains OS dependency or syscall/svc"
    exit 1
fi
echo "PASS: std/net/tls13.hydro Layer 1 freestanding (0 OS imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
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
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/linux.asm" as linux
import "std/os/net_linux.asm" as net
import "std/net/https.asm" as https

org 0x400000

emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls.rodata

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
emit http.text
emit dns.text
emit linux.text
emit linux.ipc
emit linux.net
emit net.text
emit https.text
EOF

OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_contracts.asm")
if echo "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "$OUT"
    echo "FAIL: contract violation or unproven routine detected"
    exit 1
fi
SUM_COUNT=$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUM_COUNT" -ne 2 ]; then
    echo "$OUT"
    echo "FAIL: expected clean check summaries for both targets (got $SUM_COUNT)"
    exit 1
fi
PROVEN_X64=$(printf '%s\n' "$OUT" | awk '/^# target: sysv_x64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/' | wc -l)
PROVEN_A64=$(printf '%s\n' "$OUT" | awk '/^# target: aapcs64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/' | wc -l)
if [ "$PROVEN_X64" -lt 200 ] || [ "$PROVEN_A64" -lt 200 ]; then
    echo "FAIL: expected >=200 PROVEN contracts on both targets (got sysv_x64=$PROVEN_X64, aapcs64=$PROVEN_A64)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 ($PROVEN_X64) and aapcs64 ($PROVEN_A64), 0 violated, 0 unproven, 0 findings"

echo "=== 3. Generate Real OpenSSL 3.5.8 Test PKI (Root CA, P-256, Ed25519, RSA-2048, Untrusted CA) ==="
mkdir -p "$TMP/pki" "$TMP/www"
printf 'SAPPHIRE_TLS13_OPENSSL_OK\n' > "$TMP/www/index.txt"

cat > "$TMP/pki/ext_ca.cnf" <<'EOF'
basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign
EOF

cat > "$TMP/pki/ext_leaf.cnf" <<'EOF'
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = serverAuth
subjectAltName = DNS:localhost, DNS:sapphire.local
EOF

# Trusted Root CA (ECDSA P-256)
openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/root.key" 2>/dev/null
openssl req -new -x509 -sha256 -key "$TMP/pki/root.key" -days 30 \
    -subj "/CN=Sapphire Test Root CA" -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" -out "$TMP/pki/root.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/root.pem" -outform DER -out "$TMP/pki/root.der"

# Untrusted Root CA
openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/bad_root.key" 2>/dev/null
openssl req -new -x509 -sha256 -key "$TMP/pki/bad_root.key" -days 30 \
    -subj "/CN=Untrusted Root CA" -addext "basicConstraints=critical,CA:TRUE" \
    -out "$TMP/pki/bad_root.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/bad_root.pem" -outform DER -out "$TMP/pki/bad_root.der"

# Leaf 1: ECDSA P-256
openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/leaf_p256.key" 2>/dev/null
openssl req -new -sha256 -key "$TMP/pki/leaf_p256.key" -subj "/CN=localhost" -out "$TMP/pki/leaf_p256.csr" 2>/dev/null
openssl x509 -req -in "$TMP/pki/leaf_p256.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
    -CAcreateserial -days 30 -sha256 -extfile "$TMP/pki/ext_leaf.cnf" -out "$TMP/pki/leaf_p256.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_p256.pem" -outform DER -out "$TMP/pki/leaf_p256.der"

# Leaf 2: Ed25519
openssl genpkey -algorithm ED25519 -out "$TMP/pki/leaf_ed.key" 2>/dev/null
openssl req -new -key "$TMP/pki/leaf_ed.key" -subj "/CN=localhost" -out "$TMP/pki/leaf_ed.csr" 2>/dev/null
openssl x509 -req -in "$TMP/pki/leaf_ed.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
    -CAcreateserial -days 30 -extfile "$TMP/pki/ext_leaf.cnf" -out "$TMP/pki/leaf_ed.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_ed.pem" -outform DER -out "$TMP/pki/leaf_ed.der"

# Leaf 3: RSA-2048
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$TMP/pki/leaf_rsa.key" 2>/dev/null
openssl req -new -sha256 -key "$TMP/pki/leaf_rsa.key" -subj "/CN=localhost" -out "$TMP/pki/leaf_rsa.csr" 2>/dev/null
openssl x509 -req -in "$TMP/pki/leaf_rsa.csr" -CA "$TMP/pki/root.pem" -CAkey "$TMP/pki/root.key" \
    -CAcreateserial -days 30 -sha256 -extfile "$TMP/pki/ext_leaf.cnf" -out "$TMP/pki/leaf_rsa.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_rsa.pem" -outform DER -out "$TMP/pki/leaf_rsa.der"

# Trusted Root CA 2 (ECDSA P-384 + SHA-384) & Leaf 4 (ECDSA P-384)
openssl ecparam -name secp384r1 -genkey -noout -out "$TMP/pki/root_p384.key" 2>/dev/null
openssl req -new -x509 -sha384 -key "$TMP/pki/root_p384.key" -days 30 \
    -subj "/CN=Sapphire Test P384 Root CA" -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" -out "$TMP/pki/root_p384.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/root_p384.pem" -outform DER -out "$TMP/pki/root_p384.der"

openssl ecparam -name secp384r1 -genkey -noout -out "$TMP/pki/leaf_p384.key" 2>/dev/null
openssl req -new -sha384 -key "$TMP/pki/leaf_p384.key" -subj "/CN=localhost" -out "$TMP/pki/leaf_p384.csr" 2>/dev/null
openssl x509 -req -in "$TMP/pki/leaf_p384.csr" -CA "$TMP/pki/root_p384.pem" -CAkey "$TMP/pki/root_p384.key" \
    -CAcreateserial -days 30 -sha384 -extfile "$TMP/pki/ext_leaf.cnf" -out "$TMP/pki/leaf_p384.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_p384.pem" -outform DER -out "$TMP/pki/leaf_p384.der"

# Trusted Root CA 3 (RSA-2048 + SHA-384) & Leaf 5 (RSA-2048 + SHA-384 with large SAN list > 2048 B DER!)
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$TMP/pki/root_rsa.key" 2>/dev/null
openssl req -new -x509 -sha384 -key "$TMP/pki/root_rsa.key" -days 30 \
    -subj "/CN=Sapphire Test RSA384 Root CA" -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" -out "$TMP/pki/root_rsa.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/root_rsa.pem" -outform DER -out "$TMP/pki/root_rsa.der"

{
    echo "basicConstraints = critical, CA:FALSE"
    echo "keyUsage = critical, digitalSignature"
    echo "extendedKeyUsage = serverAuth"
    printf "subjectAltName = DNS:localhost"
    for i in $(seq -w 1 65); do
        printf ", DNS:san%s.large-cert-test.sapphire.local" "$i"
    done
    echo ""
} > "$TMP/pki/ext_leaf_big_san.cnf"

openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$TMP/pki/leaf_rsa_big.key" 2>/dev/null
openssl req -new -sha384 -key "$TMP/pki/leaf_rsa_big.key" -subj "/CN=localhost" -out "$TMP/pki/leaf_rsa_big.csr" 2>/dev/null
openssl x509 -req -in "$TMP/pki/leaf_rsa_big.csr" -CA "$TMP/pki/root_rsa.pem" -CAkey "$TMP/pki/root_rsa.key" \
    -CAcreateserial -days 30 -sha384 -extfile "$TMP/pki/ext_leaf_big_san.cnf" -out "$TMP/pki/leaf_rsa_big.pem" 2>/dev/null
openssl x509 -in "$TMP/pki/leaf_rsa_big.pem" -outform DER -out "$TMP/pki/leaf_rsa_big.der"

BIG_DER_SZ=$(wc -c < "$TMP/pki/leaf_rsa_big.der")
if [ "$BIG_DER_SZ" -le 2048 ] || [ "$BIG_DER_SZ" -gt 4096 ]; then
    echo "FAIL: expected large-SAN RSA-SHA384 leaf DER size in (2048, 4096], got $BIG_DER_SZ"
    exit 1
fi
echo "PASS: Large-SAN RSA-SHA384 leaf DER is $BIG_DER_SZ bytes (> 2048 B, <= 4096 B)"

# Extract raw keys & emit assembly include file with DER certs + raw keys + current Unix time
python3 - "$TMP/pki" "$TMP/pki_data.inc" <<'PYEOF'
import os, re, subprocess, sys, time

pki_dir, out_path = sys.argv[1], sys.argv[2]

def extract_hex_block(cmd):
    txt = subprocess.check_output(cmd, text=True)
    return txt

# Extract Ed25519 raw 32B priv & 32B pub from openssl pkey -text
ed_txt = extract_hex_block(["openssl", "pkey", "-in", f"{pki_dir}/leaf_ed.key", "-text", "-noout"])
def parse_colon_hex(text, header):
    m = re.search(rf"{header}:\s*\n((?:\s+[0-9a-fA-F:]+\n)+)", text)
    assert m, f"missing {header} in:\n{text}"
    h = re.sub(r"[^0-9a-fA-F]", "", m.group(1))
    return bytes.fromhex(h)

ed_priv = parse_colon_hex(ed_txt, "priv")
ed_pub  = parse_colon_hex(ed_txt, "pub")
assert len(ed_priv) == 32 and len(ed_pub) == 32

# Extract P-256 raw 32B priv scalar
p256_txt = extract_hex_block(["openssl", "ec", "-in", f"{pki_dir}/leaf_p256.key", "-text", "-noout"])
p256_priv = parse_colon_hex(p256_txt, "priv")
if len(p256_priv) == 33 and p256_priv[0] == 0:
    p256_priv = p256_priv[1:]
p256_priv = p256_priv.rjust(32, b"\x00")
assert len(p256_priv) == 32

def emit_bytes(f, name, data):
    f.write(f"align 8\n{name}:\n")
    for i in range(0, len(data), 16):
        chunk = ", ".join(f"0x{b:02x}" for b in data[i:i+16])
        f.write(f"    byte {chunk}\n")
    f.write(f"{name}_LEN = {len(data)}\n\n")

with open(out_path, "w") as f:
    f.write(f"TEST_NOW_UNIX = {int(time.time())}\n\n")
    for name, fn in [
        ("CERT_ROOT_DER", "root.der"),
        ("CERT_ROOT_P384_DER", "root_p384.der"),
        ("CERT_ROOT_RSA_DER", "root_rsa.der"),
        ("CERT_BAD_ROOT_DER", "bad_root.der"),
        ("CERT_LEAF_P256_DER", "leaf_p256.der"),
        ("CERT_LEAF_ED_DER", "leaf_ed.der"),
    ]:
        with open(f"{pki_dir}/{fn}", "rb") as cf:
            emit_bytes(f, name, cf.read())
    emit_bytes(f, "KEY_ED_PRIV32", ed_priv)
    emit_bytes(f, "KEY_ED_PUB32", ed_pub)
    emit_bytes(f, "KEY_P256_PRIV32", p256_priv)
PYEOF
echo "PASS: Generated OpenSSL 3.5.8 PKI (Root CA, P-256, Ed25519, RSA-2048)"

# ============================================================================
# Write Freestanding W^X ELF64 Test Binaries (Dual-Arch Portable!)
# ============================================================================

# ---- Binary A: Pure-Sapphire Sans-IO Client <-> Server + Negative Security Suite ----
cat > "$TMP/test_sansio.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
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
import "std/os/linux.asm" as linux

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls.rodata

include "pki_data.inc"

sni_ok:
    byte "localhost"
SNI_OK_LEN = 9
sni_bad:
    byte "wrong.example"
SNI_BAD_LEN = 13

seed_c:
    byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88
    byte 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff, 0x01
    byte 0x12, 0x23, 0x34, 0x45, 0x56, 0x67, 0x78, 0x89
    byte 0x9a, 0xab, 0xbc, 0xcd, 0xde, 0xef, 0xf0, 0x02

seed_s:
    byte 0xa1, 0xb2, 0xc3, 0xd4, 0xe5, 0xf6, 0x07, 0x18
    byte 0x29, 0x3a, 0x4b, 0x5c, 0x6d, 0x7e, 0x8f, 0x90
    byte 0x51, 0x62, 0x73, 0x84, 0x95, 0xa6, 0xb7, 0xc8
    byte 0xd9, 0xea, 0xfb, 0x0c, 0x1d, 0x2e, 0x3f, 0x40

msg_c2s:
    byte "Hello from Sapphire TLS 1.3 client!"
MSG_C2S_LEN = 33

msg_s2c:
    byte "Greetings from Sapphire TLS 1.3 server!"
MSG_S2C_LEN = 37

align 16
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
emit linux.text

// Helper: feed all concatenated TLS records from [buf..buf+len) into conn with io.
// Returns last status (TLS_OK / TLS_ESTABLISHED / TLS_CLOSED / TLS_ERR).
contract feed_stream
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 7424
    stack_net 0
end

align 16
feed_stream:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, buf_s @ abi.s1, len_s @ abi.s2
        let io_s @ abi.s3, pos_s @ abi.s4, st_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            conn_s = a0
            buf_s = a1
            len_s = a2
            io_s = a3
            pos_s = 0
            st_s = tls.TLS_OK

            while pos_s <u len_s do
                t0 = pos_s
                t0 += 5
                if t0 >u len_s then
                    st_s = tls.TLS_ERR
                    break
                end
                a0 = buf_s
                a0 += pos_s
                t0 = mem8[a0 + 3]
                t0 <<= 8
                t1 = mem8[a0 + 4]
                t0 |= t1
                t0 += 5
                t1 = pos_s
                t1 += t0
                if t1 >u len_s then
                    st_s = tls.TLS_ERR
                    break
                end

                a1 = a0
                a0 = conn_s
                a2 = t0
                a3 = io_s
                invoke tls.feed_record
                st_s = rv
                if st_s <s 0 then
                    break
                end

                a0 = buf_s
                a0 += pos_s
                t0 = mem8[a0 + 3]
                t0 <<= 8
                t1 = mem8[a0 + 4]
                t0 |= t1
                t0 += 5
                pos_s += t0
            end
            rv = st_s
        end
        ret
    end

// run_case(cipher_pref: u32, key_type: u32, neg_mode: u32) -> bool (1=expected pass/reject, 0=FAIL)
// neg_mode:
//   0 = normal positive full handshake + bidirectional app data + close_notify
//   1 = untrusted root -> MUST fail
//   2 = wrong SNI hostname -> MUST fail
//   3 = tampered server encrypted flight -> MUST fail
//   4 = tampered app record -> MUST fail
//   5 = tampered client Finished -> server MUST fail
contract run_case
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 7680
    stack_net 0
end

align 16
run_case:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let cs_s @ abi.s0, kt_s @ abi.s1, neg_s @ abi.s2, ok_s @ abi.s3
        let cconn @ abi.s4, sconn @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ccfg: tls.Tls13ClientCfg, scfg: tls.Tls13ServerCfg, io: tls.Tls13Io, root_ders: u64, root_lens: u64, app_len: u64), align 16
            cs_s = a0
            kt_s = a1
            neg_s = a2
            ok_s = 0

            addr.near @cconn, g_client_conn
            addr.near @sconn, g_server_conn

            // Setup root trust anchor (untrusted for neg_mode == 1 and 7)
            if neg_s == 1 then
                addr.near @t0, CERT_BAD_ROOT_DER
                movi @t1, CERT_BAD_ROOT_DER_LEN
            else
                if neg_s == 7 then
                    addr.near @t0, CERT_BAD_ROOT_DER
                    movi @t1, CERT_BAD_ROOT_DER_LEN
                else
                    addr.near @t0, CERT_ROOT_DER
                    movi @t1, CERT_ROOT_DER_LEN
                end
            end
            mem64[stack + frame.root_ders] = t0
            mem64[stack + frame.root_lens] = t1

            // Setup ClientCfg (wrong hostname for neg_mode == 2 and 8)
            if neg_s == 2 then
                addr.near @t0, sni_bad
                t1 = SNI_BAD_LEN
            else
                if neg_s == 8 then
                    addr.near @t0, sni_bad
                    t1 = SNI_BAD_LEN
                else
                    if neg_s == 6 then
                        addr.near @t0, sni_ok
                        t1 = 0
                    else
                        addr.near @t0, sni_ok
                        t1 = SNI_OK_LEN
                    end
                end
            end
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.sni_ptr] = t0
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.sni_len] = t1
            addr_stack @t0, frame.root_ders
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_ders] = t0
            addr_stack @t0, frame.root_lens
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_lens] = t0
            t0 = 1
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_count] = t0
            movi @t0, TEST_NOW_UNIX
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.now_unix] = t0
            addr.near @t0, seed_c
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.seed32] = t0
            mem32[stack + frame.ccfg + tls.Tls13ClientCfg.cipher_pref] = cs_s:32
            t0 = 0
            if neg_s == 7 then
                t0 = tls.TLS_VERIFY_INSECURE_NO_VERIFY
            end
            if neg_s == 8 then
                t0 = tls.TLS_VERIFY_SKIP_HOSTNAME
            end
            mem32[stack + frame.ccfg + tls.Tls13ClientCfg.verify_flags] = t0:32
            t0 = 0
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.alpn_ptr] = t0
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.alpn_len] = t0
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_ptr] = t0
            mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_len] = t0

            // Setup ServerCfg
            if kt_s == x509.X509_KEY_ED25519 then
                addr.near @t0, CERT_LEAF_ED_DER
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_der] = t0
                movi @t0, CERT_LEAF_ED_DER_LEN
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_len] = t0
                addr.near @t0, KEY_ED_PRIV32
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.priv32] = t0
                addr.near @t0, KEY_ED_PUB32
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.pub_ptr] = t0
            else
                addr.near @t0, CERT_LEAF_P256_DER
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_der] = t0
                movi @t0, CERT_LEAF_P256_DER_LEN
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_len] = t0
                addr.near @t0, KEY_P256_PRIV32
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.priv32] = t0
                t0 = 0
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.pub_ptr] = t0
            end
            addr.near @t0, seed_s
            mem64[stack + frame.scfg + tls.Tls13ServerCfg.seed32] = t0
            mem32[stack + frame.scfg + tls.Tls13ServerCfg.key_type] = kt_s:32
            mem32[stack + frame.scfg + tls.Tls13ServerCfg.cipher_pref] = cs_s:32
            t0 = 0
            mem64[stack + frame.scfg + tls.Tls13ServerCfg.extra_cert_der] = t0
            mem64[stack + frame.scfg + tls.Tls13ServerCfg.extra_cert_len] = t0
            mem64[stack + frame.scfg + tls.Tls13ServerCfg.alpn_ptr] = t0
            mem64[stack + frame.scfg + tls.Tls13ServerCfg.alpn_len] = t0
            mem64[stack + frame.scfg + tls.Tls13ServerCfg.quic_tp_ptr] = t0
            mem64[stack + frame.scfg + tls.Tls13ServerCfg.quic_tp_len] = t0

            // Init client & server
            a0 = cconn
            addr_stack @a1, frame.ccfg
            invoke tls.client_init
            if neg_s == 6 then
                if rv0 == 0 then
                    ok_s = 1
                end
            else
            if rv0 ~= 0 then
                a0 = sconn
                addr_stack @a1, frame.scfg
                invoke tls.server_init
                if rv0 ~= 0 then
                    // 1. Client emits ClientHello -> g_buf_c2s
                    a0 = cconn
                    addr.near @a1, g_buf_c2s
                    a2 = 16384
                    invoke tls.client_start
                    if rv1 ~= 0 then
                        // 2. Server consumes ClientHello, emits ServerHello + CCS + encrypted flight -> g_buf_s2c
                        addr.near @t0, g_buf_s2c
                        mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
                        t0 = 16384
                        mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
                        t0 = 0
                        mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
                        mem64[stack + frame.io + tls.Tls13Io.app_buf] = t0
                        mem64[stack + frame.io + tls.Tls13Io.app_cap] = t0
                        mem64[stack + frame.io + tls.Tls13Io.app_len] = t0

                        a2 = rv0
                        a0 = sconn
                        addr.near @a1, g_buf_c2s
                        addr_stack @a3, frame.io
                        invoke feed_stream
                        if rv0 == tls.TLS_OK then
                            a2 = mem64[stack + frame.io + tls.Tls13Io.tx_len]
                            // For neg_mode == 3: flip a byte inside server's encrypted flight
                            if neg_s == 3 then
                                addr.near @t0, g_buf_s2c
                                t1 = a2
                                t1 -= 20
                                a0 = mem8[t0 + t1]
                                a0 ~= 0x01
                                mem8[t0 + t1] = a0
                            end

                            // 3. Client consumes server flight, emits CCS + client Finished -> g_buf_c2s
                            addr.near @t0, g_buf_c2s
                            mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
                            t0 = 16384
                            mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
                            t0 = 0
                            mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0

                            a0 = cconn
                            addr.near @a1, g_buf_s2c
                            // a2 already holds server flight len
                            addr_stack @a3, frame.io
                            invoke feed_stream

                            if neg_s == 1 then
                                if rv0 <s 0 then
                                    ok_s = 1
                                end
                            else
                                if neg_s == 2 then
                                    if rv0 <s 0 then
                                        ok_s = 1
                                    end
                                else
                                    if neg_s == 3 then
                                        if rv0 <s 0 then
                                            ok_s = 1
                                        end
                                    else
                                        // Expect TLS_ESTABLISHED on client
                                        if rv0 == tls.TLS_ESTABLISHED then
                                            a2 = mem64[stack + frame.io + tls.Tls13Io.tx_len]
                                            // For neg_mode == 5: flip a byte in client Finished record
                                            if neg_s == 5 then
                                                addr.near @t0, g_buf_c2s
                                                t1 = a2
                                                t1 -= 5
                                                a0 = mem8[t0 + t1]
                                                a0 ~= 0x01
                                                mem8[t0 + t1] = a0
                                            end

                                            // 4. Server consumes client CCS + Finished
                                            t0 = 0
                                            mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
                                            a0 = sconn
                                            addr.near @a1, g_buf_c2s
                                            addr_stack @a3, frame.io
                                            invoke feed_stream

                                            if neg_s == 5 then
                                                if rv0 <s 0 then
                                                    ok_s = 1
                                                end
                                            else
                                                if rv0 == tls.TLS_ESTABLISHED then
                                                    // 5. Client -> Server app data
                                                    a0 = cconn
                                                    addr.near @a1, msg_c2s
                                                    a2 = MSG_C2S_LEN
                                                    addr.near @a3, g_buf_c2s
                                                    a4 = 16384
                                                    invoke tls.write_app
                                                    if rv1 ~= 0 then
                                                        a2 = rv0
                                                        if neg_s == 4 then
                                                            addr.near @t0, g_buf_c2s
                                                            a0 = mem8[t0 + 10]
                                                            a0 ~= 0x01
                                                            mem8[t0 + 10] = a0
                                                        end

                                                        addr.near @t0, g_app_buf
                                                        mem64[stack + frame.io + tls.Tls13Io.app_buf] = t0
                                                        t0 = 4096
                                                        mem64[stack + frame.io + tls.Tls13Io.app_cap] = t0
                                                        t0 = 0
                                                        mem64[stack + frame.io + tls.Tls13Io.app_len] = t0
                                                        mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0

                                                        a0 = sconn
                                                        addr.near @a1, g_buf_c2s
                                                        addr_stack @a3, frame.io
                                                        invoke tls.feed_record

                                                        if neg_s == 4 then
                                                            if rv0 <s 0 then
                                                                ok_s = 1
                                                            end
                                                        else
                                                            if rv0 == tls.TLS_ESTABLISHED then
                                                                t0 = mem64[stack + frame.io + tls.Tls13Io.app_len]
                                                                if t0 == MSG_C2S_LEN then
                                                                    addr.near @a0, g_app_buf
                                                                    addr.near @a1, msg_c2s
                                                                    a2 = MSG_C2S_LEN
                                                                    invoke tls.tls13_ct_eq
                                                                    if rv0 ~= 0 then
                                                                        // 6. Server -> Client app data
                                                                        a0 = sconn
                                                                        addr.near @a1, msg_s2c
                                                                        a2 = MSG_S2C_LEN
                                                                        addr.near @a3, g_buf_s2c
                                                                        a4 = 16384
                                                                        invoke tls.write_app
                                                                        if rv1 ~= 0 then
                                                                            a2 = rv0
                                                                            t0 = 0
                                                                            mem64[stack + frame.io + tls.Tls13Io.app_len] = t0
                                                                            a0 = cconn
                                                                            addr.near @a1, g_buf_s2c
                                                                            addr_stack @a3, frame.io
                                                                            invoke tls.feed_record
                                                                            if rv0 == tls.TLS_ESTABLISHED then
                                                                                t0 = mem64[stack + frame.io + tls.Tls13Io.app_len]
                                                                                if t0 == MSG_S2C_LEN then
                                                                                    addr.near @a0, g_app_buf
                                                                                    addr.near @a1, msg_s2c
                                                                                    a2 = MSG_S2C_LEN
                                                                                    invoke tls.tls13_ct_eq
                                                                                    if rv0 ~= 0 then
                                                                                        // 7. Client -> Server close_notify
                                                                                        a0 = cconn
                                                                                        addr.near @a1, g_buf_c2s
                                                                                        a2 = 16384
                                                                                        invoke tls.close_notify
                                                                                        if rv1 ~= 0 then
                                                                                            a2 = rv0
                                                                                            a0 = sconn
                                                                                            addr.near @a1, g_buf_c2s
                                                                                            addr_stack @a3, frame.io
                                                                                            invoke tls.feed_record
                                                                                            if rv0 == tls.TLS_CLOSED then
                                                                                                ok_s = 1
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            end
            rv0 = ok_s
        end
        ret
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0
        // 1a: 0x1301 + Ed25519
        a0 = tls.TLS_AES_128_GCM_SHA256
        a1 = x509.X509_KEY_ED25519
        a2 = 0
        invoke run_case
        if rv == 0 then
            a0 = 11
            invoke linux.exit
        end

        // 1b: 0x1303 + Ed25519
        a0 = tls.TLS_CHACHA20_POLY1305_SHA256
        a1 = x509.X509_KEY_ED25519
        a2 = 0
        invoke run_case
        if rv == 0 then
            a0 = 12
            invoke linux.exit
        end

        // 1c: 0x1301 + P-256
        a0 = tls.TLS_AES_128_GCM_SHA256
        a1 = x509.X509_KEY_P256
        a2 = 0
        invoke run_case
        if rv == 0 then
            a0 = 13
            invoke linux.exit
        end

        // 1d: 0x1303 + P-256
        a0 = tls.TLS_CHACHA20_POLY1305_SHA256
        a1 = x509.X509_KEY_P256
        a2 = 0
        invoke run_case
        if rv == 0 then
            a0 = 14
            invoke linux.exit
        end

        // 1e: Untrusted Root CA -> MUST reject
        a0 = tls.TLS_AES_128_GCM_SHA256
        a1 = x509.X509_KEY_ED25519
        a2 = 1
        invoke run_case
        if rv == 0 then
            a0 = 15
            invoke linux.exit
        end

        // 1f: Wrong SNI hostname -> MUST reject
        a0 = tls.TLS_AES_128_GCM_SHA256
        a1 = x509.X509_KEY_P256
        a2 = 2
        invoke run_case
        if rv == 0 then
            a0 = 16
            invoke linux.exit
        end

        // 1g: Tampered server flight -> MUST reject
        a0 = tls.TLS_CHACHA20_POLY1305_SHA256
        a1 = x509.X509_KEY_ED25519
        a2 = 3
        invoke run_case
        if rv == 0 then
            a0 = 17
            invoke linux.exit
        end

        // 1h: Tampered app record -> MUST reject
        a0 = tls.TLS_AES_128_GCM_SHA256
        a1 = x509.X509_KEY_ED25519
        a2 = 4
        invoke run_case
        if rv == 0 then
            a0 = 18
            invoke linux.exit
        end

        // 1i: Tampered client Finished -> server MUST reject
        a0 = tls.TLS_CHACHA20_POLY1305_SHA256
        a1 = x509.X509_KEY_P256
        a2 = 5
        invoke run_case
        if rv == 0 then
            a0 = 19
            invoke linux.exit
        end

        // 1j: Empty sni_len == 0 -> client_init MUST fail closed
        a0 = tls.TLS_AES_128_GCM_SHA256
        a1 = x509.X509_KEY_P256
        a2 = 6
        invoke run_case
        if rv == 0 then
            a0 = 20
            invoke linux.exit
        end

        // 1k: Untrusted root + TLS_VERIFY_INSECURE_NO_VERIFY -> MUST succeed
        a0 = tls.TLS_AES_128_GCM_SHA256
        a1 = x509.X509_KEY_P256
        a2 = 7
        invoke run_case
        if rv == 0 then
            a0 = 21
            invoke linux.exit
        end

        // 1l: Wrong SNI hostname + TLS_VERIFY_SKIP_HOSTNAME -> MUST succeed
        a0 = tls.TLS_CHACHA20_POLY1305_SHA256
        a1 = x509.X509_KEY_ED25519
        a2 = 8
        invoke run_case
        if rv == 0 then
            a0 = 22
            invoke linux.exit
        end

        a0 = 0
        invoke linux.exit
    end

align 4096
text_end:
rw_start:
align 16
g_client_conn:
    fill tls.Tls13Conn.SIZE, 0
align 16
g_server_conn:
    fill tls.Tls13Conn.SIZE, 0
align 16
g_buf_c2s:
    fill 16384, 0
align 16
g_buf_s2c:
    fill 16384, 0
align 16
g_app_buf:
    fill 4096, 0
file_end:
align 4096
mem_end:
EOF

# ---- Binary B: Live HTTPS Client (connects to 127.0.0.1:<port> over TCP + TLS 1.3 + HTTP/1.1) ----
cat > "$TMP/https_client.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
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
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/linux.asm" as linux
import "std/os/net_linux.asm" as net
import "std/net/https.asm" as https

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls.rodata

include "pki_data.inc"

sni_ok:
    byte "localhost"
SNI_OK_LEN = 9
sni_bad:
    byte "wrong.example"
SNI_BAD_LEN = 13

http_req:
    byte "GET /index.txt HTTP/1.1", 13, 10
    byte "Host: localhost", 13, 10
    byte "Connection: close", 13, 10, 13, 10
HTTP_REQ_LEN = 63
assert $ - http_req == HTTP_REQ_LEN

expect_marker:
    byte "SAPPHIRE_TLS13_OPENSSL_OK"
EXPECT_LEN = 25
assert $ - expect_marker == EXPECT_LEN

align 16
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
emit http.text
emit dns.text
emit linux.text
emit linux.ipc
emit linux.net
emit net.text
emit https.text

// parse_u64(cstr) -> u64
contract parse_u64
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 16
parse_u64:
    do
        let s @ abi.arg0, acc @ abi.arg1, c @ abi.t0, ten @ abi.t1, rv @ abi.ret0
        acc = 0
        ten = 10
        while ten ~= 0 do
            c = mem8[s]
            if c <u 48 then
                break
            end
            if c >u 57 then
                break
            end
            acc *= ten
            c -= 48
            acc += c
            s += 1
        end
        rv = acc
        ret
    end

// client_main(port, cipher_pref, bad_sni) -> exit_code
contract client_main
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 7680
    stack_net 0
end
align 16
client_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let port_s @ abi.s0, cs_s @ abi.s1, bad_s @ abi.s2, fd_s @ abi.s3, conn_s @ abi.s4, tot_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ccfg: tls.Tls13ClientCfg, resp: http.HttpResponse, seed32: u8[32], root_ders: u64[3], root_lens: u64[3]), align 16
            port_s = a0
            cs_s = a1
            bad_s = a2
            addr.near @conn_s, g_conn

            // Seed CSPRNG from kernel getrandom
            addr_stack @a0, frame.seed32
            a1 = 32
            a2 = 0
            invoke linux.getrandom
            if rv <s 32 then
                rv = 2
            else
                addr.near @t0, CERT_ROOT_DER
                mem64[stack + frame.root_ders + 0] = t0
                movi @t0, CERT_ROOT_DER_LEN
                mem64[stack + frame.root_lens + 0] = t0
                addr.near @t0, CERT_ROOT_P384_DER
                mem64[stack + frame.root_ders + 8] = t0
                movi @t0, CERT_ROOT_P384_DER_LEN
                mem64[stack + frame.root_lens + 8] = t0
                addr.near @t0, CERT_ROOT_RSA_DER
                mem64[stack + frame.root_ders + 16] = t0
                movi @t0, CERT_ROOT_RSA_DER_LEN
                mem64[stack + frame.root_lens + 16] = t0

                if bad_s ~= 0 then
                    addr.near @t0, sni_bad
                    t1 = SNI_BAD_LEN
                else
                    addr.near @t0, sni_ok
                    t1 = SNI_OK_LEN
                end
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.sni_ptr] = t0
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.sni_len] = t1
                addr_stack @t0, frame.root_ders
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_ders] = t0
                addr_stack @t0, frame.root_lens
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_lens] = t0
                t0 = 3
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.roots_count] = t0
                movi @t0, TEST_NOW_UNIX
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.now_unix] = t0
                addr_stack @t0, frame.seed32
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.seed32] = t0
                mem32[stack + frame.ccfg + tls.Tls13ClientCfg.cipher_pref] = cs_s:32
                t0 = 0
                mem32[stack + frame.ccfg + tls.Tls13ClientCfg.verify_flags] = t0:32
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.alpn_ptr] = t0
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.alpn_len] = t0
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_ptr] = t0
                mem64[stack + frame.ccfg + tls.Tls13ClientCfg.quic_tp_len] = t0

                a0 = conn_s
                addr_stack @a1, frame.ccfg
                invoke tls.client_init
                if rv == 0 then
                    rv = 3
                else
                    // Connect to 127.0.0.1 (0x0100007f in network byte order)
                    movi @a0, 0x0100007f
                    a1 = port_s
                    invoke net.tcp_connect
                    if rv <s 0 then
                        rv = 4
                    else
                        fd_s = rv
                        a0 = conn_s
                        a1 = fd_s
                        addr.near @a2, g_io_buf
                        movi @a3, 36864
                        invoke https.handshake
                        if rv == 0 then
                            a0 = fd_s
                            invoke linux.close
                            rv = 5
                        else
                            // Send HTTP GET
                            a0 = conn_s
                            a1 = fd_s
                            addr.near @a2, http_req
                            a3 = HTTP_REQ_LEN
                            addr.near @a4, g_io_buf
                            a5 = 16645
                            invoke https.send
                            if rv <s 0 then
                                a0 = fd_s
                                invoke linux.close
                                rv = 6
                            else
                                // Receive HTTP response until EOF/close_notify or buffer full
                                tot_s = 0
                                while tot_s <u 4000 do
                                    a0 = conn_s
                                    a1 = fd_s
                                    addr.near @a2, g_http_buf
                                    a2 += tot_s
                                    a3 = 4096
                                    a3 -= tot_s
                                    addr.near @a4, g_io_buf
                                    a5 = 16645
                                    invoke https.recv
                                    if rv <=s 0 then
                                        break
                                    end
                                    tot_s += rv
                                end

                                // Send close_notify and close TCP socket
                                a0 = conn_s
                                a1 = fd_s
                                addr.near @a2, g_io_buf
                                a3 = 16645
                                invoke https.close
                                a0 = fd_s
                                invoke linux.close

                                // Parse HTTP response & verify 200 OK + body marker
                                addr.near @a0, g_http_buf
                                a1 = tot_s
                                addr_stack @a2, frame.resp
                                invoke http.parse_response
                                if rv <s 0 then
                                    rv = 7
                                else
                                    t0 = mem32[stack + frame.resp + http.HttpResponse.status_code]
                                    if t0 ~= 200 then
                                        rv = 8
                                    else
                                        // Search for EXPECT_MARKER in g_http_buf[0..tot_s)
                                        rv = 9
                                        cs_s = 0
                                        while cs_s <u tot_s do
                                            t0 = cs_s
                                            t0 += EXPECT_LEN
                                            if t0 >u tot_s then
                                                break
                                            end
                                            addr.near @a0, g_http_buf
                                            a0 += cs_s
                                            addr.near @a1, expect_marker
                                            a2 = EXPECT_LEN
                                            invoke tls.tls13_ct_eq
                                            if rv ~= 0 then
                                                rv = 0
                                                break
                                            end
                                            rv = 9
                                            cs_s += 1
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

align 16
_start:
    // Read argc/argv from initial Linux stack (sp / rsp)
    if_arch aarch64
        mov x19, sp
        ldr x20, [x19, 0]       // argc
        cmp x20, 4
        b.lo .bad_args
        ldr x0, [x19, 16]       // argv[1] = port
        bl parse_u64
        mov x21, x0
        ldr x0, [x19, 24]       // argv[2] = cipher_pref (0, 4865=0x1301, 4867=0x1303)
        bl parse_u64
        mov x22, x0
        ldr x0, [x19, 32]       // argv[3] = bad_sni (0 or 1)
        bl parse_u64
        mov x2, x0
        mov x0, x21
        mov x1, x22
        bl client_main
        bl linux.exit
    .bad_args:
        mov x0, 1
        bl linux.exit
    elseif_arch x86
        mov rbx, rsp
        mov r12, [rbx + 0]      // argc
        cmp r12, 4
        jb .bad_args
        mov rdi, [rbx + 16]     // argv[1] = port
        call parse_u64
        mov r13, rax
        mov rdi, [rbx + 24]     // argv[2] = cipher_pref
        call parse_u64
        mov r14, rax
        mov rdi, [rbx + 32]     // argv[3] = bad_sni
        call parse_u64
        mov rdx, rax
        mov rdi, r13
        mov rsi, r14
        call client_main
        mov rdi, rax
        call linux.exit
    .bad_args:
        mov edi, 1
        call linux.exit
    end

align 4096
text_end:
rw_start:
align 16
g_conn:
    fill tls.Tls13Conn.SIZE, 0
align 16
g_io_buf:
    fill 36864, 0
align 16
g_http_buf:
    fill 4096, 0
file_end:
align 4096
mem_end:
EOF

# ---- Binary C: Live HTTPS Server (listens on 127.0.0.1:<port>, serves HTTP/1.1 200 JSON over TLS 1.3) ----
cat > "$TMP/https_server.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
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
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/linux.asm" as linux
import "std/os/net_linux.asm" as net
import "std/net/https.asm" as https

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
emit sha512.rodata
emit aes.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit rec.rodata
emit tls.rodata

include "pki_data.inc"

ctype_json:
    byte "application/json", 0
resp_body:
    byte "{\"status\":\"ok\",\"tls\":\"1.3\",\"engine\":\"sapphire\"}"
RESP_BODY_LEN = 47
assert $ - resp_body == RESP_BODY_LEN

align 16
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
emit http.text
emit dns.text
emit linux.text
emit linux.ipc
emit linux.net
emit net.text
emit https.text

contract parse_u64
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 16
parse_u64:
    do
        let s @ abi.arg0, acc @ abi.arg1, c @ abi.t0, ten @ abi.t1, rv @ abi.ret0
        acc = 0
        ten = 10
        while ten ~= 0 do
            c = mem8[s]
            if c <u 48 then
                break
            end
            if c >u 57 then
                break
            end
            acc *= ten
            c -= 48
            acc += c
            s += 1
        end
        rv = acc
        ret
    end

// server_main(port, key_type) -> exit_code
contract server_main
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 7680
    stack_net 0
end
align 16
server_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0
        let port_s @ abi.s0, kt_s @ abi.s1, lfd_s @ abi.s2, cfd_s @ abi.s3, conn_s @ abi.s4, rlen_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(scfg: tls.Tls13ServerCfg, req: http.HttpRequest, seed32: u8[32]), align 16
            port_s = a0
            kt_s = a1
            addr.near @conn_s, g_conn

            addr_stack @a0, frame.seed32
            a1 = 32
            a2 = 0
            invoke linux.getrandom
            if rv <s 32 then
                rv = 2
            else
                if kt_s == x509.X509_KEY_ED25519 then
                    addr.near @t0, CERT_LEAF_ED_DER
                    mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_der] = t0
                    movi @t0, CERT_LEAF_ED_DER_LEN
                    mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_len] = t0
                    addr.near @t0, KEY_ED_PRIV32
                    mem64[stack + frame.scfg + tls.Tls13ServerCfg.priv32] = t0
                    addr.near @t0, KEY_ED_PUB32
                    mem64[stack + frame.scfg + tls.Tls13ServerCfg.pub_ptr] = t0
                else
                    addr.near @t0, CERT_LEAF_P256_DER
                    mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_der] = t0
                    movi @t0, CERT_LEAF_P256_DER_LEN
                    mem64[stack + frame.scfg + tls.Tls13ServerCfg.cert_len] = t0
                    addr.near @t0, KEY_P256_PRIV32
                    mem64[stack + frame.scfg + tls.Tls13ServerCfg.priv32] = t0
                    t0 = 0
                    mem64[stack + frame.scfg + tls.Tls13ServerCfg.pub_ptr] = t0
                end
                addr_stack @t0, frame.seed32
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.seed32] = t0
                mem32[stack + frame.scfg + tls.Tls13ServerCfg.key_type] = kt_s:32
                t0 = 0
                mem32[stack + frame.scfg + tls.Tls13ServerCfg.cipher_pref] = t0:32
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.extra_cert_der] = t0
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.extra_cert_len] = t0
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.alpn_ptr] = t0
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.alpn_len] = t0
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.quic_tp_ptr] = t0
                mem64[stack + frame.scfg + tls.Tls13ServerCfg.quic_tp_len] = t0

                a0 = conn_s
                addr_stack @a1, frame.scfg
                invoke tls.server_init
                if rv == 0 then
                    rv = 3
                else
                    // Listen on 127.0.0.1:<port>
                    movi @a0, 0x0100007f
                    a1 = port_s
                    a2 = 4
                    invoke net.tcp_listen
                    if rv <s 0 then
                        rv = 4
                    else
                        lfd_s = rv
                        a0 = lfd_s
                        a1 = 0
                        invoke net.tcp_accept
                        if rv <s 0 then
                            a0 = lfd_s
                            invoke linux.close
                            rv = 5
                        else
                            cfd_s = rv
                            a0 = conn_s
                            a1 = cfd_s
                            addr.near @a2, g_io_buf
                            movi @a3, 36864
                            invoke https.handshake
                            if rv == 0 then
                                a0 = cfd_s
                                invoke linux.close
                                a0 = lfd_s
                                invoke linux.close
                                rv = 6
                            else
                                // Receive HTTP request
                                a0 = conn_s
                                a1 = cfd_s
                                addr.near @a2, g_http_buf
                                a3 = 4096
                                addr.near @a4, g_io_buf
                                a5 = 16645
                                invoke https.recv
                                if rv <=s 0 then
                                    rv = 7
                                else
                                    a1 = rv
                                    addr.near @a0, g_http_buf
                                    addr_stack @a2, frame.req
                                    invoke http.parse_request
                                    if rv <s 0 then
                                        rv = 8
                                    else
                                        // Build HTTP/1.1 200 OK JSON response
                                        addr.near @a0, g_http_buf
                                        a1 = 4096
                                        a2 = 200
                                        addr.near @a3, ctype_json
                                        addr.near @a4, resp_body
                                        a5 = RESP_BODY_LEN
                                        invoke http.build_response
                                        if rv <=s 0 then
                                            rv = 9
                                        else
                                            rlen_s = rv
                                            a0 = conn_s
                                            a1 = cfd_s
                                            addr.near @a2, g_http_buf
                                            a3 = rlen_s
                                            addr.near @a4, g_io_buf
                                            a5 = 16645
                                            invoke https.send
                                            if rv <s 0 then
                                                rv = 10
                                            else
                                                a0 = conn_s
                                                a1 = cfd_s
                                                addr.near @a2, g_io_buf
                                                a3 = 16645
                                                invoke https.close
                                                rv = 0
                                            end
                                        end
                                    end
                                end
                                rlen_s = rv
                                a0 = cfd_s
                                invoke linux.close
                                a0 = lfd_s
                                invoke linux.close
                                rv = rlen_s
                            end
                        end
                    end
                end
            end
        end
        ret
    end

align 16
_start:
    if_arch aarch64
        mov x19, sp
        ldr x20, [x19, 0]
        cmp x20, 3
        b.lo .bad_args
        ldr x0, [x19, 16]       // argv[1] = port
        bl parse_u64
        mov x21, x0
        ldr x0, [x19, 24]       // argv[2] = key_type (2=P256, 3=ED25519)
        bl parse_u64
        mov x1, x0
        mov x0, x21
        bl server_main
        bl linux.exit
    .bad_args:
        mov x0, 1
        bl linux.exit
    elseif_arch x86
        mov rbx, rsp
        mov r12, [rbx + 0]
        cmp r12, 3
        jb .bad_args
        mov rdi, [rbx + 16]
        call parse_u64
        mov r13, rax
        mov rdi, [rbx + 24]
        call parse_u64
        mov rsi, rax
        mov rdi, r13
        call server_main
        mov rdi, rax
        call linux.exit
    .bad_args:
        mov edi, 1
        call linux.exit
    end

align 4096
text_end:
rw_start:
align 16
g_conn:
    fill tls.Tls13Conn.SIZE, 0
align 16
g_io_buf:
    fill 36864, 0
align 16
g_http_buf:
    fill 4096, 0
file_end:
align 4096
mem_end:
EOF

# ============================================================================
# Build & Run All Tests on BOTH aapcs64 (native) AND sysv_x64 (qemu-x86_64)
# ============================================================================

pick_port() {
    python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

wait_listen_port() {
    local port="$1"
    local hex_port
    hex_port=$(printf '%04X' "$port")
    for _ in $(seq 1 50); do
        if grep -q ":${hex_port} 00000000:0000 0A " /proc/net/tcp 2>/dev/null; then
            return 0
        fi
        sleep 0.05
    done
    return 1
}

for f in "$TMP/test_sansio.asm" "$TMP/https_client.asm" "$TMP/https_server.asm"; do
    python3 -c '
import sys
p, inc = sys.argv[1], sys.argv[2]
txt = open(p).read().replace("include \"pki_data.inc\"", open(inc).read())
open(p, "w").write(txt)
' "$f" "$TMP/pki_data.inc"
done

for tgt in aapcs64 sysv_x64; do
    if [ "$tgt" = "aapcs64" ]; then
        if [ "$HOST_ARCH" = "aarch64" ]; then
            RUN_PFX=""
        else
            RUN_PFX="$QEMU_A64"
        fi
    else
        if [ "$HOST_ARCH" = "x86_64" ]; then
            RUN_PFX=""
        else
            RUN_PFX="$QEMU_X64"
        fi
    fi

    echo "=== 4 [$tgt]. Build Freestanding W^X ELF64 Binaries ==="
    "$SAPPHIRE" build --target "$tgt" "$TMP/test_sansio.asm" -o "$TMP/test_sansio_${tgt}"
    "$SAPPHIRE" build --target "$tgt" "$TMP/https_client.asm" -o "$TMP/https_client_${tgt}"
    "$SAPPHIRE" build --target "$tgt" "$TMP/https_server.asm" -o "$TMP/https_server_${tgt}"
    chmod +x "$TMP/test_sansio_${tgt}" "$TMP/https_client_${tgt}" "$TMP/https_server_${tgt}"

    echo "=== 5 [$tgt]. Test 1: Pure-Sapphire Sans-IO Client <-> Server + Negative Security Suite ==="
    timeout 15 $RUN_PFX "$TMP/test_sansio_${tgt}"
    echo "PASS [$tgt]: Pure-Sapphire sans-IO (0x1301 & 0x1303, Ed25519 & P-256, 6 negative security checks incl. sni_len==0 fail-closed, verify_flags opt-in overrides)"

    echo "=== 6 [$tgt]. Test 2: LIVE OpenSSL 3.5.8 s_server <-> Pure-Sapphire HTTPS Client ==="
    for cert_mode in p256 rsa p384 rsa_big_sha384 rsa_pss_sha512; do
        EXTRA_S_ARGS=()
        if [ "$cert_mode" = "p256" ]; then
            CERT_PEM="$TMP/pki/leaf_p256.pem"
            KEY_PEM="$TMP/pki/leaf_p256.key"
        elif [ "$cert_mode" = "rsa" ]; then
            CERT_PEM="$TMP/pki/leaf_rsa.pem"
            KEY_PEM="$TMP/pki/leaf_rsa.key"
        elif [ "$cert_mode" = "p384" ]; then
            CERT_PEM="$TMP/pki/leaf_p384.pem"
            KEY_PEM="$TMP/pki/leaf_p384.key"
            EXTRA_S_ARGS=(-sigalgs "ecdsa_secp384r1_sha384")
        elif [ "$cert_mode" = "rsa_big_sha384" ]; then
            CERT_PEM="$TMP/pki/leaf_rsa_big.pem"
            KEY_PEM="$TMP/pki/leaf_rsa_big.key"
            EXTRA_S_ARGS=(-sigalgs "rsa_pss_rsae_sha384")
        else
            CERT_PEM="$TMP/pki/leaf_rsa.pem"
            KEY_PEM="$TMP/pki/leaf_rsa.key"
            EXTRA_S_ARGS=(-sigalgs "rsa_pss_rsae_sha512")
        fi
        for cs_pair in "TLS_AES_128_GCM_SHA256:4865" "TLS_CHACHA20_POLY1305_SHA256:4867"; do
            CS_NAME="${cs_pair%%:*}"
            CS_NUM="${cs_pair##*:}"
            PORT=$(pick_port)
            (cd "$TMP/www" && exec openssl s_server -accept "127.0.0.1:$PORT" -tls1_3 \
                -ciphersuites "$CS_NAME" "${EXTRA_S_ARGS[@]}" -cert "$CERT_PEM" -key "$KEY_PEM" -WWW -quiet) >/dev/null 2>&1 &
            SPID=$!
            BG_PIDS+=("$SPID")
            wait_listen_port "$PORT"
            timeout 15 $RUN_PFX "$TMP/https_client_${tgt}" "$PORT" "$CS_NUM" 0
            stop_bg "$SPID"
            echo "PASS [$tgt]: Live OpenSSL s_server ($cert_mode, $CS_NAME) <-> Sapphire HTTPS client (200 OK)"
        done
    done

    # Negative live OpenSSL check: wrong expected hostname MUST fail handshake!
    PORT=$(pick_port)
    (cd "$TMP/www" && exec openssl s_server -accept "127.0.0.1:$PORT" -tls1_3 \
        -ciphersuites TLS_AES_128_GCM_SHA256 -cert "$TMP/pki/leaf_p256.pem" -key "$TMP/pki/leaf_p256.key" -WWW -quiet) >/dev/null 2>&1 &
    SPID=$!
    BG_PIDS+=("$SPID")
    wait_listen_port "$PORT"
    if timeout 15 $RUN_PFX "$TMP/https_client_${tgt}" "$PORT" 4865 1; then
        stop_bg "$SPID"
        echo "FAIL [$tgt]: Sapphire client accepted wrong hostname against live OpenSSL!"
        exit 1
    fi
    stop_bg "$SPID"
    echo "PASS [$tgt]: Live OpenSSL s_server wrong-hostname negative check rejected"

    echo "=== 7 [$tgt]. Test 3: LIVE OpenSSL 3.5.8 s_client <-> Pure-Sapphire HTTPS Server ==="
    for srv_case in "ed25519:3:TLS_AES_128_GCM_SHA256" "ed25519:3:TLS_CHACHA20_POLY1305_SHA256" "p256:2:TLS_AES_128_GCM_SHA256" "p256:2:TLS_CHACHA20_POLY1305_SHA256"; do
        IFS=':' read -r KNAME KNUM CS_NAME <<< "$srv_case"
        PORT=$(pick_port)
        $RUN_PFX "$TMP/https_server_${tgt}" "$PORT" "$KNUM" &
        SPID=$!
        BG_PIDS+=("$SPID")
        wait_listen_port "$PORT"
        RESP=$(printf 'GET /health HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' | \
            timeout 15 openssl s_client -tls1_3 -connect "127.0.0.1:$PORT" -servername localhost \
                -groups X25519 -ciphersuites "$CS_NAME" \
                -CAfile "$TMP/pki/root.pem" -verify_return_error -ign_eof -quiet 2>"$TMP/sclient_err.log" || true)
        wait "$SPID" || { echo "FAIL [$tgt]: Sapphire server exited nonzero ($KNAME, $CS_NAME)"; cat "$TMP/sclient_err.log"; exit 1; }
        if ! printf '%s' "$RESP" | grep -q '"engine":"sapphire"'; then
            echo "FAIL [$tgt]: OpenSSL s_client did not receive expected JSON from Sapphire server ($KNAME, $CS_NAME)"
            echo "RESP: $RESP"
            cat "$TMP/sclient_err.log"
            exit 1
        fi
        echo "PASS [$tgt]: Live OpenSSL s_client ($KNAME, $CS_NAME) <-> Sapphire HTTPS server (200 OK JSON)"
    done
done

echo ""
echo "=== ALL RFC 8446 TLS 1.3 + HTTPS + LIVE OPENSSL 3.5.8 INTEROP TESTS PASSED ON BOTH aapcs64 & sysv_x64 ==="
