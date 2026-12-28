#!/usr/bin/env bash
# tests/test_std_asn1_pem.sh — Dual-Arch (aapcs64 + sysv_x64) Strict ASN.1 DER & PEM Parser Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/sapphire_asn1_pem_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_asn1_pem_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/enc/codec.hydro" as codec
import "std/parse/asn1.hydro" as asn1
import "std/parse/pem.hydro" as pem
EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

for f in std/parse/asn1.hydro std/parse/pem.hydro; do
    if sed 's://.*::' "$f" | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
        echo "FAIL: $f contains OS dependency or syscall/svc"
        exit 1
    fi
done
echo "PASS: Layer 1 freestanding check (0 OS imports, 0 svc/syscall)"

echo "=== 2. Multi-Target Contract Verification (sysv_x64,aapcs64,win64_x64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/enc/codec.hydro" as codec
import "std/parse/asn1.hydro" as asn1
import "std/parse/pem.hydro" as pem

org 0x400000

emit codec.rodata
emit codec.text
emit asn1.text
emit pem.text
EOF

OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64 --contracts "$TMP/check_contracts.asm")
echo "$OUT"
if echo "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: contract violation or unproven routine detected"
    exit 1
fi
SUM_COUNT=$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUM_COUNT" -ne 3 ]; then
    echo "FAIL: expected clean check summaries for all 3 targets (got $SUM_COUNT)"
    exit 1
fi
PROVEN_X64=$(printf '%s\n' "$OUT" | awk '/^# target: sysv_x64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/' | wc -l)
PROVEN_A64=$(printf '%s\n' "$OUT" | awk '/^# target: aapcs64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/' | wc -l)
PROVEN_W64=$(printf '%s\n' "$OUT" | awk '/^# target: win64_x64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/' | wc -l)
if [ "$PROVEN_X64" -lt 12 ] || [ "$PROVEN_A64" -lt 12 ] || [ "$PROVEN_W64" -lt 12 ]; then
    echo "FAIL: expected >=12 PROVEN contracts on all 3 targets (got sysv_x64=$PROVEN_X64, aapcs64=$PROVEN_A64, win64_x64=$PROVEN_W64)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 ($PROVEN_X64), aapcs64 ($PROVEN_A64), and win64_x64 ($PROVEN_W64), 0 violated, 0 unproven, 0 findings"

echo "=== 3. Generate DER, X.509, Time & PEM Test Vectors via Python ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import base64, sys
from datetime import datetime, timezone

def der_len(n: int) -> bytes:
    if n < 128:
        return bytes([n])
    b = n.to_bytes((n.bit_length() + 7) // 8, 'big')
    return bytes([0x80 | len(b)]) + b

def der_tlv(tag: int, val: bytes) -> bytes:
    return bytes([tag]) + der_len(len(val)) + val

def der_int(n: int) -> bytes:
    if n == 0:
        return der_tlv(0x02, b'\x00')
    b = n.to_bytes((n.bit_length() + 7) // 8, 'big')
    if b[0] & 0x80:
        b = b'\x00' + b
    return der_tlv(0x02, b)

def emit_bytes(name: str, data: bytes) -> str:
    lines = [f"{name}_LEN = {len(data)}", f"{name}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("    byte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

out = []

# 1. Real X.509-shaped DER certificate structure
oid_sha256_rsa = bytes.fromhex("2a864886f70d01010b")  # 1.2.840.113549.1.1.11
oid_cn         = bytes.fromhex("550403")              # 2.5.4.3
serial_raw     = bytes.fromhex("8102030405060708090a0b0c0d0e0f10")  # 16 bytes, MSB set

alg_id = der_tlv(0x30, der_tlv(0x06, oid_sha256_rsa) + der_tlv(0x05, b""))
issuer = der_tlv(0x30, der_tlv(0x31, der_tlv(0x30, der_tlv(0x06, oid_cn) + der_tlv(0x0C, b"Sapphire Root CA"))))
validity = der_tlv(0x30, der_tlv(0x17, b"240229120000Z") + der_tlv(0x18, b"20500101000000Z"))
spki = der_tlv(0x30, alg_id + der_tlv(0x03, b"\x00" + bytes(range(32))))
tbs_cert = der_tlv(0x30,
    der_tlv(0xA0, der_int(2)) +                       # [0] EXPLICIT version = 2 (v3)
    der_tlv(0x02, b"\x00" + serial_raw) +             # serialNumber (leading 0x00)
    alg_id +
    issuer +
    validity +
    spki
)
cert1_der = der_tlv(0x30, tbs_cert + alg_id + der_tlv(0x03, b"\x00" + b"\xAB" * 64))

# Second smaller DER cert for multi-cert PEM bundle
cert2_der = der_tlv(0x30, der_int(65537) + der_tlv(0x06, oid_cn) + der_tlv(0x04, b"LeafCertPayload"))
cert3_der = der_tlv(0x30, der_int(42) + der_tlv(0x06, oid_cn) + der_tlv(0x04, b"ThirdCertPayload"))

out.append(emit_bytes("OID_SHA256_RSA", oid_sha256_rsa))
out.append(emit_bytes("OID_CN", oid_cn))
out.append(emit_bytes("SERIAL_RAW", serial_raw))
out.append(emit_bytes("CERT1_DER", cert1_der))
out.append(emit_bytes("CERT2_DER", cert2_der))
out.append(emit_bytes("CERT3_DER", cert3_der))

# 2. Integer vectors
rsa_mod_256 = bytes([0xC3] + [(i * 37 + 11) & 0xFF for i in range(1, 256)])
assert len(rsa_mod_256) == 256 and (rsa_mod_256[0] & 0x80) != 0
out.append(emit_bytes("RSA_MOD_RAW", rsa_mod_256))
out.append(emit_bytes("DER_INT_0", der_int(0)))
out.append(emit_bytes("DER_INT_127", der_int(127)))
out.append(emit_bytes("DER_INT_128", der_int(128)))
out.append(emit_bytes("DER_INT_65537", der_int(65537)))
out.append(emit_bytes("DER_INT_U64MAX", der_int((1 << 64) - 1)))
out.append(emit_bytes("DER_INT_RSA256", der_tlv(0x02, b"\x00" + rsa_mod_256)))

# Invalid DER integers
out.append(emit_bytes("DER_INT_NEG", bytes([0x02, 0x01, 0x80])))
out.append(emit_bytes("DER_INT_NONMIN_7F", bytes([0x02, 0x02, 0x00, 0x7F])))
out.append(emit_bytes("DER_INT_NONMIN_01", bytes([0x02, 0x02, 0x00, 0x01])))
out.append(emit_bytes("DER_INT_EMPTY", bytes([0x02, 0x00])))

# Invalid DER TLVs
out.append(emit_bytes("DER_BAD_HIGHTAG", bytes([0x1F, 0x01, 0x00])))
out.append(emit_bytes("DER_BAD_INDEF", bytes([0x30, 0x80, 0x00, 0x00])))
out.append(emit_bytes("DER_BAD_NONMIN_LEN", bytes([0x04, 0x81, 0x05, 1, 2, 3, 4, 5])))
out.append(emit_bytes("DER_BAD_LEADZERO_LEN", bytes([0x04, 0x82, 0x00, 0x80]) + b"\x00" * 128))
out.append(emit_bytes("DER_BAD_LENGT4", bytes([0x04, 0x85, 0x01, 0x00, 0x00, 0x00, 0x00])))
out.append(emit_bytes("DER_BAD_TRUNC", bytes([0x04, 0x05, 1, 2, 3])))
out.append(emit_bytes("DER_BAD_4BYTE_TRUNC", bytes([0x04, 0x84, 0x01, 0x00, 0x00, 0x00])))
out.append(emit_bytes("DER_BAD_4BYTE_SHORT", bytes([0x04, 0x83, 0x01, 0x00, 0x00])))

# 3. Time vectors (verified against Python datetime)
time_cases = [
    ("TIME_EPOCH",   0x17, b"700101000000Z",   (1970, 1, 1, 0, 0, 0)),
    ("TIME_1999",    0x17, b"991231235959Z",   (1999, 12, 31, 23, 59, 59)),
    ("TIME_LEAP24",  0x17, b"240229120000Z",   (2024, 2, 29, 12, 0, 0)),
    ("TIME_GEN2050", 0x18, b"20500101000000Z", (2050, 1, 1, 0, 0, 0)),
    ("TIME_GEN2100", 0x18, b"21000228235959Z", (2100, 2, 28, 23, 59, 59)),
    ("TIME_GEN9999", 0x18, b"99991231235959Z", (9999, 12, 31, 23, 59, 59)),
]
for name, tag, raw, dt in time_cases:
    ts = int(datetime(*dt, tzinfo=timezone.utc).timestamp())
    out.append(f"{name}_SEC = {ts}\n")
    out.append(emit_bytes(name, der_tlv(tag, raw)))

# Python datetime starts at year 1; year 0000 is a leap year in the proleptic Gregorian calendar.
for name, raw, ts in [("TIME_GEN0000", b"00000101000000Z", -62167219200), ("TIME_GEN0000_LEAP", b"00000229000000Z", -62162121600)]:
    out.append(f"{name}_SEC = {ts}\n")
    out.append(emit_bytes(name, der_tlv(0x18, raw)))

out.append(emit_bytes("TIME_BAD_NONLEAP23", der_tlv(0x17, b"230229000000Z")))
out.append(emit_bytes("TIME_BAD_NONLEAP2100", der_tlv(0x18, b"21000229000000Z")))
out.append(emit_bytes("TIME_BAD_NOZ", der_tlv(0x17, b"240229120000X")))
out.append(emit_bytes("TIME_BAD_MON13", der_tlv(0x17, b"241301000000Z")))
out.append(emit_bytes("TIME_BAD_SEC60", der_tlv(0x17, b"240101000060Z")))

# 4. PEM bundle (2 certs: CRLF on cert 1, LF on cert 2, with preamble text)
def wrap_b64(b: bytes, width: int, eol: bytes) -> bytes:
    s = base64.b64encode(b)
    return eol.join(s[i:i+width] for i in range(0, len(s), width)) + eol

pem_bundle = (
    b"# Sapphire Test PEM Bundle\r\n"
    b"Bag Attributes: test\r\n"
    b"-----BEGIN CERTIFICATE-----\r\n"
    + wrap_b64(cert1_der, 64, b"\r\n")
    + b"-----END CERTIFICATE-----\r\n"
    b"\n"
    b"-----BEGIN X509 CERTIFICATE-----\n"
    + wrap_b64(cert2_der, 48, b"\n")
    + b"-----END X509 CERTIFICATE-----\n"
)
out.append(emit_bytes("PEM_BUNDLE", pem_bundle))
out.append(emit_bytes("LBL_CERT1", b"CERTIFICATE"))
out.append(emit_bytes("LBL_CERT2", b"X509 CERTIFICATE"))

# Multi-block CA bundle for decode_cert_bundle: comments + PRIVATE KEY + CERTIFICATE #1 + empty CERTIFICATE + PUBLIC KEY + CERTIFICATE #2 + X509 CERTIFICATE + CERTIFICATE #3
pem_ca_bundle = (
    b"# Root CA Bundle\r\n"
    b"Subject: Mixed PEM test\r\n"
    b"-----BEGIN PRIVATE KEY-----\n"
    + wrap_b64(b"\x30\x05\x02\x01\x01\x05\x00", 64, b"\n")
    + b"-----END PRIVATE KEY-----\n"
    b"# First valid certificate (CRLF)\r\n"
    b"-----BEGIN CERTIFICATE-----\r\n"
    + wrap_b64(cert1_der, 64, b"\r\n")
    + b"-----END CERTIFICATE-----\r\n"
    b"-----BEGIN CERTIFICATE-----\n"
    b"-----END CERTIFICATE-----\n"
    b"-----BEGIN PUBLIC KEY-----\n"
    + wrap_b64(b"\x30\x03\x02\x01\x05", 64, b"\n")
    + b"-----END PUBLIC KEY-----\n"
    b"-----BEGIN CERTIFICATE-----\n"
    + wrap_b64(cert2_der, 48, b"\n")
    + b"-----END CERTIFICATE-----\n"
    b"-----BEGIN X509 CERTIFICATE-----\n"
    + wrap_b64(cert2_der, 48, b"\n")
    + b"-----END X509 CERTIFICATE-----\n"
    b"-----BEGIN CERTIFICATE-----\n"
    + wrap_b64(cert3_der, 64, b"\n")
    + b"-----END CERTIFICATE-----\n"
    b"# Trailing comment\n"
)
out.append(emit_bytes("PEM_CA_BUNDLE", pem_ca_bundle))

# Invalid PEM vectors
pem_bad_mismatch = (
    b"-----BEGIN CERTIFICATE-----\n"
    + base64.b64encode(cert2_der) + b"\n"
    + b"-----END PRIVATE KEY-----\n"
)
pem_bad_noend = (
    b"-----BEGIN CERTIFICATE-----\n"
    + base64.b64encode(cert2_der) + b"\n"
)
pem_bad_b64 = (
    b"-----BEGIN CERTIFICATE-----\n"
    b"@@@@\n"
    b"-----END CERTIFICATE-----\n"
)
pem_bad_afterpad = (
    b"-----BEGIN CERTIFICATE-----\n"
    b"YQ==AAAA\n"
    b"-----END CERTIFICATE-----\n"
)
out.append(emit_bytes("PEM_BAD_MISMATCH", pem_bad_mismatch))
out.append(emit_bytes("PEM_BAD_NOEND", pem_bad_noend))
out.append(emit_bytes("PEM_BAD_B64", pem_bad_b64))
out.append(emit_bytes("PEM_BAD_AFTERPAD", pem_bad_afterpad))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
print("Generated vectors.inc successfully.")
PYEOF

echo "=== 4. Build & Run Dual-Arch W^X ELF64 Runtime Test Binaries ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/enc/codec.hydro" as codec
import "std/parse/asn1.hydro" as asn1
import "std/parse/pem.hydro" as pem


org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit codec.rodata
emit codec.text
emit asn1.text
emit pem.text
EOF
cat "$TMP/vectors.inc" >> "$TMP/runtime_test.asm"
cat >> "$TMP/runtime_test.asm" <<'EOF'
align 16

contract fail
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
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

contract memeq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
memeq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, len @ abi.arg2
        let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
        let rv0 @ abi.ret0

        idx = 0
        while idx <u len do
            ba = mem8[pa + idx]
            bb = mem8[pb + idx]
            if ba ~= bb then
                rv0 = 0
                ret
            end
            idx += 1
        end
        rv0 = 1
        ret
    end

// Helper: check_time_ok(der_ptr, der_len, expected_sec, err_code)
contract check_time_ok
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
check_time_ok:
    do
        let p_in @ abi.arg0, l_in @ abi.arg1, exp_in @ abi.arg2, code_in @ abi.arg3
        let exp @ abi.s0, code @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv0 @ abi.ret0, u0 @ abi.t0

        frame save abi.lr, abi.s0, abi.s1, locals(el: u8[32], ts: u64), align 16
            exp = exp_in
            code = code_in
            a0 := p_in
            a1 := l_in
            addr_stack @a2, frame.el
            invoke asn1.next
            if rv0 == 0 then
                a0 = code
                invoke fail
            end
            addr_stack @a0, frame.el
            addr_stack @a1, frame.ts
            invoke asn1.parse_time
            if rv0 == 0 then
                a0 = code
                invoke fail
            end
            u0 = mem64[stack + frame.ts]
            if u0 ~= exp then
                a0 = code
                invoke fail
            end
        end
        ret
    end

// Helper: check_time_fail(der_ptr, der_len, err_code)
contract check_time_fail
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
check_time_fail:
    do
        let p_in @ abi.arg0, l_in @ abi.arg1, code_in @ abi.arg2
        let code @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv0 @ abi.ret0

        frame save abi.lr, abi.s0, locals(el: u8[32], ts: u64), align 16
            code = code_in
            a0 := p_in
            a1 := l_in
            addr_stack @a2, frame.el
            invoke asn1.next
            if rv0 == 0 then
                a0 = code
                invoke fail
            end
            addr_stack @a0, frame.el
            addr_stack @a1, frame.ts
            invoke asn1.parse_time
            if rv0 ~= 0 then
                a0 = code
                invoke fail
            end
        end
        ret
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        let u0 @ abi.t0, u1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            // ----------------------------------------------------------------
            // TEST 1: Nested X.509-shaped DER certificate parsing
            // ----------------------------------------------------------------
            addr.near @a0, CERT1_DER
            a1 = CERT1_DER_LEN
            a2 = asn1.ASN1_SEQ
            addr.near @a3, el_outer
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 10
                invoke fail
            end
            // Verify constructed == 1 and total_len == CERT1_DER_LEN
            addr.near @p0, el_outer
            u0 = mem8[p0 + asn1.Asn1Elem.constructed]
            if u0 ~= 1 then
                a0 = 11
                invoke fail
            end
            u0 = mem64[p0 + asn1.Asn1Elem.total_len]
            if u0 ~= CERT1_DER_LEN then
                a0 = 12
                invoke fail
            end

            // Wrong expected tag must fail
            addr.near @a0, CERT1_DER
            a1 = CERT1_DER_LEN
            a2 = asn1.ASN1_SET
            addr.near @a3, el_tmp
            invoke asn1.expect_tag
            if rv0 ~= 0 then
                a0 = 13
                invoke fail
            end

            // Enter TBSCertificate SEQUENCE
            p1 = mem64[p0 + asn1.Asn1Elem.val_ptr]
            p2 = mem64[p0 + asn1.Asn1Elem.val_len]
            a0 = p1
            a1 = p2
            a2 = asn1.ASN1_SEQ
            addr.near @a3, el_tbs
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 14
                invoke fail
            end

            // Parse TBSCertificate children:
            // [0] EXPLICIT version = 2
            addr.near @p0, el_tbs
            p1 = mem64[p0 + asn1.Asn1Elem.val_ptr]
            p2 = mem64[p0 + asn1.Asn1Elem.val_len]
            a0 = p1
            a1 = p2
            a2 = asn1.ASN1_CTX0
            addr.near @a3, el_cur
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 15
                invoke fail
            end
            addr.near @p0, el_cur
            a0 = mem64[p0 + asn1.Asn1Elem.val_ptr]
            a1 = mem64[p0 + asn1.Asn1Elem.val_len]
            a2 = asn1.ASN1_INT
            addr.near @a3, el_tmp
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 16
                invoke fail
            end
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 == 0 then
                a0 = 17
                invoke fail
            end
            if rv0 ~= 2 then
                a0 = 18
                invoke fail
            end

            // Advance past [0] to serialNumber INTEGER (16-byte with leading 0x00)
            addr.near @p0, el_cur
            u0 = mem64[p0 + asn1.Asn1Elem.total_len]
            p1 += u0
            p2 -= u0
            a0 = p1
            a1 = p2
            a2 = asn1.ASN1_INT
            addr.near @a3, el_cur
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 19
                invoke fail
            end
            addr.near @a0, el_cur
            addr.near @a1, out_buf
            a2 = 512
            invoke asn1.read_uint_bytes
            if rv1 == 0 then
                a0 = 20
                invoke fail
            end
            if rv0 ~= SERIAL_RAW_LEN then
                a0 = 21
                invoke fail
            end
            addr.near @a0, out_buf
            addr.near @a1, SERIAL_RAW
            a2 = SERIAL_RAW_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 22
                invoke fail
            end

            // Advance to AlgorithmIdentifier SEQUENCE -> OID sha256WithRSAEncryption + NULL
            addr.near @p0, el_cur
            u0 = mem64[p0 + asn1.Asn1Elem.total_len]
            p1 += u0
            p2 -= u0
            a0 = p1
            a1 = p2
            a2 = asn1.ASN1_SEQ
            addr.near @a3, el_cur
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 23
                invoke fail
            end
            addr.near @p0, el_cur
            a0 = mem64[p0 + asn1.Asn1Elem.val_ptr]
            a1 = mem64[p0 + asn1.Asn1Elem.val_len]
            a2 = asn1.ASN1_OID
            addr.near @a3, el_tmp
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 24
                invoke fail
            end
            addr.near @a0, el_tmp
            addr.near @a1, OID_SHA256_RSA
            a2 = OID_SHA256_RSA_LEN
            invoke asn1.oid_equal
            if rv0 == 0 then
                a0 = 25
                invoke fail
            end
            // Negative OID match
            addr.near @a0, el_tmp
            addr.near @a1, OID_CN
            a2 = OID_CN_LEN
            invoke asn1.oid_equal
            if rv0 ~= 0 then
                a0 = 26
                invoke fail
            end

            // Advance past AlgorithmIdentifier -> Issuer SEQUENCE -> SET -> SEQUENCE -> OID_CN
            addr.near @p0, el_cur
            u0 = mem64[p0 + asn1.Asn1Elem.total_len]
            p1 += u0
            p2 -= u0
            a0 = p1
            a1 = p2
            a2 = asn1.ASN1_SEQ
            addr.near @a3, el_cur
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 27
                invoke fail
            end
            // Issuer -> SET
            addr.near @p0, el_cur
            a0 = mem64[p0 + asn1.Asn1Elem.val_ptr]
            a1 = mem64[p0 + asn1.Asn1Elem.val_len]
            a2 = asn1.ASN1_SET
            addr.near @a3, el_tmp
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 28
                invoke fail
            end
            // SET -> SEQUENCE
            addr.near @p0, el_tmp
            a0 = mem64[p0 + asn1.Asn1Elem.val_ptr]
            a1 = mem64[p0 + asn1.Asn1Elem.val_len]
            a2 = asn1.ASN1_SEQ
            addr.near @a3, el_tmp
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 29
                invoke fail
            end
            // SEQUENCE -> OID_CN
            addr.near @p0, el_tmp
            a0 = mem64[p0 + asn1.Asn1Elem.val_ptr]
            a1 = mem64[p0 + asn1.Asn1Elem.val_len]
            a2 = asn1.ASN1_OID
            addr.near @a3, el_tmp
            invoke asn1.expect_tag
            if rv0 == 0 then
                a0 = 30
                invoke fail
            end
            addr.near @a0, el_tmp
            addr.near @a1, OID_CN
            a2 = OID_CN_LEN
            invoke asn1.oid_equal
            if rv0 == 0 then
                a0 = 31
                invoke fail
            end

            // ----------------------------------------------------------------
            // TEST 2: read_u64 & read_uint_bytes
            // ----------------------------------------------------------------
            // 0
            addr.near @a0, DER_INT_0
            a1 = DER_INT_0_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 == 0 then
                a0 = 40
                invoke fail
            end
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 == 0 then
                a0 = 41
                invoke fail
            end
            if rv0 ~= 0 then
                a0 = 42
                invoke fail
            end
            addr.near @a0, el_tmp
            addr.near @a1, out_buf
            a2 = 512
            invoke asn1.read_uint_bytes
            if rv1 == 0 then
                a0 = 43
                invoke fail
            end
            if rv0 ~= 1 then
                a0 = 44
                invoke fail
            end
            addr.near @p0, out_buf
            u0 = mem8[p0]
            if u0 ~= 0 then
                a0 = 45
                invoke fail
            end

            // 127
            addr.near @a0, DER_INT_127
            a1 = DER_INT_127_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 == 0 then
                a0 = 46
                invoke fail
            end
            if rv0 ~= 127 then
                a0 = 47
                invoke fail
            end

            // 128 (00 80)
            addr.near @a0, DER_INT_128
            a1 = DER_INT_128_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 == 0 then
                a0 = 48
                invoke fail
            end
            if rv0 ~= 128 then
                a0 = 49
                invoke fail
            end
            addr.near @a0, el_tmp
            addr.near @a1, out_buf
            a2 = 512
            invoke asn1.read_uint_bytes
            if rv1 == 0 then
                a0 = 50
                invoke fail
            end
            if rv0 ~= 1 then
                a0 = 51
                invoke fail
            end
            addr.near @p0, out_buf
            u0 = mem8[p0]
            if u0 ~= 0x80 then
                a0 = 52
                invoke fail
            end

            // 65537
            addr.near @a0, DER_INT_65537
            a1 = DER_INT_65537_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 == 0 then
                a0 = 53
                invoke fail
            end
            movi @u0, 65537
            if rv0 ~= u0 then
                a0 = 54
                invoke fail
            end

            // u64::MAX
            addr.near @a0, DER_INT_U64MAX
            a1 = DER_INT_U64MAX_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 == 0 then
                a0 = 55
                invoke fail
            end
            movi @u0, 0xffffffffffffffff
            if rv0 ~= u0 then
                a0 = 56
                invoke fail
            end

            // 256-byte RSA modulus with leading 0x00
            addr.near @a0, DER_INT_RSA256
            a1 = DER_INT_RSA256_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 == 0 then
                a0 = 57
                invoke fail
            end
            // Must reject in read_u64 (> 8 bytes)
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 ~= 0 then
                a0 = 58
                invoke fail
            end
            // Must reject if dst_cap == 255
            addr.near @a0, el_tmp
            addr.near @a1, out_buf
            a2 = 255
            invoke asn1.read_uint_bytes
            if rv1 ~= 0 then
                a0 = 59
                invoke fail
            end
            // Must succeed with dst_cap == 256 and match RSA_MOD_RAW
            addr.near @a0, el_tmp
            addr.near @a1, out_buf
            a2 = 256
            invoke asn1.read_uint_bytes
            if rv1 == 0 then
                a0 = 60
                invoke fail
            end
            if rv0 ~= 256 then
                a0 = 61
                invoke fail
            end
            addr.near @a0, out_buf
            addr.near @a1, RSA_MOD_RAW
            a2 = 256
            invoke memeq
            if rv0 == 0 then
                a0 = 62
                invoke fail
            end

            // Reject negative (0x80), non-minimal (0x00 0x7F, 0x00 0x01), empty (02 00)
            addr.near @a0, DER_INT_NEG
            a1 = DER_INT_NEG_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 ~= 0 then
                a0 = 63
                invoke fail
            end
            addr.near @a0, el_tmp
            addr.near @a1, out_buf
            a2 = 64
            invoke asn1.read_uint_bytes
            if rv1 ~= 0 then
                a0 = 64
                invoke fail
            end

            addr.near @a0, DER_INT_NONMIN_7F
            a1 = DER_INT_NONMIN_7F_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 ~= 0 then
                a0 = 65
                invoke fail
            end
            addr.near @a0, el_tmp
            addr.near @a1, out_buf
            a2 = 64
            invoke asn1.read_uint_bytes
            if rv1 ~= 0 then
                a0 = 66
                invoke fail
            end

            addr.near @a0, DER_INT_NONMIN_01
            a1 = DER_INT_NONMIN_01_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            addr.near @a0, el_tmp
            addr.near @a1, out_buf
            a2 = 64
            invoke asn1.read_uint_bytes
            if rv1 ~= 0 then
                a0 = 67
                invoke fail
            end

            addr.near @a0, DER_INT_EMPTY
            a1 = DER_INT_EMPTY_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            addr.near @a0, el_tmp
            invoke asn1.read_u64
            if rv1 ~= 0 then
                a0 = 68
                invoke fail
            end
            addr.near @a0, el_tmp
            addr.near @a1, out_buf
            a2 = 64
            invoke asn1.read_uint_bytes
            if rv1 ~= 0 then
                a0 = 69
                invoke fail
            end

            // ----------------------------------------------------------------
            // TEST 3: next strict DER rejections
            // ----------------------------------------------------------------
            addr.near @a0, DER_BAD_HIGHTAG
            a1 = DER_BAD_HIGHTAG_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 ~= 0 then
                a0 = 70
                invoke fail
            end

            addr.near @a0, DER_BAD_INDEF
            a1 = DER_BAD_INDEF_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 ~= 0 then
                a0 = 71
                invoke fail
            end

            addr.near @a0, DER_BAD_NONMIN_LEN
            a1 = DER_BAD_NONMIN_LEN_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 ~= 0 then
                a0 = 72
                invoke fail
            end

            addr.near @a0, DER_BAD_LEADZERO_LEN
            a1 = DER_BAD_LEADZERO_LEN_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 ~= 0 then
                a0 = 73
                invoke fail
            end

            addr.near @a0, DER_BAD_LENGT4
            a1 = DER_BAD_LENGT4_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 ~= 0 then
                a0 = 74
                invoke fail
            end

            addr.near @a0, DER_BAD_TRUNC
            a1 = DER_BAD_TRUNC_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 ~= 0 then
                a0 = 75
                invoke fail
            end

            addr.near @a0, DER_BAD_4BYTE_TRUNC
            a1 = DER_BAD_4BYTE_TRUNC_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 ~= 0 then
                a0 = 76
                invoke fail
            end

            addr.near @a0, DER_BAD_4BYTE_SHORT
            a1 = DER_BAD_4BYTE_SHORT_LEN
            addr.near @a2, el_tmp
            invoke asn1.next
            if rv0 ~= 0 then
                a0 = 77
                invoke fail
            end

            // ----------------------------------------------------------------
            // TEST 4: parse_time (UTCTime & GeneralizedTime + rejections)
            // ----------------------------------------------------------------
            addr.near @a0, TIME_EPOCH
            a1 = TIME_EPOCH_LEN
            movi @a2, TIME_EPOCH_SEC
            a3 = 80
            invoke check_time_ok

            addr.near @a0, TIME_1999
            a1 = TIME_1999_LEN
            movi @a2, TIME_1999_SEC
            a3 = 81
            invoke check_time_ok

            addr.near @a0, TIME_LEAP24
            a1 = TIME_LEAP24_LEN
            movi @a2, TIME_LEAP24_SEC
            a3 = 82
            invoke check_time_ok

            addr.near @a0, TIME_GEN2050
            a1 = TIME_GEN2050_LEN
            movi @a2, TIME_GEN2050_SEC
            a3 = 83
            invoke check_time_ok

            addr.near @a0, TIME_GEN2100
            a1 = TIME_GEN2100_LEN
            movi @a2, TIME_GEN2100_SEC
            a3 = 84
            invoke check_time_ok

            addr.near @a0, TIME_GEN0000
            a1 = TIME_GEN0000_LEN
            movi @a2, TIME_GEN0000_SEC
            a3 = 95
            invoke check_time_ok

            addr.near @a0, TIME_GEN0000_LEAP
            a1 = TIME_GEN0000_LEAP_LEN
            movi @a2, TIME_GEN0000_LEAP_SEC
            a3 = 96
            invoke check_time_ok

            addr.near @a0, TIME_GEN9999
            a1 = TIME_GEN9999_LEN
            movi @a2, TIME_GEN9999_SEC
            a3 = 97
            invoke check_time_ok

            // Time rejections
            addr.near @a0, TIME_BAD_NONLEAP23
            a1 = TIME_BAD_NONLEAP23_LEN
            a2 = 85
            invoke check_time_fail

            addr.near @a0, TIME_BAD_NONLEAP2100
            a1 = TIME_BAD_NONLEAP2100_LEN
            a2 = 86
            invoke check_time_fail

            addr.near @a0, TIME_BAD_NOZ
            a1 = TIME_BAD_NOZ_LEN
            a2 = 87
            invoke check_time_fail

            addr.near @a0, TIME_BAD_MON13
            a1 = TIME_BAD_MON13_LEN
            a2 = 88
            invoke check_time_fail

            addr.near @a0, TIME_BAD_SEC60
            a1 = TIME_BAD_SEC60_LEN
            a2 = 89
            invoke check_time_fail

            // ----------------------------------------------------------------
            // TEST 5: decode_next (2-cert CRLF+LF bundle + rejections)
            // ----------------------------------------------------------------
            addr.near @p1, PEM_BUNDLE
            p2 = PEM_BUNDLE_LEN

            // Block 1 (CERTIFICATE, CRLF)
            a0 = p1
            a1 = p2
            addr.near @a2, out_buf
            a3 = 1024
            addr.near @a4, pem_blk
            invoke pem.decode_next
            if rv0 == 0 then
                a0 = 90
                invoke fail
            end
            addr.near @p0, pem_blk
            // Verify label == "CERTIFICATE"
            u0 = mem64[p0 + pem.PemBlock.label_len]
            if u0 ~= LBL_CERT1_LEN then
                a0 = 91
                invoke fail
            end
            a0 = mem64[p0 + pem.PemBlock.label_ptr]
            addr.near @a1, LBL_CERT1
            a2 = LBL_CERT1_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 92
                invoke fail
            end
            // Verify DER length & exact bytes == CERT1_DER
            u0 = mem64[p0 + pem.PemBlock.der_len]
            if u0 ~= CERT1_DER_LEN then
                a0 = 93
                invoke fail
            end
            addr.near @a0, out_buf
            addr.near @a1, CERT1_DER
            a2 = CERT1_DER_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 94
                invoke fail
            end

            // Advance by next_off for Block 2 (X509 CERTIFICATE, LF)
            u0 = mem64[p0 + pem.PemBlock.next_off]
            p1 += u0
            p2 -= u0
            a0 = p1
            a1 = p2
            addr.near @a2, out_buf
            a3 = 1024
            addr.near @a4, pem_blk
            invoke pem.decode_next
            if rv0 == 0 then
                a0 = 95
                invoke fail
            end
            addr.near @p0, pem_blk
            u0 = mem64[p0 + pem.PemBlock.label_len]
            if u0 ~= LBL_CERT2_LEN then
                a0 = 96
                invoke fail
            end
            a0 = mem64[p0 + pem.PemBlock.label_ptr]
            addr.near @a1, LBL_CERT2
            a2 = LBL_CERT2_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 97
                invoke fail
            end
            u0 = mem64[p0 + pem.PemBlock.der_len]
            if u0 ~= CERT2_DER_LEN then
                a0 = 98
                invoke fail
            end
            addr.near @a0, out_buf
            addr.near @a1, CERT2_DER
            a2 = CERT2_DER_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 99
                invoke fail
            end

            // 3rd call must return 0 (EOF)
            u0 = mem64[p0 + pem.PemBlock.next_off]
            p1 += u0
            p2 -= u0
            a0 = p1
            a1 = p2
            addr.near @a2, out_buf
            a3 = 1024
            addr.near @a4, pem_blk
            invoke pem.decode_next
            if rv0 ~= 0 then
                a0 = 100
                invoke fail
            end

            // PEM rejections: mismatched END label, missing END, corrupt Base64, data after padding, dst_cap overflow
            addr.near @a0, PEM_BAD_MISMATCH
            a1 = PEM_BAD_MISMATCH_LEN
            addr.near @a2, out_buf
            a3 = 1024
            addr.near @a4, pem_blk
            invoke pem.decode_next
            if rv0 ~= 0 then
                a0 = 101
                invoke fail
            end

            addr.near @a0, PEM_BAD_NOEND
            a1 = PEM_BAD_NOEND_LEN
            addr.near @a2, out_buf
            a3 = 1024
            addr.near @a4, pem_blk
            invoke pem.decode_next
            if rv0 ~= 0 then
                a0 = 102
                invoke fail
            end

            addr.near @a0, PEM_BAD_B64
            a1 = PEM_BAD_B64_LEN
            addr.near @a2, out_buf
            a3 = 1024
            addr.near @a4, pem_blk
            invoke pem.decode_next
            if rv0 ~= 0 then
                a0 = 103
                invoke fail
            end

            addr.near @a0, PEM_BAD_AFTERPAD
            a1 = PEM_BAD_AFTERPAD_LEN
            addr.near @a2, out_buf
            a3 = 1024
            addr.near @a4, pem_blk
            invoke pem.decode_next
            if rv0 ~= 0 then
                a0 = 104
                invoke fail
            end

            // dst_cap overflow (CERT1_DER is > 16 bytes)
            addr.near @a0, PEM_BUNDLE
            a1 = PEM_BUNDLE_LEN
            addr.near @a2, out_buf
            a3 = 16
            addr.near @a4, pem_blk
            invoke pem.decode_next
            if rv0 ~= 0 then
                a0 = 105
                invoke fail
            end

            // ----------------------------------------------------------------
            // TEST 6: decode_cert_bundle (mixed PEM + max_certs + der_cap)
            // ----------------------------------------------------------------
            // 6a. Full decode of PEM_CA_BUNDLE -> expects 3 CERTIFICATE blocks
            addr.near @p0, bundle_req
            addr.near @u0, PEM_CA_BUNDLE
            mem64[p0 + pem.PemCertBundleReq.pem_ptr] = u0
            movi @u0, PEM_CA_BUNDLE_LEN
            mem64[p0 + pem.PemCertBundleReq.pem_len] = u0
            addr.near @u0, out_buf
            mem64[p0 + pem.PemCertBundleReq.der_buf] = u0
            u0 = 1024
            mem64[p0 + pem.PemCertBundleReq.der_cap] = u0
            addr.near @u0, ders_arr
            mem64[p0 + pem.PemCertBundleReq.ders_out] = u0
            addr.near @u0, lens_arr
            mem64[p0 + pem.PemCertBundleReq.lens_out] = u0
            u0 = 8
            mem64[p0 + pem.PemCertBundleReq.max_certs] = u0

            a0 = p0
            invoke pem.decode_cert_bundle
            if rv0 ~= 3 then
                a0 = 110
                invoke fail
            end

            // Verify entry 0 == CERT1_DER at out_buf + 0
            addr.near @p1, ders_arr
            addr.near @p2, lens_arr
            u0 = mem64[p2 + 0]
            if u0 ~= CERT1_DER_LEN then
                a0 = 111
                invoke fail
            end
            a0 = mem64[p1 + 0]
            addr.near @u0, out_buf
            if a0 ~= u0 then
                a0 = 112
                invoke fail
            end
            addr.near @a1, CERT1_DER
            a2 = CERT1_DER_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 113
                invoke fail
            end

            // Verify entry 1 == CERT2_DER at out_buf + CERT1_DER_LEN
            u0 = mem64[p2 + 8]
            if u0 ~= CERT2_DER_LEN then
                a0 = 114
                invoke fail
            end
            a0 = mem64[p1 + 8]
            addr.near @u0, out_buf
            u0 += CERT1_DER_LEN
            if a0 ~= u0 then
                a0 = 115
                invoke fail
            end
            addr.near @a1, CERT2_DER
            a2 = CERT2_DER_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 116
                invoke fail
            end

            // Verify entry 2 == CERT3_DER at out_buf + CERT1_DER_LEN + CERT2_DER_LEN
            u0 = mem64[p2 + 16]
            if u0 ~= CERT3_DER_LEN then
                a0 = 117
                invoke fail
            end
            a0 = mem64[p1 + 16]
            addr.near @u0, out_buf
            u0 += CERT1_DER_LEN
            u0 += CERT2_DER_LEN
            if a0 ~= u0 then
                a0 = 118
                invoke fail
            end
            addr.near @a1, CERT3_DER
            a2 = CERT3_DER_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 119
                invoke fail
            end

            // 6b. max_certs truncation limit (max_certs = 2 -> returns 2)
            u0 = 2
            mem64[p0 + pem.PemCertBundleReq.max_certs] = u0
            a0 = p0
            invoke pem.decode_cert_bundle
            if rv0 ~= 2 then
                a0 = 120
                invoke fail
            end
            a0 = mem64[p1 + 8]
            addr.near @a1, CERT2_DER
            a2 = CERT2_DER_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 121
                invoke fail
            end

            // 6c. der_cap exact-fit truncation limit (CERT1 + CERT2 -> returns 2)
            u0 = 8
            mem64[p0 + pem.PemCertBundleReq.max_certs] = u0
            u0 = CERT1_DER_LEN
            u0 += CERT2_DER_LEN
            mem64[p0 + pem.PemCertBundleReq.der_cap] = u0
            a0 = p0
            invoke pem.decode_cert_bundle
            if rv0 ~= 2 then
                a0 = 122
                invoke fail
            end

            // 6d. der_cap partial truncation limit (CERT1 + 4 -> returns 1)
            u0 = CERT1_DER_LEN
            u0 += 4
            mem64[p0 + pem.PemCertBundleReq.der_cap] = u0
            a0 = p0
            invoke pem.decode_cert_bundle
            if rv0 ~= 1 then
                a0 = 123
                invoke fail
            end
            a0 = mem64[p1 + 0]
            addr.near @a1, CERT1_DER
            a2 = CERT1_DER_LEN
            invoke memeq
            if rv0 == 0 then
                a0 = 124
                invoke fail
            end

            // 6e. Null req and zero-limit guards
            a0 = 0
            invoke pem.decode_cert_bundle
            if rv0 ~= 0 then
                a0 = 125
                invoke fail
            end
            u0 = 0
            mem64[p0 + pem.PemCertBundleReq.max_certs] = u0
            a0 = p0
            invoke pem.decode_cert_bundle
            if rv0 ~= 0 then
                a0 = 126
                invoke fail
            end
            u0 = 8
            mem64[p0 + pem.PemCertBundleReq.max_certs] = u0
            u0 = 0
            mem64[p0 + pem.PemCertBundleReq.der_cap] = u0
            a0 = p0
            invoke pem.decode_cert_bundle
            if rv0 ~= 0 then
                a0 = 127
                invoke fail
            end

            // All tests passed! Exit 0.
            a0 = 0
            invoke fail
        end
    end

align 0x1000
text_end:
rw_start:
el_outer:   fill 32, 0
el_tbs:     fill 32, 0
el_cur:     fill 32, 0
el_tmp:     fill 32, 0
pem_blk:    fill 32, 0
bundle_req: fill 56, 0
ders_arr:   fill 64, 0
lens_arr:   fill 64, 0
out_buf:    fill 1024, 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"

echo "Running aapcs64 binary..."
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 runtime tests passed (exit 0)!"

echo "Running sysv_x64 binary via run_x64..."
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 emulated runtime tests passed (exit 0)!"

echo "=== ALL ASN.1 DER & PEM TESTS PASSED (aapcs64 + sysv_x64) ==="
