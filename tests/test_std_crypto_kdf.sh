#!/usr/bin/env bash
# tests/test_std_crypto_kdf.sh — Dual-Arch Verification Suite for Modern Crypto KDF/OTP/SSS
# Modules: std/crypto/sha2_ext.hydro, std/crypto/pbkdf2.hydro, std/crypto/scrypt.hydro,
#          std/crypto/otp.hydro, std/crypto/sss.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_kdf.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_kdf.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/sha2_ext.hydro
	std/crypto/pbkdf2.hydro
	std/crypto/scrypt.hydro
	std/crypto/otp.hydro
	std/crypto/sss.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/sha2_ext.hydro" as sha2_ext
import "std/crypto/pbkdf2.hydro" as pbkdf2
import "std/crypto/scrypt.hydro" as scrypt
import "std/crypto/otp.hydro" as otp
import "std/crypto/sss.hydro" as sss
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

echo "=== 2. Direct Per-Module Pin-Safe Contract Proofs (4 ABIs) ==="
# Standalone sss.asm (zero imports) checked directly with --no-simd --check-unemitted
out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/crypto/sss.hydro 2>&1)
if [ "$(printf '%s\n' "$out" | grep -c '4 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$out"
	echo "FAIL: direct check failed on std/crypto/sss.hydro"
	exit 1
fi

# Combined harness emitting ALL 5 modules + scalar sha256.text/sha512.{rodata,text} under --no-simd --std-pin --pin-safe --lint --fmt
cat > "$TMP/check_all.asm" <<'EOF'
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/sha2_ext.hydro" as sha2_ext
import "std/crypto/pbkdf2.hydro" as pbkdf2
import "std/crypto/scrypt.hydro" as scrypt
import "std/crypto/otp.hydro" as otp
import "std/crypto/sss.hydro" as sss

org 0x400000

emit sha512.rodata
emit sha2_ext.rodata
emit scrypt.rodata
emit otp.rodata

emit sha256.text
emit sha512.text
emit sha2_ext.text
emit pbkdf2.text
emit scrypt.text
emit otp.text
emit sss.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --std-pin --pin-safe --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: sha256(10) + sha512(14) + sha2_ext(9) + pbkdf2(2) + scrypt(4) + otp(10) + sss(4) = 53
if [ "$(printf '%s\n' "$check_out" | grep -c '53 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '53 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 53/53 contracts PROVEN (212/212 across 4 targets) with --no-simd --std-pin --pin-safe --lint --fmt!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Check Importing All 5 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/sha2_ext.hydro" as sha2_ext
import "std/crypto/pbkdf2.hydro" as pbkdf2
import "std/crypto/scrypt.hydro" as scrypt
import "std/crypto/otp.hydro" as otp
import "std/crypto/sss.hydro" as sss

region text
export function check_ffi_a(
	c256: *sha256.Sha256Ctx,
	c512: *sha512.Sha512Ctx,
	pb: *const pbkdf2.Pbkdf2Params,
	buf: *u8
): i64
	sha2_ext.init_224(c256)
	sha2_ext.finish_224(c256, buf)
	sha2_ext.hash_224(buf, 16, buf)

	sha2_ext.init_512_224(c512)
	sha2_ext.finish_512_224(c512, buf)
	sha2_ext.hash_512_224(buf, 16, buf)

	sha2_ext.init_512_256(c512)
	sha2_ext.finish_512_256(c512, buf)
	sha2_ext.hash_512_256(buf, 16, buf)

	local b1: bool = pbkdf2.derive_sha256(pb)
	local b2: bool = pbkdf2.derive_sha512(pb)
	return (b1 as i64) + (b2 as i64)
end

export function check_ffi_b(
	sc: *const scrypt.ScryptParams,
	op: *const otp.OtpParams,
	sp: *const sss.SssSplitParams,
	cp: *const sss.SssCombineParams
): i64
	local ws: u64 = scrypt.work_size(16, 1, 1)
	local b3: bool = scrypt.derive(sc)

	local o1: i64 = otp.hotp_sha1(op)
	local o2: i64 = otp.hotp_sha256(op)
	local o3: i64 = otp.hotp_sha512(op)
	local o4: i64 = otp.totp_sha1(op)
	local o5: i64 = otp.totp_sha256(op)
	local o6: i64 = otp.totp_sha512(op)

	local b4: bool = sss.split(sp)
	local b5: bool = sss.combine(cp)

	return o1 + o2 + o3 + o4 + o5 + o6 + (ws as i64) + (b3 as i64) + (b4 as i64) + (b5 as i64)
end
end
EOF
	"$HYDRO" check "$TMP/check_hydro.hydro" --target sysv_x64
	"$HYDRO" check "$TMP/check_hydro.hydro" --target aapcs64
	echo "PASS: Hydro FFI type-checked on sysv_x64 & aapcs64!"
fi

echo "=== 4. Generating Verified Reference Vectors (Python hashlib + RFC 4226/6238/7914) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, hashlib

def fmt_bytes(label, data: bytes) -> str:
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

out = []

# Multi-block 200-byte test message
msg200 = bytes((i * 37 + 13) & 0xFF for i in range(200))
out.append(fmt_bytes("msg_200", msg200))

# 1. SHA-224, SHA-512/224, SHA-512/256 vectors (empty, "abc", msg200)
for name, algo in [("sha224", "sha224"), ("sha512_224", "sha512_224"), ("sha512_256", "sha512_256")]:
    out.append(fmt_bytes(f"{name}_empty", hashlib.new(algo, b"").digest()))
    out.append(fmt_bytes(f"{name}_abc",   hashlib.new(algo, b"abc").digest()))
    out.append(fmt_bytes(f"{name}_200",   hashlib.new(algo, msg200).digest()))

# 2. PBKDF2-HMAC-SHA256 & PBKDF2-HMAC-SHA512 official vectors
out.append(fmt_bytes("pb256_v1", hashlib.pbkdf2_hmac("sha256", b"password", b"salt", 1, 32)))
out.append(fmt_bytes("pb256_v2", hashlib.pbkdf2_hmac("sha256", b"password", b"salt", 2, 32)))
out.append(fmt_bytes("pb256_v3", hashlib.pbkdf2_hmac("sha256", b"password", b"salt", 4096, 32)))
out.append(fmt_bytes("pb256_v4", hashlib.pbkdf2_hmac(
    "sha256", b"passwordPASSWORDpassword", b"saltSALTsaltSALTsaltSALTsaltSALTsalt", 4096, 40)))

out.append(fmt_bytes("pb512_v1", hashlib.pbkdf2_hmac("sha512", b"password", b"salt", 1, 64)))
out.append(fmt_bytes("pb512_v2", hashlib.pbkdf2_hmac("sha512", b"password", b"salt", 2, 80)))
out.append(fmt_bytes("pb512_v3", hashlib.pbkdf2_hmac("sha512", b"password", b"salt", 4096, 64)))

# 3. RFC 7914 scrypt official test vectors (cross-checked against hashlib.scrypt)
sc1_rfc = bytes.fromhex(
    "77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442"
    "fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906"
)
assert hashlib.scrypt(b"", salt=b"", n=16, r=1, p=1, dklen=64) == sc1_rfc
out.append(fmt_bytes("scrypt_v1", sc1_rfc))

sc2_rfc = bytes.fromhex(
    "fdbabe1c9d3472007856e7190d01e9fe7c6ad7cbc8237830e77376634b373162"
    "2eaf30d92e22a3886ff109279d9830dac727afb94a83ee6d8360cbdfa2cc0640"
)
assert hashlib.scrypt(b"password", salt=b"NaCl", n=1024, r=8, p=16, maxmem=4*1024*1024, dklen=64) == sc2_rfc
out.append(fmt_bytes("scrypt_v2", sc2_rfc))

# 4. SSS secrets & deterministic random coefficient pools
sec32 = bytes((i * 53 + 7) & 0xFF for i in range(32))
rand_3of5 = bytes((i * 97 + 41) & 0xFF for i in range(2 * 32))
sec100 = bytes((i * 71 + 19) & 0xFF for i in range(100))
rand_5of8 = bytes((i * 131 + 29) & 0xFF for i in range(4 * 100))
out.append(fmt_bytes("sss_sec32", sec32))
out.append(fmt_bytes("sss_rand_3of5", rand_3of5))
out.append(fmt_bytes("sss_sec100", sec100))
out.append(fmt_bytes("sss_rand_5of8", rand_5of8))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
PYEOF

echo "=== 5. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/sha2_ext.hydro" as sha2_ext
import "std/crypto/pbkdf2.hydro" as pbkdf2
import "std/crypto/scrypt.hydro" as scrypt
import "std/crypto/otp.hydro" as otp
import "std/crypto/sss.hydro" as sss

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

// _memeq(a, b, n) -> 1 if equal, 0 otherwise
_memeq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let idx @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		idx = 0
		while idx <u n do
			t0 = mem8[pa + idx]
			t1 = mem8[pb + idx]
			if t0 ~= t1 then
				res = 0
				ret
			end
			idx += 1
		end
		res = 1
		ret
	end

// _memcpy(dst, src, n)
_memcpy:
	do
		let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
		let idx @ abi.arg3, t0 @ abi.t0
		idx = 0
		while idx <u n do
			t0 = mem8[src + idx]
			mem8[dst + idx] = t0
			idx += 1
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, idx @ abi.s3, sub @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(outbuf: u8[128], ctx256: sha256.Sha256Ctx, ctx512: u8[216], pb: pbkdf2.Pbkdf2Params, sc: scrypt.ScryptParams, op: otp.OtpParams, sp: sss.SssSplitParams, cp: sss.SssCombineParams, shares: u8[1024], subset: u8[600], rec: u8[128]), align 16
			// ========================================================
			// 1. SHA-224, SHA-512/224, SHA-512/256 (empty, "abc", 200B, streaming)
			// ========================================================
			addr_stack @p0, frame.outbuf

			// SHA-224 empty
			addr.near @a0, str_abc
			a1 = 0
			a2 = p0
			invoke sha2_ext.hash_224
			a0 = p0
			addr.near @a1, sha224_empty
			a2 = 28
			invoke _memeq
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			// SHA-224 "abc"
			addr.near @a0, str_abc
			a1 = 3
			a2 = p0
			invoke sha2_ext.hash_224
			a0 = p0
			addr.near @a1, sha224_abc
			a2 = 28
			invoke _memeq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			// SHA-224 streaming 200B (73 + 127)
			addr_stack @a0, frame.ctx256
			invoke sha2_ext.init_224
			addr_stack @a0, frame.ctx256
			addr.near @a1, msg_200
			a2 = 73
			invoke sha256.update
			addr_stack @a0, frame.ctx256
			addr.near @a1, msg_200
			a1 += 73
			a2 = 127
			invoke sha256.update
			addr_stack @a0, frame.ctx256
			a1 = p0
			invoke sha2_ext.finish_224
			a0 = p0
			addr.near @a1, sha224_200
			a2 = 28
			invoke _memeq
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end

			// SHA-512/224 empty, "abc", streaming 200B
			addr.near @a0, str_abc
			a1 = 0
			a2 = p0
			invoke sha2_ext.hash_512_224
			a0 = p0
			addr.near @a1, sha512_224_empty
			a2 = 28
			invoke _memeq
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			addr.near @a0, str_abc
			a1 = 3
			a2 = p0
			invoke sha2_ext.hash_512_224
			a0 = p0
			addr.near @a1, sha512_224_abc
			a2 = 28
			invoke _memeq
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end

			addr_stack @a0, frame.ctx512
			invoke sha2_ext.init_512_224
			addr_stack @a0, frame.ctx512
			addr.near @a1, msg_200
			a2 = 131
			invoke sha512.update
			addr_stack @a0, frame.ctx512
			addr.near @a1, msg_200
			a1 += 131
			a2 = 69
			invoke sha512.update
			addr_stack @a0, frame.ctx512
			a1 = p0
			invoke sha2_ext.finish_512_224
			a0 = p0
			addr.near @a1, sha512_224_200
			a2 = 28
			invoke _memeq
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end

			// SHA-512/256 empty, "abc", streaming 200B
			addr.near @a0, str_abc
			a1 = 0
			a2 = p0
			invoke sha2_ext.hash_512_256
			a0 = p0
			addr.near @a1, sha512_256_empty
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 16
				invoke _exit_code
			end

			addr.near @a0, str_abc
			a1 = 3
			a2 = p0
			invoke sha2_ext.hash_512_256
			a0 = p0
			addr.near @a1, sha512_256_abc
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 17
				invoke _exit_code
			end

			addr_stack @a0, frame.ctx512
			invoke sha2_ext.init_512_256
			addr_stack @a0, frame.ctx512
			addr.near @a1, msg_200
			a2 = 100
			invoke sha512.update
			addr_stack @a0, frame.ctx512
			addr.near @a1, msg_200
			a1 += 100
			a2 = 100
			invoke sha512.update
			addr_stack @a0, frame.ctx512
			a1 = p0
			invoke sha2_ext.finish_512_256
			a0 = p0
			addr.near @a1, sha512_256_200
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 18
				invoke _exit_code
			end

			// ========================================================
			// 2. PBKDF2-HMAC-SHA256 & PBKDF2-HMAC-SHA512
			// ========================================================
			addr_stack @p1, frame.pb

			// PBKDF2-SHA256 v1: ("password", "salt", c=1, dkLen=32)
			addr.near @t0, str_password
			mem64[p1 + pbkdf2.Pbkdf2Params.password] = t0
			t0 = 8
			mem64[p1 + pbkdf2.Pbkdf2Params.password_len] = t0
			addr.near @t0, str_salt
			mem64[p1 + pbkdf2.Pbkdf2Params.salt] = t0
			t0 = 4
			mem64[p1 + pbkdf2.Pbkdf2Params.salt_len] = t0
			t0 = 1
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			mem64[p1 + pbkdf2.Pbkdf2Params.out] = p0
			t0 = 32
			mem64[p1 + pbkdf2.Pbkdf2Params.out_len] = t0
			a0 = p1
			invoke pbkdf2.derive_sha256
			if rv ~= 1 then
				a0 = 20
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, pb256_v1
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 21
				invoke _exit_code
			end

			// PBKDF2-SHA256 v2: c=2
			t0 = 2
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			a0 = p1
			invoke pbkdf2.derive_sha256
			a0 = p0
			addr.near @a1, pb256_v2
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 22
				invoke _exit_code
			end

			// PBKDF2-SHA256 v3: c=4096
			t0 = 4096
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			a0 = p1
			invoke pbkdf2.derive_sha256
			a0 = p0
			addr.near @a1, pb256_v3
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 23
				invoke _exit_code
			end

			// PBKDF2-SHA256 v4: multi-block dkLen=40
			addr.near @t0, str_pw_long
			mem64[p1 + pbkdf2.Pbkdf2Params.password] = t0
			t0 = 24
			mem64[p1 + pbkdf2.Pbkdf2Params.password_len] = t0
			addr.near @t0, str_salt_long
			mem64[p1 + pbkdf2.Pbkdf2Params.salt] = t0
			t0 = 36
			mem64[p1 + pbkdf2.Pbkdf2Params.salt_len] = t0
			t0 = 4096
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			t0 = 40
			mem64[p1 + pbkdf2.Pbkdf2Params.out_len] = t0
			a0 = p1
			invoke pbkdf2.derive_sha256
			a0 = p0
			addr.near @a1, pb256_v4
			a2 = 40
			invoke _memeq
			if rv ~= 1 then
				a0 = 24
				invoke _exit_code
			end

			// PBKDF2-SHA512 v1 (c=1, dkLen=64), v2 (c=2, dkLen=80), v3 (c=4096, dkLen=64)
			addr.near @t0, str_password
			mem64[p1 + pbkdf2.Pbkdf2Params.password] = t0
			t0 = 8
			mem64[p1 + pbkdf2.Pbkdf2Params.password_len] = t0
			addr.near @t0, str_salt
			mem64[p1 + pbkdf2.Pbkdf2Params.salt] = t0
			t0 = 4
			mem64[p1 + pbkdf2.Pbkdf2Params.salt_len] = t0
			t0 = 1
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			t0 = 64
			mem64[p1 + pbkdf2.Pbkdf2Params.out_len] = t0
			a0 = p1
			invoke pbkdf2.derive_sha512
			if rv ~= 1 then
				a0 = 25
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, pb512_v1
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 26
				invoke _exit_code
			end

			t0 = 2
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			t0 = 80
			mem64[p1 + pbkdf2.Pbkdf2Params.out_len] = t0
			a0 = p1
			invoke pbkdf2.derive_sha512
			a0 = p0
			addr.near @a1, pb512_v2
			a2 = 80
			invoke _memeq
			if rv ~= 1 then
				a0 = 27
				invoke _exit_code
			end

			t0 = 4096
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			t0 = 64
			mem64[p1 + pbkdf2.Pbkdf2Params.out_len] = t0
			a0 = p1
			invoke pbkdf2.derive_sha512
			a0 = p0
			addr.near @a1, pb512_v3
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 28
				invoke _exit_code
			end

			// PBKDF2 negative tests (iterations=0, out_len=0)
			t0 = 0
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			a0 = p1
			invoke pbkdf2.derive_sha256
			if rv ~= 0 then
				a0 = 29
				invoke _exit_code
			end
			t0 = 1
			mem32[p1 + pbkdf2.Pbkdf2Params.iterations] = t0
			t0 = 0
			mem64[p1 + pbkdf2.Pbkdf2Params.out_len] = t0
			a0 = p1
			invoke pbkdf2.derive_sha512
			if rv ~= 0 then
				a0 = 30
				invoke _exit_code
			end

			// ========================================================
			// 3. RFC 7914 scrypt (v1: N=16,r=1,p=1; v2: N=1024,r=8,p=16)
			// ========================================================
			// Negative work_size checks
			a0 = 3
			a1 = 1
			a2 = 1
			invoke scrypt.work_size
			if rv ~= 0 then
				a0 = 31
				invoke _exit_code
			end
			a0 = 16
			a1 = 0
			a2 = 1
			invoke scrypt.work_size
			if rv ~= 0 then
				a0 = 32
				invoke _exit_code
			end

			// scrypt v1: P="", S="", N=16, r=1, p=1, dkLen=64
			addr_stack @p1, frame.sc
			t0 = 0
			mem64[p1 + scrypt.ScryptParams.password] = t0
			mem64[p1 + scrypt.ScryptParams.password_len] = t0
			mem64[p1 + scrypt.ScryptParams.salt] = t0
			mem64[p1 + scrypt.ScryptParams.salt_len] = t0
			t0 = 16
			mem64[p1 + scrypt.ScryptParams.n_cost] = t0
			t0 = 1
			mem32[p1 + scrypt.ScryptParams.r] = t0
			mem32[p1 + scrypt.ScryptParams.p] = t0
			mem64[p1 + scrypt.ScryptParams.out] = p0
			t0 = 64
			mem64[p1 + scrypt.ScryptParams.out_len] = t0
			addr.near @t0, _bss_start
			mem64[p1 + scrypt.ScryptParams.work] = t0
			// Too-small work_len must be rejected
			t0 = 100
			mem64[p1 + scrypt.ScryptParams.work_len] = t0
			a0 = p1
			invoke scrypt.derive
			if rv ~= 0 then
				a0 = 33
				invoke _exit_code
			end

			a0 = 16
			a1 = 1
			a2 = 1
			invoke scrypt.work_size
			mem64[p1 + scrypt.ScryptParams.work_len] = rv
			a0 = p1
			invoke scrypt.derive
			if rv ~= 1 then
				a0 = 34
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, scrypt_v1
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 35
				invoke _exit_code
			end

			// scrypt v2: P="password", S="NaCl", N=1024, r=8, p=16, dkLen=64
			addr.near @t0, str_password
			mem64[p1 + scrypt.ScryptParams.password] = t0
			t0 = 8
			mem64[p1 + scrypt.ScryptParams.password_len] = t0
			addr.near @t0, str_nacl
			mem64[p1 + scrypt.ScryptParams.salt] = t0
			t0 = 4
			mem64[p1 + scrypt.ScryptParams.salt_len] = t0
			t0 = 1024
			mem64[p1 + scrypt.ScryptParams.n_cost] = t0
			t0 = 8
			mem32[p1 + scrypt.ScryptParams.r] = t0
			t0 = 16
			mem32[p1 + scrypt.ScryptParams.p] = t0
			a0 = 1024
			a1 = 8
			a2 = 16
			invoke scrypt.work_size
			mem64[p1 + scrypt.ScryptParams.work_len] = rv
			a0 = p1
			invoke scrypt.derive
			if rv ~= 1 then
				a0 = 36
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, scrypt_v2
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 37
				invoke _exit_code
			end

			// ========================================================
			// 4. RFC 4226 HOTP-SHA1 (all 10 vectors) & RFC 6238 TOTP (SHA1/256/512)
			// ========================================================
			addr_stack @p1, frame.op
			addr.near @t0, rfc_otp_key20
			mem64[p1 + otp.OtpParams.key] = t0
			t0 = 20
			mem64[p1 + otp.OtpParams.key_len] = t0
			t0 = 30
			mem32[p1 + otp.OtpParams.period] = t0
			t0 = 6
			mem32[p1 + otp.OtpParams.digits] = t0

			addr.near @p2, rfc4226_exp
			idx = 0
			while idx <u 10 do
				mem64[p1 + otp.OtpParams.counter_or_time] = idx
				a0 = p1
				invoke otp.hotp_sha1
				t0 = mem64[p2 + idx * 8]
				if rv ~= t0 then
					a0 = 40
					invoke _exit_code
				end
				idx += 1
			end

			// RFC 6238 Appendix B: 6 timestamps across SHA-1, SHA-256, SHA-512 (8 digits, period=30)
			t0 = 8
			mem32[p1 + otp.OtpParams.digits] = t0

			// TOTP-SHA1 (20-byte key)
			addr.near @t0, rfc_otp_key20
			mem64[p1 + otp.OtpParams.key] = t0
			t0 = 20
			mem64[p1 + otp.OtpParams.key_len] = t0
			idx = 0
			while idx <u 6 do
				addr.near @p2, rfc6238_times
				t0 = mem64[p2 + idx * 8]
				mem64[p1 + otp.OtpParams.counter_or_time] = t0
				a0 = p1
				invoke otp.totp_sha1
				addr.near @p2, rfc6238_sha1_exp
				t0 = mem64[p2 + idx * 8]
				if rv ~= t0 then
					a0 = 41
					invoke _exit_code
				end
				idx += 1
			end

			// TOTP-SHA256 (32-byte key)
			addr.near @t0, rfc_otp_key32
			mem64[p1 + otp.OtpParams.key] = t0
			t0 = 32
			mem64[p1 + otp.OtpParams.key_len] = t0
			idx = 0
			while idx <u 6 do
				addr.near @p2, rfc6238_times
				t0 = mem64[p2 + idx * 8]
				mem64[p1 + otp.OtpParams.counter_or_time] = t0
				a0 = p1
				invoke otp.totp_sha256
				addr.near @p2, rfc6238_sha256_exp
				t0 = mem64[p2 + idx * 8]
				if rv ~= t0 then
					a0 = 42
					invoke _exit_code
				end
				idx += 1
			end

			// TOTP-SHA512 (64-byte key)
			addr.near @t0, rfc_otp_key64
			mem64[p1 + otp.OtpParams.key] = t0
			t0 = 64
			mem64[p1 + otp.OtpParams.key_len] = t0
			idx = 0
			while idx <u 6 do
				addr.near @p2, rfc6238_times
				t0 = mem64[p2 + idx * 8]
				mem64[p1 + otp.OtpParams.counter_or_time] = t0
				a0 = p1
				invoke otp.totp_sha512
				addr.near @p2, rfc6238_sha512_exp
				t0 = mem64[p2 + idx * 8]
				if rv ~= t0 then
					a0 = 43
					invoke _exit_code
				end
				idx += 1
			end

			// OTP negative checks (digits=5, digits=9, period=0)
			t0 = 5
			mem32[p1 + otp.OtpParams.digits] = t0
			a0 = p1
			invoke otp.hotp_sha256
			t0 = -1
			if rv ~= t0 then
				a0 = 44
				invoke _exit_code
			end
			t0 = 8
			mem32[p1 + otp.OtpParams.digits] = t0
			t0 = 0
			mem32[p1 + otp.OtpParams.period] = t0
			a0 = p1
			invoke otp.totp_sha512
			t0 = -1
			if rv ~= t0 then
				a0 = 45
				invoke _exit_code
			end

			// ========================================================
			// 5. Shamir's Secret Sharing (3-of-5 on 32B, 5-of-8 on 100B, <k & negative tests)
			// ========================================================
			addr_stack @p1, frame.sp
			addr.near @t0, sss_sec32
			mem64[p1 + sss.SssSplitParams.secret] = t0
			t0 = 32
			mem64[p1 + sss.SssSplitParams.secret_len] = t0
			addr_stack @t0, frame.shares
			mem64[p1 + sss.SssSplitParams.shares_out] = t0
			t0 = 3
			mem32[p1 + sss.SssSplitParams.threshold] = t0
			t0 = 5
			mem32[p1 + sss.SssSplitParams.num_shares] = t0
			addr.near @t0, sss_rand_3of5
			mem64[p1 + sss.SssSplitParams.rand_bytes] = t0
			t0 = 64
			mem64[p1 + sss.SssSplitParams.rand_len] = t0
			a0 = p1
			invoke sss.split
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end

			// Reconstruct from ALL 10 subsets of 3 out of 5 shares!
			addr_stack @p2, frame.cp
			addr_stack @t0, frame.subset
			mem64[p2 + sss.SssCombineParams.shares] = t0
			t0 = 3
			mem32[p2 + sss.SssCombineParams.num_shares] = t0
			t0 = 32
			mem64[p2 + sss.SssCombineParams.secret_len] = t0
			addr_stack @t0, frame.rec
			mem64[p2 + sss.SssCombineParams.secret_out] = t0

			sub = 0
			while sub <u 10 do
				// Copy 3 shares from frame.shares into frame.subset (stride 33)
				idx = 0
				while idx <u 3 do
					addr.near @t0, sss_subsets_3of5
					t1 = sub
					a2 = 3
					t1 *= a2
					t1 += idx
					t1 = mem8[t0 + t1]
					a2 = 33
					t1 *= a2
					addr_stack @a1, frame.shares
					a1 += t1

					t0 = idx
					a2 = 33
					t0 *= a2
					addr_stack @a0, frame.subset
					a0 += t0
					a2 = 33
					invoke _memcpy
					idx += 1
				end

				a0 = p2
				invoke sss.combine
				if rv ~= 1 then
					a0 = 51
					invoke _exit_code
				end
				addr_stack @a0, frame.rec
				addr.near @a1, sss_sec32
				a2 = 32
				invoke _memeq
				if rv ~= 1 then
					a0 = 52
					invoke _exit_code
				end
				sub += 1
			end

			// Verify < k (2 shares of 3-of-5) does NOT reconstruct the secret
			t0 = 2
			mem32[p2 + sss.SssCombineParams.num_shares] = t0
			a0 = p2
			invoke sss.combine
			if rv ~= 1 then
				a0 = 53
				invoke _exit_code
			end
			addr_stack @a0, frame.rec
			addr.near @a1, sss_sec32
			a2 = 32
			invoke _memeq
			if rv ~= 0 then
				a0 = 54
				invoke _exit_code
			end

			// Negative test: duplicate x-coordinate rejected!
			addr_stack @a0, frame.subset
			addr_stack @a1, frame.shares
			a2 = 33
			invoke _memcpy
			addr_stack @a0, frame.subset
			a0 += 33
			addr_stack @a1, frame.shares
			a2 = 33
			invoke _memcpy
			t0 = 2
			mem32[p2 + sss.SssCombineParams.num_shares] = t0
			a0 = p2
			invoke sss.combine
			if rv ~= 0 then
				a0 = 55
				invoke _exit_code
			end

			// Negative test: zero x-coordinate rejected!
			addr_stack @t0, frame.subset
			t1 = 0
			mem8[t0] = t1
			a0 = p2
			invoke sss.combine
			if rv ~= 0 then
				a0 = 56
				invoke _exit_code
			end

			// 5-of-8 split & reconstruct on 100-byte secret (stride = 101)
			addr.near @t0, sss_sec100
			mem64[p1 + sss.SssSplitParams.secret] = t0
			t0 = 100
			mem64[p1 + sss.SssSplitParams.secret_len] = t0
			t0 = 5
			mem32[p1 + sss.SssSplitParams.threshold] = t0
			t0 = 8
			mem32[p1 + sss.SssSplitParams.num_shares] = t0
			addr.near @t0, sss_rand_5of8
			mem64[p1 + sss.SssSplitParams.rand_bytes] = t0
			t0 = 400
			mem64[p1 + sss.SssSplitParams.rand_len] = t0
			a0 = p1
			invoke sss.split
			if rv ~= 1 then
				a0 = 57
				invoke _exit_code
			end

			// Reconstruct 5-of-8 from subset {0, 2, 4, 6, 7} (x = 1, 3, 5, 7, 8)
			t0 = 5
			mem32[p2 + sss.SssCombineParams.num_shares] = t0
			t0 = 100
			mem64[p2 + sss.SssCombineParams.secret_len] = t0
			idx = 0
			while idx <u 5 do
				addr.near @t0, sss_sub_5of8
				t1 = mem8[t0 + idx]
				a2 = 101
				t1 *= a2
				addr_stack @a1, frame.shares
				a1 += t1

				t0 = idx
				a2 = 101
				t0 *= a2
				addr_stack @a0, frame.subset
				a0 += t0
				a2 = 101
				invoke _memcpy
				idx += 1
			end
			a0 = p2
			invoke sss.combine
			if rv ~= 1 then
				a0 = 58
				invoke _exit_code
			end
			addr_stack @a0, frame.rec
			addr.near @a1, sss_sec100
			a2 = 100
			invoke _memeq
			if rv ~= 1 then
				a0 = 59
				invoke _exit_code
			end

			// All runtime tests passed!
			a0 = 0
			invoke _exit_code
		end
	end

str_abc:
	byte "abc"
str_password:
	byte "password"
str_salt:
	byte "salt"
str_nacl:
	byte "NaCl"
str_pw_long:
	byte "passwordPASSWORDpassword"
str_salt_long:
	byte "saltSALTsaltSALTsaltSALTsaltSALTsalt"

// RFC 4226 / RFC 6238 ASCII test secrets ("12345678901234567890", 32B, 64B)
rfc_otp_key20:
	byte "12345678901234567890"
rfc_otp_key32:
	byte "12345678901234567890123456789012"
rfc_otp_key64:
	byte "1234567890123456789012345678901234567890123456789012345678901234"

align 8
rfc4226_exp:
	qword 755224, 287082, 359152, 969429, 338314, 254676, 287922, 162583, 399871, 520489

rfc6238_times:
	qword 59, 1111111109, 1111111111, 1234567890, 2000000000, 20000000000

rfc6238_sha1_exp:
	qword 94287082, 7081804, 14050471, 89005924, 69279037, 65353130

rfc6238_sha256_exp:
	qword 46119246, 68084774, 67062674, 91819424, 90698825, 77737706

rfc6238_sha512_exp:
	qword 90693936, 25091201, 99943326, 93441116, 38618901, 47863826

sss_subsets_3of5:
	byte 0, 1, 2
	byte 0, 1, 3
	byte 0, 1, 4
	byte 0, 2, 3
	byte 0, 2, 4
	byte 0, 3, 4
	byte 1, 2, 3
	byte 1, 2, 4
	byte 1, 3, 4
	byte 2, 3, 4

sss_sub_5of8:
	byte 0, 2, 4, 6, 7
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'

emit sha512.rodata
emit sha2_ext.rodata
emit scrypt.rodata
emit otp.rodata

emit sha256.text
emit sha512.text
emit sha2_ext.text
emit pbkdf2.text
emit scrypt.text
emit otp.text
emit sss.text

_text_end:
align 4096
_bss_start:
_mem_end = _bss_start + 1114112
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (SHA-224/512-224/512-256, PBKDF2-SHA256/512, RFC 7914 scrypt N=16 & N=1024/r=8/p=16, RFC 4226/6238 HOTP/TOTP, Shamir GF(2^8) 3-of-5 & 5-of-8)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (SHA-224/512-224/512-256, PBKDF2-SHA256/512, RFC 7914 scrypt N=16 & N=1024/r=8/p=16, RFC 4226/6238 HOTP/TOTP, Shamir GF(2^8) 3-of-5 & 5-of-8)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_kdf.sh"
