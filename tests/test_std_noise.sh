#!/usr/bin/env bash
# tests/test_std_noise.sh — Dual-Arch (aapcs64 + sysv_x64) Noise Protocol Framework (Rev 34) Suite
# Tests Noise_XX_25519_ChaChaPoly_SHA256 & Noise_IK_25519_ChaChaPoly_SHA256 against an
# independent pure-Python Noise Rev 34 reference implementation.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/sapphire_noise_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_noise_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/noise.hydro" as noise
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

# Layer 1 freestanding check: zero OS imports, zero svc/syscall instructions
if sed 's://.*::' std/crypto/noise.hydro | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/crypto/noise.hydro contains OS dependency or syscall/svc"
    exit 1
fi
echo "PASS: Layer 1 freestanding check (0 OS imports, 0 svc/syscall)"

echo "=== 2. 6-ABI Pin-Safe Contract Verification (sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
pin rt @ sysv_x64:r15, win64_x64:r15, darwin_x64:r15, aapcs64:x28, win64_a64:x28, darwin_a64:x28
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/x25519.hydro" as x25519
import "std/crypto/chacha20_poly1305.hydro" as cc
import "std/crypto/sha256.hydro" as sha
import "std/crypto/noise.hydro" as noise
emit fe.text
emit x25519.text
emit cc.text
emit sha.text
emit noise.text
EOF

OUT=$("$SAPPHIRE" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --contracts "$TMP/check_contracts.asm")
echo "$OUT"
if echo "$OUT" | grep -qE "VIOLATED|UNPROVEN"; then
    echo "FAIL: contract violation or unproven routine detected"
    exit 1
fi
SUM_COUNT=$(echo "$OUT" | grep -c "0 violated, 0 unproven, 0 findings" || true)
if [ "$SUM_COUNT" -ne 6 ]; then
    echo "FAIL: expected clean check summaries for all 6 targets (got $SUM_COUNT)"
    exit 1
fi
PROVEN_TOTAL=$(echo "$OUT" | grep -c "^\[PROVEN" || true)
if [ "$PROVEN_TOTAL" -lt 300 ]; then
    echo "FAIL: expected >=300 PROVEN entries across all 6 targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on all 6 ABIs ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Generating Independent Python Noise Rev 34 Reference Vectors ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import hashlib, hmac, struct, sys

# ---- Pure-Python RFC 7748 X25519 ----
P25519 = (1 << 255) - 19

def shared_secret(k_bytes: bytes, u_bytes: bytes) -> bytes:
    k = bytearray(k_bytes)
    k[0] &= 248
    k[31] &= 127
    k[31] |= 64
    k_int = int.from_bytes(k, "little")
    u_arr = bytearray(u_bytes)
    u_arr[31] &= 127
    x_1 = int.from_bytes(u_arr, "little") % P25519
    x_2, z_2, x_3, z_3 = 1, 0, x_1, 1
    swap = 0
    for t in range(254, -1, -1):
        k_t = (k_int >> t) & 1
        swap ^= k_t
        if swap:
            x_2, x_3 = x_3, x_2
            z_2, z_3 = z_3, z_2
        swap = k_t
        A = (x_2 + z_2) % P25519
        AA = (A * A) % P25519
        B = (x_2 - z_2) % P25519
        BB = (B * B) % P25519
        E = (AA - BB) % P25519
        C = (x_3 + z_3) % P25519
        D = (x_3 - z_3) % P25519
        DA = (D * A) % P25519
        CB = (C * B) % P25519
        x_3 = pow(DA + CB, 2, P25519)
        z_3 = (x_1 * pow(DA - CB, 2, P25519)) % P25519
        x_2 = (AA * BB) % P25519
        z_2 = (E * (AA + 121665 * E)) % P25519
    if swap:
        x_2, x_3 = x_3, x_2
        z_2, z_3 = z_3, z_2
    res = (x_2 * pow(z_2, P25519 - 2, P25519)) % P25519
    return res.to_bytes(32, "little")

def pubkey(k_bytes: bytes) -> bytes:
    return shared_secret(k_bytes, (9).to_bytes(32, "little"))

# Self-check RFC 7748 §6.1
_ap = bytes.fromhex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
assert pubkey(_ap).hex() == "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"

# ---- Pure-Python RFC 8439 ChaCha20-Poly1305 ----
def _rotl32(v, c):
    return ((v << c) & 0xffffffff) | (v >> (32 - c))

def _qround(st, a, b, c, d):
    st[a] = (st[a] + st[b]) & 0xffffffff; st[d] = _rotl32(st[d] ^ st[a], 16)
    st[c] = (st[c] + st[d]) & 0xffffffff; st[b] = _rotl32(st[b] ^ st[c], 12)
    st[a] = (st[a] + st[b]) & 0xffffffff; st[d] = _rotl32(st[d] ^ st[a], 8)
    st[c] = (st[c] + st[d]) & 0xffffffff; st[b] = _rotl32(st[b] ^ st[c], 7)

def block(key: bytes, ctr: int, nonce: bytes) -> bytes:
    init = list(struct.unpack("<4I8II3I", b"expand 32-byte k" + key + struct.pack("<I", ctr) + nonce))
    w = init[:]
    for _ in range(10):
        _qround(w, 0, 4, 8, 12); _qround(w, 1, 5, 9, 13)
        _qround(w, 2, 6, 10, 14); _qround(w, 3, 7, 11, 15)
        _qround(w, 0, 5, 10, 15); _qround(w, 1, 6, 11, 12)
        _qround(w, 2, 7, 8, 13); _qround(w, 3, 4, 9, 14)
    return struct.pack("<16I", *((w[i] + init[i]) & 0xffffffff for i in range(16)))

def stream_xor(key: bytes, ctr: int, nonce: bytes, data: bytes) -> bytes:
    out = bytearray()
    for off in range(0, len(data), 64):
        blk = block(key, ctr, nonce)
        ctr += 1
        chunk = data[off:off+64]
        out.extend(a ^ b for a, b in zip(chunk, blk))
    return bytes(out)

def mac(key: bytes, msg: bytes) -> bytes:
    r = int.from_bytes(key[:16], "little") & 0x0ffffffc0ffffffc0ffffffc0fffffff
    s = int.from_bytes(key[16:32], "little")
    acc = 0
    p = (1 << 130) - 5
    for off in range(0, len(msg), 16):
        blk = msg[off:off+16]
        n = int.from_bytes(blk + b"\x01", "little")
        acc = ((acc + n) * r) % p
    return ((acc + s) & ((1 << 128) - 1)).to_bytes(16, "little")

def aead_encrypt(key: bytes, nonce: bytes, ad: bytes, pt: bytes) -> bytes:
    otk = block(key, 0, nonce)[:32]
    ct = stream_xor(key, 1, nonce, pt)
    pad_ad = b"\x00" * ((-len(ad)) % 16)
    pad_ct = b"\x00" * ((-len(ct)) % 16)
    mac_data = ad + pad_ad + ct + pad_ct + struct.pack("<QQ", len(ad), len(ct))
    tag = mac(otk, mac_data)
    return ct + tag

def aead_decrypt(key: bytes, nonce: bytes, ad: bytes, ct_tag: bytes) -> bytes:
    assert len(ct_tag) >= 16
    ct, tag = ct_tag[:-16], ct_tag[-16:]
    otk = block(key, 0, nonce)[:32]
    pad_ad = b"\x00" * ((-len(ad)) % 16)
    pad_ct = b"\x00" * ((-len(ct)) % 16)
    mac_data = ad + pad_ad + ct + pad_ct + struct.pack("<QQ", len(ad), len(ct))
    assert hmac.compare_digest(mac(otk, mac_data), tag)
    return stream_xor(key, 1, nonce, ct)

# ---- Pure-Python Noise Protocol Framework Rev 34 ----
def noise_hkdf2(ck: bytes, ikm: bytes):
    temp_key = hmac.new(ck, ikm, hashlib.sha256).digest()
    out1 = hmac.new(temp_key, b"\x01", hashlib.sha256).digest()
    out2 = hmac.new(temp_key, out1 + b"\x02", hashlib.sha256).digest()
    return out1, out2

class CipherState:
    def __init__(self, k=None):
        self.k = k
        self.n = 0
    def _nonce(self, n):
        return b"\x00\x00\x00\x00" + struct.pack("<Q", n)
    def encrypt_with_ad(self, ad: bytes, pt: bytes) -> bytes:
        if self.k is None:
            return pt
        ct = aead_encrypt(self.k, self._nonce(self.n), ad, pt)
        self.n += 1
        return ct
    def decrypt_with_ad(self, ad: bytes, ct: bytes) -> bytes:
        if self.k is None:
            return ct
        pt = aead_decrypt(self.k, self._nonce(self.n), ad, ct)
        self.n += 1
        return pt
    def rekey(self):
        self.k = aead_encrypt(self.k, self._nonce((1 << 64) - 1), b"", b"\x00" * 32)[:32]

class SymmetricState:
    def __init__(self, proto_name: bytes):
        assert len(proto_name) == 32
        self.h = proto_name
        self.ck = proto_name
        self.cs = CipherState()
    def mix_hash(self, data: bytes):
        self.h = hashlib.sha256(self.h + data).digest()
    def mix_key(self, ikm: bytes):
        self.ck, temp_k = noise_hkdf2(self.ck, ikm)
        self.cs = CipherState(temp_k)
    def encrypt_and_hash(self, pt: bytes) -> bytes:
        ct = self.cs.encrypt_with_ad(self.h, pt)
        self.mix_hash(ct)
        return ct
    def decrypt_and_hash(self, ct: bytes) -> bytes:
        pt = self.cs.decrypt_with_ad(self.h, ct)
        self.mix_hash(ct)
        return pt
    def split(self):
        k1, k2 = noise_hkdf2(self.ck, b"")
        return CipherState(k1), CipherState(k2)

# Deterministic keys for both XX and IK tests
init_s_priv = bytes.fromhex("e61ef9919cde45dd5f82166404bd08e38bceb5dfdfded0a34c8df7ed542214d1")
init_s_pub  = pubkey(init_s_priv)
init_e_priv = bytes.fromhex("893e28b9dc6ca8d611ab664754b8ceb7bac5117349a4439a6b0569da977c464a")
init_e_pub  = pubkey(init_e_priv)

resp_s_priv = bytes.fromhex("4a3acbfdb163dec651dfa3194dece676d437029c62a408b4c5ea9114246e4893")
resp_s_pub  = pubkey(resp_s_priv)
resp_e_priv = bytes.fromhex("bbdb4cdbd309f1a1f2e1456967fe288cadd6f712d65dc7b7793d5e63da6b375b")
resp_e_pub  = pubkey(resp_e_priv)

prologue = b"Sapphire-Noise-Rev34-Prologue"

# ---- Run Noise_XX_25519_ChaChaPoly_SHA256 ----
xx_i = SymmetricState(b"Noise_XX_25519_ChaChaPoly_SHA256")
xx_r = SymmetricState(b"Noise_XX_25519_ChaChaPoly_SHA256")
xx_i.mix_hash(prologue)
xx_r.mix_hash(prologue)

xx_p1 = b"XX-hello-from-initiator"
xx_p2 = b"XX-hello-from-responder"
xx_p3 = b"XX-auth-complete"

# msg 1: -> e
xx_m1 = init_e_pub
xx_i.mix_hash(init_e_pub)
xx_m1 += xx_i.encrypt_and_hash(xx_p1)

xx_r.mix_hash(xx_m1[:32])
assert xx_r.decrypt_and_hash(xx_m1[32:]) == xx_p1

# msg 2: <- e, ee, s, es
xx_m2 = resp_e_pub
xx_r.mix_hash(resp_e_pub)
xx_r.mix_key(shared_secret(resp_e_priv, init_e_pub))
xx_m2 += xx_r.encrypt_and_hash(resp_s_pub)
xx_r.mix_key(shared_secret(resp_s_priv, init_e_pub))
xx_m2 += xx_r.encrypt_and_hash(xx_p2)

xx_i.mix_hash(xx_m2[:32])
xx_i.mix_key(shared_secret(init_e_priv, xx_m2[:32]))
assert xx_i.decrypt_and_hash(xx_m2[32:80]) == resp_s_pub
xx_i.mix_key(shared_secret(init_e_priv, resp_s_pub))
assert xx_i.decrypt_and_hash(xx_m2[80:]) == xx_p2

# msg 3: -> s, se
xx_m3 = xx_i.encrypt_and_hash(init_s_pub)
xx_i.mix_key(shared_secret(init_s_priv, resp_e_pub))
xx_m3 += xx_i.encrypt_and_hash(xx_p3)

assert xx_r.decrypt_and_hash(xx_m3[:48]) == init_s_pub
xx_r.mix_key(shared_secret(resp_e_priv, init_s_pub))
assert xx_r.decrypt_and_hash(xx_m3[48:]) == xx_p3

assert xx_i.h == xx_r.h
xx_h = xx_i.h
xx_i_tx, xx_i_rx = xx_i.split()
xx_r_rx, xx_r_tx = xx_r.split()

tx_ad = b"transport-ad"
tx_pt1 = b"Initiator to Responder transport packet #0"
tx_ct1 = xx_i_tx.encrypt_with_ad(tx_ad, tx_pt1)
assert xx_r_rx.decrypt_with_ad(tx_ad, tx_ct1) == tx_pt1

tx_pt2 = b"Responder to Initiator transport packet #0"
tx_ct2 = xx_r_tx.encrypt_with_ad(tx_ad, tx_pt2)
assert xx_i_rx.decrypt_with_ad(tx_ad, tx_ct2) == tx_pt2

# Rekey initiator tx & responder rx (n stays 1!)
xx_i_tx.rekey()
xx_r_rx.rekey()
tx_pt3 = b"Post-rekey secret message #1"
tx_ct3 = xx_i_tx.encrypt_with_ad(tx_ad, tx_pt3)
assert xx_r_rx.decrypt_with_ad(tx_ad, tx_ct3) == tx_pt3

# ---- Run Noise_IK_25519_ChaChaPoly_SHA256 ----
ik_i = SymmetricState(b"Noise_IK_25519_ChaChaPoly_SHA256")
ik_r = SymmetricState(b"Noise_IK_25519_ChaChaPoly_SHA256")
ik_i.mix_hash(prologue)
ik_r.mix_hash(prologue)
ik_i.mix_hash(resp_s_pub)
ik_r.mix_hash(resp_s_pub)

ik_p1 = b"IK-0RTT-encrypted-request"
ik_p2 = b"IK-encrypted-response"

# msg 1: -> e, es, s, ss
ik_m1 = init_e_pub
ik_i.mix_hash(init_e_pub)
ik_i.mix_key(shared_secret(init_e_priv, resp_s_pub))
ik_m1 += ik_i.encrypt_and_hash(init_s_pub)
ik_i.mix_key(shared_secret(init_s_priv, resp_s_pub))
ik_m1 += ik_i.encrypt_and_hash(ik_p1)

ik_r.mix_hash(ik_m1[:32])
ik_r.mix_key(shared_secret(resp_s_priv, ik_m1[:32]))
assert ik_r.decrypt_and_hash(ik_m1[32:80]) == init_s_pub
ik_r.mix_key(shared_secret(resp_s_priv, init_s_pub))
assert ik_r.decrypt_and_hash(ik_m1[80:]) == ik_p1

# msg 2: <- e, ee, se
ik_m2 = resp_e_pub
ik_r.mix_hash(resp_e_pub)
ik_r.mix_key(shared_secret(resp_e_priv, init_e_pub))
ik_r.mix_key(shared_secret(resp_e_priv, init_s_pub))
ik_m2 += ik_r.encrypt_and_hash(ik_p2)

ik_i.mix_hash(ik_m2[:32])
ik_i.mix_key(shared_secret(init_e_priv, ik_m2[:32]))
ik_i.mix_key(shared_secret(init_s_priv, ik_m2[:32]))
assert ik_i.decrypt_and_hash(ik_m2[32:]) == ik_p2

assert ik_i.h == ik_r.h
ik_h = ik_i.h
ik_i_tx, ik_i_rx = ik_i.split()
ik_r_rx, ik_r_tx = ik_r.split()

ik_tpt1 = b"IK-transport-I-to-R"
ik_tct1 = ik_i_tx.encrypt_with_ad(b"", ik_tpt1)
assert ik_r_rx.decrypt_with_ad(b"", ik_tct1) == ik_tpt1

ik_tpt2 = b"IK-transport-R-to-I"
ik_tct2 = ik_r_tx.encrypt_with_ad(b"", ik_tpt2)
assert ik_i_rx.decrypt_with_ad(b"", ik_tct2) == ik_tpt2

def emit_bytes(f, name, data: bytes):
    f.write(f"{name}_LEN = {len(data)}\n")
    f.write(f"align 8\n{name}:\n")
    for off in range(0, len(data), 16):
        chunk = data[off:off+16]
        f.write("    byte " + ", ".join(f"0x{b:02x}" for b in chunk) + "\n")

with open(sys.argv[1], "w") as f:
    emit_bytes(f, "v_init_s_priv", init_s_priv)
    emit_bytes(f, "v_init_s_pub",  init_s_pub)
    emit_bytes(f, "v_init_e_priv", init_e_priv)
    emit_bytes(f, "v_resp_s_priv", resp_s_priv)
    emit_bytes(f, "v_resp_s_pub",  resp_s_pub)
    emit_bytes(f, "v_resp_e_priv", resp_e_priv)
    emit_bytes(f, "v_prologue",    prologue)
    emit_bytes(f, "v_xx_p1",       xx_p1)
    emit_bytes(f, "v_xx_p2",       xx_p2)
    emit_bytes(f, "v_xx_p3",       xx_p3)
    emit_bytes(f, "v_xx_m1",       xx_m1)
    emit_bytes(f, "v_xx_m2",       xx_m2)
    emit_bytes(f, "v_xx_m3",       xx_m3)
    emit_bytes(f, "v_xx_h",        xx_h)
    emit_bytes(f, "v_tx_ad",       tx_ad)
    emit_bytes(f, "v_tx_pt1",      tx_pt1)
    emit_bytes(f, "v_tx_ct1",      tx_ct1)
    emit_bytes(f, "v_tx_pt2",      tx_pt2)
    emit_bytes(f, "v_tx_ct2",      tx_ct2)
    emit_bytes(f, "v_tx_pt3",      tx_pt3)
    emit_bytes(f, "v_tx_ct3",      tx_ct3)
    emit_bytes(f, "v_ik_p1",       ik_p1)
    emit_bytes(f, "v_ik_p2",       ik_p2)
    emit_bytes(f, "v_ik_m1",       ik_m1)
    emit_bytes(f, "v_ik_m2",       ik_m2)
    emit_bytes(f, "v_ik_h",        ik_h)
    emit_bytes(f, "v_ik_tpt1",     ik_tpt1)
    emit_bytes(f, "v_ik_tct1",     ik_tct1)
    emit_bytes(f, "v_ik_tpt2",     ik_tpt2)
    emit_bytes(f, "v_ik_tct2",     ik_tct2)

print(f"Python Noise Rev 34 reference vectors generated: XX h={xx_h.hex()[:16]}... IK h={ik_h.hex()[:16]}...")
PYEOF

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/test_noise_rt.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/x25519.hydro" as x25519
import "std/crypto/chacha20_poly1305.hydro" as cc
import "std/crypto/sha256.hydro" as sha
import "std/crypto/noise.hydro" as noise


org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

contract exit_code
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end

contract mem_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract mem_all_zero
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

align 4
exit_code:
    do
        let code @ abi.arg0
        if_arch aarch64
            mov x8, linux.SYS_EXIT_GROUP
            svc 0
        elseif_arch x86
            mov eax, linux.SYS_EXIT_GROUP
            syscall
        end
    end

align 4
mem_eq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, ba @ abi.t0, bb @ abi.t1, rv @ abi.ret0
        i = 0
        while i <u n do
            ba = mem8[pa + i]
            bb = mem8[pb + i]
            if ba ~= bb then
                rv = 0
                ret
            end
            i += 1
        end
        rv = 1
        ret
    end

align 4
mem_all_zero:
    do
        let pa @ abi.arg0, n @ abi.arg1
        let i @ abi.arg2, b @ abi.t0, rv @ abi.ret0
        i = 0
        while i <u n do
            b = mem8[pa + i]
            if b ~= 0 then
                rv = 0
                ret
            end
            i += 1
        end
        rv = 1
        ret
    end

align 16
_start:
    if_arch x86
        and rsp, -16
    end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let cfg_p @ abi.s0, st_i @ abi.s1, st_r @ abi.s2
        let i_tx @ abi.s3, i_rx @ abi.s4, r_tx @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(cfg: noise.NoiseConfig, mp: noise.MessageParams, cp: noise.CipherParams), align 16
            addr_stack @cfg_p, frame.cfg
            addr.near @st_i, state_i
            addr.near @st_r, state_r
            addr.near @i_tx, cipher_i_tx
            addr.near @i_rx, cipher_i_rx
            addr.near @r_tx, cipher_r_tx

            // ================================================================
            // TEST 1: Noise_XX_25519_ChaChaPoly_SHA256 full live handshake
            //         + Python Rev 34 exact byte-for-byte cross-check
            // ================================================================
            // Init Initiator (test s_pub = 0 auto-derivation too!)
            t0 = noise.NOISE_PAT_XX
            mem32[cfg_p + noise.NoiseConfig.pattern] = t0:32
            t0 = noise.NOISE_INITIATOR
            mem32[cfg_p + noise.NoiseConfig.is_initiator] = t0:32
            addr.near @t0, v_prologue
            mem64[cfg_p + noise.NoiseConfig.prologue] = t0
            t0 = v_prologue_LEN
            mem64[cfg_p + noise.NoiseConfig.prologue_len] = t0
            addr.near @t0, v_init_s_priv
            mem64[cfg_p + noise.NoiseConfig.s_priv] = t0
            t0 = 0
            mem64[cfg_p + noise.NoiseConfig.s_pub] = t0
            addr.near @t0, v_init_e_priv
            mem64[cfg_p + noise.NoiseConfig.e_priv] = t0
            t0 = 0
            mem64[cfg_p + noise.NoiseConfig.rs_pub] = t0

            a0 = st_i
            a1 = cfg_p
            invoke noise.init
            if rv0 ~= 1 then
                a0 = 1
                invoke exit_code
            end

            // Init Responder (explicit s_pub provided)
            t0 = noise.NOISE_RESPONDER
            mem32[cfg_p + noise.NoiseConfig.is_initiator] = t0:32
            addr.near @t0, v_resp_s_priv
            mem64[cfg_p + noise.NoiseConfig.s_priv] = t0
            addr.near @t0, v_resp_s_pub
            mem64[cfg_p + noise.NoiseConfig.s_pub] = t0
            addr.near @t0, v_resp_e_priv
            mem64[cfg_p + noise.NoiseConfig.e_priv] = t0

            a0 = st_r
            a1 = cfg_p
            invoke noise.init
            if rv0 ~= 1 then
                a0 = 2
                invoke exit_code
            end

            // Before handshake completes: remote_static must return 0, split must return 0
            a0 = st_i
            addr.near @a1, out_key
            invoke noise.remote_static
            if rv0 ~= 0 then
                a0 = 3
                invoke exit_code
            end
            a0 = st_i
            a1 = i_tx
            a2 = i_rx
            invoke noise.split
            if rv0 ~= 0 then
                a0 = 4
                invoke exit_code
            end

            // XX Message 1: Initiator -> Responder
            addr.near @t0, v_xx_p1
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_xx_p1_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_i
            addr_stack @a1, frame.mp
            invoke noise.write_message
            if rv1 ~= 1 then
                a0 = 5
                invoke exit_code
            end
            if rv0 ~= v_xx_m1_LEN then
                a0 = 6
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_xx_m1
            a2 = v_xx_m1_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 7
                invoke exit_code
            end

            // Responder reads XX msg 1
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_xx_m1_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_r
            addr_stack @a1, frame.mp
            invoke noise.read_message
            if rv1 ~= 1 then
                a0 = 8
                invoke exit_code
            end
            if rv0 ~= v_xx_p1_LEN then
                a0 = 9
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_xx_p1
            a2 = v_xx_p1_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 10
                invoke exit_code
            end

            // XX Message 2: Responder -> Initiator
            addr.near @t0, v_xx_p2
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_xx_p2_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_r
            addr_stack @a1, frame.mp
            invoke noise.write_message
            if rv1 ~= 1 then
                a0 = 11
                invoke exit_code
            end
            if rv0 ~= v_xx_m2_LEN then
                a0 = 12
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_xx_m2
            a2 = v_xx_m2_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 13
                invoke exit_code
            end

            // Initiator reads XX msg 2
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_xx_m2_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_i
            addr_stack @a1, frame.mp
            invoke noise.read_message
            if rv1 ~= 1 then
                a0 = 14
                invoke exit_code
            end
            if rv0 ~= v_xx_p2_LEN then
                a0 = 15
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_xx_p2
            a2 = v_xx_p2_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 16
                invoke exit_code
            end

            // XX Message 3: Initiator -> Responder
            addr.near @t0, v_xx_p3
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_xx_p3_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_i
            addr_stack @a1, frame.mp
            invoke noise.write_message
            if rv1 ~= 1 then
                a0 = 17
                invoke exit_code
            end
            if rv0 ~= v_xx_m3_LEN then
                a0 = 18
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_xx_m3
            a2 = v_xx_m3_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 19
                invoke exit_code
            end

            // Responder reads XX msg 3
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_xx_m3_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_r
            addr_stack @a1, frame.mp
            invoke noise.read_message
            if rv1 ~= 1 then
                a0 = 20
                invoke exit_code
            end
            if rv0 ~= v_xx_p3_LEN then
                a0 = 21
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_xx_p3
            a2 = v_xx_p3_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 22
                invoke exit_code
            end

            // Verify final handshake hash h matches Python reference on BOTH sides
            a0 = st_i
            a0 += noise.NoiseState.h
            addr.near @a1, v_xx_h
            a2 = 32
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 23
                invoke exit_code
            end
            a0 = st_r
            a0 += noise.NoiseState.h
            addr.near @a1, v_xx_h
            a2 = 32
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 24
                invoke exit_code
            end

            // Split both sides
            a0 = st_i
            a1 = i_tx
            a2 = i_rx
            invoke noise.split
            if rv0 ~= 1 then
                a0 = 25
                invoke exit_code
            end
            a0 = st_r
            a1 = r_tx
            addr.near @a2, cipher_r_rx
            invoke noise.split
            if rv0 ~= 1 then
                a0 = 26
                invoke exit_code
            end

            // Double split must be rejected!
            a0 = st_i
            a1 = i_tx
            a2 = i_rx
            invoke noise.split
            if rv0 ~= 0 then
                a0 = 27
                invoke exit_code
            end

            // Verify handshake secrets in st_i were scrubbed (cs, ck, s_priv, e_priv == 0)
            a0 = st_i
            a1 = 80
            invoke mem_all_zero
            if rv0 ~= 1 then
                a0 = 28
                invoke exit_code
            end
            a0 = st_i
            a0 += noise.NoiseState.s_priv
            a1 = 32
            invoke mem_all_zero
            if rv0 ~= 1 then
                a0 = 29
                invoke exit_code
            end
            a0 = st_i
            a0 += noise.NoiseState.e_priv
            a1 = 32
            invoke mem_all_zero
            if rv0 ~= 1 then
                a0 = 30
                invoke exit_code
            end

            // Verify authenticated remote static keys match on BOTH sides AFTER split
            a0 = st_i
            addr.near @a1, out_key
            invoke noise.remote_static
            if rv0 ~= 1 then
                a0 = 31
                invoke exit_code
            end
            addr.near @a0, out_key
            addr.near @a1, v_resp_s_pub
            a2 = 32
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 32
                invoke exit_code
            end

            a0 = st_r
            addr.near @a1, out_key
            invoke noise.remote_static
            if rv0 ~= 1 then
                a0 = 33
                invoke exit_code
            end
            addr.near @a0, out_key
            addr.near @a1, v_init_s_pub
            a2 = 32
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 34
                invoke exit_code
            end

            // ================================================================
            // TEST 2: Bidirectional Transport + Negative Tamper Tests + Rekey
            // ================================================================
            // Initiator -> Responder packet #0
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, v_tx_pt1
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_pt1_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = i_tx
            addr_stack @a1, frame.cp
            invoke noise.cipher_encrypt
            if rv1 ~= 1 then
                a0 = 35
                invoke exit_code
            end
            if rv0 ~= v_tx_ct1_LEN then
                a0 = 36
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_tx_ct1
            a2 = v_tx_ct1_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 37
                invoke exit_code
            end

            // Negative test A: Tampered ciphertext rejected WITHOUT advancing responder rx nonce n!
            addr.near @t0, msg_buf
            t1 = mem8[t0 + 5]
            t1 ~= 0x01
            mem8[t0 + 5] = t1
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_ct1_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            addr.near @a0, cipher_r_rx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 0 then
                a0 = 38
                invoke exit_code
            end
            // Restore bit
            addr.near @t0, msg_buf
            t1 = mem8[t0 + 5]
            t1 ~= 0x01
            mem8[t0 + 5] = t1
            // Check n is still 0
            addr.near @t0, cipher_r_rx
            t1 = mem64[t0 + noise.NoiseCipher.n]
            if t1 ~= 0 then
                a0 = 39
                invoke exit_code
            end

            // Negative test B: Wrong AD rejected WITHOUT advancing nonce n!
            addr.near @t0, v_prologue
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_prologue_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_ct1_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            addr.near @a0, cipher_r_rx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 0 then
                a0 = 40
                invoke exit_code
            end
            addr.near @t0, cipher_r_rx
            t1 = mem64[t0 + noise.NoiseCipher.n]
            if t1 ~= 0 then
                a0 = 41
                invoke exit_code
            end

            // Negative test C: Short ciphertext (< 16 bytes) rejected without advancing n
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = 15
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            addr.near @a0, cipher_r_rx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 0 then
                a0 = 42
                invoke exit_code
            end

            // Now decrypt valid packet #0 with exact same nonce n == 0 -> must succeed!
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_ct1_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            addr.near @a0, cipher_r_rx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 1 then
                a0 = 43
                invoke exit_code
            end
            if rv0 ~= v_tx_pt1_LEN then
                a0 = 44
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_tx_pt1
            a2 = v_tx_pt1_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 45
                invoke exit_code
            end

            // Responder -> Initiator packet #0
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, v_tx_pt2
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_pt2_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = r_tx
            addr_stack @a1, frame.cp
            invoke noise.cipher_encrypt
            if rv1 ~= 1 then
                a0 = 46
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_tx_ct2
            a2 = v_tx_ct2_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 47
                invoke exit_code
            end

            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_ct2_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = i_rx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 1 then
                a0 = 48
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_tx_pt2
            a2 = v_tx_pt2_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 49
                invoke exit_code
            end

            // Rekey i_tx and cipher_r_rx (n must stay 1!)
            a0 = i_tx
            invoke noise.cipher_rekey
            t1 = mem64[i_tx + noise.NoiseCipher.n]
            if t1 ~= 1 then
                a0 = 50
                invoke exit_code
            end
            addr.near @a0, cipher_r_rx
            invoke noise.cipher_rekey

            // Post-rekey encrypt & exact match against Python reference!
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, v_tx_pt3
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_pt3_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = i_tx
            addr_stack @a1, frame.cp
            invoke noise.cipher_encrypt
            if rv1 ~= 1 then
                a0 = 51
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_tx_ct3
            a2 = v_tx_ct3_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 52
                invoke exit_code
            end
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_ct3_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            addr.near @a0, cipher_r_rx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 1 then
                a0 = 53
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_tx_pt3
            a2 = v_tx_pt3_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 54
                invoke exit_code
            end

            // Nonce exhaustion test: set n = 0xFFFFFFFFFFFFFFFF -> both encrypt & decrypt fail!
            t0 = -1
            mem64[i_tx + noise.NoiseCipher.n] = t0
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, v_tx_pt1
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_pt1_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = i_tx
            addr_stack @a1, frame.cp
            invoke noise.cipher_encrypt
            if rv1 ~= 0 then
                a0 = 55
                invoke exit_code
            end
            addr.near @t0, v_tx_ad
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = v_tx_ad_LEN
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, v_tx_ct1
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_tx_ct1_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = i_tx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 0 then
                a0 = 56
                invoke exit_code
            end

            // ================================================================
            // TEST 3: Noise_IK_25519_ChaChaPoly_SHA256 full live handshake
            //         + Python Rev 34 exact byte-for-byte cross-check
            // ================================================================
            t0 = noise.NOISE_PAT_IK
            mem32[cfg_p + noise.NoiseConfig.pattern] = t0:32
            t0 = noise.NOISE_INITIATOR
            mem32[cfg_p + noise.NoiseConfig.is_initiator] = t0:32
            addr.near @t0, v_prologue
            mem64[cfg_p + noise.NoiseConfig.prologue] = t0
            t0 = v_prologue_LEN
            mem64[cfg_p + noise.NoiseConfig.prologue_len] = t0
            addr.near @t0, v_init_s_priv
            mem64[cfg_p + noise.NoiseConfig.s_priv] = t0
            addr.near @t0, v_init_s_pub
            mem64[cfg_p + noise.NoiseConfig.s_pub] = t0
            addr.near @t0, v_init_e_priv
            mem64[cfg_p + noise.NoiseConfig.e_priv] = t0
            addr.near @t0, v_resp_s_pub
            mem64[cfg_p + noise.NoiseConfig.rs_pub] = t0

            a0 = st_i
            a1 = cfg_p
            invoke noise.init
            if rv0 ~= 1 then
                a0 = 57
                invoke exit_code
            end

            t0 = noise.NOISE_RESPONDER
            mem32[cfg_p + noise.NoiseConfig.is_initiator] = t0:32
            addr.near @t0, v_resp_s_priv
            mem64[cfg_p + noise.NoiseConfig.s_priv] = t0
            addr.near @t0, v_resp_s_pub
            mem64[cfg_p + noise.NoiseConfig.s_pub] = t0
            addr.near @t0, v_resp_e_priv
            mem64[cfg_p + noise.NoiseConfig.e_priv] = t0
            t0 = 0
            mem64[cfg_p + noise.NoiseConfig.rs_pub] = t0

            a0 = st_r
            a1 = cfg_p
            invoke noise.init
            if rv0 ~= 1 then
                a0 = 58
                invoke exit_code
            end

            // IK Message 1 (0-RTT): Initiator -> Responder
            addr.near @t0, v_ik_p1
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_ik_p1_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_i
            addr_stack @a1, frame.mp
            invoke noise.write_message
            if rv1 ~= 1 then
                a0 = 59
                invoke exit_code
            end
            if rv0 ~= v_ik_m1_LEN then
                a0 = 60
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_ik_m1
            a2 = v_ik_m1_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 61
                invoke exit_code
            end

            // Responder reads IK msg 1
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_ik_m1_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_r
            addr_stack @a1, frame.mp
            invoke noise.read_message
            if rv1 ~= 1 then
                a0 = 62
                invoke exit_code
            end
            if rv0 ~= v_ik_p1_LEN then
                a0 = 63
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_ik_p1
            a2 = v_ik_p1_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 64
                invoke exit_code
            end

            // IK Message 2: Responder -> Initiator
            addr.near @t0, v_ik_p2
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_ik_p2_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_r
            addr_stack @a1, frame.mp
            invoke noise.write_message
            if rv1 ~= 1 then
                a0 = 65
                invoke exit_code
            end
            if rv0 ~= v_ik_m2_LEN then
                a0 = 66
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_ik_m2
            a2 = v_ik_m2_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 67
                invoke exit_code
            end

            // Initiator reads IK msg 2
            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_ik_m2_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_i
            addr_stack @a1, frame.mp
            invoke noise.read_message
            if rv1 ~= 1 then
                a0 = 68
                invoke exit_code
            end
            if rv0 ~= v_ik_p2_LEN then
                a0 = 69
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_ik_p2
            a2 = v_ik_p2_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 70
                invoke exit_code
            end

            // Verify final IK handshake hash h matches Python reference on BOTH sides
            a0 = st_i
            a0 += noise.NoiseState.h
            addr.near @a1, v_ik_h
            a2 = 32
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 71
                invoke exit_code
            end
            a0 = st_r
            a0 += noise.NoiseState.h
            addr.near @a1, v_ik_h
            a2 = 32
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 72
                invoke exit_code
            end

            // Split IK & verify bidirectional transport matches Python reference
            a0 = st_i
            a1 = i_tx
            a2 = i_rx
            invoke noise.split
            if rv0 ~= 1 then
                a0 = 73
                invoke exit_code
            end
            a0 = st_r
            a1 = r_tx
            addr.near @a2, cipher_r_rx
            invoke noise.split
            if rv0 ~= 1 then
                a0 = 74
                invoke exit_code
            end

            addr.near @t0, v_ik_tpt1
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = 0
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, v_ik_tpt1
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_ik_tpt1_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = i_tx
            addr_stack @a1, frame.cp
            invoke noise.cipher_encrypt
            if rv1 ~= 1 then
                a0 = 75
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_ik_tct1
            a2 = v_ik_tct1_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 76
                invoke exit_code
            end
            addr.near @t0, v_ik_tpt1
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = 0
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_ik_tct1_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            addr.near @a0, cipher_r_rx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 1 then
                a0 = 77
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_ik_tpt1
            a2 = v_ik_tpt1_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 78
                invoke exit_code
            end

            addr.near @t0, v_ik_tpt2
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = 0
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, v_ik_tpt2
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_ik_tpt2_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = r_tx
            addr_stack @a1, frame.cp
            invoke noise.cipher_encrypt
            if rv1 ~= 1 then
                a0 = 79
                invoke exit_code
            end
            addr.near @a0, msg_buf
            addr.near @a1, v_ik_tct2
            a2 = v_ik_tct2_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 80
                invoke exit_code
            end
            addr.near @t0, v_ik_tpt2
            mem64[stack + frame.cp + noise.CipherParams.ad] = t0
            t0 = 0
            mem64[stack + frame.cp + noise.CipherParams.ad_len] = t0
            addr.near @t0, msg_buf
            mem64[stack + frame.cp + noise.CipherParams.src] = t0
            t0 = v_ik_tct2_LEN
            mem64[stack + frame.cp + noise.CipherParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.cp + noise.CipherParams.dst] = t0
            a0 = i_rx
            addr_stack @a1, frame.cp
            invoke noise.cipher_decrypt
            if rv1 ~= 1 then
                a0 = 81
                invoke exit_code
            end
            addr.near @a0, pt_buf
            addr.near @a1, v_ik_tpt2
            a2 = v_ik_tpt2_LEN
            invoke mem_eq
            if rv0 ~= 1 then
                a0 = 82
                invoke exit_code
            end

            // ================================================================
            // TEST 4: Tampered Handshake Message Rejection (Noise_IK msg 1)
            // ================================================================
            t0 = noise.NOISE_PAT_IK
            mem32[cfg_p + noise.NoiseConfig.pattern] = t0:32
            t0 = noise.NOISE_RESPONDER
            mem32[cfg_p + noise.NoiseConfig.is_initiator] = t0:32
            addr.near @t0, v_resp_s_priv
            mem64[cfg_p + noise.NoiseConfig.s_priv] = t0
            addr.near @t0, v_resp_s_pub
            mem64[cfg_p + noise.NoiseConfig.s_pub] = t0
            addr.near @t0, v_resp_e_priv
            mem64[cfg_p + noise.NoiseConfig.e_priv] = t0
            t0 = 0
            mem64[cfg_p + noise.NoiseConfig.rs_pub] = t0

            a0 = st_r
            a1 = cfg_p
            invoke noise.init
            if rv0 ~= 1 then
                a0 = 83
                invoke exit_code
            end

            // Copy valid v_ik_m1 into msg_buf and flip a bit in encrypted static key
            addr.near @a0, msg_buf
            addr.near @a1, v_ik_m1
            t0 = 0
            while t0 <u v_ik_m1_LEN do
                t1 = mem8[a1 + t0]
                mem8[a0 + t0] = t1
                t0 += 1
            end
            t1 = mem8[a0 + 40]
            t1 ~= 0x80
            mem8[a0 + 40] = t1

            addr.near @t0, msg_buf
            mem64[stack + frame.mp + noise.MessageParams.src] = t0
            t0 = v_ik_m1_LEN
            mem64[stack + frame.mp + noise.MessageParams.src_len] = t0
            addr.near @t0, pt_buf
            mem64[stack + frame.mp + noise.MessageParams.dst] = t0
            t0 = 256
            mem64[stack + frame.mp + noise.MessageParams.dst_cap] = t0
            a0 = st_r
            addr_stack @a1, frame.mp
            invoke noise.read_message
            if rv1 ~= 0 then
                a0 = 84
                invoke exit_code
            end
            // Remote static must NOT be marked authenticated after failed read!
            a0 = st_r
            addr.near @a1, out_key
            invoke noise.remote_static
            if rv0 ~= 0 then
                a0 = 85
                invoke exit_code
            end

            a0 = 0
            invoke exit_code
        end
    end

emit fe.text
emit x25519.text
emit cc.text
emit sha.text
emit noise.text

// Generated Python Noise Rev 34 Reference Vectors
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_noise_rt.asm"
cat >> "$TMP/test_noise_rt.asm" <<'EOF'
align 0x1000
text_end:

rw_start:
align 16
state_i:      fill noise.NoiseState.SIZE, 0
align 16
state_r:      fill noise.NoiseState.SIZE, 0
align 16
cipher_i_tx:  fill noise.NoiseCipher.SIZE, 0
align 16
cipher_i_rx:  fill noise.NoiseCipher.SIZE, 0
align 16
cipher_r_tx:  fill noise.NoiseCipher.SIZE, 0
align 16
cipher_r_rx:  fill noise.NoiseCipher.SIZE, 0
align 16
msg_buf:      fill 256, 0
pt_buf:       fill 256, 0
out_key:      fill 32, 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/test_noise_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 W^X ELF64 runtime (Noise_XX + Noise_IK + Python Rev 34 cross-check + rekey + tamper/exhaustion)"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_noise_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 qemu-x86_64 W^X ELF64 runtime (Noise_XX + Noise_IK + Python Rev 34 cross-check + rekey + tamper/exhaustion)"

echo "ALL TESTS PASSED!"
