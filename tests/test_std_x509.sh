#!/usr/bin/env bash
# tests/test_std_x509.sh — Dual-Arch (aapcs64 + sysv_x64) Real OpenSSL 3.5.8 X.509 v3 Verification Suite
set -euo pipefail

KYOGRE="${KYOGRE:-./kyogre}"
HOST_ARCH="$(uname -m)"
QEMU_X64="${QEMU_X64:-$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)}"
QEMU_A64="${QEMU_A64:-$(command -v qemu-aarch64 || ([ -x /usr/local/bin/qemu-aarch64 ] && echo /usr/local/bin/qemu-aarch64) || true)}"
TMP=$(mktemp -d /tmp/opencode/kyogre_x509_XXXXXX 2>/dev/null || mktemp -d /tmp/kyogre_x509_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/x509.asm" as x509
EOF

for tgt in aapcs64 sysv_x64; do
    "$KYOGRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

if sed 's://.*::' std/crypto/x509.asm | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/crypto/x509.asm contains OS dependency or syscall/svc"
    exit 1
fi
echo "PASS: Layer 1 freestanding check (0 OS imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/parse/asn1.asm" as asn1
import "std/crypto/sha256.asm" as sha256
import "std/crypto/sha512.asm" as sha512
import "std/crypto/fe25519.asm" as fe
import "std/crypto/p256.asm" as p256
import "std/crypto/p384.asm" as p384
import "std/crypto/ed25519.asm" as ed25519
import "std/crypto/rsa_verify.asm" as rsa
import "std/crypto/x509.asm" as x509

if_arch x86
    bits 64
end
org 0x400000

emit sha512.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata

emit asn1.text
emit sha256.text
emit sha512.text
emit fe.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa.text
emit x509.text
EOF

OUT=$("$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_contracts.asm")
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
if [ "$PROVEN_X64" -lt 100 ] || [ "$PROVEN_A64" -lt 100 ]; then
    echo "FAIL: expected >=100 PROVEN contracts on both targets (got sysv_x64=$PROVEN_X64, aapcs64=$PROVEN_A64)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 ($PROVEN_X64) and aapcs64 ($PROVEN_A64), 0 violated, 0 unproven, 0 findings"

echo "=== 3. Generate Real OpenSSL 3.5.8 3-Cert X.509 v3 Chains (P-256, Ed25519, RSA-PKCS1, RSA-PSS) ==="
mkdir -p "$TMP/certs"
cd "$TMP/certs"

cat > ext_ca.cnf <<'EOF'
basicConstraints = critical, CA:TRUE, pathlen:1
keyUsage = critical, keyCertSign, cRLSign
EOF

cat > ext_inter.cnf <<'EOF'
basicConstraints = critical, CA:TRUE, pathlen:0
keyUsage = critical, keyCertSign, cRLSign
EOF

cat > ext_nonca.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
EOF

cat > ext_leaf_p256.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:api.kyogre.dev, DNS:*.wild.kyogre.dev
EOF

cat > ext_leaf_ed.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:ed.kyogre.dev
EOF

cat > ext_leaf_rsa.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:rsa.kyogre.dev
EOF

cat > ext_leaf_pss.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:pss.kyogre.dev
EOF

cat > ext_leaf_p384.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:p384.kyogre.dev
EOF

cat > ext_leaf_mixed.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:mixed.kyogre.dev
EOF

cat > ext_leaf_rsa384.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:rsa384.kyogre.dev
EOF

cat > ext_leaf_rsa512.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:rsa512.kyogre.dev
EOF

cat > ext_leaf_pss384.cnf <<'EOF'
basicConstraints = critical, CA:FALSE
subjectAltName = DNS:pss384.kyogre.dev
EOF

# --- Chain 1: ECDSA P-256 (Root -> Inter -> Leaf) ---
openssl ecparam -name prime256v1 -genkey -noout -out p256_root.key 2>/dev/null
openssl req -x509 -new -key p256_root.key -sha256 -days 3650 \
    -subj "/CN=Kyogre P256 Root CA" -addext "basicConstraints=critical,CA:TRUE,pathlen:1" \
    -out p256_root.pem 2>/dev/null
openssl ecparam -name prime256v1 -genkey -noout -out p256_inter.key 2>/dev/null
openssl req -new -key p256_inter.key -subj "/CN=Kyogre P256 Inter CA" -out p256_inter.csr 2>/dev/null
openssl x509 -req -in p256_inter.csr -CA p256_root.pem -CAkey p256_root.key -CAcreateserial \
    -sha256 -days 1825 -extfile ext_inter.cnf -out p256_inter.pem 2>/dev/null
openssl ecparam -name prime256v1 -genkey -noout -out p256_leaf.key 2>/dev/null
openssl req -new -key p256_leaf.key -subj "/CN=cn-blocked.kyogre.dev" -out p256_leaf.csr 2>/dev/null
openssl x509 -req -in p256_leaf.csr -CA p256_inter.pem -CAkey p256_inter.key -CAcreateserial \
    -sha256 -days 365 -extfile ext_leaf_p256.cnf -out p256_leaf.pem 2>/dev/null

# Non-CA intermediate signed by P-256 Root -> signs Leaf (for CA:FALSE rejection test)
openssl ecparam -name prime256v1 -genkey -noout -out p256_nonca.key 2>/dev/null
openssl req -new -key p256_nonca.key -subj "/CN=Kyogre Fake NonCA" -out p256_nonca.csr 2>/dev/null
openssl x509 -req -in p256_nonca.csr -CA p256_root.pem -CAkey p256_root.key -CAcreateserial \
    -sha256 -days 365 -extfile ext_nonca.cnf -out p256_nonca.pem 2>/dev/null
openssl x509 -req -in p256_leaf.csr -CA p256_nonca.pem -CAkey p256_nonca.key -CAcreateserial \
    -sha256 -days 365 -extfile ext_leaf_p256.cnf -out p256_leaf_badca.pem 2>/dev/null

# --- Chain 2: Ed25519 (Root -> Inter -> Leaf) ---
openssl genpkey -algorithm ED25519 -out ed_root.key 2>/dev/null
openssl req -x509 -new -key ed_root.key -days 3650 \
    -subj "/CN=Kyogre Ed25519 Root CA" -addext "basicConstraints=critical,CA:TRUE,pathlen:1" \
    -out ed_root.pem 2>/dev/null
openssl genpkey -algorithm ED25519 -out ed_inter.key 2>/dev/null
openssl req -new -key ed_inter.key -subj "/CN=Kyogre Ed25519 Inter CA" -out ed_inter.csr 2>/dev/null
openssl x509 -req -in ed_inter.csr -CA ed_root.pem -CAkey ed_root.key -CAcreateserial \
    -days 1825 -extfile ext_inter.cnf -out ed_inter.pem 2>/dev/null
openssl genpkey -algorithm ED25519 -out ed_leaf.key 2>/dev/null
openssl req -new -key ed_leaf.key -subj "/CN=ed.kyogre.dev" -out ed_leaf.csr 2>/dev/null
openssl x509 -req -in ed_leaf.csr -CA ed_inter.pem -CAkey ed_inter.key -CAcreateserial \
    -days 365 -extfile ext_leaf_ed.cnf -out ed_leaf.pem 2>/dev/null

# --- Chain 3: RSA-2048 PKCS#1 v1.5 SHA-256 (Root -> Inter -> Leaf) ---
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out rsa_root.key 2>/dev/null
openssl req -x509 -new -key rsa_root.key -sha256 -days 3650 \
    -subj "/CN=Kyogre RSA Root CA" -addext "basicConstraints=critical,CA:TRUE,pathlen:1" \
    -out rsa_root.pem 2>/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out rsa_inter.key 2>/dev/null
openssl req -new -key rsa_inter.key -subj "/CN=Kyogre RSA Inter CA" -out rsa_inter.csr 2>/dev/null
openssl x509 -req -in rsa_inter.csr -CA rsa_root.pem -CAkey rsa_root.key -CAcreateserial \
    -sha256 -days 1825 -extfile ext_inter.cnf -out rsa_inter.pem 2>/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out rsa_leaf.key 2>/dev/null
openssl req -new -key rsa_leaf.key -subj "/CN=rsa.kyogre.dev" -out rsa_leaf.csr 2>/dev/null
openssl x509 -req -in rsa_leaf.csr -CA rsa_inter.pem -CAkey rsa_inter.key -CAcreateserial \
    -sha256 -days 365 -extfile ext_leaf_rsa.cnf -out rsa_leaf.pem 2>/dev/null

# --- Chain 4: RSA-2048 RSASSA-PSS SHA-256 (same RSA Root -> PSS Inter -> PSS Leaf) ---
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out pss_inter.key 2>/dev/null
openssl req -new -key pss_inter.key -subj "/CN=Kyogre RSA-PSS Inter CA" -out pss_inter.csr 2>/dev/null
openssl x509 -req -in pss_inter.csr -CA rsa_root.pem -CAkey rsa_root.key -CAcreateserial \
    -sha256 -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:32 -sigopt rsa_mgf1_md:sha256 \
    -days 1825 -extfile ext_inter.cnf -out pss_inter.pem 2>/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out pss_leaf.key 2>/dev/null
openssl req -new -key pss_leaf.key -subj "/CN=pss.kyogre.dev" -out pss_leaf.csr 2>/dev/null
openssl x509 -req -in pss_leaf.csr -CA pss_inter.pem -CAkey pss_inter.key -CAcreateserial \
    -sha256 -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:32 -sigopt rsa_mgf1_md:sha256 \
    -days 365 -extfile ext_leaf_pss.cnf -out pss_leaf.pem 2>/dev/null

# --- Chain 5: ECDSA P-384 (secp384r1) + SHA-384 (Root -> Inter -> Leaf) ---
openssl ecparam -name secp384r1 -genkey -noout -out p384_root.key 2>/dev/null
openssl req -x509 -new -key p384_root.key -sha384 -days 3650 \
    -subj "/CN=Kyogre P384 Root CA" -addext "basicConstraints=critical,CA:TRUE,pathlen:1" \
    -out p384_root.pem 2>/dev/null
openssl ecparam -name secp384r1 -genkey -noout -out p384_inter.key 2>/dev/null
openssl req -new -key p384_inter.key -subj "/CN=Kyogre P384 Inter CA" -out p384_inter.csr 2>/dev/null
openssl x509 -req -in p384_inter.csr -CA p384_root.pem -CAkey p384_root.key -CAcreateserial \
    -sha384 -days 1825 -extfile ext_inter.cnf -out p384_inter.pem 2>/dev/null
openssl ecparam -name secp384r1 -genkey -noout -out p384_leaf.key 2>/dev/null
openssl req -new -key p384_leaf.key -subj "/CN=p384.kyogre.dev" -out p384_leaf.csr 2>/dev/null
openssl x509 -req -in p384_leaf.csr -CA p384_inter.pem -CAkey p384_inter.key -CAcreateserial \
    -sha384 -days 365 -extfile ext_leaf_p384.cnf -out p384_leaf.pem 2>/dev/null

# --- Chain 6: Mixed-Curve Let's Encrypt-style (P-384 Root -> P-384 Inter -> P-256 Leaf signed with ecdsa-with-SHA384) ---
openssl ecparam -name prime256v1 -genkey -noout -out mixed_leaf.key 2>/dev/null
openssl req -new -key mixed_leaf.key -subj "/CN=mixed.kyogre.dev" -out mixed_leaf.csr 2>/dev/null
openssl x509 -req -in mixed_leaf.csr -CA p384_inter.pem -CAkey p384_inter.key -CAcreateserial \
    -sha384 -days 365 -extfile ext_leaf_mixed.cnf -out mixed_leaf.pem 2>/dev/null

# --- Chain 7: RSA-2048 PKCS#1 v1.5 SHA-384 (RSA Root -> RSA384 Inter -> RSA384 Leaf) ---
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out rsa384_inter.key 2>/dev/null
openssl req -new -key rsa384_inter.key -subj "/CN=Kyogre RSA384 Inter CA" -out rsa384_inter.csr 2>/dev/null
openssl x509 -req -in rsa384_inter.csr -CA rsa_root.pem -CAkey rsa_root.key -CAcreateserial \
    -sha384 -days 1825 -extfile ext_inter.cnf -out rsa384_inter.pem 2>/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out rsa384_leaf.key 2>/dev/null
openssl req -new -key rsa384_leaf.key -subj "/CN=rsa384.kyogre.dev" -out rsa384_leaf.csr 2>/dev/null
openssl x509 -req -in rsa384_leaf.csr -CA rsa384_inter.pem -CAkey rsa384_inter.key -CAcreateserial \
    -sha384 -days 365 -extfile ext_leaf_rsa384.cnf -out rsa384_leaf.pem 2>/dev/null

# --- Chain 8: RSA-2048 PKCS#1 v1.5 SHA-512 (RSA Root -> RSA512 Inter -> RSA512 Leaf) ---
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out rsa512_inter.key 2>/dev/null
openssl req -new -key rsa512_inter.key -subj "/CN=Kyogre RSA512 Inter CA" -out rsa512_inter.csr 2>/dev/null
openssl x509 -req -in rsa512_inter.csr -CA rsa_root.pem -CAkey rsa_root.key -CAcreateserial \
    -sha512 -days 1825 -extfile ext_inter.cnf -out rsa512_inter.pem 2>/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out rsa512_leaf.key 2>/dev/null
openssl req -new -key rsa512_leaf.key -subj "/CN=rsa512.kyogre.dev" -out rsa512_leaf.csr 2>/dev/null
openssl x509 -req -in rsa512_leaf.csr -CA rsa512_inter.pem -CAkey rsa512_inter.key -CAcreateserial \
    -sha512 -days 365 -extfile ext_leaf_rsa512.cnf -out rsa512_leaf.pem 2>/dev/null

# --- Chain 9: RSA-2048 RSASSA-PSS SHA-384 (RSA Root -> PSS384 Inter -> PSS384 Leaf) ---
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out pss384_inter.key 2>/dev/null
openssl req -new -key pss384_inter.key -subj "/CN=Kyogre RSA-PSS-384 Inter CA" -out pss384_inter.csr 2>/dev/null
openssl x509 -req -in pss384_inter.csr -CA rsa_root.pem -CAkey rsa_root.key -CAcreateserial \
    -sha384 -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:48 -sigopt rsa_mgf1_md:sha384 \
    -days 1825 -extfile ext_inter.cnf -out pss384_inter.pem 2>/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out pss384_leaf.key 2>/dev/null
openssl req -new -key pss384_leaf.key -subj "/CN=pss384.kyogre.dev" -out pss384_leaf.csr 2>/dev/null
openssl x509 -req -in pss384_leaf.csr -CA pss384_inter.pem -CAkey pss384_inter.key -CAcreateserial \
    -sha384 -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:48 -sigopt rsa_mgf1_md:sha384 \
    -days 365 -extfile ext_leaf_pss384.cnf -out pss384_leaf.pem 2>/dev/null

# Sanity-verify all 9 valid chains with OpenSSL itself
openssl verify -CAfile p256_root.pem -untrusted p256_inter.pem p256_leaf.pem
openssl verify -CAfile ed_root.pem -untrusted ed_inter.pem ed_leaf.pem
openssl verify -CAfile rsa_root.pem -untrusted rsa_inter.pem rsa_leaf.pem
openssl verify -CAfile rsa_root.pem -untrusted pss_inter.pem pss_leaf.pem
openssl verify -CAfile p384_root.pem -untrusted p384_inter.pem p384_leaf.pem
openssl verify -CAfile p384_root.pem -untrusted p384_inter.pem mixed_leaf.pem
openssl verify -CAfile rsa_root.pem -untrusted rsa384_inter.pem rsa384_leaf.pem
openssl verify -CAfile rsa_root.pem -untrusted rsa512_inter.pem rsa512_leaf.pem
openssl verify -CAfile rsa_root.pem -untrusted pss384_inter.pem pss384_leaf.pem

# Convert all certs to DER and generate assembly include file
for c in p256_root p256_inter p256_leaf p256_nonca p256_leaf_badca \
         ed_root ed_inter ed_leaf \
         rsa_root rsa_inter rsa_leaf \
         pss_inter pss_leaf \
         p384_root p384_inter p384_leaf mixed_leaf \
         rsa384_inter rsa384_leaf rsa512_inter rsa512_leaf \
         pss384_inter pss384_leaf; do
    openssl x509 -in "${c}.pem" -outform DER -out "${c}.der"
done

NOW_UNIX=$(date +%s)
cd - > /dev/null

python3 - "$TMP/certs" "$TMP/certs_inc.asm" "$NOW_UNIX" <<'PYEOF'
import os, sys

cdir, out_path, now_unix = sys.argv[1], sys.argv[2], int(sys.argv[3])
names = [
    "p256_root", "p256_inter", "p256_leaf", "p256_nonca", "p256_leaf_badca",
    "ed_root", "ed_inter", "ed_leaf",
    "rsa_root", "rsa_inter", "rsa_leaf",
    "pss_inter", "pss_leaf",
    "p384_root", "p384_inter", "p384_leaf", "mixed_leaf",
    "rsa384_inter", "rsa384_leaf", "rsa512_inter", "rsa512_leaf",
    "pss384_inter", "pss384_leaf",
]

lines = [
    f"NOW_VALID     = {now_unix + 3600}",
    f"NOW_EXPIRED   = {now_unix + 400 * 86400}",
    f"NOW_NOT_YET   = {now_unix - 86400}",
    "",
]

def emit_bytes(sym, data):
    lines.append(f"{sym}_LEN = {len(data)}")
    lines.append(f"{sym}:")
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("    byte " + ", ".join(f"0x{b:02x}" for b in chunk))
    lines.append("")

for name in names:
    with open(os.path.join(cdir, f"{name}.der"), "rb") as f:
        data = f.read()
    emit_bytes(name.upper(), data)
    if name == "p256_leaf":
        # Flip a bit inside TBS (at offset 20, inside serialNumber/version area)
        flipped = bytearray(data)
        flipped[20] ^= 0x01
        emit_bytes("P256_LEAF_FLIPPED", bytes(flipped))
    elif name == "p384_leaf":
        flipped = bytearray(data)
        flipped[20] ^= 0x01
        emit_bytes("P384_LEAF_FLIPPED", bytes(flipped))

with open(out_path, "w") as f:
    f.write("\n".join(lines))
PYEOF

echo "=== 4. Build & Execute Freestanding W^X ELF64 Test Binaries (aapcs64 + sysv_x64) ==="
cat > "$TMP/driver.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/parse/asn1.asm" as asn1
import "std/crypto/sha256.asm" as sha256
import "std/crypto/sha512.asm" as sha512
import "std/crypto/fe25519.asm" as fe
import "std/crypto/p256.asm" as p256
import "std/crypto/p384.asm" as p384
import "std/crypto/ed25519.asm" as ed25519
import "std/crypto/rsa_verify.asm" as rsa
import "std/crypto/x509.asm" as x509

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit sha512.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata

emit asn1.text
emit sha256.text
emit sha512.text
emit fe.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa.text
emit x509.text
EOF

cat "$TMP/certs_inc.asm" >> "$TMP/driver.asm"

cat >> "$TMP/driver.asm" <<'EOF'
HOST_API:       byte "api.kyogre.dev"
HOST_API_LEN    = 14
HOST_API_UP:    byte "API.KYOGRE.DEV"
HOST_API_UP_LEN = 14
HOST_WILD_OK:   byte "sub.wild.kyogre.dev"
HOST_WILD_OK_LEN = 19
HOST_ED:        byte "ed.kyogre.dev"
HOST_ED_LEN     = 13
HOST_RSA:       byte "rsa.kyogre.dev"
HOST_RSA_LEN    = 14
HOST_PSS:       byte "pss.kyogre.dev"
HOST_PSS_LEN    = 14
HOST_EVIL:      byte "evil.kyogre.dev"
HOST_EVIL_LEN   = 15
HOST_APEX:      byte "wild.kyogre.dev"
HOST_APEX_LEN   = 15
HOST_DBL:       byte "a.b.wild.kyogre.dev"
HOST_DBL_LEN    = 19
HOST_CN_BLK:    byte "cn-blocked.kyogre.dev"
HOST_CN_BLK_LEN = 21
HOST_P384:      byte "p384.kyogre.dev"
HOST_P384_LEN   = 15
HOST_MIXED:     byte "mixed.kyogre.dev"
HOST_MIXED_LEN  = 16
HOST_RSA384:    byte "rsa384.kyogre.dev"
HOST_RSA384_LEN = 17
HOST_RSA512:    byte "rsa512.kyogre.dev"
HOST_RSA512_LEN = 17
HOST_PSS384:    byte "pss384.kyogre.dev"
HOST_PSS384_LEN = 17

// Chain & root descriptor tables
align 8
P256_CHAIN_DERS: qword P256_LEAF, P256_INTER
P256_CHAIN_LENS: qword P256_LEAF_LEN, P256_INTER_LEN
P256_ROOT_DERS:  qword P256_ROOT
P256_ROOT_LENS:  qword P256_ROOT_LEN

P256_BADCA_DERS: qword P256_LEAF_BADCA, P256_NONCA
P256_BADCA_LENS: qword P256_LEAF_BADCA_LEN, P256_NONCA_LEN

P256_FLIP_DERS:  qword P256_LEAF_FLIPPED, P256_INTER
P256_FLIP_LENS:  qword P256_LEAF_FLIPPED_LEN, P256_INTER_LEN

ED_CHAIN_DERS:   qword ED_LEAF, ED_INTER
ED_CHAIN_LENS:   qword ED_LEAF_LEN, ED_INTER_LEN
ED_ROOT_DERS:    qword ED_ROOT
ED_ROOT_LENS:    qword ED_ROOT_LEN

RSA_CHAIN_DERS:  qword RSA_LEAF, RSA_INTER
RSA_CHAIN_LENS:  qword RSA_LEAF_LEN, RSA_INTER_LEN
RSA_ROOT_DERS:   qword RSA_ROOT
RSA_ROOT_LENS:   qword RSA_ROOT_LEN

PSS_CHAIN_DERS:  qword PSS_LEAF, PSS_INTER
PSS_CHAIN_LENS:  qword PSS_LEAF_LEN, PSS_INTER_LEN

P384_CHAIN_DERS: qword P384_LEAF, P384_INTER
P384_CHAIN_LENS: qword P384_LEAF_LEN, P384_INTER_LEN
P384_ROOT_DERS:  qword P384_ROOT
P384_ROOT_LENS:  qword P384_ROOT_LEN

P384_FLIP_DERS:  qword P384_LEAF_FLIPPED, P384_INTER
P384_FLIP_LENS:  qword P384_LEAF_FLIPPED_LEN, P384_INTER_LEN

MIXED_CHAIN_DERS: qword MIXED_LEAF, P384_INTER
MIXED_CHAIN_LENS: qword MIXED_LEAF_LEN, P384_INTER_LEN

RSA384_CHAIN_DERS: qword RSA384_LEAF, RSA384_INTER
RSA384_CHAIN_LENS: qword RSA384_LEAF_LEN, RSA384_INTER_LEN

RSA512_CHAIN_DERS: qword RSA512_LEAF, RSA512_INTER
RSA512_CHAIN_LENS: qword RSA512_LEAF_LEN, RSA512_INTER_LEN

PSS384_CHAIN_DERS: qword PSS384_LEAF, PSS384_INTER
PSS384_CHAIN_LENS: qword PSS384_LEAF_LEN, PSS384_INTER_LEN

// Helper: exit_code(code @ abi.arg0)
align 16
sys_exit:
    do
        let code @ abi.arg0
        if_arch aarch64
            mov x8, 93
            svc 0
        elseif_arch x86
            mov eax, 60
            syscall
        end
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv0 @ abi.ret0
        let u0 @ abi.t0
        let req @ abi.s0

        frame save abi.lr, abi.s0, locals(vreq: x509.X509VerifyReq), align 16
            addr_stack @req, frame.vreq

            // ---- Test 1: ECDSA P-256 3-cert chain + exact SAN "api.kyogre.dev" -> MUST PASS (1) ----
            addr.near @u0, P256_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, P256_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            u0 = 2
            mem64[req + x509.X509VerifyReq.chain_count] = u0
            addr.near @u0, P256_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, P256_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            u0 = 1
            mem64[req + x509.X509VerifyReq.root_count] = u0
            movi @u0, NOW_VALID
            mem64[req + x509.X509VerifyReq.now_unix] = u0
            addr.near @u0, HOST_API
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_API_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            u0 = 0
            mem64[req + x509.X509VerifyReq.flags] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 1
                invoke sys_exit
            end

            // ---- Test 2: ECDSA P-256 + case-insensitive SAN "API.KYOGRE.DEV" -> MUST PASS (1) ----
            addr.near @u0, HOST_API_UP
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_API_UP_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 2
                invoke sys_exit
            end

            // ---- Test 3: ECDSA P-256 + wildcard SAN "sub.wild.kyogre.dev" -> MUST PASS (1) ----
            addr.near @u0, HOST_WILD_OK
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_WILD_OK_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 3
                invoke sys_exit
            end

            // ---- Test 4: Ed25519 3-cert chain + SAN "ed.kyogre.dev" -> MUST PASS (1) ----
            addr.near @u0, ED_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, ED_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, ED_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, ED_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            addr.near @u0, HOST_ED
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_ED_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 4
                invoke sys_exit
            end

            // ---- Test 5: RSA-2048 PKCS#1 v1.5 SHA-256 3-cert chain -> MUST PASS (1) ----
            addr.near @u0, RSA_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, RSA_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, RSA_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, RSA_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            addr.near @u0, HOST_RSA
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_RSA_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 5
                invoke sys_exit
            end

            // ---- Test 6: RSA-2048 RSASSA-PSS SHA-256 3-cert chain -> MUST PASS (1) ----
            addr.near @u0, PSS_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, PSS_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, HOST_PSS
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_PSS_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 6
                invoke sys_exit
            end

            // ---- Negative Test 7: Expired (now_unix > not_after) -> MUST FAIL (0) ----
            addr.near @u0, P256_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, P256_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, P256_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, P256_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            movi @u0, NOW_EXPIRED
            mem64[req + x509.X509VerifyReq.now_unix] = u0
            addr.near @u0, HOST_API
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_API_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 7
                invoke sys_exit
            end

            // ---- Negative Test 8: Not-yet-valid (now_unix < not_before) -> MUST FAIL (0) ----
            movi @u0, NOW_NOT_YET
            mem64[req + x509.X509VerifyReq.now_unix] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 8
                invoke sys_exit
            end

            // Restore valid timestamp
            movi @u0, NOW_VALID
            mem64[req + x509.X509VerifyReq.now_unix] = u0

            // ---- Negative Test 9: Wrong hostname "evil.kyogre.dev" -> MUST FAIL (0) ----
            addr.near @u0, HOST_EVIL
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_EVIL_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 9
                invoke sys_exit
            end

            // ---- Negative Test 10: Bare wildcard apex "wild.kyogre.dev" -> MUST FAIL (0) ----
            addr.near @u0, HOST_APEX
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_APEX_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 10
                invoke sys_exit
            end

            // ---- Negative Test 11: Multi-level wildcard "a.b.wild.kyogre.dev" -> MUST FAIL (0) ----
            addr.near @u0, HOST_DBL
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_DBL_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 11
                invoke sys_exit
            end

            // ---- Negative Test 12: CN fallback blocked when SAN dNSName exists -> MUST FAIL (0) ----
            addr.near @u0, HOST_CN_BLK
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_CN_BLK_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 12
                invoke sys_exit
            end

            // Restore valid hostname
            addr.near @u0, HOST_API
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_API_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0

            // ---- Negative Test 13: Non-CA intermediate (CA:FALSE) -> MUST FAIL (0) ----
            addr.near @u0, P256_BADCA_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, P256_BADCA_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 13
                invoke sys_exit
            end

            // ---- Negative Test 14: Untrusted root (Ed25519 root for P-256 chain) -> MUST FAIL (0) ----
            addr.near @u0, P256_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, P256_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, ED_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, ED_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 14
                invoke sys_exit
            end

            // ---- Negative Test 15: Bit-flipped TBS byte -> MUST FAIL (0) ----
            addr.near @u0, P256_FLIP_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, P256_FLIP_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, P256_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, P256_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 15
                invoke sys_exit
            end

            // ---- Test 16: ECDSA P-384 + SHA-384 3-cert chain -> MUST PASS (1) ----
            addr.near @u0, P384_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, P384_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, P384_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, P384_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            addr.near @u0, HOST_P384
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_P384_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 16
                invoke sys_exit
            end

            // ---- Test 17: Mixed-curve Let's Encrypt-style (P-384 Inter -> P-256 Leaf, ecdsa-with-SHA384) -> MUST PASS (1) ----
            addr.near @u0, MIXED_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, MIXED_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, HOST_MIXED
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_MIXED_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 17
                invoke sys_exit
            end

            // ---- Test 18: RSA-2048 PKCS#1 v1.5 SHA-384 3-cert chain -> MUST PASS (1) ----
            addr.near @u0, RSA384_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, RSA384_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, RSA_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, RSA_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            addr.near @u0, HOST_RSA384
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_RSA384_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 18
                invoke sys_exit
            end

            // ---- Test 19: RSA-2048 PKCS#1 v1.5 SHA-512 3-cert chain -> MUST PASS (1) ----
            addr.near @u0, RSA512_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, RSA512_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, HOST_RSA512
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_RSA512_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 19
                invoke sys_exit
            end

            // ---- Test 20: RSA-2048 RSASSA-PSS SHA-384 3-cert chain -> MUST PASS (1) ----
            addr.near @u0, PSS384_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, PSS384_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, HOST_PSS384
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_PSS384_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 20
                invoke sys_exit
            end

            // ---- Negative Test 21: Bit-flipped P-384 / SHA-384 TBS byte -> MUST FAIL (0) ----
            addr.near @u0, P384_FLIP_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, P384_FLIP_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            addr.near @u0, P384_ROOT_DERS
            mem64[req + x509.X509VerifyReq.root_ders] = u0
            addr.near @u0, P384_ROOT_LENS
            mem64[req + x509.X509VerifyReq.root_lens] = u0
            addr.near @u0, HOST_P384
            mem64[req + x509.X509VerifyReq.host] = u0
            u0 = HOST_P384_LEN
            mem64[req + x509.X509VerifyReq.host_len] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 21
                invoke sys_exit
            end

            // ---- Negative Test 22: host_len == 0 with flags == 0 -> MUST FAIL CLOSED (0) ----
            addr.near @u0, P384_CHAIN_DERS
            mem64[req + x509.X509VerifyReq.chain_ders] = u0
            addr.near @u0, P384_CHAIN_LENS
            mem64[req + x509.X509VerifyReq.chain_lens] = u0
            u0 = 0
            mem64[req + x509.X509VerifyReq.host_len] = u0
            mem64[req + x509.X509VerifyReq.flags] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 0 then
                a0 = 22
                invoke sys_exit
            end

            // ---- Test 23: host_len == 0 with explicit X509_VERIFY_SKIP_HOSTNAME -> MUST PASS (1) ----
            u0 = x509.X509_VERIFY_SKIP_HOSTNAME
            mem64[req + x509.X509VerifyReq.flags] = u0
            a0 = req
            invoke x509.x509_verify_chain
            if rv0 ~= 1 then
                a0 = 23
                invoke sys_exit
            end

            // All 23 tests passed!
            a0 = 0
            invoke sys_exit
        end
        ret
    end

align 0x1000
text_end:
rw_start:
    qword 0
file_end:
mem_end:
EOF

"$KYOGRE" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$HOST_ARCH" = "aarch64" ]; then
    "$TMP/test_a64"
elif [ -n "$QEMU_A64" ]; then
    "$QEMU_A64" "$TMP/test_a64"
else
    "$TMP/test_a64"
fi
echo "PASS: aapcs64 W^X ELF64 binary passed all 23 X.509 v3 tests (P-256, P-384, mixed P-384->P-256, Ed25519, RSA-PKCS1-SHA256/384/512, RSA-PSS-SHA256/384 + 11 negative security tests)"

"$KYOGRE" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ "$HOST_ARCH" = "x86_64" ]; then
    "$TMP/test_x64"
else
    "$QEMU_X64" "$TMP/test_x64"
fi
echo "PASS: sysv_x64 W^X ELF64 binary passed all 23 X.509 v3 tests (P-256, P-384, mixed P-384->P-256, Ed25519, RSA-PKCS1-SHA256/384/512, RSA-PSS-SHA256/384 + 11 negative security tests)"

echo "ALL X.509 v3 DUAL-ARCH TESTS PASSED!"
