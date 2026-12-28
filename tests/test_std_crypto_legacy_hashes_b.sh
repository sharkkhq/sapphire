#!/usr/bin/env bash
# tests/test_std_crypto_legacy_hashes_b.sh — Dual-Arch Verification Suite for Legacy Hash Modules (Batch B)
# Modules: std/crypto/legacy/{ripemd,tiger,haval,gost94}.asm
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_legacy_hashes_b.XXXXXX 2>/dev/null || mktemp -d /tmp/test_legacy_hashes_b.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/legacy/ripemd.hydro
	std/crypto/legacy/tiger.hydro
	std/crypto/legacy/haval.hydro
	std/crypto/legacy/gost94.hydro
)

echo "=== 1. Warning Header, Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
for m in "${MODULES[@]}"; do
	if ! head -n 3 "$m" | grep -q 'WARNING: BROKEN / LEGACY CRYPTOGRAPHY'; then
		echo "FAIL: $m missing legacy crypto warning header"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\bimport\b'; then
		echo "FAIL: $m has unexpected imports"
		exit 1
	fi
done

cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/legacy/ripemd.hydro" as ripemd
import "std/crypto/legacy/tiger.hydro" as tiger
import "std/crypto/legacy/haval.hydro" as haval
import "std/crypto/legacy/gost94.hydro" as gost94
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: warning headers, 0-byte import on 4 ABIs, 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 4 modules passed direct 4-ABI check with 0 violated, 0 unproven, 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 4 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/crypto/legacy/ripemd.hydro" as ripemd
import "std/crypto/legacy/tiger.hydro" as tiger
import "std/crypto/legacy/haval.hydro" as haval
import "std/crypto/legacy/gost94.hydro" as gost94

org 0x400000

emit tiger.rodata
emit gost94.rodata
emit ripemd.text
emit tiger.text
emit haval.text
emit gost94.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: ripemd (22) + tiger (13) + haval (12) + gost94 (12) = 59
if [ "$(printf '%s\n' "$check_out" | grep -c '59 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '59 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 59/59 contracts PROVEN (236/236 across 4 targets) with 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 4 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/legacy/ripemd.hydro" as ripemd
import "std/crypto/legacy/tiger.hydro" as tiger
import "std/crypto/legacy/haval.hydro" as haval
import "std/crypto/legacy/gost94.hydro" as gost94

region text
export function check_ripemd_ffi(
	r128: *ripemd.Ripemd128Ctx,
	r160: *ripemd.Ripemd160Ctx,
	r256: *ripemd.Ripemd256Ctx,
	r320: *ripemd.Ripemd320Ctx,
	buf: *u8
): u32
	ripemd.init_128(r128)
	ripemd.update_128(r128, buf, 8)
	ripemd.finish_128(r128, buf)
	ripemd.hash_128(buf, 8, buf)

	ripemd.init_160(r160)
	ripemd.update_160(r160, buf, 8)
	ripemd.finish_160(r160, buf)
	ripemd.hash_160(buf, 8, buf)

	ripemd.init_256(r256)
	ripemd.update_256(r256, buf, 8)
	ripemd.finish_256(r256, buf)
	ripemd.hash_256(buf, 8, buf)

	ripemd.init_320(r320)
	ripemd.update_320(r320, buf, 8)
	ripemd.finish_320(r320, buf)
	ripemd.hash_320(buf, 8, buf)
	return 0
end

export function check_other_ffi(
	tctx: *tiger.TigerCtx,
	hctx: *haval.HavalCtx,
	hp: *const haval.HavalParams,
	gctx: *gost94.Gost94Ctx,
	buf: *u8
): bool
	tiger.init(tctx)
	tiger.update(tctx, buf, 8)
	tiger.finish_192(tctx, buf)
	tiger.finish_160(tctx, buf)
	tiger.finish_128(tctx, buf)
	tiger.finish_tiger2_192(tctx, buf)
	tiger.hash_192(buf, 8, buf)
	tiger.hash_160(buf, 8, buf)
	tiger.hash_128(buf, 8, buf)
	tiger.hash_tiger2_192(buf, 8, buf)

	local ok1: bool = haval.init(hctx, 5, 256)
	haval.update(hctx, buf, 8)
	haval.finish(hctx, buf)
	local ok2: bool = haval.hash(hp)
	haval.hash_128_3(buf, 8, buf)
	haval.hash_160_4(buf, 8, buf)
	haval.hash_192_4(buf, 8, buf)
	haval.hash_224_5(buf, 8, buf)
	haval.hash_256_5(buf, 8, buf)

	gost94.init_test(gctx)
	gost94.init_cryptopro(gctx)
	gost94.update(gctx, buf, 8)
	gost94.finish(gctx, buf)
	gost94.hash_test(buf, 8, buf)
	gost94.hash_cryptopro(buf, 8, buf)

	if ok1 then
		return ok2
	end
	return false
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 4 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Cross-Checking OpenSSL RIPEMD-160 & Generating Official Reference Vectors ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, subprocess

def hex_bytes(label, hexstr):
    data = bytes.fromhex(hexstr)
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

def raw_bytes(label, data: bytes):
    if len(data) == 0:
        return f"{label}:\n\tbyte 0\n"
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

# Cross-check RIPEMD-160 official vectors against OpenSSL
rmd160_vecs = [
    (b"", "9c1185a5c5e9fc54612808977ee8f548b2258d31"),
    (b"a", "0bdc9d2d256b3ee9daae347be6f4dc835a467ffe"),
    (b"abc", "8eb208f7e05d987a9b044a8e98c6b087f15a0bfc"),
    (b"message digest", "5d0689ef49d2fae572b881b123a85ffa21595f36"),
    (b"abcdefghijklmnopqrstuvwxyz", "f71c27109c692c1b56bbdceb5b9d2865b3708dbc"),
    (b"a" * 200, None),
]
for i, (msg, exp) in enumerate(rmd160_vecs):
    out = subprocess.check_output(
        ["openssl", "dgst", "-ripemd160", "-provider", "legacy", "-provider", "default"],
        input=msg,
    ).decode().strip().split()[-1]
    if exp is not None:
        assert out == exp, f"OpenSSL RIPEMD-160 mismatch on {msg!r}: {out} != {exp}"
    else:
        rmd160_vecs[i] = (msg, out)

out_parts = []
# Messages
out_parts.append(raw_bytes("msg_empty", b""))
out_parts.append(raw_bytes("msg_a", b"a"))
out_parts.append(raw_bytes("msg_abc", b"abc"))
out_parts.append(raw_bytes("msg_md", b"message digest"))
out_parts.append(raw_bytes("msg_az", b"abcdefghijklmnopqrstuvwxyz"))
out_parts.append(raw_bytes("msg_a200", b"a" * 200))
out_parts.append(raw_bytes("msg_tiger", b"Tiger"))
out_parts.append(raw_bytes("msg_alnum", b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+-"))
out_parts.append(raw_bytes("msg_haval", b"HAVAL"))
out_parts.append(raw_bytes("msg_digits", b"0123456789"))
out_parts.append(raw_bytes("msg_gost32", b"This is message, length=32 bytes"))
out_parts.append(raw_bytes("msg_gost50", b"Suppose the original message has length = 50 bytes"))

# RIPEMD-128 official vectors
out_parts.append(hex_bytes("exp_rmd128_empty", "cdf26213a150dc3ecb610f18f6b38b46"))
out_parts.append(hex_bytes("exp_rmd128_a",     "86be7afa339d0fc7cfc785e72f578d33"))
out_parts.append(hex_bytes("exp_rmd128_abc",   "c14a12199c66e4ba84636b0f69144c77"))
out_parts.append(hex_bytes("exp_rmd128_md",    "9e327b3d6e523062afc1132d7df9d1b8"))
out_parts.append(hex_bytes("exp_rmd128_az",    "fd2aa607f71dc8f510714922b371834e"))

# RIPEMD-160 official vectors (verified with OpenSSL)
out_parts.append(hex_bytes("exp_rmd160_empty", rmd160_vecs[0][1]))
out_parts.append(hex_bytes("exp_rmd160_a",     rmd160_vecs[1][1]))
out_parts.append(hex_bytes("exp_rmd160_abc",   rmd160_vecs[2][1]))
out_parts.append(hex_bytes("exp_rmd160_md",    rmd160_vecs[3][1]))
out_parts.append(hex_bytes("exp_rmd160_az",    rmd160_vecs[4][1]))
out_parts.append(hex_bytes("exp_rmd160_a200",  rmd160_vecs[5][1]))

# RIPEMD-256 official vectors
out_parts.append(hex_bytes("exp_rmd256_empty", "02ba4c4e5f8ecd1877fc52d64d30e37a2d9774fb1e5d026380ae0168e3c5522d"))
out_parts.append(hex_bytes("exp_rmd256_a",     "f9333e45d857f5d90a91bab70a1eba0cfb1be4b0783c9acfcd883a9134692925"))
out_parts.append(hex_bytes("exp_rmd256_abc",   "afbd6e228b9d8cbbcef5ca2d03e6dba10ac0bc7dcbe4680e1e42d2e975459b65"))
out_parts.append(hex_bytes("exp_rmd256_md",    "87e971759a1ce47a514d5c914c392c9018c7c46bc14465554afcdf54a5070c0e"))
out_parts.append(hex_bytes("exp_rmd256_az",    "649d3034751ea216776bf9a18acc81bc7896118a5197968782dd1fd97d8d5133"))

# RIPEMD-320 official vectors
out_parts.append(hex_bytes("exp_rmd320_empty", "22d65d5661536cdc75c1fdf5c6de7b41b9f27325ebc61e8557177d705a0ec880151c3a32a00899b8"))
out_parts.append(hex_bytes("exp_rmd320_a",     "ce78850638f92658a5a585097579926dda667a5716562cfcf6fbe77f63542f99b04705d6970dff5d"))
out_parts.append(hex_bytes("exp_rmd320_abc",   "de4c01b3054f8930a79d09ae738e92301e5a17085beffdc1b8d116713e74f82fa942d64cdbc4682d"))
out_parts.append(hex_bytes("exp_rmd320_md",    "3a8e28502ed45d422f68844f9dd316e7b98533fa3f2a91d29f84d425c88d6b4eff727df66a7c0197"))
out_parts.append(hex_bytes("exp_rmd320_az",    "cabdb1810b92470a2093aa6bce05952c28348cf43ff60841975166bb40ed234004b8824463e6b009"))

# Tiger & Tiger2 official vectors
out_parts.append(hex_bytes("exp_tiger_empty",  "3293ac630c13f0245f92bbb1766e16167a4e58492dde73f3"))
out_parts.append(hex_bytes("exp_tiger_abc",    "2aab1484e8c158f2bfb8c5ff41b57a525129131c957b5f93"))
out_parts.append(hex_bytes("exp_tiger_tiger",  "dd00230799f5009fec6debc838bb6a27df2b9d6f110c7937"))
out_parts.append(hex_bytes("exp_tiger_alnum",  "f71c8583902afb879edfe610f82c0d4786a3a534504486b5"))
out_parts.append(hex_bytes("exp_tiger2_empty", "4441be75f6018773c206c22745374b924aa8313fef919f41"))
out_parts.append(hex_bytes("exp_tiger2_abc",   "f68d7bc5af4b43a06e048d7829560d4a9415658bb0b1f3bf"))
out_parts.append(hex_bytes("exp_tiger2_tiger", "fe40798b8eb937fd977608930548d6a894c20b04cbef7a42"))
out_parts.append(hex_bytes("exp_tiger2_alnum", "159b380ab79294e0da19f16282ce6dce0f84d34f729dbea3"))

# HAVAL official vectors (3/4/5 passes x 128/160/192/224/256 bits)
out_parts.append(hex_bytes("exp_haval_128_3_empty",  "c68f39913f901f3ddf44c707357a7d70"))
out_parts.append(hex_bytes("exp_haval_128_3_a",      "0cd40739683e15f01ca5dbceef4059f1"))
out_parts.append(hex_bytes("exp_haval_128_3_haval",  "dc1f3c893d17cc4edd9ae94af76a0af0"))
out_parts.append(hex_bytes("exp_haval_128_3_digits", "d4be2164ef387d9f4d46ea8efb180cf5"))
out_parts.append(hex_bytes("exp_haval_128_3_az",     "dc502247fb3eb8376109eda32d361d82"))
out_parts.append(hex_bytes("exp_haval_160_3_empty",  "d353c3ae22a25401d257643836d7231a9a95f953"))
out_parts.append(hex_bytes("exp_haval_160_4_haval",  "221ba4dd206172f12c2eba3295fde08d25b2f982"))
out_parts.append(hex_bytes("exp_haval_192_4_empty",  "4a8372945afa55c7dead800311272523ca19d42ea47b72da"))
out_parts.append(hex_bytes("exp_haval_192_5_haval",  "794a896d1780b76e2767cc4011bad8885d5ce6bd835a71b8"))
out_parts.append(hex_bytes("exp_haval_224_5_empty",  "3a0513c03e754f557da758d35917ac9ae43854218f39e3ac87d1837e"))
out_parts.append(hex_bytes("exp_haval_224_4_digits", "b3bd7816e89baeecf5903b1b9bc672d9fd428e4633a699f81f841529"))
out_parts.append(hex_bytes("exp_haval_256_5_empty",  "be417bb4dd5cfb76c7126f4f8eeb1553a449039307b1a3cd451dbfdc0fbbe330"))
out_parts.append(hex_bytes("exp_haval_256_5_az",     "c9c7d8afa159fd9e965cb83ff5ee6f58aeda352c0eff005548153a61551c38ee"))

# GOST R 34.11-94 RFC 5831 Test & CryptoPro vectors
out_parts.append(hex_bytes("exp_gost_test_empty",   "ce85b99cc46752fffee35cab9a7b0278abb4c2d2055cff685af4912c49490f8d"))
out_parts.append(hex_bytes("exp_gost_test_32",      "b1c466d37519b82e8319819ff32595e047a28cb6f83eff1c6916a815a637fffa"))
out_parts.append(hex_bytes("exp_gost_test_50",      "471aba57a60a770d3a76130635c1fbea4ef14de51f78b4ae57dd893b62f55208"))
out_parts.append(hex_bytes("exp_gost_cpro_empty",   "981e5f3ca30c841487830f84fb433e13ac1101569b9c13584ac483234cd656c0"))
out_parts.append(hex_bytes("exp_gost_cpro_32",      "2cefc2f7b7bdc514e18ea57fa74ff357e7fa17d652c75f69cb1be7893ede48eb"))
out_parts.append(hex_bytes("exp_gost_cpro_50",      "c3730c5cbccacf915ac292676f21e8bd4ef75331d9405e5f1a61dc3130a65011"))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out_parts))
print("OpenSSL RIPEMD-160 cross-check PASSED; wrote vectors.inc")
PYEOF

echo "=== 6. Building & Running Dual-Arch Runtime Harness (x86_64 native + aarch64 QEMU) ==="
cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as sys
import "std/crypto/legacy/ripemd.hydro" as ripemd
import "std/crypto/legacy/tiger.hydro" as tiger
import "std/crypto/legacy/haval.hydro" as haval
import "std/crypto/legacy/gost94.hydro" as gost94

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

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

_check_eq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2, err @ abi.arg3
		let rv @ abi.ret0, s_err @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_err = err
			invoke _memeq
			if rv ~= 1 then
				pa = s_err
				invoke _exit_code
			end
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let outp @ abi.s0, ctxp @ abi.s1, pp @ abi.s2, t0 @ abi.t0

		frame locals(out_buf: u8[64], ctx_buf: u8[256], hparams: u8[32]), align 16
			addr_stack @outp, frame.out_buf
			addr_stack @ctxp, frame.ctx_buf
			addr_stack @pp, frame.hparams

			// ================================================================
			// 1. RIPEMD-128 (empty, "a", "abc", "message digest", "a..z")
			// ================================================================
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke ripemd.hash_128
			a0 = outp
			addr.near @a1, exp_rmd128_empty
			a2 = 16
			a3 = 10
			invoke _check_eq

			addr.near @a0, msg_a
			a1 = 1
			a2 = outp
			invoke ripemd.hash_128
			a0 = outp
			addr.near @a1, exp_rmd128_a
			a2 = 16
			a3 = 11
			invoke _check_eq

			addr.near @a0, msg_abc
			a1 = 3
			a2 = outp
			invoke ripemd.hash_128
			a0 = outp
			addr.near @a1, exp_rmd128_abc
			a2 = 16
			a3 = 12
			invoke _check_eq

			addr.near @a0, msg_md
			a1 = 14
			a2 = outp
			invoke ripemd.hash_128
			a0 = outp
			addr.near @a1, exp_rmd128_md
			a2 = 16
			a3 = 13
			invoke _check_eq

			addr.near @a0, msg_az
			a1 = 26
			a2 = outp
			invoke ripemd.hash_128
			a0 = outp
			addr.near @a1, exp_rmd128_az
			a2 = 16
			a3 = 14
			invoke _check_eq

			// ================================================================
			// 2. RIPEMD-160 (empty, "a", "abc", "message digest", "a..z", 200x'a' streaming)
			// ================================================================
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke ripemd.hash_160
			a0 = outp
			addr.near @a1, exp_rmd160_empty
			a2 = 20
			a3 = 20
			invoke _check_eq

			addr.near @a0, msg_a
			a1 = 1
			a2 = outp
			invoke ripemd.hash_160
			a0 = outp
			addr.near @a1, exp_rmd160_a
			a2 = 20
			a3 = 21
			invoke _check_eq

			addr.near @a0, msg_abc
			a1 = 3
			a2 = outp
			invoke ripemd.hash_160
			a0 = outp
			addr.near @a1, exp_rmd160_abc
			a2 = 20
			a3 = 22
			invoke _check_eq

			addr.near @a0, msg_md
			a1 = 14
			a2 = outp
			invoke ripemd.hash_160
			a0 = outp
			addr.near @a1, exp_rmd160_md
			a2 = 20
			a3 = 23
			invoke _check_eq

			addr.near @a0, msg_az
			a1 = 26
			a2 = outp
			invoke ripemd.hash_160
			a0 = outp
			addr.near @a1, exp_rmd160_az
			a2 = 20
			a3 = 24
			invoke _check_eq

			// Multi-block streaming RIPEMD-160 (37 + 100 + 63 = 200 bytes)
			a0 = ctxp
			invoke ripemd.init_160
			a0 = ctxp
			addr.near @a1, msg_a200
			a2 = 37
			invoke ripemd.update_160
			a0 = ctxp
			addr.near @a1, msg_a200
			a1 += 37
			a2 = 100
			invoke ripemd.update_160
			a0 = ctxp
			addr.near @a1, msg_a200
			a1 += 137
			a2 = 63
			invoke ripemd.update_160
			a0 = ctxp
			a1 = outp
			invoke ripemd.finish_160
			a0 = outp
			addr.near @a1, exp_rmd160_a200
			a2 = 20
			a3 = 25
			invoke _check_eq

			// ================================================================
			// 3. RIPEMD-256 (empty, "a", "abc", "message digest", "a..z")
			// ================================================================
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke ripemd.hash_256
			a0 = outp
			addr.near @a1, exp_rmd256_empty
			a2 = 32
			a3 = 30
			invoke _check_eq

			addr.near @a0, msg_a
			a1 = 1
			a2 = outp
			invoke ripemd.hash_256
			a0 = outp
			addr.near @a1, exp_rmd256_a
			a2 = 32
			a3 = 31
			invoke _check_eq

			addr.near @a0, msg_abc
			a1 = 3
			a2 = outp
			invoke ripemd.hash_256
			a0 = outp
			addr.near @a1, exp_rmd256_abc
			a2 = 32
			a3 = 32
			invoke _check_eq

			addr.near @a0, msg_md
			a1 = 14
			a2 = outp
			invoke ripemd.hash_256
			a0 = outp
			addr.near @a1, exp_rmd256_md
			a2 = 32
			a3 = 33
			invoke _check_eq

			addr.near @a0, msg_az
			a1 = 26
			a2 = outp
			invoke ripemd.hash_256
			a0 = outp
			addr.near @a1, exp_rmd256_az
			a2 = 32
			a3 = 34
			invoke _check_eq

			// ================================================================
			// 4. RIPEMD-320 (empty, "a", "abc", "message digest", "a..z")
			// ================================================================
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke ripemd.hash_320
			a0 = outp
			addr.near @a1, exp_rmd320_empty
			a2 = 40
			a3 = 40
			invoke _check_eq

			addr.near @a0, msg_a
			a1 = 1
			a2 = outp
			invoke ripemd.hash_320
			a0 = outp
			addr.near @a1, exp_rmd320_a
			a2 = 40
			a3 = 41
			invoke _check_eq

			addr.near @a0, msg_abc
			a1 = 3
			a2 = outp
			invoke ripemd.hash_320
			a0 = outp
			addr.near @a1, exp_rmd320_abc
			a2 = 40
			a3 = 42
			invoke _check_eq

			addr.near @a0, msg_md
			a1 = 14
			a2 = outp
			invoke ripemd.hash_320
			a0 = outp
			addr.near @a1, exp_rmd320_md
			a2 = 40
			a3 = 43
			invoke _check_eq

			addr.near @a0, msg_az
			a1 = 26
			a2 = outp
			invoke ripemd.hash_320
			a0 = outp
			addr.near @a1, exp_rmd320_az
			a2 = 40
			a3 = 44
			invoke _check_eq

			// ================================================================
			// 5. Tiger (192, 160, 128) & Tiger2 (192)
			// ================================================================
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke tiger.hash_192
			a0 = outp
			addr.near @a1, exp_tiger_empty
			a2 = 24
			a3 = 50
			invoke _check_eq

			addr.near @a0, msg_abc
			a1 = 3
			a2 = outp
			invoke tiger.hash_192
			a0 = outp
			addr.near @a1, exp_tiger_abc
			a2 = 24
			a3 = 51
			invoke _check_eq

			addr.near @a0, msg_tiger
			a1 = 5
			a2 = outp
			invoke tiger.hash_192
			a0 = outp
			addr.near @a1, exp_tiger_tiger
			a2 = 24
			a3 = 52
			invoke _check_eq

			// Multi-block streaming Tiger-192 on 64-byte alnum (29 + 35)
			a0 = ctxp
			invoke tiger.init
			a0 = ctxp
			addr.near @a1, msg_alnum
			a2 = 29
			invoke tiger.update
			a0 = ctxp
			addr.near @a1, msg_alnum
			a1 += 29
			a2 = 35
			invoke tiger.update
			a0 = ctxp
			a1 = outp
			invoke tiger.finish_192
			a0 = outp
			addr.near @a1, exp_tiger_alnum
			a2 = 24
			a3 = 53
			invoke _check_eq

			// Tiger-160 and Tiger-128
			addr.near @a0, msg_tiger
			a1 = 5
			a2 = outp
			invoke tiger.hash_160
			a0 = outp
			addr.near @a1, exp_tiger_tiger
			a2 = 20
			a3 = 54
			invoke _check_eq

			addr.near @a0, msg_tiger
			a1 = 5
			a2 = outp
			invoke tiger.hash_128
			a0 = outp
			addr.near @a1, exp_tiger_tiger
			a2 = 16
			a3 = 55
			invoke _check_eq

			// Tiger2-192
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke tiger.hash_tiger2_192
			a0 = outp
			addr.near @a1, exp_tiger2_empty
			a2 = 24
			a3 = 56
			invoke _check_eq

			addr.near @a0, msg_abc
			a1 = 3
			a2 = outp
			invoke tiger.hash_tiger2_192
			a0 = outp
			addr.near @a1, exp_tiger2_abc
			a2 = 24
			a3 = 57
			invoke _check_eq

			addr.near @a0, msg_tiger
			a1 = 5
			a2 = outp
			invoke tiger.hash_tiger2_192
			a0 = outp
			addr.near @a1, exp_tiger2_tiger
			a2 = 24
			a3 = 58
			invoke _check_eq

			addr.near @a0, msg_alnum
			a1 = 64
			a2 = outp
			invoke tiger.hash_tiger2_192
			a0 = outp
			addr.near @a1, exp_tiger2_alnum
			a2 = 24
			a3 = 59
			invoke _check_eq

			// ================================================================
			// 6. HAVAL (3/4/5 passes x 128/160/192/224/256 bits + negative bounds)
			// ================================================================
			// Negative test: invalid passes=2 -> false
			a0 = ctxp
			a1 = 2
			a2 = 256
			invoke haval.init
			if rv ~= 0 then
				a0 = 60
				invoke _exit_code
			end
			// Negative test: invalid digest_bits=112 -> false
			a0 = ctxp
			a1 = 3
			a2 = 112
			invoke haval.init
			if rv ~= 0 then
				a0 = 61
				invoke _exit_code
			end

			// HAVAL-128-3: "", "a", "HAVAL", "0123456789", "a..z"
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke haval.hash_128_3
			a0 = outp
			addr.near @a1, exp_haval_128_3_empty
			a2 = 16
			a3 = 62
			invoke _check_eq

			addr.near @a0, msg_a
			a1 = 1
			a2 = outp
			invoke haval.hash_128_3
			a0 = outp
			addr.near @a1, exp_haval_128_3_a
			a2 = 16
			a3 = 63
			invoke _check_eq

			addr.near @a0, msg_haval
			a1 = 5
			a2 = outp
			invoke haval.hash_128_3
			a0 = outp
			addr.near @a1, exp_haval_128_3_haval
			a2 = 16
			a3 = 64
			invoke _check_eq

			addr.near @a0, msg_digits
			a1 = 10
			a2 = outp
			invoke haval.hash_128_3
			a0 = outp
			addr.near @a1, exp_haval_128_3_digits
			a2 = 16
			a3 = 65
			invoke _check_eq

			addr.near @a0, msg_az
			a1 = 26
			a2 = outp
			invoke haval.hash_128_3
			a0 = outp
			addr.near @a1, exp_haval_128_3_az
			a2 = 16
			a3 = 66
			invoke _check_eq

			// HAVAL-160-3("") via HavalParams
			addr.near @t0, msg_empty
			mem64[pp + haval.HavalParams.data] = t0
			t0 = 0
			mem64[pp + haval.HavalParams.len] = t0
			mem64[pp + haval.HavalParams.out] = outp
			t0 = 3
			mem32[pp + haval.HavalParams.passes] = t0
			t0 = 160
			mem32[pp + haval.HavalParams.digest_bits] = t0
			a0 = pp
			invoke haval.hash
			if rv ~= 1 then
				a0 = 67
				invoke _exit_code
			end
			a0 = outp
			addr.near @a1, exp_haval_160_3_empty
			a2 = 20
			a3 = 68
			invoke _check_eq

			// HAVAL-160-4("HAVAL")
			addr.near @a0, msg_haval
			a1 = 5
			a2 = outp
			invoke haval.hash_160_4
			a0 = outp
			addr.near @a1, exp_haval_160_4_haval
			a2 = 20
			a3 = 69
			invoke _check_eq

			// HAVAL-192-4("")
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke haval.hash_192_4
			a0 = outp
			addr.near @a1, exp_haval_192_4_empty
			a2 = 24
			a3 = 70
			invoke _check_eq

			// HAVAL-192-5("HAVAL") via HavalParams
			addr.near @t0, msg_haval
			mem64[pp + haval.HavalParams.data] = t0
			t0 = 5
			mem64[pp + haval.HavalParams.len] = t0
			mem64[pp + haval.HavalParams.out] = outp
			t0 = 5
			mem32[pp + haval.HavalParams.passes] = t0
			t0 = 192
			mem32[pp + haval.HavalParams.digest_bits] = t0
			a0 = pp
			invoke haval.hash
			if rv ~= 1 then
				a0 = 71
				invoke _exit_code
			end
			a0 = outp
			addr.near @a1, exp_haval_192_5_haval
			a2 = 24
			a3 = 72
			invoke _check_eq

			// HAVAL-224-5("")
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke haval.hash_224_5
			a0 = outp
			addr.near @a1, exp_haval_224_5_empty
			a2 = 28
			a3 = 73
			invoke _check_eq

			// HAVAL-224-4("0123456789") via HavalParams
			addr.near @t0, msg_digits
			mem64[pp + haval.HavalParams.data] = t0
			t0 = 10
			mem64[pp + haval.HavalParams.len] = t0
			mem64[pp + haval.HavalParams.out] = outp
			t0 = 4
			mem32[pp + haval.HavalParams.passes] = t0
			t0 = 224
			mem32[pp + haval.HavalParams.digest_bits] = t0
			a0 = pp
			invoke haval.hash
			if rv ~= 1 then
				a0 = 74
				invoke _exit_code
			end
			a0 = outp
			addr.near @a1, exp_haval_224_4_digits
			a2 = 28
			a3 = 75
			invoke _check_eq

			// HAVAL-256-5("") & HAVAL-256-5("a..z")
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke haval.hash_256_5
			a0 = outp
			addr.near @a1, exp_haval_256_5_empty
			a2 = 32
			a3 = 76
			invoke _check_eq

			addr.near @a0, msg_az
			a1 = 26
			a2 = outp
			invoke haval.hash_256_5
			a0 = outp
			addr.near @a1, exp_haval_256_5_az
			a2 = 32
			a3 = 77
			invoke _check_eq

			// ================================================================
			// 7. GOST R 34.11-94 (RFC 5831 TestParamSet & CryptoProParamSet)
			// ================================================================
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke gost94.hash_test
			a0 = outp
			addr.near @a1, exp_gost_test_empty
			a2 = 32
			a3 = 80
			invoke _check_eq

			addr.near @a0, msg_gost32
			a1 = 32
			a2 = outp
			invoke gost94.hash_test
			a0 = outp
			addr.near @a1, exp_gost_test_32
			a2 = 32
			a3 = 81
			invoke _check_eq

			// Streaming GOST94 Test on 50-byte message (19 + 31)
			a0 = ctxp
			invoke gost94.init_test
			a0 = ctxp
			addr.near @a1, msg_gost50
			a2 = 19
			invoke gost94.update
			a0 = ctxp
			addr.near @a1, msg_gost50
			a1 += 19
			a2 = 31
			invoke gost94.update
			a0 = ctxp
			a1 = outp
			invoke gost94.finish
			a0 = outp
			addr.near @a1, exp_gost_test_50
			a2 = 32
			a3 = 82
			invoke _check_eq

			// CryptoProParamSet
			addr.near @a0, msg_empty
			a1 = 0
			a2 = outp
			invoke gost94.hash_cryptopro
			a0 = outp
			addr.near @a1, exp_gost_cpro_empty
			a2 = 32
			a3 = 83
			invoke _check_eq

			addr.near @a0, msg_gost32
			a1 = 32
			a2 = outp
			invoke gost94.hash_cryptopro
			a0 = outp
			addr.near @a1, exp_gost_cpro_32
			a2 = 32
			a3 = 84
			invoke _check_eq

			addr.near @a0, msg_gost50
			a1 = 50
			a2 = outp
			invoke gost94.hash_cryptopro
			a0 = outp
			addr.near @a1, exp_gost_cpro_50
			a2 = 32
			a3 = 85
			invoke _check_eq

			a0 = 0
			invoke _exit_code
		end
	end

emit tiger.rodata
emit gost94.rodata
emit ripemd.text
emit tiger.text
emit haval.text
emit gost94.text

align 16
EOF
cat "$TMP/vectors.inc" >> "$TMP/harness.asm"
printf "_text_end:\nalign 4096\n_mem_end:\n" >> "$TMP/harness.asm"

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$TMP/harness_x64"
echo "PASS: x86_64 native runtime — ALL RIPEMD-128/160/256/320, Tiger/Tiger2, HAVAL (3/4/5p x 128..256b), and GOST R 34.11-94 (Test & CryptoPro) vectors matched bit-for-bit!"

"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"
run_a64 "$TMP/harness_a64"
echo "PASS: aarch64 QEMU runtime — ALL RIPEMD-128/160/256/320, Tiger/Tiger2, HAVAL (3/4/5p x 128..256b), and GOST R 34.11-94 (Test & CryptoPro) vectors matched bit-for-bit!"

echo "=== ALL LEGACY HASHES BATCH B TESTS PASSED ==="
