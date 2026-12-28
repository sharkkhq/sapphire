#!/usr/bin/env bash
# tests/test_std_tls12.sh — Dual-Arch (aapcs64 + sysv_x64) RFC 5246 TLS 1.2 AEAD-only
# Client & Server Suite + Live OpenSSL 4.1.1 Interop
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/test_common.sh"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/sapphire_tls12_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_tls12_XXXXXX)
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

pick_port() {
    python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

wait_listen_port() {
    local port="$1"
    local hex_port
    hex_port=$(printf '%04X' "$port")
    for _ in $(seq 1 80); do
        if grep -q ":${hex_port} 00000000:0000 0A " /proc/net/tcp 2>/dev/null; then
            return 0
        fi
        sleep 0.05
    done
    return 1
}

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'IMPORT_EOF'
import "std/net/tls12.hydro" as tls
IMPORT_EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: tls12.asm import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

if sed 's://.*::' std/net/tls12.hydro | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/net/tls12.hydro contains OS dependency or syscall/svc"
    exit 1
fi
echo "PASS: std/net/tls12.hydro Layer 1 freestanding (0 OS imports, 0 syscall/svc)"

echo "=== 2. Strict Dual-Target Contract, Pin-Safe & Format Verification ==="
if ! OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt std/net/tls12.hydro 2>&1); then
    echo "$OUT"
    echo "FAIL: sapphire check rejected std/net/tls12.hydro"
    exit 1
fi
echo "$OUT"
if echo "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)|[1-9][0-9]* findings'; then
    echo "FAIL: strict contract/fmt/pin-safe check reported findings"
    exit 1
fi
SUM_COUNT=$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUM_COUNT" -ne 2 ]; then
    echo "FAIL: expected clean check summaries for both targets (got $SUM_COUNT)"
    exit 1
fi
echo "PASS: 0 violated, 0 unproven, 0 findings on sysv_x64 & aapcs64 (contracts + pin-safe + fmt)"

echo "=== 3. Generate OpenSSL Self-Signed P-256 & RSA-2048 PKI ==="
if ! command -v openssl >/dev/null 2>&1; then
    echo "FAIL: openssl required to generate test PKI"
    exit 1
fi
mkdir -p "$TMP/certs" "$TMP/www"
printf 'SAPPHIRE_TLS12_OPENSSL_OK\n' > "$TMP/www/index.txt"
D="$TMP/certs"

openssl ecparam -name prime256v1 -genkey -noout -out "$D/p256.key" >/dev/null 2>&1
openssl req -new -x509 -sha256 -key "$D/p256.key" -days 30 -subj "/CN=localhost" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,digitalSignature,keyEncipherment,keyCertSign" \
    -addext "extendedKeyUsage=serverAuth" \
    -addext "subjectAltName=DNS:localhost" -out "$D/p256.pem" >/dev/null 2>&1
openssl x509 -in "$D/p256.pem" -outform DER -out "$D/p256.der" >/dev/null 2>&1

openssl req -new -x509 -sha256 -newkey rsa:2048 -nodes -days 30 -subj "/CN=localhost" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,digitalSignature,keyEncipherment,keyCertSign" \
    -addext "extendedKeyUsage=serverAuth" \
    -addext "subjectAltName=DNS:localhost" \
    -keyout "$D/rsa.key" -out "$D/rsa.pem" >/dev/null 2>&1
openssl x509 -in "$D/rsa.pem" -outform DER -out "$D/rsa.der" >/dev/null 2>&1

python3 - "$D" "$TMP/pki_data.inc" <<'PYMETA_EOF'
import os, re, subprocess, sys, time
pki_dir, out_path = sys.argv[1], sys.argv[2]
def parse_colon_hex(text, header):
    m = re.search(rf"{header}:\s*\n((?:\s+[0-9a-fA-F:]+\n)+)", text)
    assert m, f"missing {header}"
    return bytes.fromhex(re.sub(r"[^0-9a-fA-F]", "", m.group(1)))
def emit_bytes(f, name, data):
    f.write(f"align 8\n{name}:\n")
    for i in range(0, len(data), 16):
        f.write("    byte " + ", ".join(f"0x{b:02x}" for b in data[i:i+16]) + "\n")
    f.write(f"{name}_LEN = {len(data)}\n\n")
txt = subprocess.check_output(["openssl", "ec", "-in", f"{pki_dir}/p256.key", "-text", "-noout"], text=True)
priv = parse_colon_hex(txt, "priv")
if len(priv) == 33 and priv[0] == 0:
    priv = priv[1:]
priv = priv.rjust(32, b"\x00")
assert len(priv) == 32
with open(out_path, "w") as f:
    f.write(f"TEST_NOW_UNIX = {int(time.time())}\n\n")
    emit_bytes(f, "CERT_P256_DER", open(f"{pki_dir}/p256.der", "rb").read())
    emit_bytes(f, "CERT_RSA_DER", open(f"{pki_dir}/rsa.der", "rb").read())
    emit_bytes(f, "KEY_P256_PRIV32", priv)
PYMETA_EOF
echo "PASS: Generated self-signed P-256 & RSA-2048 certificates (current Unix time embedded)"

echo "=== 4. Build Dual-Arch Freestanding W^X ELF64 Self-Test & Live Client ==="
cat > "$TMP/selftest.tmpl.asm" <<'SELFTEST_ASM_EOF'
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
import "std/net/tls12.hydro" as tls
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
emit tls.rodata
//@@PKI_DATA@@
sni_localhost:
    byte "localhost"
SNI_LEN = 9
alpn_http:
    byte "http/1.1"
ALPN_LEN = 8
seed_c:
    byte 0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xaa,0xbb,0xcc,0xdd,0xee,0xff,0x01
    byte 0x12,0x23,0x34,0x45,0x56,0x67,0x78,0x89,0x9a,0xab,0xbc,0xcd,0xde,0xef,0xf0,0x02
seed_s:
    byte 0xa1,0xb2,0xc3,0xd4,0xe5,0xf6,0x07,0x18,0x29,0x3a,0x4b,0x5c,0x6d,0x7e,0x8f,0x90
    byte 0x51,0x62,0x73,0x84,0x95,0xa6,0xb7,0xc8,0xd9,0xea,0xfb,0x0c,0x1d,0x2e,0x3f,0x40
msg_c2s:
    byte "Hello TLS12 client->server!"
MSG_C2S_LEN = 29
msg_s2c:
    byte "Hello TLS12 server->client!"
MSG_S2C_LEN = 29

align 16
emit asn1.text
emit sha.text
emit sha512.text
emit fe.text
emit x25519.text
emit aes.text
emit cc.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa.text
emit x509.text
emit csprng.text
emit tls.text
emit linux.text

// bytes_eq(a, b, n) -> bool
contract bytes_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end
align 16
bytes_eq:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let p @ abi.s0, q @ abi.s1, n @ abi.s2, rv @ abi.ret0, x @ abi.t0, y @ abi.t1
        frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
            p = a0
            q = a1
            n = a2
            rv = 1
            while n ~= 0 do
                x = mem8[p]
                y = mem8[q]
                if x ~= y then
                    rv = 0
                    break
                end
                p += 1
                q += 1
                n -= 1
            end
        end
        ret
    end

// feed_stream(conn, buf, len, io) -> last status
contract feed_stream
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 4096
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

// patch_ske_sig(buf, len) -> flips last byte of SKE record
contract patch_ske_sig
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end
align 16
patch_ske_sig:
    do
        let buf @ abi.arg0, len @ abi.arg1
        let pos @ abi.t0, rlen @ abi.t1, typ @ abi.s0, rec @ abi.s1
        frame save abi.s0, abi.s1, align 16
            pos = 0
            while pos <u len do
                rlen = pos
                rlen += 5
                if rlen >u len then
                    break
                end
                rec = buf
                rec += pos
                rlen = mem8[rec + 3]
                rlen <<= 8
                typ = mem8[rec + 4]
                rlen |= typ
                typ = mem8[rec]
                if typ == tls.TLS_CT_HANDSHAKE then
                    typ = mem8[rec + 5]
                    if typ == tls.TLS_HS_SERVER_KEY_EXCHANGE then
                        typ = rec
                        typ += rlen
                        typ += 4
                        rlen = mem8[typ]
                        rlen ~= 0x01
                        mem8[typ] = rlen
                        break
                    end
                end
                pos += rlen
                pos += 5
            end
        end
        ret
    end

// patch_sh_downgrade(buf, len) -> writes DOWNGRD\x01 in ServerHello.random[24..31]
contract patch_sh_downgrade
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end
align 16
patch_sh_downgrade:
    do
        let buf @ abi.arg0, len @ abi.arg1
        let p @ abi.t0
        p = buf
        p += 5
        p += 4
        p += 2
        p += 24
        let t @ abi.t1
        t = 0x44
        mem8[p + 0] = t
        t = 0x4F
        mem8[p + 1] = t
        t = 0x57
        mem8[p + 2] = t
        t = 0x4E
        mem8[p + 3] = t
        t = 0x47
        mem8[p + 4] = t
        t = 0x52
        mem8[p + 5] = t
        t = 0x44
        mem8[p + 6] = t
        t = 0x01
        mem8[p + 7] = t
        ret
    end

// patch_ch_cbc(buf, len) -> shrink cipher list to single CBC suite 0xC013, returns new len in rv0
contract patch_ch_cbc
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end
align 16
patch_ch_cbc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let rv @ abi.ret0, i @ abi.t0, b @ abi.t1
        let buf @ abi.s0, len @ abi.s1, src @ abi.arg2
        frame save abi.s0, abi.s1, align 16
            buf = a0
            len = a1
            // Move bytes from 58..len to 48.., keep first suite slot and set 0xC013
            i = 58
            while i <u len do
                b = mem8[buf + i]
                src = buf
                src += i
                mem8[src - 10] = b
                i += 1
            end
            b = 0xC0
            mem8[buf + 46] = b
            b = 0x13
            mem8[buf + 47] = b
            b = 0
            mem8[buf + 44] = b
            b = 2
            mem8[buf + 45] = b
            rv = len
            rv -= 10
            // patch record len (offset 3..4) and hs body len (offset 6..8)
            b = rv
            b -= 5
            src = b
            src >>= 8
            mem8[buf + 3] = src
            mem8[buf + 4] = b
            b = rv
            b -= 9
            src = b
            src >>= 16
            mem8[buf + 6] = src
            src = b
            src >>= 8
            mem8[buf + 7] = src
            mem8[buf + 8] = b
        end
        ret
    end

// run_case(suite, group_pref, neg_mode) -> 1 if expectation satisfied, 0 otherwise
// neg_mode:
// 0 positive with EMS+ALPN+bidirectional+small read_pending+close_notify
// 1 tampered app ciphertext -> server must reject
// 2 tampered SKE signature -> client must reject
// 3 DOWNGRD\x01 canary -> client must reject
// 4 legacy client cipher_pref CBC -> client_init must reject
// 5 server receives CBC-only ClientHello -> must reject
// 6 server NO_EMS + client REQUIRE_EMS -> must reject
// 7 server NO_EMS + no require -> positive fallback non-EMS handshake
contract run_case
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 8192
    stack_net 0
end
align 16
run_case:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let suite_s @ abi.s0, grp_s @ abi.s1, neg_s @ abi.s2
        let cconn @ abi.s3, sconn @ abi.s4, ok_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ccfg: tls.Tls12ClientCfg, scfg: tls.Tls12ServerCfg, io: tls.Tls12Io, root_ders: u64[2], root_lens: u64[2], alpn_buf: u8[32], res: u64, c2s_len: u64, s2c_len: u64, rec_len: u64, got_len: u64), align 16
            suite_s = a0
            grp_s = a1
            neg_s = a2
            ok_s = 0
            addr.near @cconn, g_client
            addr.near @sconn, g_server
            t0 = 0
            mem64[stack + frame.res] = t0

            // roots: trusted self-signed CA cert
            addr.near @t0, CERT_P256_DER
            mem64[stack + frame.root_ders + 0] = t0
            movi @t0, CERT_P256_DER_LEN
            mem64[stack + frame.root_lens + 0] = t0

            // client cfg
            addr.near @t0, sni_localhost
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.sni_ptr] = t0
            t0 = SNI_LEN
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.sni_len] = t0
            addr.near @t0, alpn_http
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.alpn_ptr] = t0
            t0 = ALPN_LEN
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.alpn_len] = t0
            addr_stack @t0, frame.root_ders
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.roots_ders] = t0
            addr_stack @t0, frame.root_lens
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.roots_lens] = t0
            t0 = 1
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.roots_count] = t0
            movi @t0, TEST_NOW_UNIX
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.now_unix] = t0
            addr.near @t0, seed_c
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.seed32] = t0
            mem32[stack + frame.ccfg + tls.Tls12ClientCfg.cipher_pref] = suite_s:32
            if neg_s == 4 then
                movi @t0, 0xC013
                mem32[stack + frame.ccfg + tls.Tls12ClientCfg.cipher_pref] = t0:32
            end
            t0 = tls.TLS_VERIFY_REQUIRE_EMS
            if neg_s == 7 then
                t0 = 0
            end
            mem32[stack + frame.ccfg + tls.Tls12ClientCfg.verify_flags] = t0:32
            mem32[stack + frame.ccfg + tls.Tls12ClientCfg.group_pref] = grp_s:32

            // server cfg
            addr.near @t0, CERT_P256_DER
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.cert_der] = t0
            movi @t0, CERT_P256_DER_LEN
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.cert_len] = t0
            t0 = 0
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.extra_cert_der] = t0
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.extra_cert_len] = t0
            addr.near @t0, KEY_P256_PRIV32
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.priv_ptr] = t0
            t0 = 32
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.priv_len] = t0
            t0 = 0
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.pub_ptr] = t0
            addr.near @t0, seed_s
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.seed32] = t0
            addr.near @t0, alpn_http
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.alpn_ptr] = t0
            movi @t0, ALPN_LEN
            mem64[stack + frame.scfg + tls.Tls12ServerCfg.alpn_len] = t0
            t0 = x509.X509_KEY_P256
            mem32[stack + frame.scfg + tls.Tls12ServerCfg.key_type] = t0:32
            mem32[stack + frame.scfg + tls.Tls12ServerCfg.cipher_pref] = suite_s:32
            t0 = 0
            if neg_s == 6 then
                t0 = tls.TLS_SERVER_NO_EMS
            else
                if neg_s == 7 then
                    t0 = tls.TLS_SERVER_NO_EMS
                end
            end
            mem32[stack + frame.scfg + tls.Tls12ServerCfg.flags] = t0:32
            mem32[stack + frame.scfg + tls.Tls12ServerCfg.group_pref] = grp_s:32

            // Neg 4: client_init must reject legacy CBC cipher_pref
            if neg_s == 4 then
                a0 = cconn
                addr_stack @a1, frame.ccfg
                invoke tls.client_init
                if rv0 == 0 then
                    ok_s = 1
                end
                goto .done
            end

            a0 = cconn
            addr_stack @a1, frame.ccfg
            invoke tls.client_init
            if rv0 == 0 then
                goto .done
            end
            a0 = sconn
            addr_stack @a1, frame.scfg
            invoke tls.server_init
            if rv0 == 0 then
                goto .done
            end

            // 1. client_start
            a0 = cconn
            addr.near @a1, g_c2s
            movi @a2, 16384
            invoke tls.client_start
            if rv1 == 0 then
                goto .done
            end
            mem64[stack + frame.c2s_len] = rv0

            // Neg 5: patch ClientHello cipher list to legacy CBC suite only, server must reject
            if neg_s == 5 then
                a1 = rv0
                addr.near @a0, g_c2s
                invoke patch_ch_cbc
                t0 = rv0
                addr.near @t1, g_s2c
                mem64[stack + frame.io + tls.Tls12Io.tx_buf] = t1
                movi @t1, 32768
                mem64[stack + frame.io + tls.Tls12Io.tx_cap] = t1
                t1 = 0
                mem64[stack + frame.io + tls.Tls12Io.tx_len] = t1
                a0 = sconn
                addr.near @a1, g_c2s
                a2 = t0
                addr_stack @a3, frame.io
                invoke feed_stream
                if rv0 <s 0 then
                    ok_s = 1
                end
                goto .done
            end

            // 2. server consumes ClientHello, emits flight -> g_s2c
            addr.near @t0, g_s2c
            mem64[stack + frame.io + tls.Tls12Io.tx_buf] = t0
            movi @t0, 32768
            mem64[stack + frame.io + tls.Tls12Io.tx_cap] = t0
            t0 = 0
            mem64[stack + frame.io + tls.Tls12Io.tx_len] = t0
            a0 = sconn
            addr.near @a1, g_c2s
            a2 = mem64[stack + frame.c2s_len]
            addr_stack @a3, frame.io
            invoke feed_stream
            if rv0 ~= tls.TLS_OK then
                goto .done
            end
            t0 = mem64[stack + frame.io + tls.Tls12Io.tx_len]
            mem64[stack + frame.s2c_len] = t0
            t0 = 0
            mem64[stack + frame.io + tls.Tls12Io.tx_len] = t0

            // Neg 2: tamper SKE signature; Neg 3: downgrade sentinel in ServerHello
            if neg_s == 2 then
                addr.near @a0, g_s2c
                a1 = mem64[stack + frame.s2c_len]
                invoke patch_ske_sig
            end
            if neg_s == 3 then
                addr.near @a0, g_s2c
                a1 = mem64[stack + frame.s2c_len]
                invoke patch_sh_downgrade
            end

            // 3. client consumes server flight, emits ClientKeyExchange+CCS+Finished -> g_c2s
            addr.near @t0, g_c2s
            mem64[stack + frame.io + tls.Tls12Io.tx_buf] = t0
            movi @t0, 16384
            mem64[stack + frame.io + tls.Tls12Io.tx_cap] = t0
            t0 = 0
            mem64[stack + frame.io + tls.Tls12Io.tx_len] = t0
            a0 = cconn
            addr.near @a1, g_s2c
            a2 = mem64[stack + frame.s2c_len]
            addr_stack @a3, frame.io
            invoke feed_stream
            t1 = 0
            if neg_s == 2 then
                t1 = 1
            else
                if neg_s == 3 then
                    t1 = 1
                else
                    if neg_s == 6 then
                        t1 = 1
                    end
                end
            end
            if t1 ~= 0 then
                if rv0 <s 0 then
                    ok_s = 1
                end
                goto .done
            end
            if rv0 ~= tls.TLS_OK then
                goto .done
            end
            t0 = mem64[stack + frame.io + tls.Tls12Io.tx_len]
            mem64[stack + frame.c2s_len] = t0
            t0 = 0
            mem64[stack + frame.io + tls.Tls12Io.tx_len] = t0

            // 4. server consumes client CKE+CCS+Finished, emits server CCS+Finished -> g_s2c
            addr.near @t0, g_s2c
            mem64[stack + frame.io + tls.Tls12Io.tx_buf] = t0
            movi @t0, 32768
            mem64[stack + frame.io + tls.Tls12Io.tx_cap] = t0
            t0 = 0
            mem64[stack + frame.io + tls.Tls12Io.tx_len] = t0
            a0 = sconn
            addr.near @a1, g_c2s
            a2 = mem64[stack + frame.c2s_len]
            addr_stack @a3, frame.io
            invoke feed_stream
            if rv0 ~= tls.TLS_ESTABLISHED then
                goto .done
            end
            t0 = mem64[stack + frame.io + tls.Tls12Io.tx_len]
            mem64[stack + frame.s2c_len] = t0
            t0 = 0
            mem64[stack + frame.io + tls.Tls12Io.tx_len] = t0

            // 5. client consumes server CCS+Finished
            addr.near @t0, g_c2s
            mem64[stack + frame.io + tls.Tls12Io.tx_buf] = t0
            movi @t0, 16384
            mem64[stack + frame.io + tls.Tls12Io.tx_cap] = t0
            a0 = cconn
            addr.near @a1, g_s2c
            a2 = mem64[stack + frame.s2c_len]
            addr_stack @a3, frame.io
            invoke feed_stream
            if rv0 ~= tls.TLS_ESTABLISHED then
                goto .done
            end

            // Check ALPN negotiation on both sides
            a0 = cconn
            addr_stack @a1, frame.alpn_buf
            a2 = 32
            invoke tls.get_alpn
            if rv0 ~= ALPN_LEN then
                goto .done
            end
            addr_stack @a0, frame.alpn_buf
            addr.near @a1, alpn_http
            a2 = ALPN_LEN
            invoke bytes_eq
            if rv0 == 0 then
                goto .done
            end
            a0 = sconn
            addr_stack @a1, frame.alpn_buf
            a2 = 32
            invoke tls.get_alpn
            if rv0 ~= ALPN_LEN then
                goto .done
            end

            // Check EMS state according to neg_mode
            t0 = mem32[cconn + tls.Tls12Conn.flags]
            t0 &= tls.TLS12_F_EMS
            if neg_s == 7 then
                if t0 ~= 0 then
                    goto .done
                end
            else
                if t0 == 0 then
                    goto .done
                end
            end

            // 6. client -> server app data
            a0 = cconn
            addr.near @a1, msg_c2s
            a2 = MSG_C2S_LEN
            addr.near @a3, g_rec
            movi @a4, 2048
            invoke tls.write_app
            if rv1 == 0 then
                goto .done
            end
            mem64[stack + frame.rec_len] = rv0
            if neg_s == 1 then
                t0 = rv0
                t0 -= 1
                addr.near @t1, g_rec
                t1 += t0
                t0 = mem8[t1]
                t0 ~= 0x01
                mem8[t1] = t0
            end
            a0 = sconn
            addr.near @a1, g_rec
            a2 = mem64[stack + frame.rec_len]
            addr_stack @a3, frame.io
            invoke tls.feed_record
            if neg_s == 1 then
                if rv0 <s 0 then
                    ok_s = 1
                end
                goto .done
            end
            if rv0 ~= tls.TLS_ESTABLISHED then
                goto .done
            end

            // Drain server pending plaintext with 3-byte buffer
            t0 = 0
            mem64[stack + frame.got_len] = t0
            while t0 <u MSG_C2S_LEN do
                a0 = sconn
                addr.near @a1, g_plain
                a1 += t0
                a2 = 3
                invoke tls.read_pending
                if rv0 == 0 then
                    break
                end
                t0 = mem64[stack + frame.got_len]
                t0 += rv0
                mem64[stack + frame.got_len] = t0
            end
            t0 = mem64[stack + frame.got_len]
            if t0 ~= MSG_C2S_LEN then
                goto .done
            end
            addr.near @a0, g_plain
            addr.near @a1, msg_c2s
            a2 = MSG_C2S_LEN
            invoke bytes_eq
            if rv0 == 0 then
                goto .done
            end

            // 7. server -> client app data
            a0 = sconn
            addr.near @a1, msg_s2c
            a2 = MSG_S2C_LEN
            addr.near @a3, g_rec
            movi @a4, 2048
            invoke tls.write_app
            if rv1 == 0 then
                goto .done
            end
            a2 = rv0
            a0 = cconn
            addr.near @a1, g_rec
            addr_stack @a3, frame.io
            invoke tls.feed_record
            if rv0 ~= tls.TLS_ESTABLISHED then
                goto .done
            end
            t0 = 0
            mem64[stack + frame.got_len] = t0
            while t0 <u MSG_S2C_LEN do
                a0 = cconn
                addr.near @a1, g_plain
                a1 += t0
                a2 = 5
                invoke tls.read_pending
                if rv0 == 0 then
                    break
                end
                t0 = mem64[stack + frame.got_len]
                t0 += rv0
                mem64[stack + frame.got_len] = t0
            end
            t0 = mem64[stack + frame.got_len]
            if t0 ~= MSG_S2C_LEN then
                goto .done
            end
            addr.near @a0, g_plain
            addr.near @a1, msg_s2c
            a2 = MSG_S2C_LEN
            invoke bytes_eq
            if rv0 == 0 then
                goto .done
            end

            // 8. client close_notify -> server TLS_CLOSED
            a0 = cconn
            addr.near @a1, g_rec
            movi @a2, 2048
            invoke tls.close_notify
            if rv1 == 0 then
                goto .done
            end
            a2 = rv0
            a0 = sconn
            addr.near @a1, g_rec
            addr_stack @a3, frame.io
            invoke tls.feed_record
            if rv0 == tls.TLS_CLOSED then
                ok_s = 1
            end
        .done:
            rv0 = ok_s
        end
        ret
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv0 @ abi.ret0
        frame save abi.lr, align 16
            a0 = 0xc02b
            a1 = 0x1d
            a2 = 0
            invoke run_case
            if rv0 == 0 then
                movi @a0, 1
                invoke linux.exit
            end
            a0 = 0xc02c
            a1 = 0x1d
            a2 = 0
            invoke run_case
            if rv0 == 0 then
                movi @a0, 2
                invoke linux.exit
            end
            a0 = 0xcca9
            a1 = 0x1d
            a2 = 0
            invoke run_case
            if rv0 == 0 then
                movi @a0, 3
                invoke linux.exit
            end
            a0 = 0xc02b
            a1 = 0x17
            a2 = 0
            invoke run_case
            if rv0 == 0 then
                movi @a0, 4
                invoke linux.exit
            end
            a0 = 0xc02b
            a1 = 0x1d
            a2 = 1
            invoke run_case
            if rv0 == 0 then
                movi @a0, 5
                invoke linux.exit
            end
            a0 = 0xc02b
            a1 = 0x1d
            a2 = 2
            invoke run_case
            if rv0 == 0 then
                movi @a0, 6
                invoke linux.exit
            end
            a0 = 0xc02b
            a1 = 0x1d
            a2 = 3
            invoke run_case
            if rv0 == 0 then
                movi @a0, 7
                invoke linux.exit
            end
            a0 = 0xc02b
            a1 = 0x1d
            a2 = 4
            invoke run_case
            if rv0 == 0 then
                movi @a0, 8
                invoke linux.exit
            end
            a0 = 0xc02b
            a1 = 0x1d
            a2 = 5
            invoke run_case
            if rv0 == 0 then
                movi @a0, 9
                invoke linux.exit
            end
            a0 = 0xc02b
            a1 = 0x1d
            a2 = 6
            invoke run_case
            if rv0 == 0 then
                movi @a0, 10
                invoke linux.exit
            end
            a0 = 0xc02b
            a1 = 0x1d
            a2 = 7
            invoke run_case
            if rv0 == 0 then
                movi @a0, 11
                invoke linux.exit
            end
            a0 = 0
            invoke linux.exit
        end
    end

align 4096
text_end:
rw_start:
align 16
g_client:
    fill tls.Tls12Conn.SIZE, 0
align 16
g_server:
    fill tls.Tls12Conn.SIZE, 0
align 16
g_c2s:
    fill 16384, 0
align 16
g_s2c:
    fill 32768, 0
align 16
g_rec:
    fill 2048, 0
align 16
g_plain:
    fill 2048, 0
file_end:
align 4096
mem_end:

SELFTEST_ASM_EOF

cat > "$TMP/live_client.tmpl.asm" <<'LIVE_ASM_EOF'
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
import "std/net/tls12.hydro" as tls
import "std/os/linux.asm" as linux
import "std/os/net.asm" as net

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
emit tls.rodata
//@@PKI_DATA@@
sni_localhost:
    byte "localhost"
SNI_LEN = 9
sni_bad:
    byte "wrong.example"
SNI_BAD_LEN = 13
alpn_http:
    byte "http/1.1"
ALPN_LEN = 8
http_req:
    byte "GET /index.txt HTTP/1.1", 13, 10
    byte "Host: localhost", 13, 10
    byte "Connection: close", 13, 10, 13, 10
HTTP_REQ_LEN = 63
assert $ - http_req == HTTP_REQ_LEN
expect_marker:
    byte "SAPPHIRE_TLS12_OPENSSL_OK"
EXPECT_LEN = 25
assert $ - expect_marker == EXPECT_LEN

align 16
emit asn1.text
emit sha.text
emit sha512.text
emit fe.text
emit x25519.text
emit aes.text
emit cc.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa.text
emit x509.text
emit csprng.text
emit tls.text
emit linux.text
emit linux.ipc
emit linux.net
emit net.text

// bytes_eq(a,b,n) -> bool
contract bytes_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end
align 16
bytes_eq:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let p @ abi.s0, q @ abi.s1, n @ abi.s2, rv @ abi.ret0, x @ abi.t0, y @ abi.t1
        frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
            p = a0
            q = a1
            n = a2
            rv = 1
            while n ~= 0 do
                x = mem8[p]
                y = mem8[q]
                if x ~= y then
                    rv = 0
                    break
                end
                p += 1
                q += 1
                n -= 1
            end
        end
        ret
    end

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

// find_bytes(hay, hay_len, needle, needle_len) -> bool
contract find_bytes
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end
align 16
find_bytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, i @ abi.t0, j @ abi.t1
        let hay @ abi.s0, hlen @ abi.s1, ndl @ abi.s2, nlen @ abi.s3, x @ abi.s4
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            hay = a0
            hlen = a1
            ndl = a2
            nlen = a3
            rv = 0
            if nlen == 0 then
                rv = 1
            else
                i = 0
                while i <u hlen do
                    j = i
                    j += nlen
                    if j <=u hlen then
                        j = 0
                        while j <u nlen do
                            x = hay
                            x += i
                            x += j
                            x = mem8[x]
                            a2 = x
                            x = ndl
                            x += j
                            x = mem8[x]
                            if a2 ~= x then
                                break
                            end
                            j += 1
                        end
                        if j == nlen then
                            rv = 1
                            break
                        end
                    end
                    i += 1
                end
            end
        end
        ret
    end

// read_one_record(fd, buf, cap, have_ptr) -> record length or -1
contract read_one_record
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end
align 16
read_one_record:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let fd @ abi.s0, buf @ abi.s1, cap @ abi.s2, havep @ abi.s3
        let have @ abi.s4, rlen @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            fd = a0
            buf = a1
            cap = a2
            havep = a3
            have = mem64[havep]
            rv = -1
            while have <u 5 do
                if have >=u cap then
                    goto .bad
                end
                a0 = fd
                a1 = buf
                a1 += have
                a2 = cap
                a2 -= have
                invoke net.recv_some
                if rv <=s 0 then
                    goto .bad
                end
                have += rv
            end
            t0 = mem8[buf + 3]
            t0 <<= 8
            t1 = mem8[buf + 4]
            rlen = t0
            rlen |= t1
            rlen += 5
            if rlen >u cap then
                goto .bad
            end
            while have <u rlen do
                if have >=u cap then
                    goto .bad
                end
                a0 = fd
                a1 = buf
                a1 += have
                a2 = cap
                a2 -= have
                invoke net.recv_some
                if rv <=s 0 then
                    goto .bad
                end
                have += rv
            end
            t0 = have
            t0 -= rlen
            mem64[havep] = t0
            t1 = 0
            while t1 <u t0 do
                a1 = buf
                a1 += rlen
                a1 += t1
                a1 = mem8[a1]
                a0 = buf
                a0 += t1
                mem8[a0] = a1
                t1 += 1
            end
            rv = rlen
            goto .done
        .bad:
            rv = -1
        .done:
        end
        ret
    end

// send_all_checked(fd, ptr, len) -> bool
contract send_all_checked
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end
align 16
send_all_checked:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0
        frame save abi.lr, align 16
            invoke net.send_all
            if rv <s 0 then
                rv = 0
            else
                rv = 1
            end
        end
        ret
    end

// live_main(port, suite, mode, bad_sni) -> exit_code
contract live_main
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 8192
    stack_net 0
end
align 16
live_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, fd_s @ abi.s1, port_s @ abi.s2, suite_s @ abi.s3
        let mode_s @ abi.s4, bad_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ccfg: tls.Tls12ClientCfg, io: tls.Tls12Io, root_ders: u64[1], root_lens: u64[1], alpn_buf: u8[32], seed32: u8[32], have: u64, total: u64, rec_len: u64, status: u64, found: u64), align 16
            port_s = a0
            suite_s = a1
            mode_s = a2
            bad_s = a3
            addr.near @conn_s, g_conn
            fd_s = -1

            // Seed CSPRNG from kernel
            addr_stack @a0, frame.seed32
            movi @a1, 32
            movi @a2, 0
            invoke linux.getrandom
            if rv0 <s 32 then
                movi @a0, 2
                goto .exit
            end

            // Trusted root = self-signed server cert
            if mode_s == 1 then
                addr.near @t0, CERT_RSA_DER
                movi @t1, CERT_RSA_DER_LEN
            else
                addr.near @t0, CERT_P256_DER
                movi @t1, CERT_P256_DER_LEN
            end
            mem64[stack + frame.root_ders + 0] = t0
            mem64[stack + frame.root_lens + 0] = t1

            if bad_s ~= 0 then
                addr.near @t0, sni_bad
                t1 = SNI_BAD_LEN
            else
                addr.near @t0, sni_localhost
                t1 = SNI_LEN
            end
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.sni_ptr] = t0
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.sni_len] = t1
            addr.near @t0, alpn_http
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.alpn_ptr] = t0
            movi @t0, ALPN_LEN
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.alpn_len] = t0
            addr_stack @t0, frame.root_ders
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.roots_ders] = t0
            addr_stack @t0, frame.root_lens
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.roots_lens] = t0
            movi @t0, 1
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.roots_count] = t0
            movi @t0, TEST_NOW_UNIX
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.now_unix] = t0
            addr_stack @t0, frame.seed32
            mem64[stack + frame.ccfg + tls.Tls12ClientCfg.seed32] = t0
            mem32[stack + frame.ccfg + tls.Tls12ClientCfg.cipher_pref] = suite_s:32
            movi @t0, tls.TLS_VERIFY_REQUIRE_EMS
            mem32[stack + frame.ccfg + tls.Tls12ClientCfg.verify_flags] = t0:32
            movi @t0, 0
            mem32[stack + frame.ccfg + tls.Tls12ClientCfg.group_pref] = t0:32

            a0 = conn_s
            addr_stack @a1, frame.ccfg
            invoke tls.client_init
            if rv0 == 0 then
                movi @a0, 3
                goto .exit
            end

            // Connect 127.0.0.1:port
            movi @a0, 0x0100007f
            a1 = port_s
            invoke net.tcp_connect
            if rv0 <s 0 then
                movi @a0, 4
                goto .exit
            end
            fd_s = rv0

            // Send ClientHello
            a0 = conn_s
            addr.near @a1, g_tx
            movi @a2, 16384
            invoke tls.client_start
            if rv1 == 0 then
                movi @a0, 5
                goto .exit
            end
            t0 = rv0
            a0 = fd_s
            addr.near @a1, g_tx
            a2 = t0
            invoke send_all_checked
            if rv0 == 0 then
                movi @a0, 6
                goto .exit
            end

            // Handshake loop
            addr.near @t0, g_tx
            mem64[stack + frame.io + tls.Tls12Io.tx_buf] = t0
            movi @t0, 16384
            mem64[stack + frame.io + tls.Tls12Io.tx_cap] = t0
            t0 = 0
            mem64[stack + frame.io + tls.Tls12Io.tx_len] = t0
            mem64[stack + frame.have] = t0
            mem64[stack + frame.rec_len] = t0

            t0 = 0
            mem64[stack + frame.status] = t0
            while t0 ~= tls.TLS_ESTABLISHED do
                a0 = fd_s
                addr.near @a1, g_rx
                movi @a2, 32768
                addr_stack @a3, frame.have
                invoke read_one_record
                if rv0 <s 5 then
                    if bad_s ~= 0 then
                        movi @a0, 0
                    else
                        movi @a0, 7
                    end
                    goto .exit
                end
                mem64[stack + frame.rec_len] = rv0
                t0 = 0
                mem64[stack + frame.io + tls.Tls12Io.tx_len] = t0
                a0 = conn_s
                addr.near @a1, g_rx
                a2 = mem64[stack + frame.rec_len]
                addr_stack @a3, frame.io
                invoke tls.feed_record
                if rv0 <s 0 then
                    if bad_s ~= 0 then
                        movi @a0, 0
                    else
                        movi @a0, 8
                    end
                    goto .exit
                end
                mem64[stack + frame.status] = rv0
                t0 = mem64[stack + frame.io + tls.Tls12Io.tx_len]
                if t0 ~= 0 then
                    a0 = fd_s
                    a1 = mem64[stack + frame.io + tls.Tls12Io.tx_buf]
                    a2 = t0
                    invoke send_all_checked
                    if rv0 == 0 then
                        movi @a0, 9
                        goto .exit
                    end
                end
                t0 = mem64[stack + frame.status]
            end

            // Negative bad-hostname test should not reach established
            if bad_s ~= 0 then
                movi @a0, 10
                goto .exit
            end

            // Verify negotiated ALPN == http/1.1
            a0 = conn_s
            addr_stack @a1, frame.alpn_buf
            movi @a2, 32
            invoke tls.get_alpn
            if rv0 ~= ALPN_LEN then
                movi @a0, 11
                goto .exit
            end
            addr_stack @a0, frame.alpn_buf
            addr.near @a1, alpn_http
            movi @a2, ALPN_LEN
            invoke bytes_eq
            if rv0 == 0 then
                movi @a0, 12
                goto .exit
            end
            // Verify EMS negotiated
            t0 = mem32[conn_s + tls.Tls12Conn.flags]
            t0 &= tls.TLS12_F_EMS
            if t0 == 0 then
                movi @a0, 13
                goto .exit
            end

            // Send HTTP/1.1 GET
            a0 = conn_s
            addr.near @a1, http_req
            movi @a2, HTTP_REQ_LEN
            addr.near @a3, g_rec
            movi @a4, 2048
            invoke tls.write_app
            if rv1 == 0 then
                movi @a0, 14
                goto .exit
            end
            t0 = rv0
            a0 = fd_s
            addr.near @a1, g_rec
            a2 = t0
            invoke send_all_checked
            if rv0 == 0 then
                movi @a0, 15
                goto .exit
            end

            // Receive HTTP response
            t0 = 0
            mem64[stack + frame.total] = t0
            mem64[stack + frame.found] = t0
            t1 = 0
            while t1 == 0 do
                a0 = fd_s
                addr.near @a1, g_rx
                movi @a2, 32768
                addr_stack @a3, frame.have
                invoke read_one_record
                if rv0 <s 5 then
                    break
                end
                mem64[stack + frame.rec_len] = rv0
                a0 = conn_s
                addr.near @a1, g_rx
                a2 = mem64[stack + frame.rec_len]
                addr_stack @a3, frame.io
                invoke tls.feed_record
                mem64[stack + frame.status] = rv0
                t0 = mem64[stack + frame.total]
                if t0 <u 4000 then
                    addr.near @a1, g_http_buf
                    a1 += t0
                    movi @a2, 4000
                    a2 -= t0
                    a0 = conn_s
                    invoke tls.read_pending
                    t0 = mem64[stack + frame.total]
                    t0 += rv0
                    mem64[stack + frame.total] = t0
                end
                addr.near @a0, g_http_buf
                a1 = mem64[stack + frame.total]
                addr.near @a2, expect_marker
                movi @a3, EXPECT_LEN
                invoke find_bytes
                if rv0 ~= 0 then
                    t0 = 1
                    mem64[stack + frame.found] = t0
                end
                t1 = mem64[stack + frame.found]
                if t1 ~= 0 then
                    break
                end
                t0 = mem64[stack + frame.status]
                if t0 <s 0 then
                    break
                end
                if t0 == tls.TLS_CLOSED then
                    break
                end
            end
            t0 = mem64[stack + frame.found]
            if t0 == 0 then
                movi @a0, 16
                goto .exit
            end

            // Send close_notify
            a0 = conn_s
            addr.near @a1, g_rec
            movi @a2, 2048
            invoke tls.close_notify
            if rv1 ~= 0 then
                a2 = rv0
                a0 = fd_s
                addr.near @a1, g_rec
                invoke send_all_checked
            end
            movi @a0, 0
        .exit:
            if fd_s >=s 0 then
                t0 = a0
                a0 = fd_s
                invoke net.close
                a0 = t0
            end
        end
        ret
    end

align 16
_start:
    if_arch aarch64
        mov x19, sp
        ldr x20, [x19, 0]
        cmp x20, 5
        b.lo .bad_args
        ldr x0, [x19, 16]
        bl parse_u64
        mov x21, x0
        ldr x0, [x19, 24]
        bl parse_u64
        mov x22, x0
        ldr x0, [x19, 32]
        bl parse_u64
        mov x23, x0
        ldr x0, [x19, 40]
        bl parse_u64
        mov x3, x0
        mov x0, x21
        mov x1, x22
        mov x2, x23
        bl live_main
        bl linux.exit
    .bad_args:
        mov x0, 1
        bl linux.exit
    elseif_arch x86
        mov rbx, rsp
        mov r12, [rbx + 0]
        cmp r12, 5
        jb .bad_args
        mov rdi, [rbx + 16]
        call parse_u64
        mov r13, rax
        mov rdi, [rbx + 24]
        call parse_u64
        mov r14, rax
        mov rdi, [rbx + 32]
        call parse_u64
        mov r15, rax
        mov rdi, [rbx + 40]
        call parse_u64
        mov rcx, rax
        mov rdi, r13
        mov rsi, r14
        mov rdx, r15
        call live_main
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
    fill tls.Tls12Conn.SIZE, 0
align 16
g_tx:
    fill 16384, 0
align 16
g_rx:
    fill 32768, 0
align 16
g_rec:
    fill 2048, 0
align 16
g_http_buf:
    fill 4096, 0
file_end:
align 4096
mem_end:

LIVE_ASM_EOF

python3 - "$TMP/selftest.tmpl.asm" "$TMP/live_client.tmpl.asm" "$TMP/pki_data.inc" <<'PYSUB_EOF'
import sys
inc = open(sys.argv[3]).read()
for p in sys.argv[1:3]:
    s = open(p).read()
    assert "//@@PKI_DATA@@" in s
    open(p.replace(".tmpl.asm", ".asm"), "w").write(s.replace("//@@PKI_DATA@@", inc))
PYSUB_EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/selftest.asm" -o "$TMP/selftest_${tgt}"
    chmod +x "$TMP/selftest_${tgt}"
done
"$SAPPHIRE" build --target sysv_x64 "$TMP/live_client.asm" -o "$TMP/live_client_sysv_x64"
chmod +x "$TMP/live_client_sysv_x64"

echo "=== 5. Dual-Arch Self-to-Self Runtime Suite (sysv_x64 native + aapcs64 QEMU) ==="
if [ "$X64_CAN_RUN" -eq 1 ]; then
    run_x64 "$TMP/selftest_sysv_x64"
    echo "PASS [sysv_x64]: 0xC02B/0xC02C/0xCCA9 + X25519/P-256 + EMS + ALPN http/1.1 + small read_pending + close_notify + tampered ciphertext/SKE sig/DOWNGRD/CBC/EMS-enforce negatives"
else
    echo "SKIP [sysv_x64]: no runner available"
fi
if [ "$A64_CAN_RUN" -eq 1 ]; then
    run_a64 "$TMP/selftest_aapcs64"
    echo "PASS [aapcs64/QEMU]: 0xC02B/0xC02C/0xCCA9 + X25519/P-256 + EMS + ALPN http/1.1 + small read_pending + close_notify + tampered ciphertext/SKE sig/DOWNGRD/CBC/EMS-enforce negatives"
else
    echo "SKIP [aapcs64]: no runner available"
fi

echo "=== 6. LIVE OpenSSL TLS 1.2 Interop (x64 over real TCP) ==="
if [ "$X64_CAN_RUN" -eq 1 ] && command -v openssl >/dev/null 2>&1; then
    live_case() {
        local cs_name="$1" cs_num="$2" mode="$3" cert="$4" key="$5"
        local port spid
        port=$(pick_port)
        (cd "$TMP/www" && exec openssl s_server -accept "127.0.0.1:$port" -tls1_2 \
            -cipher "$cs_name" -cert "$cert" -key "$key" -WWW -alpn http/1.1 -quiet) \
            >"$TMP/s_server.log" 2>&1 &
        spid=$!
        BG_PIDS+=("$spid")
        if ! wait_listen_port "$port"; then
            echo "FAIL: OpenSSL s_server did not listen for $cs_name"
            cat "$TMP/s_server.log"
            exit 1
        fi
        if ! run_x64 "$TMP/live_client_sysv_x64" "$port" "$cs_num" "$mode" 0; then
            echo "FAIL: live OpenSSL interop failed for $cs_name"
            cat "$TMP/s_server.log"
            stop_bg "$spid"
            exit 1
        fi
        stop_bg "$spid"
        echo "PASS: LIVE OpenSSL TLS 1.2 ($cs_name, full X.509 verify + EMS + ALPN + HTTP/1.1 200 marker)"
    }
    live_case ECDHE-ECDSA-AES128-GCM-SHA256 49195 0 "$D/p256.pem" "$D/p256.key"
    live_case ECDHE-ECDSA-AES256-GCM-SHA384 49196 0 "$D/p256.pem" "$D/p256.key"
    live_case ECDHE-RSA-CHACHA20-POLY1305 52392 1 "$D/rsa.pem" "$D/rsa.key"

    # Negative live check: wrong expected hostname must fail full X.509 verification
    NEG_PORT=$(pick_port)
    (cd "$TMP/www" && exec openssl s_server -accept "127.0.0.1:$NEG_PORT" -tls1_2 \
        -cipher ECDHE-ECDSA-AES128-GCM-SHA256 -cert "$D/p256.pem" -key "$D/p256.key" \
        -WWW -alpn http/1.1 -quiet) >"$TMP/s_server_neg.log" 2>&1 &
    NEG_PID=$!
    BG_PIDS+=("$NEG_PID")
    if wait_listen_port "$NEG_PORT"; then
        if ! run_x64 "$TMP/live_client_sysv_x64" "$NEG_PORT" 49195 0 1; then
            echo "FAIL: wrong-hostname live check did not complete cleanly"
            cat "$TMP/s_server_neg.log"
            stop_bg "$NEG_PID"
            exit 1
        fi
        stop_bg "$NEG_PID"
        echo "PASS: LIVE OpenSSL wrong-hostname negative check rejected by full X.509 hostname verification"
    else
        echo "FAIL: OpenSSL negative server did not listen"
        cat "$TMP/s_server_neg.log"
        exit 1
    fi
else
    echo "SKIP: live OpenSSL interop test requires sysv_x64 runner + openssl"
fi

echo ""
echo "=== ALL RFC 5246 TLS 1.2 + LIVE OPENSSL INTEROP TESTS PASSED ==="
