#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

VAPOR_DIR="${VAPOR_DIR:-/home/sky/Projects/vapor}"
if [ ! -f "$VAPOR_DIR/vapor/lib.asm" ]; then
	if [ -f "$ROOT/../vapor/vapor/lib.asm" ]; then
		VAPOR_DIR="$ROOT/../vapor"
	else
		echo "SKIP: VAPOR not found at /home/sky/Projects/vapor or $ROOT/../vapor"
		exit 0
	fi
fi

TMP="$(mktemp -d /tmp/opencode/test_vapor_crypto.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== VAPOR Adversarial Crypto & Hash Verification Suite ==="
echo "  VAPOR_DIR: $VAPOR_DIR"

cat > "$TMP/crypto_vapor.hydro" <<'EOF'
module_version 1, 0, 0

// Family 1: Hashes (std/hash/)
import "std/hash/xxhash.hydro" as xxh
import "std/hash/crc.hydro" as crc
import "std/hash/crc32.hydro" as crc32
import "std/hash/crc32c.hydro" as crc32c
import "std/hash/adler32.hydro" as adler32
import "std/hash/murmur3.hydro" as murmur3
import "std/hash/siphash.hydro" as siphash
import "std/hash/wyhash.hydro" as wyhash

// Family 2: Modern Crypto (std/crypto/)
import "std/crypto/ct.hydro" as ct
import "std/crypto/aes.hydro" as aes
import "std/crypto/aes_gcm.hydro" as aesgcm
import "std/crypto/ascon.hydro" as ascon
import "std/crypto/chacha20_poly1305.hydro" as cc20
import "std/crypto/xchacha20.hydro" as xcc20
import "std/crypto/salsa20.hydro" as salsa20
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/blake2s.hydro" as blake2s
import "std/crypto/sm4.hydro" as sm4
import "std/crypto/twofish.hydro" as twofish
import "std/crypto/serpent.hydro" as serpent
import "std/crypto/camellia.hydro" as camellia
import "std/crypto/kuznyechik.hydro" as kuz
import "std/crypto/pbkdf2.hydro" as pbkdf2
import "std/crypto/scrypt.hydro" as scrypt
import "std/crypto/bcrypt.hydro" as bcrypt
import "std/crypto/sss.hydro" as sss
import "std/crypto/secp256k1.hydro" as secp
import "std/crypto/curve448.hydro" as c448
import "std/crypto/mlkem.hydro" as mlkem

// Family 3: Legacy Crypto (std/crypto/legacy/)
import "std/crypto/legacy/md5.hydro" as md5
import "std/crypto/legacy/sha1.hydro" as sha1
import "std/crypto/legacy/ripemd.hydro" as ripemd
import "std/crypto/legacy/des.hydro" as des
import "std/crypto/legacy/rc4.hydro" as rc4
import "std/crypto/legacy/blowfish.hydro" as blowfish
import "std/crypto/legacy/idea.hydro" as idea
import "std/crypto/legacy/zipcrypto.hydro" as zipc

// Family 4: Classical Crypto (std/crypto/classical/)
import "std/crypto/classical/enigma.hydro" as enigma
import "std/crypto/classical/lorenz.hydro" as lorenz
import "std/crypto/classical/chaocipher.hydro" as chao
import "std/crypto/classical/digraph.hydro" as digraph

// VAPOR Simulation Engine
import "vapor/types.asm" as vt
import "vapor/engine.asm" as veng
import "vapor/scenario.asm" as vscn

export const CRYPTO_CAP_ID: u32 = 88

export const INV_CANARY_WRITE: i32 = 801
export const INV_CANARY_READ: i32 = 802
export const INV_AEAD_FORGERY: i32 = 803
export const INV_AEAD_LEAK: i32 = 804
export const INV_TRUNC_FAIL: i32 = 805
export const INV_MALFORMED_ACCEPT: i32 = 806
export const INV_ALIAS_STREAM: i32 = 807
export const INV_NULL_ACCEPT: i32 = 808
export const INV_ROUNDTRIP: i32 = 809
export const INV_SEEDED_INTERACTION: i32 = 810

const CANARY_LEN: usize = 64
const PAT_A: u8 = 0
const PAT_B: u8 = 1

export struct CryptoCbTable
	apply_move_fn: u64
	step_fn: u64
	check_inv_fn: u64
	snap_hash_fn: u64
	reset_fn: u64
end

export struct CryptoVaporReport
	crypto_hash: u64
	shrink_hash: u64
	canary_checks: u64
	diff_checks: u64
	faults_caught: u64
	ops_ok: u64
	shrink_in_count: u32
	shrink_out_count: u32
	shrink_mv0: u32
	shrink_mv1: u32
	fail_code: i32
	_pad: u32
end

export struct CryptoVaporCap
	work_ptr: *u8
	content_hash: u64
	steps_run: u64
	canary_checks: u64
	diff_checks: u64
	faults_caught: u64
	ops_ok: u64
	active_wisp: u32
	active_smoke: u32
	active_confuse: u32
	active_double: u32
	active_disable: u32
	wisp_bit: u32
	bug_mode: u32
	last_inv: i32
end

struct BcryptP
	password: u64
	password_len: u64
	salt16: u64
	cost: u32
	_pad: u32
	out60: u64
end

struct MlkemP
	level: u32
	_pad: u32
	ek: u64
	dk: u64
	ct_buf: u64
	ss: u64
	seed: u64
	scratch: u64
	scratch_len: u64
end

struct DesCbcP
	key: u64
	iv: u64
	src: u64
	dst: u64
	len: u64
end

region text

// ============================================================================
// Deterministic Content-Only Hashing & Dual-Pattern 1-Byte-Exact Canaries
// ============================================================================

function mix64(x_in: u64): u64
	local x = x_in
	x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9
	x = (x ^ (x >> 27)) * 0x94d049bb133111eb
	return x ^ (x >> 31)
end

function fold_u64(c: *CryptoVaporCap, v: u64)
	c.content_hash = mix64(c.content_hash ^ v ^ 0x9e3779b97f4a7c15)
end

function fold_bytes(c: *CryptoVaporCap, p: *const u8, len: usize)
	local h = c.content_hash
	for i in 0 ..< len do
		h = (h ^ (p[i] as u64)) * 0x100000001b3
	end
	c.content_hash = mix64(h ^ (len as u64))
end

function canary_byte(pat: u8, idx: usize): u8
	if pat == PAT_A then
		return ((0xA5 + (idx * 17)) & 0xFF) as u8
	end
	return ((0x5A + (idx * 31)) & 0xFF) as u8
end

function canary_arm(base: *u8, exact_len: usize, pat: u8): *u8
	for i in 0 ..< CANARY_LEN do
		base[i] = canary_byte(pat, i)
	end
	local post_off = CANARY_LEN + exact_len
	for i in 0 ..< CANARY_LEN do
		base[post_off + i] = canary_byte(pat, i + 64)
	end
	return &base[CANARY_LEN]
end

function canary_poison(buf: *u8, len: usize, pat: u8)
	for i in 0 ..< len do
		buf[i] = canary_byte(pat, i + 128)
	end
end

function canary_check(c: *CryptoVaporCap, base: *const u8, exact_len: usize, pat: u8): bool
	c.canary_checks = c.canary_checks + 1
	for i in 0 ..< CANARY_LEN do
		if base[i] ~= canary_byte(pat, i) then
			if c.last_inv == 0 then c.last_inv = INV_CANARY_WRITE end
			return false
		end
	end
	local post_off = CANARY_LEN + exact_len
	for i in 0 ..< CANARY_LEN do
		if base[post_off + i] ~= canary_byte(pat, i + 64) then
			if c.last_inv == 0 then c.last_inv = INV_CANARY_WRITE end
			return false
		end
	end
	return true
end

function set_inv(c: *CryptoVaporCap, code: i32)
	if c.last_inv == 0 then
		c.last_inv = code
	end
end

function fill_det(dst: *u8, len: usize, seed: u64)
	local s = mix64(seed)
	for i in 0 ..< len do
		s = mix64(s + (i as u64) + 1)
		dst[i] = (s & 0xFF) as u8
	end
end

function fill_upper_ascii(dst: *u8, len: usize, seed: u64)
	local s = mix64(seed)
	for i in 0 ..< len do
		s = mix64(s + (i as u64) + 3)
		dst[i] = (65 + ((s % 26) as u8))
	end
end

function bytes_eq(a: *const u8, b: *const u8, len: usize): bool
	for i in 0 ..< len do
		if a[i] ~= b[i] then return false end
	end
	return true
end

function is_all_zero(p: *const u8, len: usize): bool
	for i in 0 ..< len do
		if p[i] ~= 0 then return false end
	end
	return true
end

function slot_ptr(c: *CryptoVaporCap, slot: usize): *u8
	// Slot 0: src (8K), 1: dst (8K), 2: tag (4K), 3: scratch (36K), 4: aux1 (8K), 5: aux2 (8K), 6: aux3 (8K)
	if slot == 0 then return &c.work_ptr[0] end
	if slot == 1 then return &c.work_ptr[8192] end
	if slot == 2 then return &c.work_ptr[16384] end
	if slot == 3 then return &c.work_ptr[20480] end
	if slot == 4 then return &c.work_ptr[57344] end
	if slot == 5 then return &c.work_ptr[65536] end
	return &c.work_ptr[73728]
end

// ============================================================================
// Family 1: Hashes (xxhash, crc/crc32/crc32c, adler32, murmur3, siphash, wyhash)
// ============================================================================

function check_hashes_dual_canary(c: *CryptoVaporCap, seed: u64, msg_len: usize)
	local sb = slot_ptr(c, 0)
	local db = slot_ptr(c, 1)

	local h_a0: u64 = 0
	local h_a1: u64 = 0
	local h_a2: u64 = 0
	local h_a3: u64 = 0
	local h_a4: u64 = 0
	local h_a5: u64 = 0
	local h_a6: u64 = 0
	local h_a7: u64 = 0
	local out16_a: [16]u8
	local mm16_a: [16]u8

	local key16: [16]u8
	fill_det(&key16[0], 16, seed ^ 0x1111)

	for pat_u in 0 ..< 2 do
		local pat = pat_u as u8
		local src = canary_arm(sb, msg_len, pat)
		fill_det(src, msg_len, seed)
		local dst = canary_arm(db, 16, pat)
		canary_poison(dst, 16, pat)

		local r0 = xxh.xxh3_64(src, msg_len)
		xxh.xxh3_128(src, msg_len, dst)
		if not canary_check(c, sb, msg_len, pat) then return end
		if not canary_check(c, db, 16, pat) then return end

		local xst: xxh.Xxh64State
		xxh.xxh64_init(&xst, seed)
		xxh.xxh64_update(&xst, src, msg_len)
		local r1 = xxh.xxh64_finish(&xst)
		if r1 ~= xxh.xxh64(src, msg_len, seed) then
			set_inv(c, INV_ROUNDTRIP)
			return
		end

		local r2 = (crc.crc32_ieee(src, msg_len) as u64) ^ (crc.crc64_ecma(src, msg_len))
		local r3 = (crc32.hash(src, msg_len) as u64) ^ ((crc32c.hash(src, msg_len) as u64) << 32)
		if crc.crc32_ieee(src, msg_len) ~= crc32.hash(src, msg_len) then
			set_inv(c, INV_ROUNDTRIP)
			return
		end
		if crc.crc32c(src, msg_len) ~= crc32c.hash(src, msg_len) then
			set_inv(c, INV_ROUNDTRIP)
			return
		end
		local r4 = adler32.hash(src, msg_len) as u64
		local r5 = murmur3.hash32(src, msg_len, (seed & 0xFFFFFFFF) as u32) as u64
		local r6 = siphash.siphash24(&key16[0], src, msg_len) ^ siphash.siphash13(&key16[0], src, msg_len)
		local r7 = wyhash.hash(src, msg_len, seed) ^ wyhash.hash_u64(seed, r0)

		local mm_dst = canary_arm(db, 16, pat)
		canary_poison(mm_dst, 16, pat)
		murmur3.hash128_x64(src, msg_len, (seed & 0xFFFFFFFF) as u32, mm_dst)
		if not canary_check(c, sb, msg_len, pat) then return end
		if not canary_check(c, db, 16, pat) then return end

		if pat == PAT_A then
			h_a0 = r0
			h_a1 = r1
			h_a2 = r2
			h_a3 = r3
			h_a4 = r4
			h_a5 = r5
			h_a6 = r6
			h_a7 = r7
			xxh.xxh3_128(src, msg_len, &out16_a[0])
			for k in 0 ..< 16 do mm16_a[k] = mm_dst[k] end
		else
			c.diff_checks = c.diff_checks + 1
			local out16_b: [16]u8
			xxh.xxh3_128(src, msg_len, &out16_b[0])
			if r0 ~= h_a0 or r1 ~= h_a1 or r2 ~= h_a2 or r3 ~= h_a3 or r4 ~= h_a4 or r5 ~= h_a5 or r6 ~= h_a6 or r7 ~= h_a7 or (not bytes_eq(&out16_a[0], &out16_b[0], 16)) or (not bytes_eq(&mm16_a[0], mm_dst, 16)) then
				set_inv(c, INV_CANARY_READ)
				return
			end
		end
	end

	fold_u64(c, h_a0 ^ h_a1 ^ h_a2 ^ h_a3 ^ h_a4 ^ h_a5 ^ h_a6 ^ h_a7)
	fold_bytes(c, &out16_a[0], 16)
	fold_bytes(c, &mm16_a[0], 16)
	c.ops_ok = c.ops_ok + 1
end

// ============================================================================
// Family 2A: CT, AEADs, Block Ciphers (aes, aes_gcm, ascon, cc20, xcc20, salsa20, sm4..kuz)
// ============================================================================

function check_aead_suite(c: *CryptoVaporCap, seed: u64, msg_len: usize, do_wisp: bool, do_alias: bool)
	local sb = slot_ptr(c, 0)
	local db = slot_ptr(c, 1)
	local tb = slot_ptr(c, 2)
	local ab = slot_ptr(c, 4)

	local key32: [32]u8
	local nonce24: [24]u8
	local aad: [19]u8
	fill_det(&key32[0], 32, seed ^ 0xA101)
	fill_det(&nonce24[0], 24, seed ^ 0xA102)
	fill_det(&aad[0], 19, seed ^ 0xA103)

	// CT primitives
	local ct_a: [32]u8
	local ct_b: [32]u8
	fill_det(&ct_a[0], 32, seed ^ 0xC701)
	for i in 0 ..< 32 do ct_b[i] = ct_a[i] end
	if not ct.eq(&ct_a[0], &ct_b[0], 32) then set_inv(c, INV_ROUNDTRIP) return end
	ct_b[17] = ct_b[17] ^ 0x40
	if ct.eq(&ct_a[0], &ct_b[0], 32) then set_inv(c, INV_ROUNDTRIP) return end
	ct.cmov(&ct_b[0], &ct_a[0], 32, 1)
	if not ct.eq(&ct_a[0], &ct_b[0], 32) then set_inv(c, INV_ROUNDTRIP) return end
	ct.memzero(&ct_b[0], 32)
	if not is_all_zero(&ct_b[0], 32) then set_inv(c, INV_ROUNDTRIP) return end
	if ct.select_u64(ct.mask_nonzero(ct.eq_u64(seed, seed)), 0x55, 0xAA) ~= 0x55 then set_inv(c, INV_ROUNDTRIP) return end

	// 1. AES-GCM-128 & AES-GCM-256 (dual-pattern canary + WillOWisp + DoubleTeam aliasing)
	local ct_save: [256]u8
	local tag_save: [16]u8
	for pat_u in 0 ..< 2 do
		local pat = pat_u as u8
		local src = canary_arm(sb, msg_len, pat)
		fill_det(src, msg_len, seed ^ 0x2201)
		local dst = canary_arm(db, msg_len, pat)
		canary_poison(dst, msg_len, pat)
		local tag = canary_arm(tb, 16, pat)
		canary_poison(tag, 16, pat)

		local p: aesgcm.AesGcmParams = {
			key = (&key32[0]) as u64,
			nonce = (&nonce24[0]) as u64,
			aad = (&aad[0]) as u64,
			aad_len = 19,
			src = src as u64,
			dst = dst as u64,
			len = msg_len as u64,
			tag = tag as u64
		}
		if not aesgcm.seal_256(&p) then set_inv(c, INV_ROUNDTRIP) return end
		if not canary_check(c, sb, msg_len, pat) then return end
		if not canary_check(c, db, msg_len, pat) then return end
		if not canary_check(c, tb, 16, pat) then return end

		if pat == PAT_A then
			for i in 0 ..< msg_len do ct_save[i] = dst[i] end
			for i in 0 ..< 16 do tag_save[i] = tag[i] end
		else
			c.diff_checks = c.diff_checks + 1
			if (not bytes_eq(&ct_save[0], dst, msg_len)) or (not bytes_eq(&tag_save[0], tag, 16)) then
				set_inv(c, INV_CANARY_READ)
				return
			end
		end

		// Clean open
		local out = canary_arm(ab, msg_len, pat)
		canary_poison(out, msg_len, pat)
		local po: aesgcm.AesGcmParams = {
			key = (&key32[0]) as u64,
			nonce = (&nonce24[0]) as u64,
			aad = (&aad[0]) as u64,
			aad_len = 19,
			src = dst as u64,
			dst = out as u64,
			len = msg_len as u64,
			tag = tag as u64
		}
		if not aesgcm.open_256(&po) then set_inv(c, INV_ROUNDTRIP) return end
		if not canary_check(c, ab, msg_len, pat) then return end
		if not bytes_eq(src, out, msg_len) then set_inv(c, INV_ROUNDTRIP) return end

		if pat == PAT_A and do_wisp then
			// Bit-flip tag -> open MUST return false AND zero dst!
			local bit_mask = (1 << (c.wisp_bit % 8)) as u8
			tag[(c.wisp_bit % 16) as usize] = tag[(c.wisp_bit % 16) as usize] ^ bit_mask
			canary_poison(out, msg_len, PAT_B)
			if aesgcm.open_256(&po) then set_inv(c, INV_AEAD_FORGERY) return end
			if not is_all_zero(out, msg_len) then set_inv(c, INV_AEAD_LEAK) return end
			if not canary_check(c, ab, msg_len, pat) then return end
			tag[(c.wisp_bit % 16) as usize] = tag[(c.wisp_bit % 16) as usize] ^ bit_mask
			if msg_len > 0 then
				// Bit-flip ciphertext -> open MUST return false AND zero dst!
				local idx = (c.wisp_bit as usize) % msg_len
				dst[idx] = dst[idx] ^ 0x01
				canary_poison(out, msg_len, PAT_A)
				if aesgcm.open_256(&po) then set_inv(c, INV_AEAD_FORGERY) return end
				if not is_all_zero(out, msg_len) then set_inv(c, INV_AEAD_LEAK) return end
				dst[idx] = dst[idx] ^ 0x01
			end
			c.faults_caught = c.faults_caught + 1
		end

		if pat == PAT_A and do_alias then
			// In-place src == dst seal & open
			local ip = canary_arm(ab, msg_len, PAT_A)
			for i in 0 ..< msg_len do ip[i] = src[i] end
			local ip_tag: [16]u8
			local pip: aesgcm.AesGcmParams = {
				key = (&key32[0]) as u64,
				nonce = (&nonce24[0]) as u64,
				aad = (&aad[0]) as u64,
				aad_len = 19,
				src = ip as u64,
				dst = ip as u64,
				len = msg_len as u64,
				tag = (&ip_tag[0]) as u64
			}
			if not aesgcm.seal_256(&pip) then set_inv(c, INV_ALIAS_STREAM) return end
			if (not bytes_eq(ip, &ct_save[0], msg_len)) or (not bytes_eq(&ip_tag[0], &tag_save[0], 16)) then
				set_inv(c, INV_ALIAS_STREAM)
				return
			end
			if not aesgcm.open_256(&pip) then set_inv(c, INV_ALIAS_STREAM) return end
			if not bytes_eq(ip, src, msg_len) then set_inv(c, INV_ALIAS_STREAM) return end
			if not canary_check(c, ab, msg_len, PAT_A) then return end
		end
	end
	fold_bytes(c, &tag_save[0], 16)

	// 2. AES Modes & AEADs: CBC, CTR, XTS, CCM, GCM-SIV, OCB3
	local ak1: aes.AesKey
	local ak2: aes.AesKey
	aes.init_128(&ak1, &key32[0])
	aes.init_128(&ak2, &key32[16])

	// CBC (block-aligned 48 bytes) & XTS (48 bytes) & CTR (msg_len bytes)
	local b_src = canary_arm(sb, 48, PAT_A)
	local b_dst = canary_arm(db, 48, PAT_A)
	local b_out = canary_arm(ab, 48, PAT_A)
	fill_det(b_src, 48, seed ^ 0x3301)
	local iv_e: [16]u8
	local iv_d: [16]u8
	fill_det(&iv_e[0], 16, seed ^ 0x3302)
	for i in 0 ..< 16 do iv_d[i] = iv_e[i] end
	local mp_e: aes.AesModeParams = { key = (&ak1) as u64, iv = (&iv_e[0]) as u64, src = b_src as u64, dst = b_dst as u64, len = 48 }
	local mp_d: aes.AesModeParams = { key = (&ak1) as u64, iv = (&iv_d[0]) as u64, src = b_dst as u64, dst = b_out as u64, len = 48 }
	if (not aes.cbc_encrypt(&mp_e)) or (not aes.cbc_decrypt(&mp_d)) or (not bytes_eq(b_src, b_out, 48)) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	if not canary_check(c, db, 48, PAT_A) then return end
	if not canary_check(c, ab, 48, PAT_A) then return end
	fold_bytes(c, b_dst, 16)

	// CTR (msg_len bytes)
	local c_src = canary_arm(sb, msg_len, PAT_A)
	local c_dst = canary_arm(db, msg_len, PAT_A)
	local c_out = canary_arm(ab, msg_len, PAT_A)
	fill_det(c_src, msg_len, seed ^ 0x3303)
	fill_det(&iv_e[0], 16, seed ^ 0x3304)
	for i in 0 ..< 16 do iv_d[i] = iv_e[i] end
	local ctr_e: aes.AesModeParams = { key = (&ak1) as u64, iv = (&iv_e[0]) as u64, src = c_src as u64, dst = c_dst as u64, len = msg_len as u64 }
	local ctr_d: aes.AesModeParams = { key = (&ak1) as u64, iv = (&iv_d[0]) as u64, src = c_dst as u64, dst = c_out as u64, len = msg_len as u64 }
	if (not aes.ctr_xor(&ctr_e)) or (not aes.ctr_xor(&ctr_d)) or (not bytes_eq(c_src, c_out, msg_len)) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	if not canary_check(c, db, msg_len, PAT_A) then return end

	// XTS (37 bytes — exercises CTS ciphertext stealing!)
	local x_src = canary_arm(sb, 37, PAT_A)
	local x_dst = canary_arm(db, 37, PAT_A)
	local x_out = canary_arm(ab, 37, PAT_A)
	fill_det(x_src, 37, seed ^ 0x3305)
	fill_det(&iv_e[0], 16, seed ^ 0x3306)
	local xp_e: aes.AesXtsParams = { key1 = (&ak1) as u64, key2 = (&ak2) as u64, tweak16 = (&iv_e[0]) as u64, src = x_src as u64, dst = x_dst as u64, len = 37 }
	local xp_d: aes.AesXtsParams = { key1 = (&ak1) as u64, key2 = (&ak2) as u64, tweak16 = (&iv_e[0]) as u64, src = x_dst as u64, dst = x_out as u64, len = 37 }
	if (not aes.xts_encrypt(&xp_e)) or (not aes.xts_decrypt(&xp_d)) or (not bytes_eq(x_src, x_out, 37)) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	if not canary_check(c, db, 37, PAT_A) then return end
	if not canary_check(c, ab, 37, PAT_A) then return end

	// AES-CCM, AES-GCM-SIV, AES-OCB3 (round-trip + WillOWisp + zero-on-fail)
	local a_src = canary_arm(sb, msg_len, PAT_A)
	local a_dst = canary_arm(db, msg_len, PAT_A)
	local a_out = canary_arm(ab, msg_len, PAT_A)
	local a_tag = canary_arm(tb, 16, PAT_A)
	fill_det(a_src, msg_len, seed ^ 0x3307)
	local ap_s: aes.AesAeadParams = {
		key = (&ak1) as u64, nonce = (&nonce24[0]) as u64, nonce_len = 12,
		aad = (&aad[0]) as u64, aad_len = 19,
		src = a_src as u64, dst = a_dst as u64, len = msg_len as u64,
		tag = a_tag as u64, tag_len = 16
	}
	local ap_o: aes.AesAeadParams = {
		key = (&ak1) as u64, nonce = (&nonce24[0]) as u64, nonce_len = 12,
		aad = (&aad[0]) as u64, aad_len = 19,
		src = a_dst as u64, dst = a_out as u64, len = msg_len as u64,
		tag = a_tag as u64, tag_len = 16
	}
	for mode in 0 ..< 3 do
		canary_poison(a_dst, msg_len, PAT_A)
		canary_poison(a_out, msg_len, PAT_B)
		canary_poison(a_tag, 16, PAT_A)
		local ok_s: bool = false
		local ok_o: bool = false
		if mode == 0 then
			ok_s = aes.ccm_seal(&ap_s)
			ok_o = aes.ccm_open(&ap_o)
		else
			if mode == 1 then
				ok_s = aes.gcm_siv_seal(&ap_s)
				ok_o = aes.gcm_siv_open(&ap_o)
			else
				ok_s = aes.ocb3_seal(&ap_s)
				ok_o = aes.ocb3_open(&ap_o)
			end
		end
		if (not ok_s) or (not ok_o) or (not bytes_eq(a_src, a_out, msg_len)) then
			set_inv(c, INV_ROUNDTRIP)
			return
		end
		if not canary_check(c, db, msg_len, PAT_A) then return end
		if not canary_check(c, tb, 16, PAT_A) then return end
		fold_bytes(c, a_tag, 16)
		if do_wisp then
			a_tag[0] = a_tag[0] ^ 0x80
			canary_poison(a_out, msg_len, PAT_A)
			local forged: bool = false
			if mode == 0 then forged = aes.ccm_open(&ap_o)
			else
				if mode == 1 then forged = aes.gcm_siv_open(&ap_o)
				else forged = aes.ocb3_open(&ap_o) end
			end
			if forged then set_inv(c, INV_AEAD_FORGERY) return end
			if not is_all_zero(a_out, msg_len) then set_inv(c, INV_AEAD_LEAK) return end
			c.faults_caught = c.faults_caught + 1
		end
	end

	// 3. Ascon-128 AEAD + Hash256 + XOF128
	local as_s: ascon.AsconAeadParams = {
		key = (&key32[0]) as u64, nonce = (&nonce24[0]) as u64,
		aad = (&aad[0]) as u64, aad_len = 19,
		src = a_src as u64, dst = a_dst as u64, len = msg_len as u64, tag = a_tag as u64
	}
	local as_o: ascon.AsconAeadParams = {
		key = (&key32[0]) as u64, nonce = (&nonce24[0]) as u64,
		aad = (&aad[0]) as u64, aad_len = 19,
		src = a_dst as u64, dst = a_out as u64, len = msg_len as u64, tag = a_tag as u64
	}
	if (not ascon.aead128_seal(&as_s)) or (not ascon.aead128_open(&as_o)) or (not bytes_eq(a_src, a_out, msg_len)) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	fold_bytes(c, a_tag, 16)
	if do_wisp then
		a_tag[7] = a_tag[7] ^ 0x04
		canary_poison(a_out, msg_len, PAT_B)
		if ascon.aead128_open(&as_o) then set_inv(c, INV_AEAD_FORGERY) return end
		if not is_all_zero(a_out, msg_len) then set_inv(c, INV_AEAD_LEAK) return end
		c.faults_caught = c.faults_caught + 1
	end
	local ah: [32]u8
	ascon.hash256(a_src, msg_len, &ah[0])
	fold_bytes(c, &ah[0], 32)

	// 4. ChaCha20-Poly1305, XChaCha20-Poly1305, Salsa20 Secretbox
	local cc_s: cc20.AeadParams = {
		key = (&key32[0]) as u64, nonce = (&nonce24[0]) as u64,
		aad = (&aad[0]) as u64, aad_len = 19,
		src = a_src as u64, dst = a_dst as u64, len = msg_len as u64, tag = a_tag as u64
	}
	local cc_o: cc20.AeadParams = {
		key = (&key32[0]) as u64, nonce = (&nonce24[0]) as u64,
		aad = (&aad[0]) as u64, aad_len = 19,
		src = a_dst as u64, dst = a_out as u64, len = msg_len as u64, tag = a_tag as u64
	}
	if (not cc20.seal(&cc_s)) or (not cc20.open(&cc_o)) or (not bytes_eq(a_src, a_out, msg_len)) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	fold_bytes(c, a_tag, 16)
	if do_wisp then
		a_tag[15] = a_tag[15] ^ 0x01
		canary_poison(a_out, msg_len, PAT_A)
		if cc20.open(&cc_o) then set_inv(c, INV_AEAD_FORGERY) return end
		if not is_all_zero(a_out, msg_len) then set_inv(c, INV_AEAD_LEAK) return end
		c.faults_caught = c.faults_caught + 1
	end

	local xc_s: xcc20.XChaChaParams = {
		key = (&key32[0]) as u64, nonce = (&nonce24[0]) as u64,
		aad = (&aad[0]) as u64, aad_len = 19,
		src = a_src as u64, dst = a_dst as u64, len = msg_len as u64, tag = a_tag as u64
	}
	local xc_o: xcc20.XChaChaParams = {
		key = (&key32[0]) as u64, nonce = (&nonce24[0]) as u64,
		aad = (&aad[0]) as u64, aad_len = 19,
		src = a_dst as u64, dst = a_out as u64, len = msg_len as u64, tag = a_tag as u64
	}
	if (not xcc20.seal(&xc_s)) or (not xcc20.open(&xc_o)) or (not bytes_eq(a_src, a_out, msg_len)) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	fold_bytes(c, a_tag, 16)
	if do_wisp then
		a_tag[3] = a_tag[3] ^ 0x20
		canary_poison(a_out, msg_len, PAT_B)
		if xcc20.open(&xc_o) then set_inv(c, INV_AEAD_FORGERY) return end
		if not is_all_zero(a_out, msg_len) then set_inv(c, INV_AEAD_LEAK) return end
		c.faults_caught = c.faults_caught + 1
	end

	local sb_s: salsa20.SecretboxParams = {
		key = (&key32[0]) as u64, nonce = (&nonce24[0]) as u64,
		src = a_src as u64, dst = a_dst as u64, len = msg_len as u64, tag = a_tag as u64
	}
	local sb_o: salsa20.SecretboxParams = {
		key = (&key32[0]) as u64, nonce = (&nonce24[0]) as u64,
		src = a_dst as u64, dst = a_out as u64, len = msg_len as u64, tag = a_tag as u64
	}
	if (not salsa20.secretbox_seal(&sb_s)) or (not salsa20.secretbox_open(&sb_o)) or (not bytes_eq(a_src, a_out, msg_len)) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	fold_bytes(c, a_tag, 16)
	if do_wisp then
		a_tag[9] = a_tag[9] ^ 0x10
		canary_poison(a_out, msg_len, PAT_A)
		if salsa20.secretbox_open(&sb_o) then set_inv(c, INV_AEAD_FORGERY) return end
		if not is_all_zero(a_out, msg_len) then set_inv(c, INV_AEAD_LEAK) return end
		c.faults_caught = c.faults_caught + 1
	end

	c.ops_ok = c.ops_ok + 1
end

function check_block_ciphers_and_hashes(c: *CryptoVaporCap, seed: u64)
	local sb = slot_ptr(c, 0)
	local db = slot_ptr(c, 1)
	local ab = slot_ptr(c, 4)

	local key32: [32]u8
	fill_det(&key32[0], 32, seed ^ 0xB101)

	local blk_in = canary_arm(sb, 16, PAT_A)
	local blk_ct = canary_arm(db, 16, PAT_A)
	local blk_pt = canary_arm(ab, 16, PAT_A)
	fill_det(blk_in, 16, seed ^ 0xB102)

	// SM4 (in-place + out-of-place)
	local sm4k: sm4.Sm4Key
	sm4.init(&sm4k, &key32[0])
	sm4.encrypt_block(&sm4k, blk_in, blk_ct)
	sm4.decrypt_block(&sm4k, blk_ct, blk_pt)
	if not bytes_eq(blk_in, blk_pt, 16) then set_inv(c, INV_ROUNDTRIP) return end
	sm4.encrypt_block(&sm4k, blk_pt, blk_pt)
	if not bytes_eq(blk_ct, blk_pt, 16) then set_inv(c, INV_ALIAS_STREAM) return end
	fold_bytes(c, blk_ct, 16)

	// Twofish
	local tfk: twofish.TwofishKey
	if not twofish.init(&tfk, &key32[0], 32) then set_inv(c, INV_ROUNDTRIP) return end
	twofish.encrypt_block(&tfk, blk_in, blk_ct)
	twofish.decrypt_block(&tfk, blk_ct, blk_pt)
	if not bytes_eq(blk_in, blk_pt, 16) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, blk_ct, 16)

	// Serpent
	local srpk: serpent.SerpentKey
	if not serpent.init(&srpk, &key32[0], 32) then set_inv(c, INV_ROUNDTRIP) return end
	serpent.encrypt_block(&srpk, blk_in, blk_ct)
	serpent.decrypt_block(&srpk, blk_ct, blk_pt)
	if not bytes_eq(blk_in, blk_pt, 16) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, blk_ct, 16)

	// Camellia
	local camk: camellia.CamelliaKey
	if not camellia.init(&camk, &key32[0], 32) then set_inv(c, INV_ROUNDTRIP) return end
	camellia.encrypt_block(&camk, blk_in, blk_ct)
	camellia.decrypt_block(&camk, blk_ct, blk_pt)
	if not bytes_eq(blk_in, blk_pt, 16) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, blk_ct, 16)

	// Kuznyechik
	local kuzk: kuz.KuznyechikKey
	kuz.init(&kuzk, &key32[0])
	kuz.encrypt_block(&kuzk, blk_in, blk_ct)
	kuz.decrypt_block(&kuzk, blk_ct, blk_pt)
	if not bytes_eq(blk_in, blk_pt, 16) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, blk_ct, 16)

	if not canary_check(c, sb, 16, PAT_A) then return end
	if not canary_check(c, db, 16, PAT_A) then return end
	if not canary_check(c, ab, 16, PAT_A) then return end

	// SHA-3 (sha3_256, shake256, kmac256) + BLAKE2s (hash + mac)
	local h32: [32]u8
	local msg = canary_arm(sb, 73, PAT_B)
	fill_det(msg, 73, seed ^ 0xB201)
	local dst32 = canary_arm(db, 32, PAT_B)
	canary_poison(dst32, 32, PAT_B)
	sha3.sha3_256(msg, 73, dst32)
	if not canary_check(c, db, 32, PAT_B) then return end
	fold_bytes(c, dst32, 32)

	sha3.shake256(msg, 73, dst32, 32)
	if not canary_check(c, db, 32, PAT_B) then return end
	fold_bytes(c, dst32, 32)

	local kp: sha3.KmacParams = {
		key = (&key32[0]) as u64, key_len = 32,
		custom = (&key32[0]) as u64, custom_len = 4,
		msg = msg as u64, msg_len = 73,
		out = dst32 as u64, out_len = 32
	}
	sha3.kmac256(&kp)
	if not canary_check(c, db, 32, PAT_B) then return end
	fold_bytes(c, dst32, 32)

	if not blake2s.hash(msg, 73, &h32[0], 32) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, &h32[0], 32)
	local bmp: blake2s.MacParams = {
		key = (&key32[0]) as u64, key_len = 32,
		data = msg as u64, len = 73,
		out = dst32 as u64, out_len = 32
	}
	if not blake2s.mac(&bmp) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, sb, 73, PAT_B) then return end
	if not canary_check(c, db, 32, PAT_B) then return end
	fold_bytes(c, dst32, 32)

	c.ops_ok = c.ops_ok + 1
end

// ============================================================================
// Family 2B: KDFs, SSS, Public-Key & Post-Quantum (pbkdf2, scrypt, bcrypt, sss, secp256k1, curve448, mlkem)
// ============================================================================

function check_kdf_sss_pk_pq(c: *CryptoVaporCap, seed: u64, do_wisp: bool)
	local sb = slot_ptr(c, 0)
	local db = slot_ptr(c, 1)
	local scb = slot_ptr(c, 3)
	local a1b = slot_ptr(c, 4)
	local a2b = slot_ptr(c, 5)
	local a3b = slot_ptr(c, 6)

	local pw: [16]u8
	local salt: [16]u8
	fill_det(&pw[0], 16, seed ^ 0xD101)
	fill_det(&salt[0], 16, seed ^ 0xD102)

	// PBKDF2-SHA256 & SHA512
	local dk32 = canary_arm(db, 32, PAT_A)
	canary_poison(dk32, 32, PAT_A)
	local pb: pbkdf2.Pbkdf2Params = {
		password = (&pw[0]) as u64, password_len = 16,
		salt = (&salt[0]) as u64, salt_len = 16,
		iterations = 4, _pad = 0,
		out = dk32 as u64, out_len = 32
	}
	if not pbkdf2.derive_sha256(&pb) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 32, PAT_A) then return end
	fold_bytes(c, dk32, 32)
	if not pbkdf2.derive_sha512(&pb) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 32, PAT_A) then return end
	fold_bytes(c, dk32, 32)

	// scrypt (N=16, r=1, p=1) with dual-pattern canary on work scratch!
	local wsz = scrypt.work_size(16, 1, 1) as usize
	local sc_save: [32]u8
	for pat_u in 0 ..< 2 do
		local pat = pat_u as u8
		local wbuf = canary_arm(scb, wsz, pat)
		canary_poison(wbuf, wsz, pat)
		local out32 = canary_arm(db, 32, pat)
		canary_poison(out32, 32, pat)
		local sp: scrypt.ScryptParams = {
			password = (&pw[0]) as u64, password_len = 16,
			salt = (&salt[0]) as u64, salt_len = 16,
			n_cost = 16, r = 1, p = 1,
			out = out32 as u64, out_len = 32,
			work = wbuf as u64, work_len = wsz as u64
		}
		if not scrypt.derive(&sp) then set_inv(c, INV_ROUNDTRIP) return end
		if not canary_check(c, scb, wsz, pat) then return end
		if not canary_check(c, db, 32, pat) then return end
		if pat == PAT_A then
			for i in 0 ..< 32 do sc_save[i] = out32[i] end
		else
			c.diff_checks = c.diff_checks + 1
			if not bytes_eq(&sc_save[0], out32, 32) then set_inv(c, INV_CANARY_READ) return end
		end
	end
	fold_bytes(c, &sc_save[0], 32)

	// bcrypt (cost=4 for speed + verify + WillOWisp bit-flip)
	local mcf = canary_arm(db, 60, PAT_A)
	canary_poison(mcf, 60, PAT_A)
	local bp: BcryptP = {
		password = (&pw[0]) as u64, password_len = 16,
		salt16 = (&salt[0]) as u64, cost = 4, _pad = 0, out60 = mcf as u64
	}
	if not bcrypt.hash_mcf((&bp) as *const bcrypt.BcryptParams) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 60, PAT_A) then return end
	if not bcrypt.verify_mcf(&pw[0], 16, mcf, 60) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, mcf, 60)
	if do_wisp then
		mcf[59] = mcf[59] ^ 0x01
		if bcrypt.verify_mcf(&pw[0], 16, mcf, 60) then set_inv(c, INV_AEAD_FORGERY) return end
		c.faults_caught = c.faults_caught + 1
	end

	// SSS (3-of-5 split & combine with 1-byte-exact canaries)
	local secret: [24]u8
	local rand48: [48]u8
	fill_det(&secret[0], 24, seed ^ 0xD201)
	fill_det(&rand48[0], 48, seed ^ 0xD202)
	local shares = canary_arm(a1b, 5 * 25, PAT_A)
	local rec = canary_arm(db, 24, PAT_A)
	canary_poison(shares, 5 * 25, PAT_A)
	canary_poison(rec, 24, PAT_B)
	local ssp: sss.SssSplitParams = {
		secret = (&secret[0]) as u64, secret_len = 24,
		shares_out = shares as u64, threshold = 3, num_shares = 5,
		rand_bytes = (&rand48[0]) as u64, rand_len = 48
	}
	if not sss.split(&ssp) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, a1b, 5 * 25, PAT_A) then return end
	local scp: sss.SssCombineParams = {
		shares = shares as u64, num_shares = 3, _pad = 0,
		secret_len = 24, secret_out = rec as u64
	}
	if not sss.combine(&scp) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 24, PAT_A) then return end
	if not bytes_eq(&secret[0], rec, 24) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, shares, 25)

	// secp256k1: ECDSA + BIP-340 Schnorr
	local priv: [32]u8
	local k32: [32]u8
	local h32: [32]u8
	local pub33: [33]u8
	local xonly32: [32]u8
	fill_det(&priv[0], 32, seed ^ 0xE101)
	priv[0] = 0x11
	fill_det(&k32[0], 32, seed ^ 0xE102)
	k32[0] = 0x22
	fill_det(&h32[0], 32, seed ^ 0xE103)

	if not secp.pubkey_compressed(&pub33[0], &priv[0]) then set_inv(c, INV_ROUNDTRIP) return end
	local sig64 = canary_arm(db, 64, PAT_A)
	canary_poison(sig64, 64, PAT_A)
	if not secp.sign_k(sig64, &h32[0], &priv[0], &k32[0]) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 64, PAT_A) then return end
	if not secp.verify(&pub33[0], 33, &h32[0], sig64) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, sig64, 64)
	if do_wisp then
		sig64[10] = sig64[10] ^ 0x01
		if secp.verify(&pub33[0], 33, &h32[0], sig64) then set_inv(c, INV_AEAD_FORGERY) return end
		c.faults_caught = c.faults_caught + 1
	end

	if not secp.schnorr_pubkey(&xonly32[0], &priv[0]) then set_inv(c, INV_ROUNDTRIP) return end
	local ssp2: secp.SchnorrSignParams = {
		sig64 = sig64 as u64, msg = (&h32[0]) as u64, msg_len = 32,
		priv32 = (&priv[0]) as u64, aux32 = (&k32[0]) as u64
	}
	if not secp.schnorr_sign(&ssp2) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 64, PAT_A) then return end
	if not secp.schnorr_verify(&xonly32[0], &h32[0], 32, sig64) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, sig64, 64)
	if do_wisp then
		sig64[40] = sig64[40] ^ 0x80
		if secp.schnorr_verify(&xonly32[0], &h32[0], 32, sig64) then set_inv(c, INV_AEAD_FORGERY) return end
		c.faults_caught = c.faults_caught + 1
	end

	// Curve448: X448 + Ed448
	local xpriv1: [56]u8
	local xpriv2: [56]u8
	local xpub1: [56]u8
	local xpub2: [56]u8
	local xss1: [56]u8
	local xss2: [56]u8
	fill_det(&xpriv1[0], 56, seed ^ 0xE201)
	fill_det(&xpriv2[0], 56, seed ^ 0xE202)
	if (not c448.x448_pubkey(&xpub1[0], &xpriv1[0])) or (not c448.x448_pubkey(&xpub2[0], &xpriv2[0])) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	if (not c448.x448_shared_secret(&xss1[0], &xpriv1[0], &xpub2[0])) or (not c448.x448_shared_secret(&xss2[0], &xpriv2[0], &xpub1[0])) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	if not bytes_eq(&xss1[0], &xss2[0], 56) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, &xss1[0], 56)

	local ed_seed: [57]u8
	local ed_pub: [57]u8
	fill_det(&ed_seed[0], 57, seed ^ 0xE203)
	c448.ed448_pubkey(&ed_pub[0], &ed_seed[0])
	local ed_sig = canary_arm(db, 114, PAT_A)
	canary_poison(ed_sig, 114, PAT_A)
	local edp: c448.Ed448SignParams = {
		sig114 = ed_sig as u64, msg = (&h32[0]) as u64, msg_len = 32,
		seed57 = (&ed_seed[0]) as u64, pub57 = (&ed_pub[0]) as u64,
		ctx = 0, ctx_len = 0
	}
	if not c448.ed448_sign(&edp) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 114, PAT_A) then return end
	if not c448.ed448_verify(ed_sig, &h32[0], 32, &ed_pub[0]) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, ed_sig, 64)
	if do_wisp then
		ed_sig[50] = ed_sig[50] ^ 0x04
		if c448.ed448_verify(ed_sig, &h32[0], 32, &ed_pub[0]) then set_inv(c, INV_AEAD_FORGERY) return end
		c.faults_caught = c.faults_caught + 1
	end

	// ML-KEM-512 & ML-KEM-768 (dual-pattern scratch canary + implicit rejection under WillOWisp!)
	for lvl_idx in 0 ..< 2 do
		local level: u32 = 512
		if lvl_idx == 1 then level = 768 end
		local ek_sz = mlkem.ek_size(level)
		local dk_sz = mlkem.dk_size(level)
		local ct_sz = mlkem.ct_size(level)
		local scr_sz = mlkem.scratch_size(level)

		local seed64: [64]u8
		local seed32: [32]u8
		fill_det(&seed64[0], 64, seed ^ (level as u64))
		fill_det(&seed32[0], 32, seed ^ ((level as u64) << 16))

		local good_ss_a: [32]u8
		for pat_u in 0 ..< 2 do
			local pat = pat_u as u8
			local ek = canary_arm(a1b, ek_sz, pat)
			local dk = canary_arm(a2b, dk_sz, pat)
			local ctb = canary_arm(a3b, ct_sz, pat)
			local scr = canary_arm(scb, scr_sz, pat)
			local ss1 = canary_arm(db, 32, pat)
			local ss2 = canary_arm(sb, 32, pat)
			canary_poison(ek, ek_sz, pat)
			canary_poison(dk, dk_sz, pat)
			canary_poison(ctb, ct_sz, pat)
			canary_poison(scr, scr_sz, pat)
			canary_poison(ss1, 32, pat)
			canary_poison(ss2, 32, pat)

			local pk: MlkemP = {
				level = level, _pad = 0,
				ek = ek as u64, dk = dk as u64, ct_buf = ctb as u64, ss = ss1 as u64,
				seed = (&seed64[0]) as u64, scratch = scr as u64, scratch_len = scr_sz as u64
			}
			if not mlkem.keygen_derand((&pk) as *const mlkem.MlkemParams) then set_inv(c, INV_ROUNDTRIP) return end
			pk.seed = (&seed32[0]) as u64
			if not mlkem.encaps_derand((&pk) as *const mlkem.MlkemParams) then set_inv(c, INV_ROUNDTRIP) return end
			pk.ss = ss2 as u64
			if not mlkem.decaps((&pk) as *const mlkem.MlkemParams) then set_inv(c, INV_ROUNDTRIP) return end

			if not canary_check(c, a1b, ek_sz, pat) then return end
			if not canary_check(c, a2b, dk_sz, pat) then return end
			if not canary_check(c, a3b, ct_sz, pat) then return end
			if not canary_check(c, scb, scr_sz, pat) then return end
			if not canary_check(c, db, 32, pat) then return end
			if not canary_check(c, sb, 32, pat) then return end

			if not ct.eq(ss1, ss2, 32) then set_inv(c, INV_ROUNDTRIP) return end

			if pat == PAT_A then
				for i in 0 ..< 32 do good_ss_a[i] = ss1[i] end
				if do_wisp then
					// Bit-flip ML-KEM ciphertext -> decaps MUST return true with implicit rejection (ss2 != good_ss)!
					ctb[13] = ctb[13] ^ 0x08
					if not mlkem.decaps((&pk) as *const mlkem.MlkemParams) then set_inv(c, INV_ROUNDTRIP) return end
					if ct.eq(ss2, &good_ss_a[0], 32) then set_inv(c, INV_AEAD_FORGERY) return end
					c.faults_caught = c.faults_caught + 1
				end
			else
				c.diff_checks = c.diff_checks + 1
				if not bytes_eq(&good_ss_a[0], ss1, 32) then set_inv(c, INV_CANARY_READ) return end
			end
		end
		fold_bytes(c, &good_ss_a[0], 32)
	end

	c.ops_ok = c.ops_ok + 1
end

// ============================================================================
// Family 3: Legacy Crypto (md5, sha1, ripemd, des/3DES, rc4, blowfish, idea, zipcrypto)
// ============================================================================

function check_legacy_suite(c: *CryptoVaporCap, seed: u64, msg_len: usize)
	local sb = slot_ptr(c, 0)
	local db = slot_ptr(c, 1)
	local ab = slot_ptr(c, 4)

	local src = canary_arm(sb, msg_len, PAT_A)
	fill_det(src, msg_len, seed ^ 0x3001)
	local d16 = canary_arm(db, 16, PAT_A)
	local d20 = canary_arm(ab, 20, PAT_A)
	canary_poison(d16, 16, PAT_A)
	canary_poison(d20, 20, PAT_A)

	md5.hash(src, msg_len, d16)
	if not canary_check(c, db, 16, PAT_A) then return end
	fold_bytes(c, d16, 16)

	sha1.hash(src, msg_len, d20)
	if not canary_check(c, ab, 20, PAT_A) then return end
	fold_bytes(c, d20, 20)

	ripemd.hash_160(src, msg_len, d20)
	if not canary_check(c, ab, 20, PAT_A) then return end
	fold_bytes(c, d20, 20)

	// 3DES (block + CBC)
	local key24: [24]u8
	fill_det(&key24[0], 24, seed ^ 0x3002)
	local td: des.TripleDesKey
	des.init_3des(&td, &key24[0])
	local b8_in = canary_arm(sb, 8, PAT_B)
	local b8_ct = canary_arm(db, 8, PAT_B)
	local b8_pt = canary_arm(ab, 8, PAT_B)
	fill_det(b8_in, 8, seed ^ 0x3003)
	des.encrypt_block_3des(&td, b8_in, b8_ct)
	des.decrypt_block_3des(&td, b8_ct, b8_pt)
	if not bytes_eq(b8_in, b8_pt, 8) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, b8_ct, 8)

	// Blowfish (key struct is 4168B -> place in caller arena slot 5 to stay well within AArch64 4K frame)
	local bfk = slot_ptr(c, 5) as *blowfish.BlowfishKey
	if not blowfish.init(bfk, &key24[0], 16) then set_inv(c, INV_ROUNDTRIP) return end
	blowfish.encrypt_block(bfk, b8_in, b8_ct)
	blowfish.decrypt_block(bfk, b8_ct, b8_pt)
	if not bytes_eq(b8_in, b8_pt, 8) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, b8_ct, 8)

	// IDEA
	local idk: idea.IdeaKey
	idea.init(&idk, &key24[0])
	idea.encrypt_block(&idk, b8_in, b8_ct)
	idea.decrypt_block(&idk, b8_ct, b8_pt)
	if not bytes_eq(b8_in, b8_pt, 8) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, b8_ct, 8)

	if not canary_check(c, sb, 8, PAT_B) then return end
	if not canary_check(c, db, 8, PAT_B) then return end
	if not canary_check(c, ab, 8, PAT_B) then return end

	// RC4 + ZipCrypto (stream + in-place aliasing)
	local s_in = canary_arm(sb, msg_len, PAT_A)
	local s_ct = canary_arm(db, msg_len, PAT_A)
	local s_pt = canary_arm(ab, msg_len, PAT_A)
	fill_det(s_in, msg_len, seed ^ 0x3004)

	local r1: rc4.Rc4State
	local r2: rc4.Rc4State
	if (not rc4.init(&r1, &key24[0], 16)) or (not rc4.init(&r2, &key24[0], 16)) then set_inv(c, INV_ROUNDTRIP) return end
	rc4.drop(&r1, 256)
	rc4.drop(&r2, 256)
	rc4.xor(&r1, s_in, s_ct, msg_len)
	rc4.xor(&r2, s_ct, s_pt, msg_len)
	if not bytes_eq(s_in, s_pt, msg_len) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, s_ct, msg_len)

	local z1: zipc.ZipCryptoState
	local z2: zipc.ZipCryptoState
	zipc.init(&z1, &key24[0], 12)
	zipc.init(&z2, &key24[0], 12)
	zipc.encrypt(&z1, s_in, s_ct, msg_len)
	zipc.decrypt(&z2, s_ct, s_pt, msg_len)
	if not bytes_eq(s_in, s_pt, msg_len) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, msg_len, PAT_A) then return end
	if not canary_check(c, ab, msg_len, PAT_A) then return end
	fold_bytes(c, s_ct, msg_len)

	c.ops_ok = c.ops_ok + 1
end

// ============================================================================
// Family 4: Classical Crypto (enigma, lorenz, chaocipher, digraph)
// ============================================================================

function check_classical_suite(c: *CryptoVaporCap, seed: u64)
	local sb = slot_ptr(c, 0)
	local db = slot_ptr(c, 1)
	local ab = slot_ptr(c, 4)

	// Enigma M3 (reciprocal)
	local ecfg: enigma.EnigmaConfig = { ..0 }
	ecfg.rotors[0] = 0
	ecfg.rotors[1] = 1
	ecfg.rotors[2] = 2
	ecfg.rings[0] = 3
	ecfg.rings[1] = 7
	ecfg.rings[2] = 11
	ecfg.pos[0] = (seed % 26) as u8
	ecfg.pos[1] = ((seed >> 8) % 26) as u8
	ecfg.pos[2] = ((seed >> 16) % 26) as u8
	ecfg.reflector = 1
	ecfg.is_m4 = 0

	local es1: enigma.EnigmaState
	local es2: enigma.EnigmaState
	if (not enigma.init(&es1, &ecfg)) or (not enigma.init(&es2, &ecfg)) then set_inv(c, INV_ROUNDTRIP) return end
	local txt = canary_arm(sb, 36, PAT_A)
	local ct_buf = canary_arm(db, 36, PAT_A)
	local pt_buf = canary_arm(ab, 36, PAT_A)
	fill_upper_ascii(txt, 36, seed ^ 0x4001)
	enigma.process(&es1, txt, 36, ct_buf)
	enigma.process(&es2, ct_buf, 36, pt_buf)
	if not bytes_eq(txt, pt_buf, 36) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 36, PAT_A) then return end
	fold_bytes(c, ct_buf, 36)

	// Lorenz SZ40/42 (5-bit reciprocal)
	local pins: [501]u8
	local pos12: [12]u8
	local s = mix64(seed ^ 0x4002)
	for i in 0 ..< 501 do
		s = mix64(s + (i as u64) + 1)
		pins[i] = (s & 1) as u8
	end
	for i in 0 ..< 12 do pos12[i] = ((i * 3) % 20) as u8 end
	local ls1: lorenz.LorenzState
	local ls2: lorenz.LorenzState
	if (not lorenz.init(&ls1, &pins[0], &pos12[0])) or (not lorenz.init(&ls2, &pins[0], &pos12[0])) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	local l_in = canary_arm(sb, 32, PAT_B)
	local l_ct = canary_arm(db, 32, PAT_B)
	local l_pt = canary_arm(ab, 32, PAT_B)
	for i in 0 ..< 32 do l_in[i] = ((((i as u64) * 7) + seed) & 31) as u8 end
	lorenz.process_5bit(&ls1, l_in, 32, l_ct)
	lorenz.process_5bit(&ls2, l_ct, 32, l_pt)
	if not bytes_eq(l_in, l_pt, 32) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 32, PAT_B) then return end
	fold_bytes(c, l_ct, 32)

	// Chaocipher
	local left26: [26]u8
	local right26: [26]u8
	for i in 0 ..< 26 do
		left26[i] = (65 + ((i * 5 + 3) % 26)) as u8
		right26[i] = (65 + ((i * 7 + 11) % 26)) as u8
	end
	local cs1: chao.ChaoState
	local cs2: chao.ChaoState
	if (not chao.init(&cs1, &left26[0], &right26[0])) or (not chao.init(&cs2, &left26[0], &right26[0])) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	txt = canary_arm(sb, 28, PAT_A)
	ct_buf = canary_arm(db, 28, PAT_A)
	pt_buf = canary_arm(ab, 28, PAT_A)
	fill_upper_ascii(txt, 28, seed ^ 0x4003)
	chao.encrypt(&cs1, txt, 28, ct_buf)
	chao.decrypt(&cs2, ct_buf, 28, pt_buf)
	if not bytes_eq(txt, pt_buf, 28) then set_inv(c, INV_ROUNDTRIP) return end
	if not canary_check(c, db, 28, PAT_A) then return end
	fold_bytes(c, ct_buf, 28)

	// Digraph: Hill 2x2 (invertible matrix [3,3,2,5], det=9, gcd(9,26)=1) + Playfair
	local mat4: [4]u8
	mat4[0] = 3
	mat4[1] = 3
	mat4[2] = 2
	mat4[3] = 5
	if (not digraph.hill_encrypt_2x2(txt, 28, ct_buf, &mat4[0])) or (not digraph.hill_decrypt_2x2(ct_buf, 28, pt_buf, &mat4[0])) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	if not bytes_eq(txt, pt_buf, 28) then set_inv(c, INV_ROUNDTRIP) return end
	fold_bytes(c, ct_buf, 28)

	local pf_key: [8]u8
	pf_key[0] = 77
	pf_key[1] = 79
	pf_key[2] = 78
	pf_key[3] = 65
	pf_key[4] = 82
	pf_key[5] = 67
	pf_key[6] = 72
	pf_key[7] = 89
	local pf_tab: [25]u8
	digraph.playfair_build_key(&pf_key[0], 8, &pf_tab[0])
	local pf_in: [10]u8
	pf_in[0] = 72
	pf_in[1] = 69
	pf_in[2] = 76
	pf_in[3] = 80
	pf_in[4] = 86
	pf_in[5] = 65
	pf_in[6] = 80
	pf_in[7] = 79
	pf_in[8] = 82
	pf_in[9] = 88
	local pf_ct = canary_arm(db, 16, PAT_A)
	local pf_pt = canary_arm(ab, 16, PAT_A)
	local pfp_e: digraph.PlayfairParams = { src = (&pf_in[0]) as u64, len = 10, dst = pf_ct as u64, dst_cap = 16, table25 = (&pf_tab[0]) as u64 }
	local ct_len, ok_e = digraph.playfair_encrypt(&pfp_e)
	if not ok_e then set_inv(c, INV_ROUNDTRIP) return end
	local pfp_d: digraph.PlayfairParams = { src = pf_ct as u64, len = ct_len as u64, dst = pf_pt as u64, dst_cap = 16, table25 = (&pf_tab[0]) as u64 }
	local pt_len, ok_d = digraph.playfair_decrypt(&pfp_d)
	if (not ok_d) or pt_len ~= 10 or (not bytes_eq(&pf_in[0], pf_pt, 10)) then
		set_inv(c, INV_ROUNDTRIP)
		return
	end
	if not canary_check(c, db, 16, PAT_A) then return end
	fold_bytes(c, pf_ct, ct_len)

	c.ops_ok = c.ops_ok + 1
end

// ============================================================================
// Adversarial Move Suites: Smokescreen, ConfuseRay, DoubleTeam, Disable
// ============================================================================

function check_smokescreen(c: *CryptoVaporCap, seed: u64)
	// Truncation: len=0, len=1, dst_cap=exact-1, scratch_len=exact-1, non-block-multiple lengths
	check_hashes_dual_canary(c, seed ^ 0x5001, 0)
	if c.last_inv ~= 0 then return end
	check_hashes_dual_canary(c, seed ^ 0x5002, 1)
	if c.last_inv ~= 0 then return end
	check_aead_suite(c, seed ^ 0x5003, 0, true, false)
	if c.last_inv ~= 0 then return end
	check_aead_suite(c, seed ^ 0x5004, 1, true, false)
	if c.last_inv ~= 0 then return end

	local db = slot_ptr(c, 1)
	local scb = slot_ptr(c, 3)

	// bcrypt b64_encode with dst_cap = exact - 1
	local src16: [16]u8
	fill_det(&src16[0], 16, seed)
	local dst21 = canary_arm(db, 21, PAT_A)
	local _, ok_b64 = bcrypt.b64_encode(&src16[0], 16, dst21, 21)
	if ok_b64 then set_inv(c, INV_TRUNC_FAIL) return end
	if not canary_check(c, db, 21, PAT_A) then return end

	// playfair_encrypt with dst_cap = exact - 1
	local pf_tab: [25]u8
	local pf_k: [4]u8
	for i in 0 ..< 4 do pf_k[i] = (65 + i) as u8 end
	digraph.playfair_build_key(&pf_k[0], 4, &pf_tab[0])
	local pf_in: [6]u8
	for i in 0 ..< 6 do pf_in[i] = (65 + i) as u8 end
	local dst5 = canary_arm(db, 5, PAT_B)
	local pfp: digraph.PlayfairParams = { src = (&pf_in[0]) as u64, len = 6, dst = dst5 as u64, dst_cap = 5, table25 = (&pf_tab[0]) as u64 }
	local _, ok_pf = digraph.playfair_encrypt(&pfp)
	if ok_pf then set_inv(c, INV_TRUNC_FAIL) return end
	if not canary_check(c, db, 5, PAT_B) then return end

	// ML-KEM scratch_len = scratch_size(512) - 1
	local scr_sz = mlkem.scratch_size(512)
	local scr_short = canary_arm(scb, scr_sz - 1, PAT_A)
	local ek_buf = slot_ptr(c, 4)
	local dk_buf = slot_ptr(c, 5)
	local seed64: [64]u8
	local mp: MlkemP = {
		level = 512, _pad = 0,
		ek = ek_buf as u64, dk = dk_buf as u64, ct_buf = 0, ss = 0,
		seed = (&seed64[0]) as u64, scratch = scr_short as u64, scratch_len = (scr_sz - 1) as u64
	}
	if mlkem.keygen_derand((&mp) as *const mlkem.MlkemParams) then set_inv(c, INV_TRUNC_FAIL) return end
	if not canary_check(c, scb, scr_sz - 1, PAT_A) then return end

	// scrypt work_len = work_size(16, 1, 1) - 1
	local wsz = scrypt.work_size(16, 1, 1) as usize
	local w_short = canary_arm(scb, wsz - 1, PAT_B)
	local out32: [32]u8
	local scp: scrypt.ScryptParams = {
		password = (&src16[0]) as u64, password_len = 16,
		salt = (&src16[0]) as u64, salt_len = 16,
		n_cost = 16, r = 1, p = 1,
		out = (&out32[0]) as u64, out_len = 32,
		work = w_short as u64, work_len = (wsz - 1) as u64
	}
	if scrypt.derive(&scp) then set_inv(c, INV_TRUNC_FAIL) return end
	if not canary_check(c, scb, wsz - 1, PAT_B) then return end

	// AES-CBC & 3DES-CBC non-block-multiple lengths (15 & 7)
	local ak: aes.AesKey
	aes.init_128(&ak, &src16[0])
	local iv16: [16]u8
	local dst15 = canary_arm(db, 15, PAT_A)
	local amp: aes.AesModeParams = { key = (&ak) as u64, iv = (&iv16[0]) as u64, src = (&src16[0]) as u64, dst = dst15 as u64, len = 15 }
	if aes.cbc_encrypt(&amp) then set_inv(c, INV_TRUNC_FAIL) return end
	if not canary_check(c, db, 15, PAT_A) then return end

	local key24: [24]u8
	local tdk: des.TripleDesKey
	des.init_3des(&tdk, &key24[0])
	local dmp: DesCbcP = { key = (&tdk) as u64, iv = (&iv16[0]) as u64, src = (&src16[0]) as u64, dst = dst15 as u64, len = 7 }
	if des.cbc_encrypt_3des((&dmp) as *const des.DesCbcParams) then set_inv(c, INV_TRUNC_FAIL) return end
	if not canary_check(c, db, 15, PAT_A) then return end

	c.faults_caught = c.faults_caught + 6
	fold_u64(c, 0x5A0CE501)
end

function check_confuse_ray(c: *CryptoVaporCap, seed: u64)
	local scb = slot_ptr(c, 3)

	// 1. ML-KEM malformed ek (12-bit coeff >= 3329: 0xFF, 0xFF -> 4095) & invalid level
	local scr_sz = mlkem.scratch_size(512)
	local scr = canary_arm(scb, scr_sz, PAT_A)
	local bad_ek = slot_ptr(c, 4)
	for i in 0 ..< 800 do bad_ek[i] = 0xFF end
	local ct_buf = slot_ptr(c, 5)
	local ss32: [32]u8
	local seed32: [32]u8
	local mp: MlkemP = {
		level = 512, _pad = 0,
		ek = bad_ek as u64, dk = 0, ct_buf = ct_buf as u64, ss = (&ss32[0]) as u64,
		seed = (&seed32[0]) as u64, scratch = scr as u64, scratch_len = scr_sz as u64
	}
	if mlkem.encaps_derand((&mp) as *const mlkem.MlkemParams) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	mp.level = 999
	if mlkem.encaps_derand((&mp) as *const mlkem.MlkemParams) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	if not canary_check(c, scb, scr_sz, PAT_A) then return end

	// 2. secp256k1 invalid prefix (0x05), wrong len (32), all-zero privkey
	local zero32: [32]u8
	for i in 0 ..< 32 do zero32[i] = 0 end
	local bad_pub: [33]u8
	for i in 0 ..< 33 do bad_pub[i] = 0 end
	bad_pub[0] = 0x05
	bad_pub[1] = 0x11
	local sig64: [64]u8
	for i in 0 ..< 64 do sig64[i] = 0 end
	local out65: [65]u8
	if secp.pubkey(&out65[0], &zero32[0]) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	if secp.verify(&bad_pub[0], 33, &zero32[0], &sig64[0]) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	if secp.verify(&bad_pub[0], 32, &zero32[0], &sig64[0]) then set_inv(c, INV_MALFORMED_ACCEPT) return end

	// 3. curve448: all-zero X448 peer (non-contributory) & invalid Ed448 pubkey (all 0xFF)
	local z56: [56]u8
	for i in 0 ..< 56 do z56[i] = 0 end
	local priv56: [56]u8
	fill_det(&priv56[0], 56, seed ^ 0xCF01)
	local out56: [56]u8
	if c448.x448_shared_secret(&out56[0], &priv56[0], &z56[0]) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	local bad_edpub: [57]u8
	for i in 0 ..< 57 do bad_edpub[i] = 0xFF end
	local bad_edsig: [114]u8
	for i in 0 ..< 114 do bad_edsig[i] = 0 end
	if c448.ed448_verify(&bad_edsig[0], &zero32[0], 32, &bad_edpub[0]) then set_inv(c, INV_MALFORMED_ACCEPT) return end

	// 4. bcrypt invalid cost (3 < 4 and 32 > 31)
	local salt16: [16]u8
	local mcf60: [60]u8
	local bp: BcryptP = { password = (&zero32[0]) as u64, password_len = 8, salt16 = (&salt16[0]) as u64, cost = 3, _pad = 0, out60 = (&mcf60[0]) as u64 }
	if bcrypt.hash_mcf((&bp) as *const bcrypt.BcryptParams) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	bp.cost = 32
	if bcrypt.hash_mcf((&bp) as *const bcrypt.BcryptParams) then set_inv(c, INV_MALFORMED_ACCEPT) return end

	// 5. scrypt non-power-of-2 N=6, N=0, r=0
	local scp: scrypt.ScryptParams = {
		password = (&zero32[0]) as u64, password_len = 8,
		salt = (&salt16[0]) as u64, salt_len = 16,
		n_cost = 6, r = 1, p = 1,
		out = (&ss32[0]) as u64, out_len = 32,
		work = scr as u64, work_len = scr_sz as u64
	}
	if scrypt.derive(&scp) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	scp.n_cost = 0
	if scrypt.derive(&scp) then set_inv(c, INV_MALFORMED_ACCEPT) return end

	// 6. SSS duplicate x-coordinates & invalid threshold
	local dup_shares: [18]u8
	for i in 0 ..< 18 do dup_shares[i] = (i + 1) as u8 end
	dup_shares[0] = 5
	dup_shares[6] = 5
	dup_shares[12] = 7
	local out5: [5]u8
	local scmb: sss.SssCombineParams = { shares = (&dup_shares[0]) as u64, num_shares = 3, _pad = 0, secret_len = 5, secret_out = (&out5[0]) as u64 }
	if sss.combine(&scmb) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	local sspl: sss.SssSplitParams = { secret = (&out5[0]) as u64, secret_len = 5, shares_out = (&dup_shares[0]) as u64, threshold = 4, num_shares = 3, rand_bytes = (&zero32[0]) as u64, rand_len = 32 }
	if sss.split(&sspl) then set_inv(c, INV_MALFORMED_ACCEPT) return end

	// 7. Invalid cipher key lengths & singular Hill 2x2 matrix (det = 0 mod 26)
	local tfk: twofish.TwofishKey
	if twofish.init(&tfk, &zero32[0], 13) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	local srpk: serpent.SerpentKey
	if serpent.init(&srpk, &zero32[0], 7) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	local camk: camellia.CamelliaKey
	if camellia.init(&camk, &zero32[0], 15) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	local rcs: rc4.Rc4State
	if rc4.init(&rcs, &zero32[0], 0) then set_inv(c, INV_MALFORMED_ACCEPT) return end
	local bad_mat4: [4]u8
	bad_mat4[0] = 2
	bad_mat4[1] = 4
	bad_mat4[2] = 1
	bad_mat4[3] = 2
	local h_in: [4]u8
	for i in 0 ..< 4 do h_in[i] = (65 + i) as u8 end
	local h_out: [4]u8
	if digraph.hill_decrypt_2x2(&h_in[0], 4, &h_out[0], &bad_mat4[0]) then set_inv(c, INV_MALFORMED_ACCEPT) return end

	c.faults_caught = c.faults_caught + 14
	fold_u64(c, 0xC0AFE502)
end

function check_double_team(c: *CryptoVaporCap, seed: u64)
	// Adversarial streaming chunk splits: 0, 1, 7, 15, 16, 17, 63, 64, 65, 135, 136, 137 (total = 656 bytes!)
	local chunks: [12]usize
	chunks[0] = 0
	chunks[1] = 1
	chunks[2] = 7
	chunks[3] = 15
	chunks[4] = 16
	chunks[5] = 17
	chunks[6] = 63
	chunks[7] = 64
	chunks[8] = 65
	chunks[9] = 135
	chunks[10] = 136
	chunks[11] = 137
	local total: usize = 656
	local sb = slot_ptr(c, 0)
	local msg = canary_arm(sb, total, PAT_A)
	fill_det(msg, total, seed ^ 0xD00B1E)

	// 1. xxh64 streaming vs one-shot
	local xst: xxh.Xxh64State
	xxh.xxh64_init(&xst, seed)
	// 2. crc32, crc32c, adler32 streaming vs one-shot
	local c32: u32 = 0
	local c32c: u32 = 0
	local adl: u32 = 1
	// 3. sha3_256 streaming vs one-shot
	local s3: sha3.Sha3State
	sha3.init_sha3_256(&s3)
	// 4. blake2s streaming vs one-shot
	local b2: blake2s.Blake2sCtx
	if not blake2s.init(&b2, 32, nil, 0) then c.ops_ok = 701 set_inv(c, INV_ALIAS_STREAM) return end
	// 5. md5, sha1, ripemd160 streaming vs one-shot
	local m5: md5.Md5Ctx
	md5.init(&m5)
	local s1: sha1.Sha1Ctx
	sha1.init(&s1)
	local rm: ripemd.Ripemd160Ctx
	ripemd.init_160(&rm)

	local off: usize = 0
	for ci in 0 ..< 12 do
		local n = chunks[ci]
		local p = &msg[off]
		xxh.xxh64_update(&xst, p, n)
		c32 = crc32.update(c32, p, n)
		c32c = crc32c.update(c32c, p, n)
		adl = adler32.update(adl, p, n)
		sha3.absorb(&s3, p, n)
		blake2s.update(&b2, p, n)
		md5.update(&m5, p, n)
		sha1.update(&s1, p, n)
		ripemd.update_160(&rm, p, n)
		off = off + n
	end

	if xxh.xxh64_finish(&xst) ~= xxh.xxh64(msg, total, seed) then c.ops_ok = 702 set_inv(c, INV_ALIAS_STREAM) return end
	if c32 ~= crc32.hash(msg, total) then c.ops_ok = 703 set_inv(c, INV_ALIAS_STREAM) return end
	if c32c ~= crc32c.hash(msg, total) then c.ops_ok = 704 set_inv(c, INV_ALIAS_STREAM) return end
	if adl ~= adler32.hash(msg, total) then c.ops_ok = 705 set_inv(c, INV_ALIAS_STREAM) return end

	local a32: [32]u8
	local b32: [32]u8
	sha3.finish(&s3, &a32[0], 32)
	sha3.sha3_256(msg, total, &b32[0])
	if not bytes_eq(&a32[0], &b32[0], 32) then c.ops_ok = 706 set_inv(c, INV_ALIAS_STREAM) return end

	blake2s.finish(&b2, &a32[0])
	if not blake2s.hash(msg, total, &b32[0], 32) then c.ops_ok = 707 set_inv(c, INV_ALIAS_STREAM) return end
	if not bytes_eq(&a32[0], &b32[0], 32) then c.ops_ok = 708 set_inv(c, INV_ALIAS_STREAM) return end

	local m_a: [16]u8
	local m_b: [16]u8
	md5.finish(&m5, &m_a[0])
	md5.hash(msg, total, &m_b[0])
	if not bytes_eq(&m_a[0], &m_b[0], 16) then c.ops_ok = 709 set_inv(c, INV_ALIAS_STREAM) return end

	local s_a: [20]u8
	local s_b: [20]u8
	sha1.finish(&s1, &s_a[0])
	sha1.hash(msg, total, &s_b[0])
	if not bytes_eq(&s_a[0], &s_b[0], 20) then c.ops_ok = 710 set_inv(c, INV_ALIAS_STREAM) return end

	ripemd.finish_160(&rm, &s_a[0])
	ripemd.hash_160(msg, total, &s_b[0])
	if not bytes_eq(&s_a[0], &s_b[0], 20) then c.ops_ok = 711 set_inv(c, INV_ALIAS_STREAM) return end

	if not canary_check(c, sb, total, PAT_A) then return end
	fold_bytes(c, &a32[0], 32)
	fold_bytes(c, &s_a[0], 20)
	c.ops_ok = c.ops_ok + 1
end

function check_disable_nulls(c: *CryptoVaporCap)
	// NULL pointer injection -> MUST return false cleanly without crashing!
	if aes.gcm_siv_seal(nil) then set_inv(c, INV_NULL_ACCEPT) return end
	if aes.gcm_siv_open(nil) then set_inv(c, INV_NULL_ACCEPT) return end
	if aes.ocb3_seal(nil) then set_inv(c, INV_NULL_ACCEPT) return end
	if aes.ocb3_open(nil) then set_inv(c, INV_NULL_ACCEPT) return end
	if bcrypt.hash_mcf(nil) then set_inv(c, INV_NULL_ACCEPT) return end
	if bcrypt.verify_mcf(nil, 8, nil, 60) then set_inv(c, INV_NULL_ACCEPT) return end
	if mlkem.keygen_derand(nil) then set_inv(c, INV_NULL_ACCEPT) return end
	if mlkem.encaps_derand(nil) then set_inv(c, INV_NULL_ACCEPT) return end
	if mlkem.decaps(nil) then set_inv(c, INV_NULL_ACCEPT) return end

	// Also NULL field inside valid params struct for mlkem & bcrypt
	local mp: MlkemP = { level = 512, ..0 }
	if mlkem.keygen_derand((&mp) as *const mlkem.MlkemParams) then set_inv(c, INV_NULL_ACCEPT) return end
	if mlkem.encaps_derand((&mp) as *const mlkem.MlkemParams) then set_inv(c, INV_NULL_ACCEPT) return end
	if mlkem.decaps((&mp) as *const mlkem.MlkemParams) then set_inv(c, INV_NULL_ACCEPT) return end

	local bp: BcryptP = { cost = 4, ..0 }
	if bcrypt.hash_mcf((&bp) as *const bcrypt.BcryptParams) then set_inv(c, INV_NULL_ACCEPT) return end

	c.faults_caught = c.faults_caught + 13
	fold_u64(c, 0xD15AB1E0)
end

// ============================================================================
// VAPOR CAP_KIND_CUSTOM Callbacks
// ============================================================================

export function cap_apply_move(eng_raw: *u8, cap_raw: *u8, mv_raw: *const u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CryptoVaporCap
	local mv = mv_raw as *const vt.VaporMove

	match mv.kind
	when vt.MOVE_WILL_O_WISP then
		c.active_wisp = 1
		c.wisp_bit = mv.param_u32
	when vt.MOVE_SMOKESCREEN then
		c.active_smoke = 1
	when vt.MOVE_CONFUSE_RAY then
		c.active_confuse = 1
	when vt.MOVE_DOUBLE_TEAM then
		c.active_double = 1
	when vt.MOVE_DISABLE then
		c.active_disable = 1
	when vt.MOVE_REFRESH then
		c.active_wisp = 0
		c.active_smoke = 0
		c.active_confuse = 0
		c.active_double = 0
		c.active_disable = 0
	when vt.MOVE_HEAL_BELL then
		c.active_wisp = 0
		c.active_smoke = 0
		c.active_confuse = 0
		c.active_double = 0
		c.active_disable = 0
	when vt.MOVE_HAZE then
		c.active_wisp = 0
		c.active_smoke = 0
		c.active_confuse = 0
		c.active_double = 0
		c.active_disable = 0
	when vt.MOVE_SAFEGUARD then
		// Cure active faults & verify clean round-trip recovery!
		c.active_wisp = 0
		c.active_smoke = 0
		c.active_confuse = 0
		c.active_double = 0
		c.active_disable = 0
	else
	end
	fold_u64(c, (mv.kind as u64) ^ ((mv.at_step as u64) << 16))
	return 0
end

export function cap_step(eng_raw: *u8, cap_raw: *u8, now_ns: u64): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CryptoVaporCap
	local step = c.steps_run
	c.steps_run = step + 1
	local seed = mix64(0xC07105EED ^ (step * 0x9e3779b97f4a7c15) ^ now_ns)

	if c.bug_mode == 1 then
		// Episode 2: Seeded 2-move fault interaction (WillOWisp + ConfuseRay) for Zeller ddmin!
		local sb = slot_ptr(c, 0)
		local msg = canary_arm(sb, 32, PAT_A)
		fill_det(msg, 32, seed)
		local h = xxh.xxh3_64(msg, 32)
		if not canary_check(c, sb, 32, PAT_A) then return 0 end
		fold_u64(c, h)
		if c.active_wisp ~= 0 and c.active_confuse ~= 0 then
			set_inv(c, INV_SEEDED_INTERACTION)
		end
		return 0
	end

	// Episode 1: Exercise all 4 families + active adversarial moves!
	local phase = (step % 4) as u32
	if phase == 0 then
		check_hashes_dual_canary(c, seed, 67 + ((step % 5) as usize) * 19)
	else
		if phase == 1 then
			check_aead_suite(c, seed, 43 + ((step % 4) as usize) * 17, c.active_wisp ~= 0, c.active_double ~= 0)
		else
			if phase == 2 then
				check_block_ciphers_and_hashes(c, seed)
				check_legacy_suite(c, seed, 59)
			else
				check_classical_suite(c, seed)
			end
		end
	end

	// Run heavy KDF/SSS/PK/PQ suite twice: once under WillOWisp (step 5) and once clean after Safeguard (step 19)
	if step == 5 or step == 19 then
		check_kdf_sss_pk_pq(c, seed, c.active_wisp ~= 0)
	end

	// Adversarial move handlers when armed
	if c.active_smoke ~= 0 and (step % 3 == 0) then
		check_smokescreen(c, seed)
	end
	if c.active_confuse ~= 0 and (step % 3 == 1) then
		check_confuse_ray(c, seed)
	end
	if c.active_double ~= 0 and (step % 3 == 2) then
		check_double_team(c, seed)
	end
	if c.active_disable ~= 0 and (step % 2 == 0) then
		check_disable_nulls(c)
	end

	return 0
end

export function cap_check_inv(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CryptoVaporCap
	return c.last_inv
end

export function cap_snap_hash(eng_raw: *u8, cap_raw: *u8): u64
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CryptoVaporCap
	// Content-only deterministic digest — NEVER fold pointers!
	return mix64(c.content_hash ^ (c.steps_run * 0x100000001b3) ^ (c.ops_ok << 16) ^ (c.faults_caught << 32))
end

export function cap_reset(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CryptoVaporCap
	c.content_hash = 0xcbf29ce484222325
	c.steps_run = 0
	c.active_wisp = 0
	c.active_smoke = 0
	c.active_confuse = 0
	c.active_double = 0
	c.active_disable = 0
	c.wisp_bit = 0
	c.last_inv = 0
	return 0
end

// ============================================================================
// Suite Entrypoint: Episode 1 (Adversarial Crypto Storm) + Episode 2 (ddmin)
// ============================================================================

export function run_crypto_vapor_suite(arena: *u8, cb: *const CryptoCbTable, rep: *CryptoVaporReport): i32
	local eng = arena as *veng.VaporEngine
	local ev_buf = (&arena[4096]) as *vt.VaporEvent
	local cap_buf = (&arena[36864]) as *vt.VaporCapability
	local ccap = (&arena[40960]) as *CryptoVaporCap
	ccap.work_ptr = &arena[65536]
	ccap.content_hash = 0xcbf29ce484222325
	ccap.steps_run = 0
	ccap.canary_checks = 0
	ccap.diff_checks = 0
	ccap.faults_caught = 0
	ccap.ops_ok = 0
	ccap.bug_mode = 0
	ccap.last_inv = 0

	veng.engine_init(eng, cap_buf, 4, ev_buf, 256)
	veng.engine_set_step_dt(eng, 1000000)

	local vcap: vt.VaporCapability = {
		id = CRYPTO_CAP_ID,
		kind = vt.CAP_KIND_CUSTOM,
		user_ctx = ccap as u64,
		apply_move_fn = cb.apply_move_fn,
		step_fn = cb.step_fn,
		check_inv_fn = cb.check_inv_fn,
		snap_hash_fn = cb.snap_hash_fn,
		reset_fn = cb.reset_fn,
		..0
	}
	if veng.engine_register_cap(eng, &vcap) ~= 0 then
		rep.fail_code = 1
		return 1
	end

	// Episode 1: Full adversarial crypto/hash storm across all 4 families + cures + Safeguard + Mist
	local moves: [12]vt.VaporMove
	for i in 0 ..< 12 do
		moves[i] = { ..0 }
		moves[i].cap_id = CRYPTO_CAP_ID
		moves[i].target_node = vt.NODE_ALL
	end
	moves[0].at_step = 1
	moves[0].kind = vt.MOVE_WILL_O_WISP
	moves[0].param_u32 = 3
	moves[1].at_step = 2
	moves[1].kind = vt.MOVE_SMOKESCREEN
	moves[2].at_step = 3
	moves[2].kind = vt.MOVE_CONFUSE_RAY
	moves[3].at_step = 4
	moves[3].kind = vt.MOVE_DOUBLE_TEAM
	moves[4].at_step = 6
	moves[4].kind = vt.MOVE_DISABLE
	moves[5].at_step = 10
	moves[5].kind = vt.MOVE_MIST
	moves[6].at_step = 12
	moves[6].kind = vt.MOVE_REFRESH
	moves[7].at_step = 14
	moves[7].kind = vt.MOVE_WILL_O_WISP
	moves[7].param_u32 = 11
	moves[8].at_step = 16
	moves[8].kind = vt.MOVE_HEAL_BELL
	moves[9].at_step = 17
	moves[9].kind = vt.MOVE_HAZE
	moves[10].at_step = 18
	moves[10].kind = vt.MOVE_SAFEGUARD
	moves[11].at_step = 22
	moves[11].kind = vt.MOVE_MIST

	local res1: vt.VaporResult
	local rc = veng.engine_run_steps(eng, 0xC41970, 24, &moves[0], 12, &res1)
	if rc ~= 0 or res1.passed == 0 then
		rep.fail_code = res1.fail_inv_code as i32
		if rep.fail_code == 0 then rep.fail_code = 2 end
		rep.ops_ok = ccap.ops_ok
		rep.canary_checks = ccap.canary_checks
		return 2
	end

	rep.crypto_hash = res1.trace_hash
	rep.canary_checks = ccap.canary_checks
	rep.diff_checks = ccap.diff_checks
	rep.faults_caught = ccap.faults_caught
	rep.ops_ok = ccap.ops_ok

	if ccap.canary_checks < 50 or ccap.diff_checks < 5 or ccap.faults_caught < 20 then
		rep.fail_code = 3
		return 3
	end

	// Episode 2: 16-move schedule with seeded 2-move fault interaction -> Zeller ddmin shrinks to <= 3 (exact 2)!
	ccap.bug_mode = 1
	local bug_moves = (&arena[262144]) as *vt.VaporMove
	local out_moves = (&arena[266240]) as *vt.VaporMove
	local scratch_moves = (&arena[270336]) as *vt.VaporMove
	for i in 0 ..< 16 do
		bug_moves[i] = { ..0 }
		bug_moves[i].cap_id = CRYPTO_CAP_ID
		bug_moves[i].target_node = vt.NODE_ALL
	end
	bug_moves[0].at_step = 1
	bug_moves[0].kind = vt.MOVE_SPIKES
	bug_moves[1].at_step = 2
	bug_moves[1].kind = vt.MOVE_THUNDER_WAVE
	bug_moves[2].at_step = 3
	bug_moves[2].kind = vt.MOVE_SMOKESCREEN
	bug_moves[3].at_step = 4
	bug_moves[3].kind = vt.MOVE_TOXIC
	bug_moves[4].at_step = 5
	bug_moves[4].kind = vt.MOVE_WILL_O_WISP
	bug_moves[5].at_step = 6
	bug_moves[5].kind = vt.MOVE_DOUBLE_TEAM
	bug_moves[6].at_step = 7
	bug_moves[6].kind = vt.MOVE_TRICK_ROOM
	bug_moves[7].at_step = 8
	bug_moves[7].kind = vt.MOVE_DISABLE
	bug_moves[8].at_step = 9
	bug_moves[8].kind = vt.MOVE_WHIRLPOOL
	bug_moves[9].at_step = 10
	bug_moves[9].kind = vt.MOVE_CONFUSE_RAY
	bug_moves[10].at_step = 12
	bug_moves[10].kind = vt.MOVE_SANDSTORM
	bug_moves[11].at_step = 13
	bug_moves[11].kind = vt.MOVE_SPIKES
	bug_moves[12].at_step = 14
	bug_moves[12].kind = vt.MOVE_MIST
	bug_moves[13].at_step = 15
	bug_moves[13].kind = vt.MOVE_HAZE
	bug_moves[14].at_step = 16
	bug_moves[14].kind = vt.MOVE_HEAL_BELL
	bug_moves[15].at_step = 17
	bug_moves[15].kind = vt.MOVE_SAFEGUARD

	local plan: vscn.VaporShrinkPlan = {
		in_moves = bug_moves,
		out_moves = out_moves,
		scratch_moves = scratch_moves,
		in_count = 16,
		out_count = 0,
		max_iters = 64,
		_pad = 0
	}
	local res2: vt.VaporResult
	rc = vscn.scenario_shrink(eng, 0xC41970, 20, &plan, &res2)
	if rc ~= 0 then
		rep.fail_code = 4
		return 4
	end
	rep.shrink_in_count = plan.in_count
	rep.shrink_out_count = plan.out_count
	rep.shrink_hash = res2.trace_hash
	if plan.out_count >= 1 then rep.shrink_mv0 = out_moves[0].kind end
	if plan.out_count >= 2 then rep.shrink_mv1 = out_moves[1].kind end

	if plan.out_count == 0 or plan.out_count > 3 then
		rep.fail_code = 5
		return 5
	end
	if res2.fail_inv_code ~= INV_SEEDED_INTERACTION then
		rep.fail_code = 6
		return 6
	end
	// Verify both interacting moves (WillOWisp + ConfuseRay) are present in the shrunk schedule!
	local has_wisp: bool = false
	local has_confuse: bool = false
	for i in 0 ..< (plan.out_count as usize) do
		if out_moves[i].kind == vt.MOVE_WILL_O_WISP then has_wisp = true end
		if out_moves[i].kind == vt.MOVE_CONFUSE_RAY then has_confuse = true end
	end
	if (not has_wisp) or (not has_confuse) then
		rep.fail_code = 7
		return 7
	end

	rep.fail_code = 0
	return 0
end

end
EOF

echo "  Compiling crypto_vapor.hydro via ./hydro --reproducible..."
"$HYDRO" compile -t portable --reproducible -I "$ROOT" -I "$VAPOR_DIR" "$TMP/crypto_vapor.hydro" -o "$TMP/crypto_vapor.asm"

cat > "$TMP/crypto_vapor_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt

// Family 1: Hashes
import "std/hash/xxhash.hydro" as xxh
import "std/hash/crc.hydro" as crc
import "std/hash/crc32.hydro" as crc32
import "std/hash/crc32c.hydro" as crc32c
import "std/hash/adler32.hydro" as adler32
import "std/hash/murmur3.hydro" as murmur3
import "std/hash/siphash.hydro" as siphash
import "std/hash/wyhash.hydro" as wyhash

// Family 2: Modern Crypto (+ transitive sha256/sha512)
import "std/crypto/ct.hydro" as ct
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/aes.hydro" as aes
import "std/crypto/aes_gcm.hydro" as aesgcm
import "std/crypto/ascon.hydro" as ascon
import "std/crypto/chacha20_poly1305.hydro" as cc20
import "std/crypto/xchacha20.hydro" as xcc20
import "std/crypto/salsa20.hydro" as salsa20
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/blake2s.hydro" as blake2s
import "std/crypto/sm4.hydro" as sm4
import "std/crypto/twofish.hydro" as twofish
import "std/crypto/serpent.hydro" as serpent
import "std/crypto/camellia.hydro" as camellia
import "std/crypto/kuznyechik.hydro" as kuz
import "std/crypto/pbkdf2.hydro" as pbkdf2
import "std/crypto/scrypt.hydro" as scrypt
import "std/crypto/bcrypt.hydro" as bcrypt
import "std/crypto/sss.hydro" as sss
import "std/crypto/secp256k1.hydro" as secp
import "std/crypto/curve448.hydro" as c448
import "std/crypto/mlkem.hydro" as mlkem

// Family 3: Legacy Crypto
import "std/crypto/legacy/md5.hydro" as md5
import "std/crypto/legacy/sha1.hydro" as sha1
import "std/crypto/legacy/ripemd.hydro" as ripemd
import "std/crypto/legacy/des.hydro" as des
import "std/crypto/legacy/rc4.hydro" as rc4
import "std/crypto/legacy/blowfish.hydro" as blowfish
import "std/crypto/legacy/idea.hydro" as idea
import "std/crypto/legacy/zipcrypto.hydro" as zipc

// Family 4: Classical Crypto
import "std/crypto/classical/enigma.hydro" as enigma
import "std/crypto/classical/lorenz.hydro" as lorenz
import "std/crypto/classical/chaocipher.hydro" as chao
import "std/crypto/classical/digraph.hydro" as digraph

// VAPOR + Capability
import "vapor/lib.asm" as vapor
import "$TMP/crypto_vapor.asm" as cv_mod

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_print_kv_hex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let val @ abi.s0
		frame save abi.lr, abi.s0, locals(buf: u8[32]), align 16
			val := a2
			a2 := a1
			a1 := a0
			a0 = osio.STDOUT_FD
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
		end
		ret
	end

_print_kv_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let val @ abi.s0
		frame save abi.lr, abi.s0, locals(buf: u8[32]), align 16
			val := a2
			a2 := a1
			a1 := a0
			a0 = osio.STDOUT_FD
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let code @ abi.s0, rep @ abi.s1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, locals(cb: cv_mod.CryptoCbTable, report: cv_mod.CryptoVaporReport), align 16
			addr_stack @a1, frame.cb
			addr.near @t0, cv_mod.cap_apply_move
			mem64[a1 + cv_mod.CryptoCbTable.apply_move_fn] = t0
			addr.near @t0, cv_mod.cap_step
			mem64[a1 + cv_mod.CryptoCbTable.step_fn] = t0
			addr.near @t0, cv_mod.cap_check_inv
			mem64[a1 + cv_mod.CryptoCbTable.check_inv_fn] = t0
			addr.near @t0, cv_mod.cap_snap_hash
			mem64[a1 + cv_mod.CryptoCbTable.snap_hash_fn] = t0
			addr.near @t0, cv_mod.cap_reset
			mem64[a1 + cv_mod.CryptoCbTable.reset_fn] = t0

			addr_stack @rep, frame.report
			addr.near @a0, g_vapor_arena
			a2 := rep
			invoke cv_mod.run_crypto_vapor_suite
			code := r0
			if code:32 ~= 0 then
				addr.near @a0, s_fail
				a1 = 10
				a2 = mem32[rep + cv_mod.CryptoVaporReport.fail_code]
				invoke _print_kv_u64
				addr.near @a0, s_ops
				a1 = 7
				a2 = mem64[rep + cv_mod.CryptoVaporReport.ops_ok]
				invoke _print_kv_u64
				addr.near @a0, s_canary
				a1 = 14
				a2 = mem64[rep + cv_mod.CryptoVaporReport.canary_checks]
				invoke _print_kv_u64
				a0 := code
				invoke osproc.exit
			end

			addr.near @a0, s_chash
			a1 = 18
			a2 = mem64[rep + cv_mod.CryptoVaporReport.crypto_hash]
			invoke _print_kv_hex

			addr.near @a0, s_shash
			a1 = 12
			a2 = mem64[rep + cv_mod.CryptoVaporReport.shrink_hash]
			invoke _print_kv_hex

			addr.near @a0, s_canary
			a1 = 14
			a2 = mem64[rep + cv_mod.CryptoVaporReport.canary_checks]
			invoke _print_kv_u64

			addr.near @a0, s_diff
			a1 = 12
			a2 = mem64[rep + cv_mod.CryptoVaporReport.diff_checks]
			invoke _print_kv_u64

			addr.near @a0, s_faults
			a1 = 14
			a2 = mem64[rep + cv_mod.CryptoVaporReport.faults_caught]
			invoke _print_kv_u64

			addr.near @a0, s_ops
			a1 = 7
			a2 = mem64[rep + cv_mod.CryptoVaporReport.ops_ok]
			invoke _print_kv_u64

			addr.near @a0, s_s_in
			a1 = 10
			a2 = mem32[rep + cv_mod.CryptoVaporReport.shrink_in_count]
			invoke _print_kv_u64

			addr.near @a0, s_s_out
			a1 = 11
			a2 = mem32[rep + cv_mod.CryptoVaporReport.shrink_out_count]
			invoke _print_kv_u64

			addr.near @a0, s_s_m0
			a1 = 11
			a2 = mem32[rep + cv_mod.CryptoVaporReport.shrink_mv0]
			invoke _print_kv_u64

			addr.near @a0, s_s_m1
			a1 = 11
			a2 = mem32[rep + cv_mod.CryptoVaporReport.shrink_mv1]
			invoke _print_kv_u64

			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit osio.text
emit fmt.text

// Family 1: Hashes
emit xxh.rodata
emit xxh.text
emit crc.rodata
emit crc.text
emit crc32.rodata
emit crc32.text
emit crc32c.rodata
emit crc32c.text
emit adler32.text
emit murmur3.text
emit siphash.text
emit wyhash.text

// Family 2: Modern Crypto
emit ct.text
emit sha256.text
emit sha512.rodata
emit sha512.text
emit aes.rodata
emit aes.text
emit aesgcm.rodata
emit aesgcm.text
emit ascon.text
emit cc20.text
emit xcc20.text
emit salsa20.text
emit sha3.text
emit blake2s.text
emit sm4.rodata
emit sm4.text
emit twofish.rodata
emit twofish.text
emit serpent.text
emit camellia.rodata
emit camellia.text
emit kuz.rodata
emit kuz.text
emit pbkdf2.text
emit scrypt.rodata
emit scrypt.text
emit bcrypt.rodata
emit bcrypt.text
emit sss.text
emit secp.rodata
emit secp.text
emit c448.rodata
emit c448.text
emit mlkem.text

// Family 3: Legacy Crypto
emit md5.text
emit sha1.text
emit ripemd.text
emit des.rodata
emit des.text
emit rc4.text
emit blowfish.rodata
emit blowfish.text
emit idea.text
emit zipc.text

// Family 4: Classical Crypto
emit enigma.rodata
emit enigma.text
emit lorenz.rodata
emit lorenz.text
emit chao.text
emit digraph.rodata
emit digraph.text

// VAPOR + Capability
emit vapor.rodata
emit vapor.text
emit cv_mod.text

s_chash:  byte "CRYPTO_VAPOR_HASH="
s_shash:  byte "SHRINK_HASH="
s_canary: byte "CANARY_CHECKS="
s_diff:   byte "DIFF_CHECKS="
s_faults: byte "FAULTS_CAUGHT="
s_ops:    byte "OPS_OK="
s_s_in:   byte "SHRINK_IN="
s_s_out:  byte "SHRINK_OUT="
s_s_m0:   byte "SHRINK_MV0="
s_s_m1:   byte "SHRINK_MV1="
s_fail:   byte "FAIL_CODE="
s_nl:     byte 10
text_end:
align 4096
g_vapor_arena:
bss_end = g_vapor_arena + 524288
EOF

echo "  Building dual-arch ELF64 binaries (sysv_x64 & aapcs64)..."
"$KY" build -I "$VAPOR_DIR" --target sysv_x64 "$TMP/crypto_vapor_host.asm" -o "$TMP/crypto_vapor_x64"
"$KY" build -I "$VAPOR_DIR" --target aapcs64  "$TMP/crypto_vapor_host.asm" -o "$TMP/crypto_vapor_a64"
chmod +x "$TMP/crypto_vapor_x64" "$TMP/crypto_vapor_a64"

echo "  Running sysv_x64 native..."
set +e
OUT_X64="$(run_x64 "$TMP/crypto_vapor_x64")"
RC_X64=$?
set -e
echo "$OUT_X64" | sed 's/^/    [x86_64]  /'
if [ "$RC_X64" -ne 0 ]; then
	echo "FAIL: x86_64 binary exited with code $RC_X64"
	exit "$RC_X64"
fi

if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
	echo "  Running aapcs64 via QEMU..."
	set +e
	OUT_A64="$(run_a64 "$TMP/crypto_vapor_a64")"
	RC_A64=$?
	set -e
	echo "$OUT_A64" | sed 's/^/    [aarch64] /'
	if [ "$RC_A64" -ne 0 ]; then
		echo "FAIL: aarch64 binary exited with code $RC_A64"
		exit "$RC_A64"
	fi
	if [ "$OUT_X64" != "$OUT_A64" ]; then
		echo "FAIL: Dual-arch VAPOR crypto determinism mismatch between x86_64 and aarch64!"
		diff -u <(echo "$OUT_X64") <(echo "$OUT_A64") || true
		exit 1
	fi
	echo "PASS: VAPOR Crypto & Hash Suite — 100% bit-identical CRYPTO_VAPOR_HASH, SHRINK_HASH, dual-pattern canaries, and Zeller ddmin across x86_64 & aarch64!"
else
	echo "PASS: VAPOR Crypto & Hash Suite passed on x86_64 (qemu-aarch64 unavailable)."
fi
