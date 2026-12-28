#!/usr/bin/env bash
# tests/test_std_crypto_compress_compose.sh
# Large-binary composition gate:
#   1. >1.5 MiB AArch64 text<->rodata gap proof (#213/#251) across all crypto/hash/enc/compress
#      modules plus png/unicode/tls13 (every cross-region addr.near converted to addr),
#      built for sysv_x64 + aapcs64 at --opt none/safe/max and executed with real vectors.
#   2. Idempotent multi-facade composition (#237) across sysv_x64, aapcs64, darwin_a64, win64_x64.
#   3. Multi-format --emit obj (#194/#239): ELF64 x86-64, ELF64 AArch64, Mach-O 64 ARM64, COFF x64.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_compress_compose.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_compress_compose.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

build_checked() {
	local label="$1"
	shift
	if ! "$@" 2>"$TMP/build.err"; then
		echo "FAIL: build failed for $label" >&2
		cat "$TMP/build.err" >&2
		exit 1
	fi
	if [ -s "$TMP/build.err" ]; then
		cat "$TMP/build.err" >&2
		fail "build emitted diagnostics for $label"
	fi
}

if [ "$X64_CAN_RUN" -ne 1 ]; then
	fail "cannot execute sysv_x64 binaries on $HOST_ARCH"
fi
if [ "$A64_CAN_RUN" -ne 1 ]; then
	fail "cannot execute aapcs64 binaries on $HOST_ARCH (qemu-aarch64 + sysroot required)"
fi


runtime_desc() {
	case "$1" in
	1) echo "gap: text_begin - rodata_end < 1600000" ;;
	11) echo "xxhash.xxh64" ;;
	12) echo "crc32.hash" ;;
	13) echo "crc32c.hash" ;;
	14) echo "crc.crc32_ieee" ;;
	15|16) echo "sha3.sha3_256/512" ;;
	17) echo "codec.hex_encode" ;;
	20|21|22|23) echo "aes" ;;
	30|31|32|33|34) echo "aes_gcm" ;;
	40|41) echo "camellia" ;;
	42|43) echo "sm4" ;;
	44) echo "kuznyechik" ;;
	45|46|47) echo "twofish" ;;
	48|49) echo "des" ;;
	50) echo "enigma" ;;
	51) echo "tiger" ;;
	52) echo "bcrypt" ;;
	60|61) echo "secp256k1" ;;
	70|71) echo "curve448" ;;
	80) echo "p521" ;;
	90|91|92|93|94|95|96|97) echo "mlkem" ;;
	100|101|102) echo "corphish" ;;
	110|111|112) echo "brotli" ;;
	120|121|122) echo "deflate64" ;;
	130|131|132) echo "lzma" ;;
	140|141|142) echo "zstd" ;;
	*) echo "unknown check" ;;
	esac
}

run_arch() {
	local arch="$1" bin="$2"
	if [ "$arch" = "sysv_x64" ]; then
		run_x64 "$bin"
	else
		run_a64 "$bin"
	fi
}

echo "=== Generating reference vectors (xxHash/CRC/SHA3/AES/GCM/ciphers/DES/Enigma/Tiger/ECC/ML-KEM) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, hashlib, struct

def fmt_bytes(label, data, width=16):
    lines = [f"{label}:"]
    if len(data) == 0:
        lines.append("\tbyte 0")
    else:
        for i in range(0, len(data), width):
            chunk = data[i:i+width]
            lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

def H(label, hexstr):
    return fmt_bytes(label, bytes.fromhex(hexstr))

out = []
out.append(fmt_bytes("msg_abc", b"abc"))
out.append(fmt_bytes("msg_digits", b"123456789"))
out.append(fmt_bytes("codec_hex_abc", b"616263"))
out.append(H("sha3_256_abc", hashlib.sha3_256(b"abc").hexdigest()))
out.append(H("sha3_512_abc", hashlib.sha3_512(b"abc").hexdigest()))
out.append("crc32_exp:\n\tdword 0xcbf43926\n")
out.append("crc32c_exp:\n\tdword 0xe3069283\n")

# xxHash64("abc", seed=0) reference implementation
M64 = 0xFFFFFFFFFFFFFFFF
P1 = 0x9E3779B185EBCA87
P2 = 0xC2B2AE3D27D4EB4F
P3 = 0x165667B19E3779F9
P4 = 0x85EBCA77C2B2AE63
P5 = 0x27D4EB2F165667C5
def rotl64(x, r): return ((x << r) | (x >> (64 - r))) & M64
def xxh64_ref(data, seed=0):
    n = len(data); p = 0
    h = (seed + P5 + n) & M64
    while p + 8 <= n:
        k = int.from_bytes(data[p:p+8], "little")
        k = (k * P2) & M64
        k = rotl64(k, 31)
        k = (k * P1) & M64
        h ^= k
        h = (rotl64(h, 27) * P1 + P4) & M64
        p += 8
    if p + 4 <= n:
        k = int.from_bytes(data[p:p+4], "little")
        h ^= (k * P1) & M64
        h = (rotl64(h, 23) * P2 + P3) & M64
        p += 4
    while p < n:
        h ^= (data[p] * P5) & M64
        h = (rotl64(h, 11) * P1) & M64
        p += 1
    h ^= h >> 33; h = (h * P2) & M64
    h ^= h >> 29; h = (h * P3) & M64
    h ^= h >> 32
    return h
out.append(f"xxh64_abc_exp:\n\tqword 0x{xxh64_ref(b'abc'):016x}\n")

# FIPS 197 AES-128/192/256
out.append(H("aes_k128", "000102030405060708090a0b0c0d0e0f"))
out.append(H("aes_k192", "000102030405060708090a0b0c0d0e0f1011121314151617"))
out.append(H("aes_k256", "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"))
out.append(H("aes_pt", "00112233445566778899aabbccddeeff"))
out.append(H("aes_c128", "69c4e0d86a7b0430d8cdb78070b4c55a"))
out.append(H("aes_c192", "dda97ca4864cdfe06eaf70a0ec0d7191"))
out.append(H("aes_c256", "8ea2b7ca516745bfeafc49904b496089"))

# NIST SP 800-38D AES-128-GCM Test Case 2 (16B zero PT, empty AAD)
out.append(fmt_bytes("gcm_key", bytes(16)))
out.append(fmt_bytes("gcm_iv", bytes(12)))
out.append(fmt_bytes("gcm_pt", bytes(16)))
out.append(H("gcm_ct", "0388dace60b6a392f328c2b971b2fe78"))
out.append(H("gcm_tag", "ab6e47d42cec13bdf53a67b21257bddf"))

# Camellia / SM4 / Kuznyechik / Twofish
out.append(H("cam_key", "0123456789abcdeffedcba9876543210"))
out.append(H("cam_pt", "0123456789abcdeffedcba9876543210"))
out.append(H("cam_ct128", "67673138549669730857065648eabe43"))
out.append(H("sm4_key", "0123456789abcdeffedcba9876543210"))
out.append(H("sm4_pt", "0123456789abcdeffedcba9876543210"))
out.append(H("sm4_ct", "681edf34d206965e86b3e94f536e4246"))
out.append(H("kuz_key", "8899aabbccddeeff0011223344556677fedcba98765432100123456789abcdef"))
out.append(H("kuz_pt", "1122334455667700ffeeddccbbaa9988"))
out.append(H("kuz_ct", "7f679d90bebc24305a468d42b9d4edcd"))
out.append(fmt_bytes("zero16", bytes(16)))
out.append(H("twofish_ct", "9f589f5cf6122c32b6bfec2f2ae8c35a"))

# DES / Enigma / Tiger / bcrypt
out.append(H("des_key", "133457799bbcdff1"))
out.append(H("des_pt", "0123456789abcdef"))
out.append(H("des_ct", "85e813540f0ab405"))
out.append(fmt_bytes("enigma_in", b"AAAAA"))
out.append(fmt_bytes("enigma_out", b"BDZGO"))
out.append(H("tiger_abc", "2aab1484e8c158f2bfb8c5ff41b57a525129131c957b5f93"))
out.append(fmt_bytes("bcrypt_pw", b"abc"))
out.append(fmt_bytes("bcrypt_salt", bytes(16)))
out.append(fmt_bytes("bcrypt_mcf", b"$2b$04$......................ini1L2hXWkegMV822DC6vks..mWmZHK"))

# secp256k1, curve448, P-521
out.append(H("secp_priv_1", "00"*31 + "01"))
out.append(H("secp_pub_1g", "04" +
    "79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798" +
    "483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8"))
out.append(H("bip340_pk", "F9308A019258C31049344F85F89D5229B531C845836F99B08601F113BCE036F9"))
out.append(H("bip340_msg", "0000000000000000000000000000000000000000000000000000000000000000"))
out.append(H("bip340_sig", "E907831F80848D1069A5371B402410364BDF1C5F8307B0084C55F1CE2DCA821525F66A4A85EA8B71E482A74F382D2CE5EBEEE8FDB2172F477DF4900D310536C0"))
out.append(H("x448_alice_sk", "9a8f4925d1519f5775cf46b04b5800d4ee9ee8bae8bc5565d498c28dd9c9baf574a9419744897391006382a6f127ab1d9ac2d8c0a598726b"))
out.append(H("x448_alice_pk", "9b08f7cc31b7e3e67d22d5aea121074a273bd2b83de09c63faa73d2c22c5d9bbc836647241d953d40c5b12da88120d53177f80e532c41fa0"))
out.append(H("x448_bob_pk", "3eb7a829b0cd20f5bcfc0b599b6feccf6da4627107bdb0d4f345b43027d8b972fc3e34fb4232a13ca706dcb57aec3dae07bdc1c67bf33609"))
out.append(H("x448_shared", "07fff4181ac6cc95ec1c16a94a0f74d12da232ce40a77552281d282bb60c0b56fd2464c335543936521c24403085d59a449a5037514a879d"))
out.append(H("p521_priv_1", "00"*65 + "01"))
out.append(H("p521_pub_1g", "04" +
    "00c6858e06b70404e9cd9e3ecb662395b4429c648139053fb521f828af606b4d3dbaa14b5e77efe75928fe1dc127a2ffa8de3348b3c1856a429bf97e7e31c2e5bd66" +
    "011839296a789a3bc0045c8a5fb42c7d1bd998f54449579b446817afbd17273e662c97ee72995ef42640c550b9013fad0761353c7086a272c24088be94769fd16650"))

# ML-KEM-512 FIPS 203 deterministic oracle vector
Q = 3329
def br7(x): return int(f"{x:07b}"[::-1], 2)
ZETAS = [pow(17, br7(i), Q) for i in range(128)]
GAMMAS = [pow(17, 2 * br7(i) + 1, Q) for i in range(128)]
def Hx(s): return hashlib.sha3_256(s).digest()
def G(c): return hashlib.sha3_512(c).digest()
def PRF(eta, s, b): return hashlib.shake_256(s + bytes([b])).digest(64 * eta)
def ntt(f_in):
    f = list(f_in); i = 1; length = 128
    while length >= 2:
        start = 0
        while start < 256:
            zeta = ZETAS[i]; i += 1
            for j in range(start, start + length):
                t = (zeta * f[j + length]) % Q
                f[j + length] = (f[j] - t) % Q
                f[j] = (f[j] + t) % Q
            start += 2 * length
        length >>= 1
    return f
def intt(f_in):
    f = list(f_in); i = 127; length = 2
    while length <= 128:
        start = 0
        while start < 256:
            zeta = ZETAS[i]; i -= 1
            for j in range(start, start + length):
                t = f[j]
                f[j] = (t + f[j + length]) % Q
                f[j + length] = (zeta * (f[j + length] - t)) % Q
            start += 2 * length
        length <<= 1
    return [(x * 3303) % Q for x in f]
def mul_ntts(f, g):
    h = [0] * 256
    for i in range(128):
        a0, a1 = f[2*i], f[2*i + 1]
        b0, b1 = g[2*i], g[2*i + 1]
        gam = GAMMAS[i]
        h[2*i] = (a0 * b0 + a1 * b1 * gam) % Q
        h[2*i + 1] = (a0 * b1 + a1 * b0) % Q
    return h
def poly_add(a, b): return [(x + y) % Q for x, y in zip(a, b)]
def byte_encode(F, d):
    bits = []
    for a in F:
        for j in range(d): bits.append((a >> j) & 1)
    b = bytearray(32 * d)
    for i, bit in enumerate(bits): b[i >> 3] |= bit << (i & 7)
    return bytes(b)
def byte_decode(B, d):
    bits = [(B[i >> 3] >> (i & 7)) & 1 for i in range(256 * d)]
    m = Q if d == 12 else (1 << d)
    return [sum(bits[i * d + j] << j for j in range(d)) % m for i in range(256)]
def compress(F, d):
    mask = (1 << d) - 1
    return [(((x << d) + 1664) // Q) & mask for x in F]
def decompress(F, d):
    half = 1 << (d - 1)
    return [((y * Q + half) >> d) for y in F]
def sample_ntt(rho, b0, b1):
    stream = hashlib.shake_128(rho + bytes([b0, b1])).digest(840)
    a = []; pos = 0
    while len(a) < 256:
        d1 = stream[pos] + 256 * (stream[pos + 1] & 0x0F)
        d2 = (stream[pos + 1] >> 4) + 16 * stream[pos + 2]
        pos += 3
        if d1 < Q: a.append(d1)
        if d2 < Q and len(a) < 256: a.append(d2)
    return a
def sample_cbd(B, eta):
    bits = [(B[i >> 3] >> (i & 7)) & 1 for i in range(len(B) * 8)]
    out_f = []
    for i in range(256):
        x = sum(bits[2 * i * eta + j] for j in range(eta))
        y = sum(bits[2 * i * eta + eta + j] for j in range(eta))
        out_f.append((x - y) % Q)
    return out_f
def kpke_keygen_512(d):
    k, eta1, eta2, du, dv = 2, 3, 2, 10, 4
    gs = G(d + bytes([k])); rho, sigma = gs[:32], gs[32:]
    A = [[sample_ntt(rho, j, i) for j in range(k)] for i in range(k)]
    N_cnt = 0; s = []
    for _ in range(k):
        s.append(ntt(sample_cbd(PRF(eta1, sigma, N_cnt), eta1))); N_cnt += 1
    e = []
    for _ in range(k):
        e.append(ntt(sample_cbd(PRF(eta1, sigma, N_cnt), eta1))); N_cnt += 1
    t = []
    for i in range(k):
        acc = list(e[i])
        for j in range(k): acc = poly_add(acc, mul_ntts(A[i][j], s[j]))
        t.append(acc)
    ek = b"".join(byte_encode(ti, 12) for ti in t) + rho
    dk = b"".join(byte_encode(si, 12) for si in s)
    return ek, dk
def kpke_encrypt_512(ek, m, r):
    k, eta1, eta2, du, dv = 2, 3, 2, 10, 4
    t = [byte_decode(ek[384*i:384*(i+1)], 12) for i in range(k)]
    rho = ek[384*k:384*k+32]
    AT = [[sample_ntt(rho, i, j) for j in range(k)] for i in range(k)]
    N_cnt = 0; y = []
    for _ in range(k):
        y.append(ntt(sample_cbd(PRF(eta1, r, N_cnt), eta1))); N_cnt += 1
    e1 = []
    for _ in range(k):
        e1.append(sample_cbd(PRF(eta2, r, N_cnt), eta2)); N_cnt += 1
    e2 = sample_cbd(PRF(eta2, r, N_cnt), eta2)
    c1 = bytearray()
    for i in range(k):
        acc = [0] * 256
        for j in range(k): acc = poly_add(acc, mul_ntts(AT[i][j], y[j]))
        u_i = poly_add(intt(acc), e1[i])
        c1 += byte_encode(compress(u_i, du), du)
    acc = [0] * 256
    for j in range(k): acc = poly_add(acc, mul_ntts(t[j], y[j]))
    mu = decompress(byte_decode(m, 1), 1)
    v = poly_add(poly_add(intt(acc), e2), mu)
    c2 = byte_encode(compress(v, dv), dv)
    return bytes(c1) + c2

d = hashlib.sha3_256(b"mlkem-512-d").digest()
z = hashlib.sha3_256(b"mlkem-512-z").digest()
m = hashlib.sha3_256(b"mlkem-512-m").digest()
ek, dk_pke = kpke_keygen_512(d)
dk = dk_pke + ek + Hx(ek) + z
kr = G(m + Hx(ek)); K, r = kr[:32], kr[32:]
ct = kpke_encrypt_512(ek, m, r)
out.append(fmt_bytes("v512_dz", d + z))
out.append(fmt_bytes("v512_m", m))
out.append(fmt_bytes("v512_ek", ek))
out.append(fmt_bytes("v512_dk", dk))
out.append(fmt_bytes("v512_ct", ct))
out.append(fmt_bytes("v512_ss", K))

# Compression payload: exactly 512 deterministic bytes
payload = (b"Sapphire composition crypto+compress payload! The quick brown fox jumps over the lazy dog. 0123456789 " * 8)[:512]
assert len(payload) == 512
out.append(fmt_bytes("payload_comp", payload))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
print("  generated vectors.inc")
PYEOF

echo "=== 1. >1.5 MiB AArch64 Text<->Rodata Gap + Full Crypto/Compress Composition ==="
cat > "$TMP/big_compose.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/compress/corphish.hydro" as corphish
import "std/hash/xxhash.hydro" as xxhash
import "std/hash/crc.hydro" as crc
import "std/hash/crc32.hydro" as crc32
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/aes.hydro" as aes
import "std/crypto/aes_gcm.hydro" as aes_gcm
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/sm4.hydro" as sm4
import "std/crypto/camellia.hydro" as camellia
import "std/crypto/kuznyechik.hydro" as kuznyechik
import "std/crypto/twofish.hydro" as twofish
import "std/crypto/bcrypt.hydro" as bcrypt
import "std/crypto/legacy/blowfish.hydro" as blowfish
import "std/crypto/secp256k1.hydro" as secp256k1
import "std/crypto/curve448.hydro" as curve448
import "std/crypto/p256.hydro" as p256
import "std/crypto/p384.hydro" as p384
import "std/crypto/p521.hydro" as p521
import "std/crypto/mlkem.hydro" as mlkem
import "std/compress/brotli.hydro" as brotli
import "std/compress/bzip2.hydro" as bzip2
import "std/compress/deflate.hydro" as deflate
import "std/compress/deflate64.hydro" as deflate64
import "std/compress/lzma.hydro" as lzma
import "std/compress/zstd.hydro" as zstd
import "std/enc/codec.hydro" as codec
import "std/crypto/classical/enigma.hydro" as enigma
import "std/crypto/legacy/des.hydro" as des
import "std/crypto/legacy/tiger.hydro" as tiger
import "std/enc/bitstream.hydro" as bitstream
import "std/enc/range_coder.hydro" as range_coder
import "std/crypto/ct.hydro" as ct
import "std/crypto/sha256.hydro" as sha256
import "std/enc/rans.hydro" as rans
import "std/enc/transforms.hydro" as transforms
import "std/image/png.hydro" as png
import "std/unicode.hydro" as uni
import "std/net/tls13.hydro" as tls13
import "std/net/tls13_record.hydro" as tls13_rec
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/chacha20_poly1305.hydro" as cc
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/x25519.hydro" as x25519
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/rsa_verify.hydro" as rsa_verify
import "std/crypto/x509.hydro" as x509
import "std/crypto/csprng.hydro" as csprng
import "std/parse/asn1.hydro" as asn1

org 0x400000
emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_end)

// --- All rodata-bearing modules emitted first ---
emit corphish.rodata
emit_once xxhash.rodata
emit_once crc32c.rodata
emit crc.rodata
emit crc32.rodata
emit aes.rodata
emit aes_gcm.rodata
emit sm4.rodata
emit camellia.rodata
emit kuznyechik.rodata
emit twofish.rodata
emit bcrypt.rodata
emit blowfish.rodata
emit secp256k1.rodata
emit curve448.rodata
emit p256.rodata
emit p384.rodata
emit p521.rodata
emit brotli.rodata
emit bzip2.rodata
emit deflate.rodata
emit deflate64.rodata
emit codec.rodata
emit enigma.rodata
emit des.rodata
emit tiger.rodata
emit uni.rodata
emit uni.rodata_props
emit sha512.rodata
emit tls13_rec.rodata
emit tls13.rodata
emit ed25519.rodata
emit rsa_verify.rodata
emit x509.rodata

align 16
rodata_end:
// Explicit >1.5 MiB gap (#213 regression gate): every text -> rodata distance > AArch64 +/-1 MiB.
fill 1600000
align 16
text_begin:

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_memeq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1, rv @ abi.ret0
		idx = 0
		while idx <u n do
			ba = mem8[pa + idx]
			bb = mem8[pb + idx]
			if ba ~= bb then
				rv = 0
				ret
			end
			idx += 1
		end
		rv = 1
		ret
	end

_expect_eq:
	do
		let actual @ abi.arg0, expected @ abi.arg1, code @ abi.arg2
		frame save abi.lr, align 16
			if actual ~= expected then
				actual := code
				invoke _exit_code
			end
		end
		ret
	end

_check_mem:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2, code @ abi.arg3
		let rv @ abi.ret0, sv @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv := code
			invoke _memeq
			if rv ~= 1 then
				pa := sv
				invoke _exit_code
			end
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p0 @ abi.s0, p1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16

			// Gap proof: text_begin - rodata_end >= 1,600,000 (> AArch64 +/-1 MiB adr limit)
			addr @p0, text_begin
			addr @p1, rodata_end
			p0 -= p1
			movi @t0, 1600000
			if p0 <u t0 then
				a0 = 1
				invoke _exit_code
			end

			// Load fixed 512-byte compression payload into g_in
			addr @p0, payload_comp
			addr @p1, g_in
			t0 = 0
			while t0 <u 512 do
				t1 = mem8[p0 + t0]
				mem8[p1 + t0] = t1
				t0 += 1
			end

			addr @p1, g_params

			// ---- xxHash64 ----
			addr @a0, msg_abc
			a1 = 3
			a2 = 0
			invoke xxhash.xxh64
			addr @t0, xxh64_abc_exp
			t0 = mem64[t0]
			a0 := rv
			a1 := t0
			a2 = 11
			invoke _expect_eq

			// ---- CRC32 / CRC32C / CRC ----
			addr @a0, msg_digits
			a1 = 9
			invoke crc32.hash
			addr @t0, crc32_exp
			t0 = mem32[t0]
			a0 := rv
			a1 := t0
			a2 = 12
			invoke _expect_eq

			addr @a0, msg_digits
			a1 = 9
			invoke crc32c.hash
			addr @t0, crc32c_exp
			t0 = mem32[t0]
			a0 := rv
			a1 := t0
			a2 = 13
			invoke _expect_eq

			addr @a0, msg_digits
			a1 = 9
			invoke crc.crc32_ieee
			addr @t0, crc32_exp
			t0 = mem32[t0]
			a0 := rv
			a1 := t0
			a2 = 14
			invoke _expect_eq

			// ---- SHA3-256 / SHA3-512 ----
			addr @a0, msg_abc
			a1 = 3
			addr @a2, g_dec
			invoke sha3.sha3_256
			addr @a0, g_dec
			addr @a1, sha3_256_abc
			a2 = 32
			a3 = 15
			invoke _check_mem

			addr @a0, msg_abc
			a1 = 3
			addr @a2, g_dec
			invoke sha3.sha3_512
			addr @a0, g_dec
			addr @a1, sha3_512_abc
			a2 = 64
			a3 = 16
			invoke _check_mem

			// ---- codec hex ----
			addr @a0, msg_abc
			a1 = 3
			addr @a2, g_dec
			a3 = 16
			invoke codec.hex_encode
			if rv1 ~= 1 then
				a0 = 17
				invoke _exit_code
			end
			a0 := rv
			a1 = 6
			a2 = 17
			invoke _expect_eq
			addr @a0, g_dec
			addr @a1, codec_hex_abc
			a2 = 6
			a3 = 17
			invoke _check_mem

			// ---- AES (FIPS 197) ----
			addr @a0, g_key
			addr @a1, aes_k128
			invoke aes.init_128
			addr @a0, g_key
			addr @a1, aes_pt
			addr @a2, g_out
			invoke aes.encrypt_block
			addr @a0, g_out
			addr @a1, aes_c128
			a2 = 16
			a3 = 20
			invoke _check_mem
			addr @a0, g_key
			addr @a1, g_out
			addr @a2, g_dec
			invoke aes.decrypt_block
			addr @a0, g_dec
			addr @a1, aes_pt
			a2 = 16
			a3 = 21
			invoke _check_mem

			addr @a0, g_key
			addr @a1, aes_k256
			invoke aes.init_256
			addr @a0, g_key
			addr @a1, aes_pt
			addr @a2, g_out
			invoke aes.encrypt_block
			addr @a0, g_out
			addr @a1, aes_c256
			a2 = 16
			a3 = 22
			invoke _check_mem
			addr @a0, g_key
			addr @a1, g_out
			addr @a2, g_dec
			invoke aes.decrypt_block
			addr @a0, g_dec
			addr @a1, aes_pt
			a2 = 16
			a3 = 23
			invoke _check_mem

			// ---- AES-GCM (NIST SP 800-38D) ----
			addr @t0, gcm_key
			mem64[p1 + aes_gcm.AesGcmParams.key] = t0
			addr @t0, gcm_iv
			mem64[p1 + aes_gcm.AesGcmParams.nonce] = t0
			addr @t0, gcm_pt
			mem64[p1 + aes_gcm.AesGcmParams.aad] = t0
			t0 = 0
			mem64[p1 + aes_gcm.AesGcmParams.aad_len] = t0
			addr @t0, gcm_pt
			mem64[p1 + aes_gcm.AesGcmParams.src] = t0
			addr @t0, g_out
			mem64[p1 + aes_gcm.AesGcmParams.dst] = t0
			t0 = 16
			mem64[p1 + aes_gcm.AesGcmParams.len] = t0
			addr @t0, g_out
			t0 += 64
			mem64[p1 + aes_gcm.AesGcmParams.tag] = t0
			a0 := p1
			invoke aes_gcm.seal_128
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end
			addr @a0, g_out
			addr @a1, gcm_ct
			a2 = 16
			a3 = 31
			invoke _check_mem
			addr @a0, g_out
			a0 += 64
			addr @a1, gcm_tag
			a2 = 16
			a3 = 32
			invoke _check_mem

			addr @t0, g_out
			mem64[p1 + aes_gcm.AesGcmParams.src] = t0
			addr @t0, g_dec
			mem64[p1 + aes_gcm.AesGcmParams.dst] = t0
			a0 := p1
			invoke aes_gcm.open_128
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end
			addr @a0, g_dec
			addr @a1, gcm_pt
			a2 = 16
			a3 = 34
			invoke _check_mem

			// ---- Camellia / SM4 / Kuznyechik / Twofish ----
			addr @a0, g_key
			addr @a1, cam_key
			a2 = 16
			invoke camellia.init
			if rv ~= 1 then
				a0 = 40
				invoke _exit_code
			end
			addr @a0, g_key
			addr @a1, cam_pt
			addr @a2, g_out
			invoke camellia.encrypt_block
			addr @a0, g_out
			addr @a1, cam_ct128
			a2 = 16
			a3 = 41
			invoke _check_mem

			addr @a0, g_key
			addr @a1, sm4_key
			invoke sm4.init
			addr @a0, g_key
			addr @a1, sm4_pt
			addr @a2, g_out
			invoke sm4.encrypt_block
			addr @a0, g_out
			addr @a1, sm4_ct
			a2 = 16
			a3 = 42
			invoke _check_mem
			addr @a0, g_key
			addr @a1, g_out
			addr @a2, g_dec
			invoke sm4.decrypt_block
			addr @a0, g_dec
			addr @a1, sm4_pt
			a2 = 16
			a3 = 43
			invoke _check_mem

			addr @a0, g_key
			addr @a1, kuz_key
			invoke kuznyechik.init
			addr @a0, g_key
			addr @a1, kuz_pt
			addr @a2, g_out
			invoke kuznyechik.encrypt_block
			addr @a0, g_out
			addr @a1, kuz_ct
			a2 = 16
			a3 = 44
			invoke _check_mem

			addr @a0, g_key
			addr @a1, zero16
			a2 = 16
			invoke twofish.init
			if rv ~= 1 then
				a0 = 45
				invoke _exit_code
			end
			addr @a0, g_key
			addr @a1, zero16
			addr @a2, g_out
			invoke twofish.encrypt_block
			addr @a0, g_out
			addr @a1, twofish_ct
			a2 = 16
			a3 = 46
			invoke _check_mem
			addr @a0, g_key
			addr @a1, g_out
			addr @a2, g_dec
			invoke twofish.decrypt_block
			addr @a0, g_dec
			addr @a1, zero16
			a2 = 16
			a3 = 47
			invoke _check_mem

			// ---- DES ----
			addr @a0, g_key
			addr @a1, des_key
			invoke des.init
			addr @a0, g_key
			addr @a1, des_pt
			addr @a2, g_out
			invoke des.encrypt_block
			addr @a0, g_out
			addr @a1, des_ct
			a2 = 8
			a3 = 48
			invoke _check_mem
			addr @a0, g_key
			addr @a1, g_out
			addr @a2, g_dec
			invoke des.decrypt_block
			addr @a0, g_dec
			addr @a1, des_pt
			a2 = 8
			a3 = 49
			invoke _check_mem

			// ---- Enigma I historical vector AAAAA -> BDZGO ----
			t0 = 0
			p0 := p1
			while t0 <u 42 do
				t1 = 0
				mem8[p0 + t0] = t1
				t0 += 1
			end
			t0 = 0
			mem8[p1 + enigma.EnigmaConfig.rotors + 0] = t0
			t0 = 1
			mem8[p1 + enigma.EnigmaConfig.rotors + 1] = t0
			t0 = 2
			mem8[p1 + enigma.EnigmaConfig.rotors + 2] = t0
			t0 = enigma.Reflector.UKW_B
			mem8[p1 + enigma.EnigmaConfig.reflector] = t0
			t0 = 0
			mem8[p1 + enigma.EnigmaConfig.is_m4] = t0
			addr @a0, g_key
			a1 := p1
			invoke enigma.init
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end
			addr @a0, g_key
			addr @a1, enigma_in
			a2 = 5
			addr @a3, g_out
			invoke enigma.process
			addr @a0, g_out
			addr @a1, enigma_out
			a2 = 5
			a3 = 50
			invoke _check_mem

			// ---- Tiger-192 ----
			addr @a0, msg_abc
			a1 = 3
			addr @a2, g_out
			invoke tiger.hash_192
			addr @a0, g_out
			addr @a1, tiger_abc
			a2 = 24
			a3 = 51
			invoke _check_mem

			// ---- bcrypt ($2b$04$, pw="abc", zero salt) ----
			addr @t0, bcrypt_pw
			mem64[p1 + bcrypt.BcryptParams.password] = t0
			t0 = 3
			mem64[p1 + bcrypt.BcryptParams.password_len] = t0
			addr @t0, bcrypt_salt
			mem64[p1 + bcrypt.BcryptParams.salt16] = t0
			t0 = 4
			mem32[p1 + bcrypt.BcryptParams.cost] = t0:32
			t0 = 0
			mem32[p1 + bcrypt.BcryptParams._pad] = t0:32
			addr @t0, g_out
			mem64[p1 + bcrypt.BcryptParams.out60] = t0
			a0 := p1
			invoke bcrypt.hash_mcf
			if rv ~= 1 then
				a0 = 52
				invoke _exit_code
			end
			addr @a0, g_out
			addr @a1, bcrypt_mcf
			a2 = 60
			a3 = 52
			invoke _check_mem

			// ---- secp256k1: pubkey(1) + BIP-340 Schnorr verify ----
			addr @a0, g_out
			addr @a1, secp_priv_1
			invoke secp256k1.pubkey
			if rv ~= 1 then
				a0 = 60
				invoke _exit_code
			end
			addr @a0, g_out
			addr @a1, secp_pub_1g
			a2 = 65
			a3 = 60
			invoke _check_mem

			addr @a0, bip340_pk
			addr @a1, bip340_msg
			a2 = 32
			addr @a3, bip340_sig
			invoke secp256k1.schnorr_verify
			if rv ~= 1 then
				a0 = 61
				invoke _exit_code
			end

			// ---- curve448: RFC 7748 X448 ----
			addr @a0, g_out
			addr @a1, x448_alice_sk
			invoke curve448.x448_pubkey
			if rv ~= 1 then
				a0 = 70
				invoke _exit_code
			end
			addr @a0, g_out
			addr @a1, x448_alice_pk
			a2 = 56
			a3 = 70
			invoke _check_mem
			addr @a0, g_dec
			addr @a1, x448_alice_sk
			addr @a2, x448_bob_pk
			invoke curve448.x448_shared_secret
			if rv ~= 1 then
				a0 = 71
				invoke _exit_code
			end
			addr @a0, g_dec
			addr @a1, x448_shared
			a2 = 56
			a3 = 71
			invoke _check_mem

			// ---- NIST P-521: pubkey(1) ----
			addr @a0, g_out
			addr @a1, p521_priv_1
			invoke p521.pubkey
			if rv ~= 1 then
				a0 = 80
				invoke _exit_code
			end
			addr @a0, g_out
			addr @a1, p521_pub_1g
			a2 = 133
			a3 = 80
			invoke _check_mem

			// ---- ML-KEM-512 FIPS 203 vector (keygen/encaps/decaps) ----
			t0 = 512
			mem32[p1 + mlkem.MlkemParams.level] = t0:32
			t0 = 0
			mem32[p1 + mlkem.MlkemParams._pad] = t0:32
			addr @t0, g_ml_ek
			mem64[p1 + mlkem.MlkemParams.ek] = t0
			addr @t0, g_ml_dk
			mem64[p1 + mlkem.MlkemParams.dk] = t0
			addr @t0, g_ml_ct
			mem64[p1 + mlkem.MlkemParams.ct_buf] = t0
			addr @t0, g_ml_ss
			mem64[p1 + mlkem.MlkemParams.ss] = t0
			addr @t0, v512_dz
			mem64[p1 + mlkem.MlkemParams.seed] = t0
			addr @t0, g_ml_sc
			mem64[p1 + mlkem.MlkemParams.scratch] = t0
			movi @t0, mlkem.SCRATCH_SIZE
			mem64[p1 + mlkem.MlkemParams.scratch_len] = t0
			a0 := p1
			invoke mlkem.keygen_derand
			if rv ~= 1 then
				a0 = 90
				invoke _exit_code
			end
			addr @a0, g_ml_ek
			addr @a1, v512_ek
			a2 = mlkem.MLKEM512_EK_SIZE
			a3 = 91
			invoke _check_mem
			addr @a0, g_ml_dk
			addr @a1, v512_dk
			a2 = mlkem.MLKEM512_DK_SIZE
			a3 = 92
			invoke _check_mem
			addr @t0, v512_m
			mem64[p1 + mlkem.MlkemParams.seed] = t0
			a0 := p1
			invoke mlkem.encaps_derand
			if rv ~= 1 then
				a0 = 93
				invoke _exit_code
			end
			addr @a0, g_ml_ct
			addr @a1, v512_ct
			a2 = mlkem.MLKEM512_CT_SIZE
			a3 = 94
			invoke _check_mem
			addr @a0, g_ml_ss
			addr @a1, v512_ss
			a2 = 32
			a3 = 95
			invoke _check_mem
			a0 := p1
			invoke mlkem.decaps
			if rv ~= 1 then
				a0 = 96
				invoke _exit_code
			end
			addr @a0, g_ml_ss
			addr @a1, v512_ss
			a2 = 32
			a3 = 97
			invoke _check_mem

			// ---- Corphish compress/decompress roundtrip ----
			addr @t0, g_in
			mem64[p1 + corphish.CorphishEncParams.src] = t0
			t0 = 512
			mem64[p1 + corphish.CorphishEncParams.src_len] = t0
			addr @t0, g_out
			mem64[p1 + corphish.CorphishEncParams.dst] = t0
			movi @t0, 65536
			mem64[p1 + corphish.CorphishEncParams.dst_cap] = t0
			addr @t0, g_scratch
			mem64[p1 + corphish.CorphishEncParams.scratch] = t0
			movi @t0, 1048576
			mem64[p1 + corphish.CorphishEncParams.scratch_len] = t0
			t0 = 2
			mem32[p1 + corphish.CorphishEncParams.tier] = t0:32
			t0 = 0
			mem32[p1 + corphish.CorphishEncParams.effort] = t0:32
			mem32[p1 + corphish.CorphishEncParams.flags] = t0:32
			t0 = 15
			mem32[p1 + corphish.CorphishEncParams.quantum_log] = t0:32
			t0 = 0
			mem32[p1 + corphish.CorphishEncParams.facade_mode] = t0:32
			mem32[p1 + corphish.CorphishEncParams.lambda] = t0:32
			a0 := p1
			invoke corphish.compress
			if rv1 ~= 1 then
				a0 = 100
				invoke _exit_code
			end
			p0 := rv
			addr @t0, g_out
			mem64[p1 + corphish.CorphishDecParams.src] = t0
			mem64[p1 + corphish.CorphishDecParams.src_len] = p0
			addr @t0, g_dec
			mem64[p1 + corphish.CorphishDecParams.dst] = t0
			movi @t0, 65536
			mem64[p1 + corphish.CorphishDecParams.dst_cap] = t0
			addr @t0, g_scratch
			mem64[p1 + corphish.CorphishDecParams.scratch] = t0
			movi @t0, 1048576
			mem64[p1 + corphish.CorphishDecParams.scratch_len] = t0
			a0 := p1
			invoke corphish.decompress
			if rv1 ~= 1 then
				a0 = 101
				invoke _exit_code
			end
			a0 := rv
			a1 = 512
			a2 = 102
			invoke _expect_eq
			addr @a0, g_dec
			addr @a1, g_in
			a2 = 512
			a3 = 102
			invoke _check_mem

			// ---- Brotli compress/decompress roundtrip ----
			addr @t0, g_in
			mem64[p1 + brotli.BrotliParams.src] = t0
			t0 = 512
			mem64[p1 + brotli.BrotliParams.src_len] = t0
			addr @t0, g_out
			mem64[p1 + brotli.BrotliParams.dst] = t0
			movi @t0, 65536
			mem64[p1 + brotli.BrotliParams.dst_cap] = t0
			addr @t0, g_scratch
			mem64[p1 + brotli.BrotliParams.scratch] = t0
			movi @t0, 1048576
			mem64[p1 + brotli.BrotliParams.scratch_len] = t0
			a0 := p1
			invoke brotli.compress
			if rv1 ~= 1 then
				a0 = 110
				invoke _exit_code
			end
			p0 := rv
			addr @t0, g_out
			mem64[p1 + brotli.BrotliParams.src] = t0
			mem64[p1 + brotli.BrotliParams.src_len] = p0
			addr @t0, g_dec
			mem64[p1 + brotli.BrotliParams.dst] = t0
			a0 := p1
			invoke brotli.decompress
			if rv1 ~= 1 then
				a0 = 111
				invoke _exit_code
			end
			a0 := rv
			a1 = 512
			a2 = 112
			invoke _expect_eq
			addr @a0, g_dec
			addr @a1, g_in
			a2 = 512
			a3 = 112
			invoke _check_mem

			// ---- Deflate64 compress/decompress roundtrip ----
			addr @t0, g_in
			mem64[p1 + deflate64.Deflate64Params.src] = t0
			t0 = 512
			mem64[p1 + deflate64.Deflate64Params.src_len] = t0
			addr @t0, g_out
			mem64[p1 + deflate64.Deflate64Params.dst] = t0
			movi @t0, 65536
			mem64[p1 + deflate64.Deflate64Params.dst_cap] = t0
			addr @t0, g_scratch
			mem64[p1 + deflate64.Deflate64Params.scratch] = t0
			movi @t0, 1048576
			mem64[p1 + deflate64.Deflate64Params.scratch_len] = t0
			a0 := p1
			invoke deflate64.compress
			if rv1 ~= 1 then
				a0 = 120
				invoke _exit_code
			end
			p0 := rv
			addr @t0, g_out
			mem64[p1 + deflate64.Deflate64Params.src] = t0
			mem64[p1 + deflate64.Deflate64Params.src_len] = p0
			addr @t0, g_dec
			mem64[p1 + deflate64.Deflate64Params.dst] = t0
			a0 := p1
			invoke deflate64.decompress
			if rv1 ~= 1 then
				a0 = 121
				invoke _exit_code
			end
			a0 := rv
			a1 = 512
			a2 = 122
			invoke _expect_eq
			addr @a0, g_dec
			addr @a1, g_in
			a2 = 512
			a3 = 122
			invoke _check_mem

			// ---- LZMA compress/decompress roundtrip ----
			addr @t0, g_in
			mem64[p1 + lzma.LzmaParams.src] = t0
			t0 = 512
			mem64[p1 + lzma.LzmaParams.src_len] = t0
			addr @t0, g_out
			mem64[p1 + lzma.LzmaParams.dst] = t0
			movi @t0, 65536
			mem64[p1 + lzma.LzmaParams.dst_cap] = t0
			addr @t0, g_scratch
			mem64[p1 + lzma.LzmaParams.scratch] = t0
			movi @t0, 1048576
			mem64[p1 + lzma.LzmaParams.scratch_len] = t0
			t0 = 0x5D
			mem32[p1 + lzma.LzmaParams.props] = t0:32
			movi @t0, 65536
			mem32[p1 + lzma.LzmaParams.dict_size] = t0:32
			a0 := p1
			invoke lzma.lzma_encode
			if rv1 ~= 1 then
				a0 = 130
				invoke _exit_code
			end
			p0 := rv
			addr @t0, g_out
			mem64[p1 + lzma.LzmaParams.src] = t0
			mem64[p1 + lzma.LzmaParams.src_len] = p0
			addr @t0, g_dec
			mem64[p1 + lzma.LzmaParams.dst] = t0
			a0 := p1
			invoke lzma.lzma_decode
			if rv1 ~= 1 then
				a0 = 131
				invoke _exit_code
			end
			a0 := rv
			a1 = 512
			a2 = 132
			invoke _expect_eq
			addr @a0, g_dec
			addr @a1, g_in
			a2 = 512
			a3 = 132
			invoke _check_mem

			// ---- Zstd compress/decompress roundtrip ----
			addr @a0, g_in
			a1 = 512
			addr @a2, g_out
			movi @a3, 65536
			addr @a4, g_scratch
			invoke zstd.compress
			if rv1 ~= 0 then
				a0 = 140
				invoke _exit_code
			end
			p0 := rv
			addr @a0, g_out
			a1 := p0
			addr @a2, g_dec
			movi @a3, 65536
			addr @a4, g_scratch
			invoke zstd.decompress
			if rv1 ~= 0 then
				a0 = 141
				invoke _exit_code
			end
			a0 := rv
			a1 = 512
			a2 = 142
			invoke _expect_eq
			addr @a0, g_dec
			addr @a1, g_in
			a2 = 512
			a3 = 142
			invoke _check_mem

			// Success
			a0 = 0
			invoke _exit_code
		end
	end

// --- All text-bearing modules emitted after the >1.5 MiB gap ---
emit corphish.text
emit_once xxhash.text
emit_once crc32c.text
emit_once rans.text
emit_once transforms.text
emit crc.text
emit crc32.text
emit aes.text
emit aes_gcm.text
emit sha3.text
emit sm4.text
emit camellia.text
emit kuznyechik.text
emit twofish.text
emit bcrypt.text
emit blowfish.text
emit secp256k1.text
emit curve448.text
emit p256.text
emit p384.text
emit p521.text
emit mlkem.text
emit brotli.text
emit bzip2.text
emit bitstream.text
emit deflate.text
emit deflate64.text
emit lzma.text
emit range_coder.text
emit ct.text
emit sha256.text
emit zstd.text
emit codec.text
emit enigma.text
emit des.text
emit tiger.text
emit asn1.text
emit sha512.text
emit fe.text
emit x25519.text
emit ed25519.text
emit rsa_verify.text
emit x509.text
emit csprng.text
emit cc.text
emit tls13_rec.text
emit tls13.text
emit png.text
emit uni.text
emit uni.text_props
EOF
cat "$TMP/vectors.inc" >> "$TMP/big_compose.asm"
cat >> "$TMP/big_compose.asm" <<'EOF'

align 16
file_end:
region bss, nobits, align=0x1000
g_in:      reserve u8[4096]
g_out:     reserve u8[65536]
g_dec:     reserve u8[65536]
g_scratch: reserve u8[1048576]
g_key:     reserve u8[1024]
g_params:  reserve u8[128]
g_ml_ek:   reserve u8[1024]
g_ml_dk:   reserve u8[2048]
g_ml_ct:   reserve u8[1024]
g_ml_ss:   reserve u8[64]
g_ml_sc:   reserve u8[8192]
bss_end:
end
emit bss
EOF

for arch in sysv_x64 aapcs64; do
	for opt in none safe max; do
		label="big_compose_${arch}_${opt}"
		bin="$TMP/$label"
		echo "  building $arch --opt $opt ..."
		build_checked "$label" "$SAPPHIRE" build --target "$arch" --opt "$opt" "$TMP/big_compose.asm" -o "$bin"
		chmod +x "$bin"
		sz=$(wc -c < "$bin")
		if [ "$sz" -le 1600000 ]; then
			fail "$label binary size $sz <= 1600000 (gap fill missing)"
		fi
		rc=0
		run_arch "$arch" "$bin" || rc=$?
		if [ "$rc" -ne 0 ]; then
			fail "$label runtime vector check failed: module=$(runtime_desc "$rc") (exit $rc, arch=$arch opt=$opt)"
		fi
		echo "  PASS $arch --opt $opt ($sz bytes, all vectors+gap verified)"
	done
done

echo "=== 2. Idempotent Multi-Facade Composition (#237) across 4 ABIs ==="
cat > "$TMP/compose.asm" <<'EOF'
export entry, function
import "std/compress/corphish.hydro" as corphish
import "std/hash/xxhash.hydro" as xxhash
import "std/hash/crc32c.hydro" as crc32c
import "std/enc/rans.hydro" as rans
import "std/enc/transforms.hydro" as transforms
import "std/crypto/mlkem.hydro" as mlkem
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/ct.hydro" as ct
import "std/crypto/bcrypt.hydro" as bcrypt
import "std/crypto/legacy/blowfish.hydro" as blowfish
import "std/compress/lzma.hydro" as lzma
import "std/enc/range_coder.hydro" as range_coder
import "std/hash/crc.hydro" as crc
import "std/hash/crc32.hydro" as crc32
import "std/crypto/sha256.hydro" as sha256

region ro_bundle, align=16
	emit corphish.rodata
	emit xxhash.rodata
	emit crc32c.rodata
	emit blowfish.rodata
	emit bcrypt.rodata
	emit crc.rodata
	emit crc32.rodata
end

region text, alloc, exec, align=16
entry:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
	emit corphish.text
	emit xxhash.text
	emit crc32c.text
	emit rans.text
	emit transforms.text
	emit mlkem.text
	emit sha3.text
	emit ct.text
	emit bcrypt.text
	emit blowfish.text
	emit lzma.text
	emit range_coder.text
	emit crc.text
	emit crc32.text
	emit sha256.text
end

region ro_emit, alloc, align=16
	emit ro_bundle
end
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	obj="$TMP/compose_${abi}.o"
	build_checked "compose_$abi" "$SAPPHIRE" build --emit obj --target "$abi" "$TMP/compose.asm" -o "$obj"
	if [ ! -s "$obj" ]; then
		fail "compose object empty for $abi"
	fi
	if command -v llvm-nm >/dev/null 2>&1; then
		dups="$(llvm-nm --defined-only --extern-only --format=posix "$obj" 2>/dev/null | awk '{print $1}' | sort | uniq -d)"
		if [ -n "$dups" ]; then
			echo "$dups" >&2
			fail "compose_$abi has duplicate global symbols"
		fi
	fi
	echo "  PASS compose_$abi ($(wc -c < "$obj") bytes, 0 duplicate symbols)"
done

echo "=== 3. Multi-Format --emit obj (#194/#239) ==="
check_elf() {
	local f="$1" machine="$2" abi="$3"
	local magic
	magic="$(od -An -tx1 -N4 "$f" | tr -d ' \n')"
	[ "$magic" = "7f454c46" ] || fail "$abi: bad ELF magic '$magic'"
	local m
	m="$(od -An -tx1 -j18 -N2 "$f" | tr -d ' \n')"
	[ "$m" = "$machine" ] || fail "$abi: bad ELF e_machine '$m' != '$machine'"
	echo "  PASS $abi: ELF64 magic + e_machine 0x$machine ($(wc -c < "$f") bytes)"
}
check_elf "$TMP/compose_sysv_x64.o" "3e00" "sysv_x64"
check_elf "$TMP/compose_aapcs64.o" "b700" "aapcs64"

magic="$(od -An -tx1 -N4 "$TMP/compose_darwin_a64.o" | tr -d ' \n')"
[ "$magic" = "cffaedfe" ] || fail "darwin_a64: bad Mach-O 64 magic '$magic' (want cffaedfe = 0xFEEDFACF LE)"
echo "  PASS darwin_a64: Mach-O 64 ARM64 magic 0xFEEDFACF ($(wc -c < "$TMP/compose_darwin_a64.o") bytes)"

machine="$(od -An -tx1 -N2 "$TMP/compose_win64_x64.o" | tr -d ' \n')"
[ "$machine" = "6486" ] || fail "win64_x64: bad COFF machine '$machine' (want 6486 = 0x8664 LE)"
echo "  PASS win64_x64: COFF/PE32+ machine 0x8664 ($(wc -c < "$TMP/compose_win64_x64.o") bytes)"

echo "PASS: test_std_crypto_compress_compose"
