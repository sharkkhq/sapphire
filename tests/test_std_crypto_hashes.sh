#!/usr/bin/env bash
# tests/test_std_crypto_hashes.sh — Dual-Arch Verification Suite for Modern Crypto Hash / XOF / AEAD Modules
# Modules: std/crypto/sha3.hydro, std/crypto/blake2s.hydro, std/crypto/ascon.hydro, std/crypto/sm3.hydro, std/crypto/streebog.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_hashes.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_hashes.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/sha3.hydro
	std/crypto/blake2s.hydro
	std/crypto/ascon.hydro
	std/crypto/sm3.hydro
	std/crypto/streebog.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/blake2s.hydro" as blake2s
import "std/crypto/ascon.hydro" as ascon
import "std/crypto/sm3.hydro" as sm3
import "std/crypto/streebog.hydro" as streebog
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in "${MODULES[@]}"; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct 4-ABI check failed on $m"
		exit 1
	fi
	echo "PASS: $m"
done

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 5 Modules (+ ct) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/crypto/ct.hydro" as ct
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/blake2s.hydro" as blake2s
import "std/crypto/ascon.hydro" as ascon
import "std/crypto/sm3.hydro" as sm3
import "std/crypto/streebog.hydro" as streebog

org 0x400000

emit ct.text
emit sha3.text
emit blake2s.text
emit ascon.text
emit sm3.text
emit streebog.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: ct (7) + sha3 (25) + blake2s (7) + ascon (7) + sm3 (5) + streebog (11) = 62
if [ "$(printf '%s\n' "$check_out" | grep -c '62 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '62 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 62/62 contracts PROVEN (248/248 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 5 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/blake2s.hydro" as blake2s
import "std/crypto/ascon.hydro" as ascon
import "std/crypto/sm3.hydro" as sm3
import "std/crypto/streebog.hydro" as streebog

region text
export function check_ffi_a(
	s3: *sha3.Sha3State,
	kp: *const sha3.KmacParams,
	b2: *blake2s.Blake2sCtx,
	mp: *const blake2s.MacParams,
	buf: *u8
): bool
	sha3.init_sha3_224(s3)
	sha3.init_sha3_256(s3)
	sha3.init_sha3_384(s3)
	sha3.init_sha3_512(s3)
	sha3.init_keccak_256(s3)
	sha3.init_shake128(s3)
	sha3.init_shake256(s3)
	sha3.absorb(s3, buf, 16)
	sha3.squeeze(s3, buf, 32)
	sha3.finish(s3, buf, 32)
	sha3.sha3_224(buf, 3, buf)
	sha3.sha3_256(buf, 3, buf)
	sha3.sha3_384(buf, 3, buf)
	sha3.sha3_512(buf, 3, buf)
	sha3.keccak_256(buf, 3, buf)
	sha3.shake128(buf, 3, buf, 64)
	sha3.shake256(buf, 3, buf, 64)
	sha3.kmac128(kp)
	sha3.kmac256(kp)

	local b_ok: bool = blake2s.init(b2, 32, buf, 0)
	blake2s.update(b2, buf, 16)
	blake2s.finish(b2, buf)
	local b_h: bool = blake2s.hash(buf, 3, buf, 32)
	local b_m: bool = blake2s.mac(mp)
	return b_ok and b_h and b_m
end

export function check_ffi_b(
	ap: *const ascon.AsconAeadParams,
	sm: *sm3.Sm3State,
	sb: *streebog.StreebogState,
	buf: *u8
): bool
	local a_s: bool = ascon.aead128_seal(ap)
	local a_o: bool = ascon.aead128_open(ap)
	ascon.hash256(buf, 3, buf)
	ascon.xof128(buf, 3, buf, 32)

	sm3.init(sm)
	sm3.update(sm, buf, 16)
	sm3.finish(sm, buf)
	sm3.hash(buf, 3, buf)

	streebog.init_256(sb)
	streebog.init_512(sb)
	streebog.update(sb, buf, 16)
	streebog.finish(sb, buf)
	streebog.hash_256(buf, 3, buf)
	streebog.hash_512(buf, 3, buf)
	return a_s and a_o
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 5 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Generating Authoritative Reference Vectors ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, hashlib

def fmt_bytes(label, data: bytes) -> str:
    lines = [f"{label}:"]
    if len(data) == 0:
        lines.append("\tbyte 0x00")
    else:
        for i in range(0, len(data), 16):
            chunk = data[i:i+16]
            lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

# --- NIST SP 800-232 Final Ascon reference ---
def ror64(x, n):
    return ((x >> n) | ((x << (64 - n)) & 0xFFFFFFFFFFFFFFFF)) & 0xFFFFFFFFFFFFFFFF

def ascon_perm(S, rounds=12):
    rc = [0xf0, 0xe1, 0xd2, 0xc3, 0xb4, 0xa5, 0x96, 0x87, 0x78, 0x69, 0x5a, 0x4b]
    x0, x1, x2, x3, x4 = S
    M = 0xFFFFFFFFFFFFFFFF
    for r in range(12 - rounds, 12):
        x2 ^= rc[r]
        x0 ^= x4; x4 ^= x3; x2 ^= x1
        t0 = (~x0 & M) & x1
        t1 = (~x1 & M) & x2
        t2 = (~x2 & M) & x3
        t3 = (~x3 & M) & x4
        t4 = (~x4 & M) & x0
        x0 ^= t1; x1 ^= t2; x2 ^= t3; x3 ^= t4; x4 ^= t0
        x1 ^= x0; x0 ^= x4; x3 ^= x2; x2 = (~x2) & M
        x0 ^= ror64(x0, 19) ^ ror64(x0, 28)
        x1 ^= ror64(x1, 61) ^ ror64(x1, 39)
        x2 ^= ror64(x2,  1) ^ ror64(x2,  6)
        x3 ^= ror64(x3, 10) ^ ror64(x3, 17)
        x4 ^= ror64(x4,  7) ^ ror64(x4, 41)
    return [x0, x1, x2, x3, x4]

def ascon_aead128_seal(key, nonce, aad, pt):
    K0 = int.from_bytes(key[0:8], "little")
    K1 = int.from_bytes(key[8:16], "little")
    N0 = int.from_bytes(nonce[0:8], "little")
    N1 = int.from_bytes(nonce[8:16], "little")
    S = [0x00001000808c0001, K0, K1, N0, N1]
    S = ascon_perm(S, 12)
    S[3] ^= K0; S[4] ^= K1
    if len(aad) > 0:
        padded = aad + b"\x01" + b"\x00" * ((16 - (len(aad) + 1) % 16) % 16)
        for i in range(0, len(padded), 16):
            S[0] ^= int.from_bytes(padded[i:i+8], "little")
            S[1] ^= int.from_bytes(padded[i+8:i+16], "little")
            S = ascon_perm(S, 8)
    S[4] ^= 0x8000000000000000
    ct = bytearray()
    pos = 0
    while len(pt) - pos >= 16:
        S[0] ^= int.from_bytes(pt[pos:pos+8], "little")
        S[1] ^= int.from_bytes(pt[pos+8:pos+16], "little")
        ct.extend(S[0].to_bytes(8, "little"))
        ct.extend(S[1].to_bytes(8, "little"))
        S = ascon_perm(S, 8)
        pos += 16
    rem = pt[pos:]
    sb = bytearray(S[0].to_bytes(8, "little") + S[1].to_bytes(8, "little"))
    for i, b in enumerate(rem):
        sb[i] ^= b
        ct.append(sb[i])
    sb[len(rem)] ^= 0x01
    S[0] = int.from_bytes(sb[0:8], "little")
    S[1] = int.from_bytes(sb[8:16], "little")
    S[2] ^= K0; S[3] ^= K1
    S = ascon_perm(S, 12)
    tag = (S[3] ^ K0).to_bytes(8, "little") + (S[4] ^ K1).to_bytes(8, "little")
    return bytes(ct), tag

def ascon_hash256(msg):
    S = ascon_perm([0x0000080100cc0002, 0, 0, 0, 0], 12)
    padded = msg + b"\x01" + b"\x00" * ((8 - (len(msg) + 1) % 8) % 8)
    for i in range(0, len(padded), 8):
        S[0] ^= int.from_bytes(padded[i:i+8], "little")
        S = ascon_perm(S, 12)
    out = b""
    for i in range(4):
        out += S[0].to_bytes(8, "little")
        if i < 3: S = ascon_perm(S, 12)
    return out

def ascon_xof128(msg, outlen):
    S = ascon_perm([0x0000080000cc0003, 0, 0, 0, 0], 12)
    padded = msg + b"\x01" + b"\x00" * ((8 - (len(msg) + 1) % 8) % 8)
    for i in range(0, len(padded), 8):
        S[0] ^= int.from_bytes(padded[i:i+8], "little")
        S = ascon_perm(S, 12)
    out = b""
    while len(out) < outlen:
        out += S[0].to_bytes(8, "little")
        if len(out) < outlen: S = ascon_perm(S, 12)
    return out[:outlen]

out = []

# Shared messages
msg_abc = b"abc"
msg_200 = bytes((i * 37 + 13) & 0xFF for i in range(200))
out.append(fmt_bytes("msg_abc", msg_abc))
out.append(fmt_bytes("msg_200", msg_200))

# 1. SHA-3 / SHAKE / Keccak-256 / KMAC
out.append(fmt_bytes("exp_sha3_224_abc", hashlib.sha3_224(msg_abc).digest()))
out.append(fmt_bytes("exp_sha3_256_empty", hashlib.sha3_256(b"").digest()))
out.append(fmt_bytes("exp_sha3_256_abc", hashlib.sha3_256(msg_abc).digest()))
out.append(fmt_bytes("exp_sha3_256_200", hashlib.sha3_256(msg_200).digest()))
out.append(fmt_bytes("exp_sha3_384_abc", hashlib.sha3_384(msg_abc).digest()))
out.append(fmt_bytes("exp_sha3_512_abc", hashlib.sha3_512(msg_abc).digest()))
out.append(fmt_bytes("exp_keccak256_empty", bytes.fromhex("c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470")))
out.append(fmt_bytes("exp_keccak256_abc", bytes.fromhex("4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45")))
out.append(fmt_bytes("exp_shake128_200", hashlib.shake_128(msg_abc).digest(200)))
out.append(fmt_bytes("exp_shake256_200", hashlib.shake_256(msg_200).digest(200)))

# Official NIST SP 800-185 KMAC128 Sample #1 & #2 and KMAC256 Sample #4
kmac_key = bytes(range(0x40, 0x60))
kmac_msg = b"\x00\x01\x02\x03"
kmac_custom = b"My Tagged Application"
out.append(fmt_bytes("kmac_key", kmac_key))
out.append(fmt_bytes("kmac_msg", kmac_msg))
out.append(fmt_bytes("kmac_custom", kmac_custom))
out.append(fmt_bytes("exp_kmac128_s1", bytes.fromhex("e5780b0d3ea6f7d3a429c5706aa43a00fadbd7d49628839e3187243f456ee14e")))
out.append(fmt_bytes("exp_kmac128_s2", bytes.fromhex("3b1fba963cd8b0b59e8c1a6d71888b7143651af8ba0a7070c0979e2811324aa5")))
out.append(fmt_bytes("exp_kmac256_s4", bytes.fromhex("20c570c31346f703c9ac36c61c03cb64c3970d0cfc787e9b79599d273a68d2f7f69d4cc3de9d104a351689f27cf6f5951f0103f33f4f24871024d9c27773a8dd")))

# 2. BLAKE2s (RFC 7693)
b2s_key = bytes(range(32))
out.append(fmt_bytes("b2s_key", b2s_key))
out.append(fmt_bytes("exp_b2s_empty_32", hashlib.blake2s(b"", digest_size=32).digest()))
out.append(fmt_bytes("exp_b2s_abc_32", hashlib.blake2s(msg_abc, digest_size=32).digest()))
out.append(fmt_bytes("exp_b2s_200_16", hashlib.blake2s(msg_200, digest_size=16).digest()))
out.append(fmt_bytes("exp_b2s_mac_200_32", hashlib.blake2s(msg_200, key=b2s_key, digest_size=32).digest()))

# 3. Ascon (NIST SP 800-232 Final)
ascon_key = bytes(range(16))
ascon_nonce = bytes(range(0x10, 0x20))
ascon_aad = b"NIST SP 800-232 AAD"  # 19 bytes (> 16B rate)
ascon_pt = b"Ascon-AEAD128 Final PT!"  # 23 bytes (> 16B rate)
_, ascon_tag_empty = ascon_aead128_seal(ascon_key, ascon_nonce, b"", b"")
ascon_ct, ascon_tag = ascon_aead128_seal(ascon_key, ascon_nonce, ascon_aad, ascon_pt)
out.append(fmt_bytes("ascon_key", ascon_key))
out.append(fmt_bytes("ascon_nonce", ascon_nonce))
out.append(fmt_bytes("ascon_aad", ascon_aad))
out.append(fmt_bytes("ascon_pt", ascon_pt))
out.append(fmt_bytes("exp_ascon_tag_empty", ascon_tag_empty))
out.append(fmt_bytes("exp_ascon_ct", ascon_ct))
out.append(fmt_bytes("exp_ascon_tag", ascon_tag))
out.append(fmt_bytes("exp_ascon_hash256_empty", ascon_hash256(b"")))
assert ascon_hash256(b"").hex() == "0b3be5850f2f6b98caf29f8fdea89b64a1fa70aa249b8f839bd53baa304d92b2"
out.append(fmt_bytes("exp_ascon_hash256_abc", ascon_hash256(msg_abc)))
out.append(fmt_bytes("exp_ascon_xof128_empty_40", ascon_xof128(b"", 40)))
assert ascon_xof128(b"", 32).hex() == "473d5e6164f58b39dfd84aacdb8ae42ec2d91fed33388ee0d960d9b3993295c6"

# 4. SM3 (GB/T 32905 / ISO/IEC 10118-3)
msg_sm3_64 = b"abcd" * 16
out.append(fmt_bytes("msg_sm3_64", msg_sm3_64))
out.append(fmt_bytes("exp_sm3_empty", hashlib.new("sm3", b"").digest()))
out.append(fmt_bytes("exp_sm3_abc", hashlib.new("sm3", msg_abc).digest()))
out.append(fmt_bytes("exp_sm3_64", hashlib.new("sm3", msg_sm3_64).digest()))
out.append(fmt_bytes("exp_sm3_200", hashlib.new("sm3", msg_200).digest()))

# 5. Streebog (GOST R 34.11-2012 / RFC 6986 M1 + M2)
streebog_m1 = b"012345678901234567890123456789012345678901234567890123456789012"  # 63 bytes
streebog_m2 = bytes.fromhex("d1e520e2e5f2f0e82c20d1f2f0e8e1eee6e820e2ede3f6e82c20e2e5fef2fa20f120eceef0ff20f1f2f0e5ebe0ece820ede020f5f0e0e1f0fbff20efebeafafb20c8e3eef0e5e2fb")  # 72 bytes
out.append(fmt_bytes("streebog_m1", streebog_m1))
out.append(fmt_bytes("streebog_m2", streebog_m2))
out.append(fmt_bytes("exp_streebog256_m1", bytes.fromhex("9d151eefd8590b89daa6ba6cb74af9275dd051026bb149a452fd84e5e57b5500")))
out.append(fmt_bytes("exp_streebog512_m1", bytes.fromhex("1b54d01a4af5b9d5cc3d86d68d285462b19abc2475222f35c085122be4ba1ffa00ad30f8767b3a82384c6574f024c311e2a481332b08ef7f41797891c1646f48")))
out.append(fmt_bytes("exp_streebog256_m2", bytes.fromhex("9d8521f4d42208ee3aeeffdb23909efa1c59ecb4eb89c62f9653efe6e413241f")))
out.append(fmt_bytes("exp_streebog512_m2", bytes.fromhex("8525e10970af963a36f65ca942ae0e7ee6265b29d33878573d5f8bd1b1e793b6b2c9410c16f36c21890454218d45d57c9a4e007f81c2881b31ef0b0299766fe1")))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 native & aapcs64 QEMU) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/ct.hydro" as ct
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/blake2s.hydro" as blake2s
import "std/crypto/ascon.hydro" as ascon
import "std/crypto/sm3.hydro" as sm3
import "std/crypto/streebog.hydro" as streebog

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_memeq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let rv @ abi.ret0, idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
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

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2

		frame locals(s3: u8[216], kp: u8[64], b2: u8[112], mp: u8[48], ap: u8[64], sm: u8[112], sb: u8[264], out_buf: u8[256], tmp_buf: u8[64], tag_buf: u8[16]), align 16
			addr_stack @p0, frame.out_buf

			// ================================================================
			// 1. SHA-3 / SHAKE / Keccak-256 / KMAC128 / KMAC256
			// ================================================================
			// SHA3-224("abc")
			addr.near @a0, msg_abc
			a1 = 3
			a2 := p0
			invoke sha3.sha3_224
			a0 := p0
			addr.near @a1, exp_sha3_224_abc
			a2 = 28
			invoke _memeq
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			// SHA3-256("")
			a0 = 0
			a1 = 0
			a2 := p0
			invoke sha3.sha3_256
			a0 := p0
			addr.near @a1, exp_sha3_256_empty
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			// SHA3-256("abc")
			addr.near @a0, msg_abc
			a1 = 3
			a2 := p0
			invoke sha3.sha3_256
			a0 := p0
			addr.near @a1, exp_sha3_256_abc
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end

			// Streaming SHA3-256 on 200-byte message (73 + 127)
			addr_stack @p1, frame.s3
			a0 := p1
			invoke sha3.init_sha3_256
			a0 := p1
			addr.near @a1, msg_200
			a2 = 73
			invoke sha3.absorb
			a0 := p1
			addr.near @a1, msg_200
			a1 += 73
			a2 = 127
			invoke sha3.absorb
			a0 := p1
			a1 := p0
			a2 = 32
			invoke sha3.finish
			a0 := p0
			addr.near @a1, exp_sha3_256_200
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			// SHA3-384("abc") & SHA3-512("abc")
			addr.near @a0, msg_abc
			a1 = 3
			a2 := p0
			invoke sha3.sha3_384
			a0 := p0
			addr.near @a1, exp_sha3_384_abc
			a2 = 48
			invoke _memeq
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end

			addr.near @a0, msg_abc
			a1 = 3
			a2 := p0
			invoke sha3.sha3_512
			a0 := p0
			addr.near @a1, exp_sha3_512_abc
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end

			// Ethereum Keccak-256("") & Keccak-256("abc")
			a0 = 0
			a1 = 0
			a2 := p0
			invoke sha3.keccak_256
			a0 := p0
			addr.near @a1, exp_keccak256_empty
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 16
				invoke _exit_code
			end

			addr.near @a0, msg_abc
			a1 = 3
			a2 := p0
			invoke sha3.keccak_256
			a0 := p0
			addr.near @a1, exp_keccak256_abc
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 17
				invoke _exit_code
			end

			// SHAKE128("abc", 200) multi-block squeeze (streaming 50 + 150 == 200)
			a0 := p1
			invoke sha3.init_shake128
			a0 := p1
			addr.near @a1, msg_abc
			a2 = 3
			invoke sha3.absorb
			a0 := p1
			a1 := p0
			a2 = 50
			invoke sha3.squeeze
			a0 := p1
			a1 := p0
			a1 += 50
			a2 = 150
			invoke sha3.squeeze
			a0 := p0
			addr.near @a1, exp_shake128_200
			a2 = 200
			invoke _memeq
			if rv ~= 1 then
				a0 = 18
				invoke _exit_code
			end

			// SHAKE256(msg_200, 200) one-shot
			addr.near @a0, msg_200
			a1 = 200
			a2 := p0
			a3 = 200
			invoke sha3.shake256
			a0 := p0
			addr.near @a1, exp_shake256_200
			a2 = 200
			invoke _memeq
			if rv ~= 1 then
				a0 = 19
				invoke _exit_code
			end

			// NIST SP 800-185 KMAC128 Sample #1 (S = "")
			addr_stack @p2, frame.kp
			addr.near @t0, kmac_key
			mem64[p2 + sha3.KmacParams.key] = t0
			t0 = 32
			mem64[p2 + sha3.KmacParams.key_len] = t0
			t0 = 0
			mem64[p2 + sha3.KmacParams.custom] = t0
			mem64[p2 + sha3.KmacParams.custom_len] = t0
			addr.near @t0, kmac_msg
			mem64[p2 + sha3.KmacParams.msg] = t0
			t0 = 4
			mem64[p2 + sha3.KmacParams.msg_len] = t0
			mem64[p2 + sha3.KmacParams.out] = p0
			t0 = 32
			mem64[p2 + sha3.KmacParams.out_len] = t0
			a0 := p2
			invoke sha3.kmac128
			a0 := p0
			addr.near @a1, exp_kmac128_s1
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 20
				invoke _exit_code
			end

			// NIST SP 800-185 KMAC128 Sample #2 (S = "My Tagged Application")
			addr.near @t0, kmac_custom
			mem64[p2 + sha3.KmacParams.custom] = t0
			t0 = 21
			mem64[p2 + sha3.KmacParams.custom_len] = t0
			a0 := p2
			invoke sha3.kmac128
			a0 := p0
			addr.near @a1, exp_kmac128_s2
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 21
				invoke _exit_code
			end

			// NIST SP 800-185 KMAC256 Sample #4 (S = "My Tagged Application", L = 64B)
			t0 = 64
			mem64[p2 + sha3.KmacParams.out_len] = t0
			a0 := p2
			invoke sha3.kmac256
			a0 := p0
			addr.near @a1, exp_kmac256_s4
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 22
				invoke _exit_code
			end

			// ================================================================
			// 2. BLAKE2s (RFC 7693)
			// ================================================================
			// Empty 32B
			a0 = 0
			a1 = 0
			a2 := p0
			a3 = 32
			invoke blake2s.hash
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end
			a0 := p0
			addr.near @a1, exp_b2s_empty_32
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 31
				invoke _exit_code
			end

			// "abc" 32B
			addr.near @a0, msg_abc
			a1 = 3
			a2 := p0
			a3 = 32
			invoke blake2s.hash
			if rv ~= 1 then
				a0 = 32
				invoke _exit_code
			end
			a0 := p0
			addr.near @a1, exp_b2s_abc_32
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end

			// Streaming 200B -> 16B digest (64 + 1 + 135)
			addr_stack @p1, frame.b2
			a0 := p1
			a1 = 16
			a2 = 0
			a3 = 0
			invoke blake2s.init
			if rv ~= 1 then
				a0 = 34
				invoke _exit_code
			end
			a0 := p1
			addr.near @a1, msg_200
			a2 = 64
			invoke blake2s.update
			a0 := p1
			addr.near @a1, msg_200
			a1 += 64
			a2 = 1
			invoke blake2s.update
			a0 := p1
			addr.near @a1, msg_200
			a1 += 65
			a2 = 135
			invoke blake2s.update
			a0 := p1
			a1 := p0
			invoke blake2s.finish
			a0 := p0
			addr.near @a1, exp_b2s_200_16
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 35
				invoke _exit_code
			end

			// Keyed MAC (32B key, 200B msg, 32B out)
			addr_stack @p2, frame.mp
			addr.near @t0, b2s_key
			mem64[p2 + blake2s.MacParams.key] = t0
			t0 = 32
			mem64[p2 + blake2s.MacParams.key_len] = t0
			addr.near @t0, msg_200
			mem64[p2 + blake2s.MacParams.data] = t0
			t0 = 200
			mem64[p2 + blake2s.MacParams.len] = t0
			mem64[p2 + blake2s.MacParams.out] = p0
			t0 = 32
			mem64[p2 + blake2s.MacParams.out_len] = t0
			a0 := p2
			invoke blake2s.mac
			if rv ~= 1 then
				a0 = 36
				invoke _exit_code
			end
			a0 := p0
			addr.near @a1, exp_b2s_mac_200_32
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 37
				invoke _exit_code
			end

			// Negative bounds: out_len=0, out_len=33, key_len=33
			a0 := p1
			a1 = 0
			a2 = 0
			a3 = 0
			invoke blake2s.init
			if rv ~= 0 then
				a0 = 38
				invoke _exit_code
			end
			a0 := p1
			a1 = 33
			a2 = 0
			a3 = 0
			invoke blake2s.init
			if rv ~= 0 then
				a0 = 39
				invoke _exit_code
			end

			// ================================================================
			// 3. Ascon (NIST SP 800-232 Final)
			// ================================================================
			// Hash256("") & Hash256("abc")
			a0 = 0
			a1 = 0
			a2 := p0
			invoke ascon.hash256
			a0 := p0
			addr.near @a1, exp_ascon_hash256_empty
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 40
				invoke _exit_code
			end

			addr.near @a0, msg_abc
			a1 = 3
			a2 := p0
			invoke ascon.hash256
			a0 := p0
			addr.near @a1, exp_ascon_hash256_abc
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 41
				invoke _exit_code
			end

			// XOF128("", 40)
			a0 = 0
			a1 = 0
			a2 := p0
			a3 = 40
			invoke ascon.xof128
			a0 := p0
			addr.near @a1, exp_ascon_xof128_empty_40
			a2 = 40
			invoke _memeq
			if rv ~= 1 then
				a0 = 42
				invoke _exit_code
			end

			// Ascon-AEAD128 empty PT & empty AAD
			addr_stack @p2, frame.ap
			addr_stack @p1, frame.tag_buf
			addr.near @t0, ascon_key
			mem64[p2 + ascon.AsconAeadParams.key] = t0
			addr.near @t0, ascon_nonce
			mem64[p2 + ascon.AsconAeadParams.nonce] = t0
			t0 = 0
			mem64[p2 + ascon.AsconAeadParams.aad] = t0
			mem64[p2 + ascon.AsconAeadParams.aad_len] = t0
			mem64[p2 + ascon.AsconAeadParams.src] = t0
			mem64[p2 + ascon.AsconAeadParams.dst] = t0
			mem64[p2 + ascon.AsconAeadParams.len] = t0
			mem64[p2 + ascon.AsconAeadParams.tag] = p1
			a0 := p2
			invoke ascon.aead128_seal
			if rv ~= 1 then
				a0 = 43
				invoke _exit_code
			end
			a0 := p1
			addr.near @a1, exp_ascon_tag_empty
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 44
				invoke _exit_code
			end

			// Ascon-AEAD128 seal (19B AAD, 23B PT)
			addr.near @t0, ascon_aad
			mem64[p2 + ascon.AsconAeadParams.aad] = t0
			t0 = 19
			mem64[p2 + ascon.AsconAeadParams.aad_len] = t0
			addr.near @t0, ascon_pt
			mem64[p2 + ascon.AsconAeadParams.src] = t0
			mem64[p2 + ascon.AsconAeadParams.dst] = p0
			t0 = 23
			mem64[p2 + ascon.AsconAeadParams.len] = t0
			mem64[p2 + ascon.AsconAeadParams.tag] = p1
			a0 := p2
			invoke ascon.aead128_seal
			if rv ~= 1 then
				a0 = 45
				invoke _exit_code
			end
			a0 := p0
			addr.near @a1, exp_ascon_ct
			a2 = 23
			invoke _memeq
			if rv ~= 1 then
				a0 = 46
				invoke _exit_code
			end
			a0 := p1
			addr.near @a1, exp_ascon_tag
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 47
				invoke _exit_code
			end

			// Ascon-AEAD128 open (valid)
			addr_stack @t0, frame.tmp_buf
			mem64[p2 + ascon.AsconAeadParams.src] = p0
			mem64[p2 + ascon.AsconAeadParams.dst] = t0
			a0 := p2
			invoke ascon.aead128_open
			if rv ~= 1 then
				a0 = 48
				invoke _exit_code
			end
			addr_stack @a0, frame.tmp_buf
			addr.near @a1, ascon_pt
			a2 = 23
			invoke _memeq
			if rv ~= 1 then
				a0 = 49
				invoke _exit_code
			end

			// Tampered tag -> MUST return 0 and zero dst!
			t0 = mem8[p1 + 7]
			t0 ^= 1
			mem8[p1 + 7] = t0
			a0 := p2
			invoke ascon.aead128_open
			if rv ~= 0 then
				a0 = 50
				invoke _exit_code
			end
			addr_stack @t0, frame.tmp_buf
			t1 = mem8[t0 + 0]
			if t1 ~= 0 then
				a0 = 51
				invoke _exit_code
			end
			// Restore tag, tamper AAD length -> MUST return 0!
			t0 = mem8[p1 + 7]
			t0 ^= 1
			mem8[p1 + 7] = t0
			t0 = 18
			mem64[p2 + ascon.AsconAeadParams.aad_len] = t0
			a0 := p2
			invoke ascon.aead128_open
			if rv ~= 0 then
				a0 = 52
				invoke _exit_code
			end

			// ================================================================
			// 4. SM3 (GB/T 32905 / ISO/IEC 10118-3)
			// ================================================================
			a0 = 0
			a1 = 0
			a2 := p0
			invoke sm3.hash
			a0 := p0
			addr.near @a1, exp_sm3_empty
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 60
				invoke _exit_code
			end

			addr.near @a0, msg_abc
			a1 = 3
			a2 := p0
			invoke sm3.hash
			a0 := p0
			addr.near @a1, exp_sm3_abc
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 61
				invoke _exit_code
			end

			addr.near @a0, msg_sm3_64
			a1 = 64
			a2 := p0
			invoke sm3.hash
			a0 := p0
			addr.near @a1, exp_sm3_64
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 62
				invoke _exit_code
			end

			// Streaming SM3 on 200B (17 + 183)
			addr_stack @p1, frame.sm
			a0 := p1
			invoke sm3.init
			a0 := p1
			addr.near @a1, msg_200
			a2 = 17
			invoke sm3.update
			a0 := p1
			addr.near @a1, msg_200
			a1 += 17
			a2 = 183
			invoke sm3.update
			a0 := p1
			a1 := p0
			invoke sm3.finish
			a0 := p0
			addr.near @a1, exp_sm3_200
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 63
				invoke _exit_code
			end

			// ================================================================
			// 5. Streebog (GOST R 34.11-2012 / RFC 6986 M1 + M2)
			// ================================================================
			// M1 (63 bytes) — Streebog-256 & Streebog-512
			addr.near @a0, streebog_m1
			a1 = 63
			a2 := p0
			invoke streebog.hash_256
			a0 := p0
			addr.near @a1, exp_streebog256_m1
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 70
				invoke _exit_code
			end

			addr.near @a0, streebog_m1
			a1 = 63
			a2 := p0
			invoke streebog.hash_512
			a0 := p0
			addr.near @a1, exp_streebog512_m1
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 71
				invoke _exit_code
			end

			// M2 (72 bytes, multi-block) — streaming Streebog-256 (30 + 42) & one-shot Streebog-512
			addr_stack @p1, frame.sb
			a0 := p1
			invoke streebog.init_256
			a0 := p1
			addr.near @a1, streebog_m2
			a2 = 30
			invoke streebog.update
			a0 := p1
			addr.near @a1, streebog_m2
			a1 += 30
			a2 = 42
			invoke streebog.update
			a0 := p1
			a1 := p0
			invoke streebog.finish
			a0 := p0
			addr.near @a1, exp_streebog256_m2
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 72
				invoke _exit_code
			end

			addr.near @a0, streebog_m2
			a1 = 72
			a2 := p0
			invoke streebog.hash_512
			a0 := p0
			addr.near @a1, exp_streebog512_m2
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 73
				invoke _exit_code
			end

			a0 = 0
			invoke _exit_code
		end
	end

emit ct.text
emit sha3.text
emit blake2s.text
emit ascon.text
emit sm3.text
emit streebog.text

align 16
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'
_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$TMP/test_x64"
echo "PASS: x86-64 (sysv_x64) native runtime verification PASSED (exit 0)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: AArch64 (aapcs64) QEMU runtime verification PASSED (exit 0)!"

echo "ALL TESTS PASSED!"
