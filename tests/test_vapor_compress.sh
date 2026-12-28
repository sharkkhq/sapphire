#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

VAPOR_DIR="${VAPOR_DIR:-/home/sky/Projects/vapor}"
if [ ! -f "$VAPOR_DIR/vapor/lib.asm" ] && [ -f "$ROOT/../vapor/vapor/lib.asm" ]; then
	VAPOR_DIR="$ROOT/../vapor"
fi

if [ ! -f "$VAPOR_DIR/vapor/lib.asm" ]; then
	echo "SKIP: VAPOR not found at $VAPOR_DIR (set VAPOR_DIR to run)"
	exit 0
fi

TMP="$(mktemp -d /tmp/opencode/test_vapor_compress.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Building VAPOR Compression Adversarial Suite (Hydro -> Dual-Arch ELF64) ==="

# Thin portable Sapphire FFI shim for std/compress/zstd.hydro (whose // hydro: comment sits above if_abi)
cat > "$TMP/zstd_shim.asm" <<'EOF'
module_version 1, 0, 0
import "std/compress/zstd.hydro" as zstd

// hydro: function compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8): (usize, i64)
contract compress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, scratch: *u8): (usize, i64)
contract decompress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

region text, align=16
compress:
	do
		tail_invoke zstd.compress
	end

decompress:
	do
		tail_invoke zstd.decompress
	end
end
EOF

cat > "$TMP/compress_vapor.hydro" <<'EOF'
module_version 1, 0, 0

import "vapor/types.asm" as vt
import "vapor/engine.asm" as veng
import "vapor/scenario.asm" as vscn

import "std/compress/corphish.hydro" as corph
import "std/compress/corphish/format.hydro" as cfmt
import "std/compress/corphish/facade.hydro" as cfac
import "std/compress/corphish/entropy.hydro" as cent
import "std/compress/corphish/aquajet.hydro" as caj

import "std/compress/lz4.hydro" as lz4b
import "std/compress/lz4_frame.hydro" as lz4f
import "std/compress/snappy.hydro" as snap
import "std/compress/lzo.hydro" as lzoc
import "std/compress/lzfse.hydro" as lzfsec
import "std/compress/lzma.hydro" as lzmac
import "std/compress/deflate64.hydro" as d64c
import "std/compress/brotli.hydro" as brotlic
import "zstd_shim.asm" as zstdc
import "std/compress/bzip2.hydro" as bzip2c
import "std/compress/gzip.hydro" as gzipc

import "std/compress/legacy/rle.hydro" as rlec
import "std/compress/legacy/lzss.hydro" as lzssc
import "std/compress/legacy/lzw.hydro" as lzwc
import "std/compress/legacy/lz78.hydro" as lz78c
import "std/compress/legacy/shannon_fano.hydro" as sfc
import "std/compress/legacy/adaptive_huffman.hydro" as ahuffc
import "std/compress/legacy/arith.hydro" as arithc
import "std/compress/legacy/lzh.hydro" as lzhc
import "std/compress/legacy/pkzip_legacy.hydro" as pkzipc
import "std/compress/legacy/ppmd.hydro" as ppmdc

import "std/enc/rans.hydro" as ransc
import "std/enc/fse.hydro" as fsec
import "std/enc/range_coder.hydro" as rcc
import "std/enc/transforms.hydro" as xformc

export const COMP_CAP_ID: u32 = 88

// Invariant failure codes
export const INV_CANARY_WRITE: i32 = 801
export const INV_CANARY_READ: i32 = 802
export const INV_ROUNDTRIP: i32 = 803
export const INV_CHECKSUM_BYPASS: i32 = 804
export const INV_REJECT_EXPECTED: i32 = 805
export const INV_SEEDED_INTERACTION: i32 = 899

const CANARY_LEN: usize = 64
const NUM_CODECS: u32 = 38

const ZSTD_DEC_SCRATCH: usize = 147456
const ZSTD_ENC_SCRATCH: usize = 149504

// Corphish wire constants (matching std/compress/corphish/format.hydro)
const CRPH_FLAG_FRAME_CHECKSUM: u32 = 1
const CRPH_FLAG_SEEK_TABLE: u32 = 2
const CRPH_FLAG_INDEPENDENT: u32 = 4
const CRPH_FLAG_QUANTUM_CRC: u32 = 8
const CRPH_QFLAG_RESET_HISTORY: u8 = 16

const CRPH_TIER_AQUA_JET: u32 = 2
const CRPH_TIER_WATER_GUN: u32 = 3
const CRPH_TIER_VICE_GRIP: u32 = 4
const CRPH_TIER_CRAB_HAMMER: u32 = 5
const CRPH_TIER_ENDEAVOR: u32 = 6

const CRPH_FACADE_NONE: u32 = 0
const CRPH_FACADE_DELTA1: u32 = 1
const CRPH_FACADE_SHUFFLE2: u32 = 4
const CRPH_FACADE_SHUFFLE4: u32 = 5
const CRPH_FACADE_SHUFFLE8: u32 = 6
const CRPH_FACADE_BCN_8B: u32 = 9
const CRPH_FACADE_BCN_16B: u32 = 10
const CRPH_FACADE_AUTO: u32 = 255

// Exact-layout C descriptor structs for Sapphire modules whose .asm structs use ptr/usize fields
struct HCorphishEncParams
	src: u64
	src_len: u64
	dst: u64
	dst_cap: u64
	scratch: u64
	scratch_len: u64
	tier: u32
	effort: u32
	flags: u32
	quantum_log: u32
	facade_mode: u32
	lambda: u32
end

struct HCorphishDecParams
	src: u64
	src_len: u64
	dst: u64
	dst_cap: u64
	scratch: u64
	scratch_len: u64
end

struct HFacadeParams
	src: u64
	len: u64
	dst: u64
	facade_id: u32
	start_ip: u32
end

struct HEntropyDecParams
	src: u64
	src_len: u64
	dst: u64
	max_raw_len: u64
	scratch: u64
	scratch_len: u64
	out_ptr: u64
	out_raw_len: u64
end

struct HAquaJetParams
	src: u64
	src_len: u64
	dst: u64
	dst_cap: u64
	scratch: u64
	scratch_len: u64
	hist_base: u64
	hist_pos: u64
	rep_ptr: u64
end

struct HBufScrParams
	src: u64
	src_len: u64
	dst: u64
	dst_cap: u64
	scratch: u64
	scratch_len: u64
end

struct HBufScrU32U32Params
	src: u64
	src_len: u64
	dst: u64
	dst_cap: u64
	scratch: u64
	scratch_len: u64
	p0: u32
	p1: u32
end

struct HBufScrU32OrigParams
	src: u64
	src_len: u64
	dst: u64
	dst_cap: u64
	scratch: u64
	scratch_len: u64
	p0: u32
	p1: u32
	orig_len: u64
end

struct HTgaRleParams
	src: u64
	src_len: u64
	dst: u64
	dst_cap: u64
	bpp: u32
	_pad: u32
end

struct HRansFseParams
	src: u64
	src_len: u64
	dst: u64
	dst_cap: u64
	table: u64
end

struct HBwtInvParams
	src: u64
	len: u64
	primary_idx: u64
	dst: u64
	scratch: u64
end

struct CodecCall
	codec_id: u32
	is_dec: u32
	extra0: u32
	_pad: u32
	src: *const u8
	src_len: usize
	dst: *u8
	dst_cap: usize
	scr: *u8
	scr_len: usize
	orig_len: usize
	save_out: *u8
end

export struct CompCbTable
	apply_move_fn: u64
	step_fn: u64
	check_inv_fn: u64
	snap_hash_fn: u64
	reset_fn: u64
end

export struct CompVaporCap
	plain_buf: *u8
	comp_buf: *u8
	src_box: *u8
	dst_box: *u8
	alt_box: *u8
	scratch_box: *u8
	digest: u64
	step_idx: u64
	canary_checks: u64
	dual_runs: u64
	roundtrips_ok: u64
	checksum_rejects: u64
	confuse_rejects: u64
	smoke_rejects: u64
	toxic_rejects: u64
	disable_rejects: u64
	double_checks: u64
	enc_core_checks: u64
	inv_code: i32
	bug_mode: u32
	payload_kind: u32
	f_sandstorm: u32
	f_wisp: u32
	f_smoke: u32
	f_confuse: u32
	f_double: u32
	f_toxic: u32
	f_disable: u32
	wisp_intensity: u32
	_pad0: u32
end

export struct VaporSuiteReport
	clean_hash: u64
	ddmin_hash: u64
	canary_checks: u64
	dual_runs: u64
	roundtrips_ok: u64
	checksum_rejects: u64
	confuse_rejects: u64
	ddmin_out_count: u32
	ddmin_fail_code: i32
	last_step: u64
end

region text

// ============================================================================
// Deterministic Hashing & Dual-Pattern 1-Byte-Exact Canary Sandwich (Carbon §2B)
// ============================================================================

function mix64(h: u64, v: u64): u64
	local x = h ^ (v + 0x9E3779B97F4A7C15 + (h << 6) + (h >> 2))
	x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9
	x = (x ^ (x >> 27)) * 0x94D049BB133111EB
	return x ^ (x >> 31)
end

function hash_bytes(p: *const u8, len: usize): u64
	local h: u64 = 0xCBF29CE484222325 ^ (len as u64)
	for i in 0 ..< len do
		h = (h ^ (p[i] as u64)) * 0x100000001B3
	end
	return h
end

function bytes_equal(a: *const u8, b: *const u8, len: usize): bool
	for i in 0 ..< len do
		if a[i] ~= b[i] then return false end
	end
	return true
end

function copy_bytes(dst: *u8, src: *const u8, len: usize)
	for i in 0 ..< len do
		dst[i] = src[i]
	end
end

function canary_byte(pat: u8, idx: usize): u8
	if pat == 0 then
		return (0xA5 ^ (((idx * 37) + 13) & 0xFF)) as u8
	end
	return (0x5A ^ (((idx * 53) + 29) & 0xFF)) as u8
end

function sandwich_init(base: *u8, exact_len: usize, pat: u8): *u8
	for i in 0 ..< CANARY_LEN do
		base[i] = canary_byte(pat, i)
	end
	local post = &base[CANARY_LEN + exact_len]
	for i in 0 ..< CANARY_LEN do
		post[i] = canary_byte(pat, CANARY_LEN + i)
	end
	return &base[CANARY_LEN]
end

function sandwich_poison(buf: *u8, exact_len: usize, pat: u8)
	local p64: u64 = 0xA53C69D25AC3962D
	if pat ~= 0 then
		p64 = 0x5AC3962DA53C69D2
	end
	local qwords = exact_len / 8
	local p_u64 = buf as *u64
	for i in 0 ..< qwords do
		p_u64[i] = p64 ^ ((i as u64) * 0x0101010101010101)
	end
	local tail = qwords * 8
	for i in tail ..< exact_len do
		buf[i] = canary_byte(pat, 128 + i)
	end
end

function sandwich_check(c: *CompVaporCap, base: *const u8, exact_len: usize, pat: u8): bool
	c.canary_checks = c.canary_checks + 1
	for i in 0 ..< CANARY_LEN do
		if base[i] ~= canary_byte(pat, i) then
			if c.inv_code == 0 then c.inv_code = INV_CANARY_WRITE end
			return false
		end
	end
	local post = &base[CANARY_LEN + exact_len]
	for i in 0 ..< CANARY_LEN do
		if post[i] ~= canary_byte(pat, CANARY_LEN + i) then
			if c.inv_code == 0 then c.inv_code = INV_CANARY_WRITE end
			return false
		end
	end
	return true
end

// ============================================================================
// Payload Generators (0=Zeros/RLE, 1=Skewed Prose, 2=RGBA4/BC1, 3=PRNG RAW)
// ============================================================================

function fill_payload(dst: *u8, len: usize, kind: u32, seed: u64)
	if kind == 0 then
		for i in 0 ..< len do
			if (i & 63) < 52 then
				dst[i] = 0
			else
				dst[i] = ((i / 64) & 3) as u8
			end
		end
	elseif kind == 1 then
		local s: u64 = seed ^ 0x123456789ABCDEF0
		for i in 0 ..< len do
			local m = i % 32
			if m < 10 then
				dst[i] = (97 + (m % 5)) as u8
			elseif m < 20 then
				dst[i] = (32 + ((i / 32) % 3) * 33) as u8
			elseif m < 28 then
				dst[i] = (101 + ((m + (i / 64)) % 7)) as u8
			else
				s = mix64(s, i as u64)
				dst[i] = (97 + ((s & 15) as usize)) as u8
			end
		end
	elseif kind == 2 then
		for i in 0 ..< len do
			local blk = i / 8
			local off = i & 7
			if off < 4 then
				dst[i] = (((blk * 3) + off * 17) & 0xFF) as u8
			else
				dst[i] = (((blk & 7) * 29 + off * 5) & 0xFF) as u8
			end
		end
	else
		local s: u64 = seed ^ 0xCAFEBABE1337BEEF
		for i in 0 ..< len do
			s = mix64(s, i as u64)
			dst[i] = (s & 0xFF) as u8
		end
	end
end

// ============================================================================
// Codec Dispatch Table (All 38 Codec Slots Across All 3 Families)
// ============================================================================

function codec_scratch_need(codec_id: u32, is_dec: bool): usize
	match codec_id
	when 0 then
		if is_dec then return cfmt.decompress_scratch_size(15) end
		return corph.enc_scratch_size(CRPH_TIER_AQUA_JET, 15)
	when 1 then
		if is_dec then return cfmt.decompress_scratch_size(15) end
		return corph.enc_scratch_size(CRPH_TIER_WATER_GUN, 15)
	when 2 then
		if is_dec then return cfmt.decompress_scratch_size(15) end
		return corph.enc_scratch_size(CRPH_TIER_VICE_GRIP, 15)
	when 3 then
		if is_dec then return cfmt.decompress_scratch_size(15) end
		return corph.enc_scratch_size(CRPH_TIER_CRAB_HAMMER, 15)
	when 4 then
		if is_dec then return cfmt.decompress_scratch_size(15) end
		return corph.enc_scratch_size(CRPH_TIER_ENDEAVOR, 15)
	when 5 then
		if is_dec then return 64 end
		return 65536
	when 6 then
		if is_dec then return 64 end
		return lz4f.hc_scratch_size()
	when 7 then
		if is_dec then return 64 end
		return 16384
	when 8 then
		if is_dec then return 64 end
		return 16384
	when 9 then
		if is_dec then return 64 end
		return lzoc.scratch_size()
	when 10 then
		if is_dec then return 64 end
		return 16384
	when 11 then
		return 16384
	when 12 then
		if is_dec then return 16264 end
		return 311176
	when 13 then
		if is_dec then return 16264 end
		return 311176
	when 14 then
		if is_dec then return 16264 end
		return 311176
	when 15 then
		return d64c.scratch_size()
	when 16 then
		if is_dec then return brotlic.dec_scratch_size() end
		return brotlic.enc_scratch_size()
	when 17 then
		if is_dec then return ZSTD_DEC_SCRATCH end
		return ZSTD_ENC_SCRATCH
	when 18 then
		return bzip2c.scratch_size(1)
	when 19 then
		return 64
	when 20 then return 64
	when 21 then return 64
	when 22 then return 64
	when 23 then
		if is_dec then return 64 end
		return 16384
	when 24 then
		if is_dec then return 64 end
		return 16384
	when 25 then
		if is_dec then return 64 end
		return 16384
	when 26 then return lzwc.scratch_size()
	when 27 then return lzwc.scratch_size()
	when 28 then return lz78c.scratch_size()
	when 29 then return 64
	when 30 then return ahuffc.scratch_size()
	when 31 then return arithc.scratch_size(0)
	when 32 then return arithc.scratch_size(1)
	when 33 then return lzhc.scratch_size(5)
	when 34 then return pkzipc.scratch_size()
	when 35 then return pkzipc.scratch_size()
	when 36 then return pkzipc.scratch_size()
	when 37 then return ppmdc.min_scratch_size()
	else
		return 64
	end
end

function codec_is_checksummed(codec_id: u32): bool
	if codec_id <= 5 or codec_id == 8 or codec_id == 14 or codec_id == 17 or codec_id == 18 or codec_id == 19 then
		return true
	end
	return false
end

function codec_has_scratch_len_check(codec_id: u32, is_dec: bool): bool
	if codec_id <= 4 then return true end
	if codec_id == 5 and (not is_dec) then return true end
	if codec_id >= 12 and codec_id <= 16 then return true end
	if codec_id == 18 then return true end
	if codec_id == 26 or codec_id == 27 or codec_id == 28 then return true end
	if codec_id >= 30 and codec_id <= 37 then return true end
	return false
end

function invoke_codec(call: *const CodecCall): (usize, bool)
	local cid = call.codec_id
	local is_dec = (call.is_dec ~= 0)
	local src = call.src
	local src_len = call.src_len
	local dst = call.dst
	local dst_cap = call.dst_cap
	local scr = call.scr
	local scr_len = call.scr_len
	local extra0 = call.extra0
	local orig_len = call.orig_len

	match cid
	when 0 then
		if not is_dec then
			local p: HCorphishEncParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64,
				tier = CRPH_TIER_AQUA_JET, effort = 3,
				flags = CRPH_FLAG_FRAME_CHECKSUM | CRPH_FLAG_QUANTUM_CRC,
				quantum_log = 15, facade_mode = CRPH_FACADE_NONE, lambda = 0
			}
			local n, ok = corph.compress((&p) as *const corph.CorphishEncParams)
			return n, ok
		end
		local dp: HCorphishDecParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		local n, ok = corph.decompress((&dp) as *const corph.CorphishDecParams)
		return n, ok
	when 1 then
		if not is_dec then
			local p: HCorphishEncParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64,
				tier = CRPH_TIER_WATER_GUN, effort = 3,
				flags = CRPH_FLAG_FRAME_CHECKSUM | CRPH_FLAG_QUANTUM_CRC | CRPH_FLAG_INDEPENDENT,
				quantum_log = 15, facade_mode = CRPH_FACADE_NONE, lambda = 0
			}
			local n, ok = corph.compress((&p) as *const corph.CorphishEncParams)
			return n, ok
		end
		local dp: HCorphishDecParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		local n, ok = corph.decompress((&dp) as *const corph.CorphishDecParams)
		return n, ok
	when 2 then
		if not is_dec then
			local p: HCorphishEncParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64,
				tier = CRPH_TIER_VICE_GRIP, effort = 3,
				flags = CRPH_FLAG_FRAME_CHECKSUM | CRPH_FLAG_QUANTUM_CRC,
				quantum_log = 15, facade_mode = CRPH_FACADE_NONE, lambda = 0
			}
			local n, ok = corph.compress((&p) as *const corph.CorphishEncParams)
			return n, ok
		end
		local dp: HCorphishDecParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		local n, ok = corph.decompress((&dp) as *const corph.CorphishDecParams)
		return n, ok
	when 3 then
		if not is_dec then
			local p: HCorphishEncParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64,
				tier = CRPH_TIER_CRAB_HAMMER, effort = 3,
				flags = CRPH_FLAG_FRAME_CHECKSUM | CRPH_FLAG_QUANTUM_CRC | CRPH_FLAG_INDEPENDENT,
				quantum_log = 15, facade_mode = CRPH_FACADE_NONE, lambda = 0
			}
			local n, ok = corph.compress((&p) as *const corph.CorphishEncParams)
			return n, ok
		end
		local dp: HCorphishDecParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		local n, ok = corph.decompress((&dp) as *const corph.CorphishDecParams)
		return n, ok
	when 4 then
		if not is_dec then
			local p: HCorphishEncParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64,
				tier = CRPH_TIER_ENDEAVOR, effort = 3,
				flags = CRPH_FLAG_FRAME_CHECKSUM | CRPH_FLAG_QUANTUM_CRC | CRPH_FLAG_INDEPENDENT | CRPH_FLAG_SEEK_TABLE,
				quantum_log = 15, facade_mode = CRPH_FACADE_AUTO, lambda = 0
			}
			local n, ok = corph.compress((&p) as *const corph.CorphishEncParams)
			return n, ok
		end
		local dp: HCorphishDecParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		local n, ok = corph.decompress((&dp) as *const corph.CorphishDecParams)
		return n, ok
	when 5 then
		if not is_dec then
			local p: lz4f.Lz4FrameEncParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64,
				flags = 7, level = 0
			}
			local n, ok = lz4f.frame_compress(&p)
			return n, ok
		end
		local dp: lz4f.Lz4FrameDecParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64, out_len = 0
		}
		local n, ok = lz4f.frame_decompress(&dp)
		return n, ok
	when 6 then
		if not is_dec then
			local p: lz4f.Lz4HcParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, level = 6, _pad = 0
			}
			local n, ok = lz4f.hc_compress(&p)
			return n, ok
		end
		local n, ok = lz4b.decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 7 then
		if not is_dec then
			local p: snap.SnappyParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64, scratch = scr as u64
			}
			local n, ok = snap.compress(&p)
			return n, ok
		end
		local n, ok = snap.decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 8 then
		if not is_dec then
			local p: snap.SnappyParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64, scratch = scr as u64
			}
			local n, ok = snap.frame_compress(&p)
			return n, ok
		end
		local n, ok = snap.frame_decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 9 then
		if not is_dec then
			local p: lzoc.LzoParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64, scratch = scr as u64
			}
			local n, ok = lzoc.compress(&p)
			return n, ok
		end
		local n, ok = lzoc.decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 10 then
		if not is_dec then
			local p: lzfsec.LzfseParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64, scratch = scr as u64
			}
			local n, ok = lzfsec.lzvn_compress(&p)
			return n, ok
		end
		local n, ok = lzfsec.lzvn_decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 11 then
		local p: lzfsec.LzfseParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64, scratch = scr as u64
		}
		if not is_dec then
			local n, ok = lzfsec.compress(&p)
			return n, ok
		end
		local n, ok = lzfsec.decompress(&p)
		return n, ok
	when 12 then
		local p: HBufScrU32U32Params = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 0x5D, p1 = 4096
		}
		if not is_dec then
			local n, ok = lzmac.lzma_encode((&p) as *const lzmac.LzmaParams)
			return n, ok
		end
		local n, ok = lzmac.lzma_decode((&p) as *const lzmac.LzmaParams)
		return n, ok
	when 13 then
		local p: HBufScrU32U32Params = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 0x5D, p1 = 4096
		}
		if not is_dec then
			local n, ok = lzmac.lzma2_encode((&p) as *const lzmac.LzmaParams)
			return n, ok
		end
		local n, ok = lzmac.lzma2_decode((&p) as *const lzmac.LzmaParams)
		return n, ok
	when 14 then
		local p: HBufScrU32U32Params = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 0x5D, p1 = 4096
		}
		if not is_dec then
			local n, ok = lzmac.xz_compress((&p) as *const lzmac.LzmaParams)
			return n, ok
		end
		local n, ok = lzmac.xz_decompress((&p) as *const lzmac.LzmaParams)
		return n, ok
	when 15 then
		local p: HBufScrParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		if not is_dec then
			local n, ok = d64c.compress((&p) as *const d64c.Deflate64Params)
			return n, ok
		end
		local n, ok = d64c.decompress((&p) as *const d64c.Deflate64Params)
		return n, ok
	when 16 then
		local p: brotlic.BrotliParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		if not is_dec then
			local n, ok = brotlic.compress(&p)
			return n, ok
		end
		local n, ok = brotlic.decompress(&p)
		return n, ok
	when 17 then
		if not is_dec then
			local n, err = zstdc.compress(src, src_len, dst, dst_cap, scr)
			return n, (err == 0)
		end
		local n, err = zstdc.decompress(src, src_len, dst, dst_cap, scr)
		return n, (err == 0)
	when 18 then
		if not is_dec then
			local r = bzip2c.compress(src, src_len, dst, dst_cap, scr, scr_len)
			if r < 0 then return 0, false end
			return r as usize, true
		end
		local r = bzip2c.decompress(src, src_len, dst, dst_cap, scr, scr_len)
		if r < 0 then return 0, false end
		return r as usize, true
	when 19 then
		if not is_dec then
			local r = gzipc.compress(src, src_len, dst, dst_cap)
			if r < 0 then return 0, false end
			return r as usize, true
		end
		local r = gzipc.decompress(src, src_len, dst, dst_cap)
		if r < 0 then return 0, false end
		return r as usize, true
	when 20 then
		if not is_dec then
			local n, ok = rlec.packbits_compress(src, src_len, dst, dst_cap)
			return n, ok
		end
		local n, ok = rlec.packbits_decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 21 then
		if not is_dec then
			local n, ok = rlec.pcx_compress(src, src_len, dst, dst_cap)
			return n, ok
		end
		local n, ok = rlec.pcx_decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 22 then
		local p: HTgaRleParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			bpp = 4, _pad = 0
		}
		if not is_dec then
			local n, ok = rlec.tga_compress_bpp((&p) as *const rlec.TgaRleParams)
			return n, ok
		end
		local n, ok = rlec.tga_decompress_bpp((&p) as *const rlec.TgaRleParams)
		return n, ok
	when 23 then
		if not is_dec then
			local p: HBufScrParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64
			}
			local n, ok = lzssc.compress((&p) as *const lzssc.LzssParams)
			return n, ok
		end
		local n, ok = lzssc.decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 24 then
		if not is_dec then
			local p: HBufScrParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64
			}
			local n, ok = lzssc.gba_lz10_compress((&p) as *const lzssc.LzssParams)
			return n, ok
		end
		local n, ok = lzssc.gba_lz10_decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 25 then
		if not is_dec then
			local p: HBufScrParams = {
				src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
				scratch = scr as u64, scratch_len = scr_len as u64
			}
			local n, ok = lzssc.gba_lz11_compress((&p) as *const lzssc.LzssParams)
			return n, ok
		end
		local n, ok = lzssc.gba_lz11_decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 26 then
		local p: HBufScrU32U32Params = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 0, p1 = 12
		}
		if not is_dec then
			local n, ok = lzwc.compress((&p) as *const lzwc.LzwParams)
			return n, ok
		end
		local n, ok = lzwc.decompress((&p) as *const lzwc.LzwParams)
		return n, ok
	when 27 then
		local v: u32 = 1
		local prm: u32 = 8
		if (extra0 % 3) == 1 then
			v = 2
			prm = 0
		elseif (extra0 % 3) == 2 then
			v = 3
			prm = 0
		end
		local p: HBufScrU32U32Params = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = v, p1 = prm
		}
		if not is_dec then
			local n, ok = lzwc.compress((&p) as *const lzwc.LzwParams)
			return n, ok
		end
		local n, ok = lzwc.decompress((&p) as *const lzwc.LzwParams)
		return n, ok
	when 28 then
		local p: HBufScrParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		if not is_dec then
			local n, ok = lz78c.compress((&p) as *const lz78c.Lz78Params)
			return n, ok
		end
		local n, ok = lz78c.decompress((&p) as *const lz78c.Lz78Params)
		return n, ok
	when 29 then
		if not is_dec then
			local n, ok = sfc.compress(src, src_len, dst, dst_cap)
			return n, ok
		end
		local n, ok = sfc.decompress(src, src_len, dst, dst_cap)
		return n, ok
	when 30 then
		local p: HBufScrParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64
		}
		if not is_dec then
			local n, ok = ahuffc.compress((&p) as *const ahuffc.AdapHuffParams)
			return n, ok
		end
		local n, ok = ahuffc.decompress((&p) as *const ahuffc.AdapHuffParams)
		return n, ok
	when 31 then
		local p: HBufScrU32U32Params = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 0, p1 = 0
		}
		if not is_dec then
			local n, ok = arithc.compress((&p) as *const arithc.ArithParams)
			return n, ok
		end
		local n, ok = arithc.decompress((&p) as *const arithc.ArithParams)
		return n, ok
	when 32 then
		local p: HBufScrU32U32Params = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 1, p1 = 0
		}
		if not is_dec then
			local n, ok = arithc.compress((&p) as *const arithc.ArithParams)
			return n, ok
		end
		local n, ok = arithc.decompress((&p) as *const arithc.ArithParams)
		return n, ok
	when 33 then
		local p: HBufScrU32U32Params = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 5, p1 = 0
		}
		if not is_dec then
			local n, ok = lzhc.compress((&p) as *const lzhc.LzhParams)
			return n, ok
		end
		local n, ok = lzhc.decompress((&p) as *const lzhc.LzhParams)
		return n, ok
	when 34 then
		local p: HBufScrU32OrigParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 0, p1 = 0, orig_len = orig_len as u64
		}
		if not is_dec then
			local n, ok = pkzipc.shrink_compress((&p) as *const pkzipc.PkzipLegacyParams)
			return n, ok
		end
		local n, ok = pkzipc.shrink_decompress((&p) as *const pkzipc.PkzipLegacyParams)
		return n, ok
	when 35 then
		local p: HBufScrU32OrigParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 4, p1 = 0, orig_len = orig_len as u64
		}
		if not is_dec then
			local n, ok = pkzipc.reduce_compress((&p) as *const pkzipc.PkzipLegacyParams)
			return n, ok
		end
		local n, ok = pkzipc.reduce_decompress((&p) as *const pkzipc.PkzipLegacyParams)
		return n, ok
	when 36 then
		local p: HBufScrU32OrigParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 3, p1 = 0, orig_len = orig_len as u64
		}
		if not is_dec then
			local n, ok = pkzipc.implode_compress((&p) as *const pkzipc.PkzipLegacyParams)
			return n, ok
		end
		local n, ok = pkzipc.implode_decompress((&p) as *const pkzipc.PkzipLegacyParams)
		return n, ok
	when 37 then
		local p: HBufScrU32OrigParams = {
			src = src as u64, src_len = src_len as u64, dst = dst as u64, dst_cap = dst_cap as u64,
			scratch = scr as u64, scratch_len = scr_len as u64, p0 = 4, p1 = 0, orig_len = orig_len as u64
		}
		if not is_dec then
			local n, ok = ppmdc.compress((&p) as *const ppmdc.PpmdParams)
			return n, ok
		end
		local n, ok = ppmdc.decompress((&p) as *const ppmdc.PpmdParams)
		return n, ok
	else
		return 0, false
	end
end

// ============================================================================
// Dual-Pattern Differential Canary Runner (Catches 1B OOB Write & 1B OOB Read!)
// ============================================================================

function run_codec_dual(c: *CompVaporCap, req: *const CodecCall): (usize, bool)
	c.dual_runs = c.dual_runs + 1
	local src_len = req.src_len
	local dst_cap = req.dst_cap
	local scr_len = req.scr_len

	// Run A: Pattern 0 (0xA5..)
	local s_a = sandwich_init(c.src_box, src_len, 0)
	copy_bytes(s_a, req.src, src_len)
	local d_a = sandwich_init(c.dst_box, dst_cap, 0)
	sandwich_poison(d_a, dst_cap, 0)
	local sc_a = sandwich_init(c.scratch_box, scr_len, 0)
	sandwich_poison(sc_a, scr_len, 0)

	local call_a: CodecCall = {
		codec_id = req.codec_id, is_dec = req.is_dec, extra0 = req.extra0, _pad = 0,
		src = s_a, src_len = src_len, dst = d_a, dst_cap = dst_cap,
		scr = sc_a, scr_len = scr_len, orig_len = req.orig_len, save_out = nil
	}
	local len_a, ok_a = invoke_codec(&call_a)
	if not sandwich_check(c, c.src_box, src_len, 0) then return 0, false end
	if not sandwich_check(c, c.dst_box, dst_cap, 0) then return 0, false end
	if not sandwich_check(c, c.scratch_box, scr_len, 0) then return 0, false end

	local hash_a: u64 = 0
	if ok_a then
		if len_a > dst_cap then
			if c.inv_code == 0 then c.inv_code = INV_CANARY_WRITE end
			return 0, false
		end
		hash_a = hash_bytes(d_a, len_a)
		if req.save_out ~= nil then
			copy_bytes(req.save_out, d_a, len_a)
		end
	end

	// Run B: Pattern 1 (0x5A..)
	local s_b = sandwich_init(c.src_box, src_len, 1)
	copy_bytes(s_b, req.src, src_len)
	local d_b = sandwich_init(c.dst_box, dst_cap, 1)
	sandwich_poison(d_b, dst_cap, 1)
	local sc_b = sandwich_init(c.scratch_box, scr_len, 1)
	sandwich_poison(sc_b, scr_len, 1)

	local call_b: CodecCall = {
		codec_id = req.codec_id, is_dec = req.is_dec, extra0 = req.extra0, _pad = 0,
		src = s_b, src_len = src_len, dst = d_b, dst_cap = dst_cap,
		scr = sc_b, scr_len = scr_len, orig_len = req.orig_len, save_out = nil
	}
	local len_b, ok_b = invoke_codec(&call_b)
	if not sandwich_check(c, c.src_box, src_len, 1) then return 0, false end
	if not sandwich_check(c, c.dst_box, dst_cap, 1) then return 0, false end
	if not sandwich_check(c, c.scratch_box, scr_len, 1) then return 0, false end

	if ok_a ~= ok_b then
		if c.inv_code == 0 then c.inv_code = INV_CANARY_READ end
		return 0, false
	end
	if ok_a then
		if len_a ~= len_b then
			if c.inv_code == 0 then c.inv_code = INV_CANARY_READ end
			return 0, false
		end
		local hash_b = hash_bytes(d_b, len_b)
		if hash_a ~= hash_b then
			if c.inv_code == 0 then c.inv_code = INV_CANARY_READ end
			return 0, false
		end
	end

	// Fold content-only deterministic metadata into snap_hash digest (NEVER pointers!)
	local ok_bit: u64 = 0
	if ok_a then ok_bit = 1 end
	c.digest = mix64(c.digest, ((req.codec_id as u64) << 32) | ((req.is_dec as u64) << 16) | ok_bit)
	if ok_a then
		c.digest = mix64(c.digest, (len_a as u64) ^ hash_a)
	end
	return len_a, ok_a
end

// ============================================================================
// Adversarial Attack Suites (Mapped to VAPOR Pokemon Moves)
// ============================================================================

function attack_will_o_wisp(c: *CompVaporCap, codec_id: u32, comp_len: usize, plain_len: usize, extra0: u32)
	if comp_len == 0 then return end
	local dec_scr = codec_scratch_need(codec_id, true)
	local strict_csum = codec_is_checksummed(codec_id)

	local offsets: [4]usize
	offsets[0] = 0
	offsets[1] = comp_len / 4
	offsets[2] = comp_len / 2
	offsets[3] = comp_len - 1

	for k in 0 ..< 4 do
		local pos = offsets[k]
		if pos < comp_len then
			local sh: u64 = (((k as u64) + (codec_id as u64)) & 7)
			local mask: u8 = ((1 as u64) << sh) as u8
			c.comp_buf[pos] = c.comp_buf[pos] ^ mask
			local req: CodecCall = {
				codec_id = codec_id, is_dec = 1, extra0 = extra0, _pad = 0,
				src = c.comp_buf, src_len = comp_len, dst = nil, dst_cap = plain_len + 64,
				scr = nil, scr_len = dec_scr, orig_len = plain_len, save_out = nil
			}
			local _, ok = run_codec_dual(c, &req)
			c.comp_buf[pos] = c.comp_buf[pos] ^ mask
			if c.inv_code ~= 0 then return end
			if strict_csum then
				if ok then
					c.inv_code = INV_CHECKSUM_BYPASS
					return
				end
				c.checksum_rejects = c.checksum_rejects + 1
			end
		end
	end
end

function attack_smokescreen(c: *CompVaporCap, codec_id: u32, comp_len: usize, plain_len: usize, extra0: u32)
	local dec_scr = codec_scratch_need(codec_id, true)

	local truncs: [5]usize
	truncs[0] = 0
	truncs[1] = 1
	truncs[2] = 7
	truncs[3] = comp_len / 2
	truncs[4] = 0
	if comp_len > 0 then truncs[4] = comp_len - 1 end

	for i in 0 ..< 5 do
		local tlen = truncs[i]
		if tlen < comp_len then
			local req: CodecCall = {
				codec_id = codec_id, is_dec = 1, extra0 = extra0, _pad = 0,
				src = c.comp_buf, src_len = tlen, dst = nil, dst_cap = plain_len + 64,
				scr = nil, scr_len = dec_scr, orig_len = plain_len, save_out = nil
			}
			local _, ok = run_codec_dual(c, &req)
			if c.inv_code ~= 0 then return end
			if not ok then
				c.smoke_rejects = c.smoke_rejects + 1
			end
		end
	end

	// Shrink dst_cap: exact_out_len - 1 and 0 -> MUST reject cleanly + untouched post-canary!
	if plain_len > 0 then
		local req1: CodecCall = {
			codec_id = codec_id, is_dec = 1, extra0 = extra0, _pad = 0,
			src = c.comp_buf, src_len = comp_len, dst = nil, dst_cap = plain_len - 1,
			scr = nil, scr_len = dec_scr, orig_len = plain_len, save_out = nil
		}
		local _, ok1 = run_codec_dual(c, &req1)
		if c.inv_code ~= 0 then return end
		if ok1 then
			c.inv_code = INV_REJECT_EXPECTED
			return
		end
		c.smoke_rejects = c.smoke_rejects + 1

		local req0: CodecCall = {
			codec_id = codec_id, is_dec = 1, extra0 = extra0, _pad = 0,
			src = c.comp_buf, src_len = comp_len, dst = nil, dst_cap = 0,
			scr = nil, scr_len = dec_scr, orig_len = plain_len, save_out = nil
		}
		local _, ok0 = run_codec_dual(c, &req0)
		if c.inv_code ~= 0 then return end
		if ok0 then
			c.inv_code = INV_REJECT_EXPECTED
			return
		end
		c.smoke_rejects = c.smoke_rejects + 1
	end
end

function attack_confuse_ray(c: *CompVaporCap)
	fill_payload(c.plain_buf, 1024, 1, 0xC04F05E)
	local enc_scr = corph.enc_scratch_size(CRPH_TIER_CRAB_HAMMER, 15)
	local req_e: CodecCall = {
		codec_id = 3, is_dec = 0, extra0 = 0, _pad = 0,
		src = c.plain_buf, src_len = 1024, dst = nil, dst_cap = 4096,
		scr = nil, scr_len = enc_scr, orig_len = 1024, save_out = c.comp_buf
	}
	local clen, cok = run_codec_dual(c, &req_e)
	if (not cok) or c.inv_code ~= 0 then return end

	// 1. Corphish quantum_log = 20 with only 128 KiB scratch -> MUST reject!
	local saved_qlog = c.comp_buf[6]
	c.comp_buf[6] = 20
	local req1: CodecCall = {
		codec_id = 3, is_dec = 1, extra0 = 0, _pad = 0,
		src = c.comp_buf, src_len = clen, dst = nil, dst_cap = 2048,
		scr = nil, scr_len = 131072, orig_len = 1024, save_out = nil
	}
	local _, ok1 = run_codec_dual(c, &req1)
	c.comp_buf[6] = saved_qlog
	if c.inv_code ~= 0 then return end
	if ok1 then c.inv_code = INV_REJECT_EXPECTED return end
	c.confuse_rejects = c.confuse_rejects + 1

	// 2. Corphish facade_id != 0 with QFLAG_RESET_HISTORY == 0 -> MUST reject!
	local saved_flags = c.comp_buf[5]
	local saved_fac = c.comp_buf[17]
	local saved_qfl = c.comp_buf[18]
	c.comp_buf[5] = 0
	c.comp_buf[17] = CRPH_FACADE_DELTA1 as u8
	c.comp_buf[18] = saved_qfl & (0xFF ^ CRPH_QFLAG_RESET_HISTORY)
	local dec_scr = cfmt.decompress_scratch_size(15)
	local req2: CodecCall = {
		codec_id = 3, is_dec = 1, extra0 = 0, _pad = 0,
		src = c.comp_buf, src_len = clen, dst = nil, dst_cap = 2048,
		scr = nil, scr_len = dec_scr, orig_len = 1024, save_out = nil
	}
	local _, ok2 = run_codec_dual(c, &req2)
	c.comp_buf[5] = saved_flags
	c.comp_buf[17] = saved_fac
	c.comp_buf[18] = saved_qfl
	if c.inv_code ~= 0 then return end
	if ok2 then c.inv_code = INV_REJECT_EXPECTED return end
	c.confuse_rejects = c.confuse_rejects + 1

	// 3. Corphish CrabHammer ctx_mode = 6 and ctx_mode = 7 -> MUST reject!
	for bad_ctx in 6 ..< 8 do
		c.comp_buf[5] = 0
		c.comp_buf[18] = (saved_qfl & 0xF1) | ((bad_ctx << 1) as u8)
		local req3: CodecCall = {
			codec_id = 3, is_dec = 1, extra0 = 0, _pad = 0,
			src = c.comp_buf, src_len = clen, dst = nil, dst_cap = 2048,
			scr = nil, scr_len = dec_scr, orig_len = 1024, save_out = nil
		}
		local _, ok3 = run_codec_dual(c, &req3)
		c.comp_buf[5] = saved_flags
		c.comp_buf[18] = saved_qfl
		if c.inv_code ~= 0 then return end
		if ok3 then c.inv_code = INV_REJECT_EXPECTED return end
		c.confuse_rejects = c.confuse_rejects + 1
	end

	// 4. Corphish ENT_RANS4 opcode 0xE0 in frequency header -> MUST reject!
	local bad_rans: [16]u8
	for i in 0 ..< 16 do bad_rans[i] = 0 end
	bad_rans[0] = 3
	bad_rans[1] = 16
	bad_rans[2] = 10
	bad_rans[3] = 0xE0
	local es_len = cent.dec_scratch_size()
	for pat in 0 ..< 2 do
		local s = sandwich_init(c.src_box, 16, pat as u8)
		copy_bytes(s, &bad_rans[0], 16)
		local d = sandwich_init(c.dst_box, 64, pat as u8)
		sandwich_poison(d, 64, pat as u8)
		local sc = sandwich_init(c.scratch_box, es_len, pat as u8)
		sandwich_poison(sc, es_len, pat as u8)
		local out_p: u64 = 0
		local out_l: usize = 0
		local ep: HEntropyDecParams = {
			src = s as u64, src_len = 16, dst = d as u64, max_raw_len = 64,
			scratch = sc as u64, scratch_len = es_len as u64,
			out_ptr = (&out_p) as u64, out_raw_len = (&out_l) as u64
		}
		local _, ok4 = cent.decode((&ep) as *const cent.EntropyDecParams)
		if not sandwich_check(c, c.src_box, 16, pat as u8) then return end
		if not sandwich_check(c, c.dst_box, 64, pat as u8) then return end
		if not sandwich_check(c, c.scratch_box, es_len, pat as u8) then return end
		if ok4 then c.inv_code = INV_REJECT_EXPECTED return end
	end
	c.confuse_rejects = c.confuse_rejects + 1

	// 5. Corphish ENT_HUFF4 bad Kraft sum -> MUST reject!
	local bad_huff: [16]u8
	for i in 0 ..< 16 do bad_huff[i] = 0 end
	bad_huff[0] = 2
	bad_huff[1] = 16
	bad_huff[2] = 10
	bad_huff[3] = 4
	bad_huff[5] = 1
	bad_huff[6] = 1
	bad_huff[7] = 1
	bad_huff[8] = 1
	for pat in 0 ..< 2 do
		local s = sandwich_init(c.src_box, 16, pat as u8)
		copy_bytes(s, &bad_huff[0], 16)
		local d = sandwich_init(c.dst_box, 64, pat as u8)
		sandwich_poison(d, 64, pat as u8)
		local sc = sandwich_init(c.scratch_box, es_len, pat as u8)
		sandwich_poison(sc, es_len, pat as u8)
		local out_p: u64 = 0
		local out_l: usize = 0
		local ep: HEntropyDecParams = {
			src = s as u64, src_len = 16, dst = d as u64, max_raw_len = 64,
			scratch = sc as u64, scratch_len = es_len as u64,
			out_ptr = (&out_p) as u64, out_raw_len = (&out_l) as u64
		}
		local _, ok5 = cent.decode((&ep) as *const cent.EntropyDecParams)
		if not sandwich_check(c, c.src_box, 16, pat as u8) then return end
		if not sandwich_check(c, c.dst_box, 64, pat as u8) then return end
		if not sandwich_check(c, c.scratch_box, es_len, pat as u8) then return end
		if ok5 then c.inv_code = INV_REJECT_EXPECTED return end
	end
	c.confuse_rejects = c.confuse_rejects + 1

	// 6. Corphish AquaJet explicit off == 0 -> MUST reject!
	local bad_aj: [4]u8
	bad_aj[0] = 0x39
	bad_aj[1] = 0x41
	bad_aj[2] = 0x00
	bad_aj[3] = 0x00
	local reps: [3]u32
	reps[0] = 1
	reps[1] = 4
	reps[2] = 8
	for pat in 0 ..< 2 do
		local s = sandwich_init(c.src_box, 4, pat as u8)
		copy_bytes(s, &bad_aj[0], 4)
		local d = sandwich_init(c.dst_box, 64, pat as u8)
		sandwich_poison(d, 64, pat as u8)
		local ap: HAquaJetParams = {
			src = s as u64, src_len = 4, dst = d as u64, dst_cap = 64,
			scratch = 0, scratch_len = 0, hist_base = d as u64, hist_pos = 0,
			rep_ptr = (&reps[0]) as u64
		}
		local _, ok6 = caj.decode_quantum((&ap) as *const caj.AquaJetParams)
		if not sandwich_check(c, c.src_box, 4, pat as u8) then return end
		if not sandwich_check(c, c.dst_box, 64, pat as u8) then return end
		if ok6 then c.inv_code = INV_REJECT_EXPECTED return end
	end
	c.confuse_rejects = c.confuse_rejects + 1

	// 7. LZMA bad props byte (225..255) -> MUST reject!
	local bad_lzma: [20]u8
	for i in 0 ..< 20 do bad_lzma[i] = 0 end
	bad_lzma[0] = 225
	bad_lzma[2] = 16
	bad_lzma[5] = 16
	local lscr = lzmac.lzma_scratch_size(3, 0, 4096)
	local req7: CodecCall = {
		codec_id = 12, is_dec = 1, extra0 = 0, _pad = 0,
		src = &bad_lzma[0], src_len = 20, dst = nil, dst_cap = 64,
		scr = nil, scr_len = lscr, orig_len = 16, save_out = nil
	}
	local _, ok7 = run_codec_dual(c, &req7)
	if c.inv_code ~= 0 then return end
	if ok7 then c.inv_code = INV_REJECT_EXPECTED return end
	c.confuse_rejects = c.confuse_rejects + 1

	// 8. Brotli reserved WBITS -> MUST reject!
	local bad_br: [4]u8
	bad_br[0] = 0x11
	bad_br[1] = 0xFF
	bad_br[2] = 0xFF
	bad_br[3] = 0xFF
	local bscr = brotlic.dec_scratch_size()
	local req8: CodecCall = {
		codec_id = 16, is_dec = 1, extra0 = 0, _pad = 0,
		src = &bad_br[0], src_len = 4, dst = nil, dst_cap = 64,
		scr = nil, scr_len = bscr, orig_len = 16, save_out = nil
	}
	local _, ok8 = run_codec_dual(c, &req8)
	if c.inv_code ~= 0 then return end
	if ok8 then c.inv_code = INV_REJECT_EXPECTED return end
	c.confuse_rejects = c.confuse_rejects + 1
end

function attack_double_team(c: *CompVaporCap)
	// 1. Test ALL 11 Corphish Facade transforms (0..10): out-of-place round-trip + in-place aliasing contract!
	local flen: usize = 256
	fill_payload(c.plain_buf, flen, 2, 0xD0B1E)

	for fid in 0 ..< 11 do
		local f32 = fid as u32
		local must_reject_inplace = (f32 == CRPH_FACADE_SHUFFLE2) or (f32 == CRPH_FACADE_SHUFFLE4) or (f32 == CRPH_FACADE_SHUFFLE8) or (f32 == CRPH_FACADE_BCN_8B) or (f32 == CRPH_FACADE_BCN_16B)

		for pat in 0 ..< 2 do
			local s = sandwich_init(c.src_box, flen, pat as u8)
			copy_bytes(s, c.plain_buf, flen)
			local d = sandwich_init(c.dst_box, flen, pat as u8)
			sandwich_poison(d, flen, pat as u8)
			local fp_e: HFacadeParams = {
				src = s as u64, len = flen as u64, dst = d as u64, facade_id = f32, start_ip = 0x1000
			}
			local eok = cfac.encode((&fp_e) as *const cfac.FacadeParams)
			if not sandwich_check(c, c.src_box, flen, pat as u8) then return end
			if not sandwich_check(c, c.dst_box, flen, pat as u8) then return end
			if not eok then c.inv_code = INV_ROUNDTRIP return end

			local out = sandwich_init(c.alt_box, flen, pat as u8)
			sandwich_poison(out, flen, pat as u8)
			local fp_d: HFacadeParams = {
				src = d as u64, len = flen as u64, dst = out as u64, facade_id = f32, start_ip = 0x1000
			}
			local dok = cfac.decode((&fp_d) as *const cfac.FacadeParams)
			if not sandwich_check(c, c.dst_box, flen, pat as u8) then return end
			if not sandwich_check(c, c.alt_box, flen, pat as u8) then return end
			if (not dok) or (not bytes_equal(out, c.plain_buf, flen)) then
				c.inv_code = INV_ROUNDTRIP
				return
			end
		end

		// In-place aliasing check (src == dst): SHUFFLE*/BCN* MUST reject, DELTA*/BCJ*/NONE MUST accept & round-trip!
		local buf = sandwich_init(c.src_box, flen, 0)
		copy_bytes(buf, c.plain_buf, flen)
		local fp_ip: HFacadeParams = {
			src = buf as u64, len = flen as u64, dst = buf as u64, facade_id = f32, start_ip = 0x1000
		}
		local ip_eok = cfac.encode((&fp_ip) as *const cfac.FacadeParams)
		if not sandwich_check(c, c.src_box, flen, 0) then return end
		if must_reject_inplace then
			if ip_eok then c.inv_code = INV_REJECT_EXPECTED return end
			local ip_dok = cfac.decode((&fp_ip) as *const cfac.FacadeParams)
			if not sandwich_check(c, c.src_box, flen, 0) then return end
			if ip_dok then c.inv_code = INV_REJECT_EXPECTED return end
		else
			if not ip_eok then c.inv_code = INV_ROUNDTRIP return end
			local ip_dok = cfac.decode((&fp_ip) as *const cfac.FacadeParams)
			if not sandwich_check(c, c.src_box, flen, 0) then return end
			if (not ip_dok) or (not bytes_equal(buf, c.plain_buf, flen)) then
				c.inv_code = INV_ROUNDTRIP
				return
			end
		end
		c.double_checks = c.double_checks + 1
	end

	// 2. Multi-quantum Corphish SEEK random-access decompress_quantum (3 quanta: 70000 bytes, qlog=15)
	local big_len: usize = 70000
	fill_payload(c.plain_buf, big_len, 1, 0x5EE47000)
	local enc_scr = corph.enc_scratch_size(CRPH_TIER_AQUA_JET, 15)
	local s_enc = sandwich_init(c.src_box, big_len, 0)
	copy_bytes(s_enc, c.plain_buf, big_len)
	local d_enc = sandwich_init(c.dst_box, 90000, 0)
	sandwich_poison(d_enc, 90000, 0)
	local sc_enc = sandwich_init(c.scratch_box, enc_scr, 0)
	sandwich_poison(sc_enc, enc_scr, 0)
	local ep: HCorphishEncParams = {
		src = s_enc as u64, src_len = big_len as u64, dst = d_enc as u64, dst_cap = 90000,
		scratch = sc_enc as u64, scratch_len = enc_scr as u64,
		tier = CRPH_TIER_AQUA_JET, effort = 3,
		flags = CRPH_FLAG_FRAME_CHECKSUM | CRPH_FLAG_QUANTUM_CRC | CRPH_FLAG_INDEPENDENT | CRPH_FLAG_SEEK_TABLE,
		quantum_log = 15, facade_mode = CRPH_FACADE_NONE, lambda = 0
	}
	local clen, cok = corph.compress((&ep) as *const corph.CorphishEncParams)
	if not sandwich_check(c, c.src_box, big_len, 0) then return end
	if not sandwich_check(c, c.dst_box, 90000, 0) then return end
	if not sandwich_check(c, c.scratch_box, enc_scr, 0) then return end
	if not cok then c.inv_code = INV_ROUNDTRIP return end
	copy_bytes(c.comp_buf, d_enc, clen)

	// Random-access decode q_idx = 2, 0, 1 (out of order!) and out-of-range q_idx = 3!
	local dec_scr = cfmt.decompress_scratch_size(15)
	local q_order: [3]u32
	q_order[0] = 2
	q_order[1] = 0
	q_order[2] = 1
	for qi in 0 ..< 3 do
		local qidx = q_order[qi]
		local exp_off: usize = (qidx as usize) * 32768
		local exp_len: usize = 32768
		if exp_off + exp_len > big_len then exp_len = big_len - exp_off end

		local s_q = sandwich_init(c.src_box, clen, 1)
		copy_bytes(s_q, c.comp_buf, clen)
		local d_q = sandwich_init(c.dst_box, exp_len, 1)
		sandwich_poison(d_q, exp_len, 1)
		local sc_q = sandwich_init(c.scratch_box, dec_scr, 1)
		sandwich_poison(sc_q, dec_scr, 1)
		local dp: HCorphishDecParams = {
			src = s_q as u64, src_len = clen as u64, dst = d_q as u64, dst_cap = exp_len as u64,
			scratch = sc_q as u64, scratch_len = dec_scr as u64
		}
		local qn, qok = corph.decompress_quantum((&dp) as *const corph.CorphishDecParams, qidx)
		if not sandwich_check(c, c.src_box, clen, 1) then return end
		if not sandwich_check(c, c.dst_box, exp_len, 1) then return end
		if not sandwich_check(c, c.scratch_box, dec_scr, 1) then return end
		if (not qok) or qn ~= exp_len or (not bytes_equal(d_q, &c.plain_buf[exp_off], exp_len)) then
			c.inv_code = INV_ROUNDTRIP
			return
		end
		c.digest = mix64(c.digest, hash_bytes(d_q, qn))
		c.double_checks = c.double_checks + 1
	end

	local s_oob = sandwich_init(c.src_box, clen, 0)
	copy_bytes(s_oob, c.comp_buf, clen)
	local d_oob = sandwich_init(c.dst_box, 32768, 0)
	local sc_oob = sandwich_init(c.scratch_box, dec_scr, 0)
	local dp_oob: HCorphishDecParams = {
		src = s_oob as u64, src_len = clen as u64, dst = d_oob as u64, dst_cap = 32768,
		scratch = sc_oob as u64, scratch_len = dec_scr as u64
	}
	local _, oob_ok = corph.decompress_quantum((&dp_oob) as *const corph.CorphishDecParams, 3)
	if not sandwich_check(c, c.src_box, clen, 0) then return end
	if not sandwich_check(c, c.dst_box, 32768, 0) then return end
	if not sandwich_check(c, c.scratch_box, dec_scr, 0) then return end
	if oob_ok then c.inv_code = INV_REJECT_EXPECTED return end
	c.double_checks = c.double_checks + 1
end

function attack_toxic(c: *CompVaporCap, codec_id: u32, comp_len: usize, plain_len: usize, extra0: u32)
	if codec_has_scratch_len_check(codec_id, false) then
		local req_s = codec_scratch_need(codec_id, false)
		if req_s > 1 then
			local req: CodecCall = {
				codec_id = codec_id, is_dec = 0, extra0 = extra0, _pad = 0,
				src = c.plain_buf, src_len = plain_len, dst = nil, dst_cap = plain_len + 4096,
				scr = nil, scr_len = req_s - 1, orig_len = plain_len, save_out = nil
			}
			local _, ok = run_codec_dual(c, &req)
			if c.inv_code ~= 0 then return end
			if ok then c.inv_code = INV_REJECT_EXPECTED return end
			c.toxic_rejects = c.toxic_rejects + 1
		end
	end
	if codec_has_scratch_len_check(codec_id, true) and comp_len > 0 then
		local req_s = codec_scratch_need(codec_id, true)
		// LZMA2/.xz uncompressed chunks only need 256B state on decode, so shrink to 255 for unconditional reject
		if (codec_id == 13 or codec_id == 14) and req_s > 256 then req_s = 256 end
		if req_s > 1 then
			local req: CodecCall = {
				codec_id = codec_id, is_dec = 1, extra0 = extra0, _pad = 0,
				src = c.comp_buf, src_len = comp_len, dst = nil, dst_cap = plain_len + 64,
				scr = nil, scr_len = req_s - 1, orig_len = plain_len, save_out = nil
			}
			local _, ok = run_codec_dual(c, &req)
			if c.inv_code ~= 0 then return end
			if ok then c.inv_code = INV_REJECT_EXPECTED return end
			c.toxic_rejects = c.toxic_rejects + 1
		end
	end
end

function attack_disable(c: *CompVaporCap)
	local nil_enc: *const corph.CorphishEncParams = nil
	local _, ok0 = corph.compress(nil_enc)
	if ok0 then c.inv_code = INV_REJECT_EXPECTED return end
	local nil_dec: *const corph.CorphishDecParams = nil
	local _, ok1 = corph.decompress(nil_dec)
	if ok1 then c.inv_code = INV_REJECT_EXPECTED return end
	local _, ok2 = corph.decompress_quantum(nil_dec, 0)
	if ok2 then c.inv_code = INV_REJECT_EXPECTED return end

	local p_null: HCorphishEncParams = {
		src = 0, src_len = 64, dst = c.dst_box as u64, dst_cap = 256,
		scratch = c.scratch_box as u64, scratch_len = 65536,
		tier = CRPH_TIER_AQUA_JET, effort = 1, flags = 0, quantum_log = 15, facade_mode = 0, lambda = 0
	}
	local _, ok3 = corph.compress((&p_null) as *const corph.CorphishEncParams)
	if ok3 then c.inv_code = INV_REJECT_EXPECTED return end

	p_null.src = c.plain_buf as u64
	p_null.dst = 0
	local _, ok4 = corph.compress((&p_null) as *const corph.CorphishEncParams)
	if ok4 then c.inv_code = INV_REJECT_EXPECTED return end

	p_null.dst = c.dst_box as u64
	p_null.scratch = 0
	local _, ok5 = corph.compress((&p_null) as *const corph.CorphishEncParams)
	if ok5 then c.inv_code = INV_REJECT_EXPECTED return end

	local nil_br: *const brotlic.BrotliParams = nil
	local _, ok6 = brotlic.decompress(nil_br)
	if ok6 then c.inv_code = INV_REJECT_EXPECTED return end

	local nil_lzma: *const lzmac.LzmaParams = nil
	local _, ok7 = lzmac.xz_decompress(nil_lzma)
	if ok7 then c.inv_code = INV_REJECT_EXPECTED return end

	local nil_d64: *const d64c.Deflate64Params = nil
	local _, ok8 = d64c.decompress(nil_d64)
	if ok8 then c.inv_code = INV_REJECT_EXPECTED return end

	local nil_lzw: *const lzwc.LzwParams = nil
	local _, ok9 = lzwc.decompress(nil_lzw)
	if ok9 then c.inv_code = INV_REJECT_EXPECTED return end

	local nil_ppmd: *const ppmdc.PpmdParams = nil
	local _, ok10 = ppmdc.decompress(nil_ppmd)
	if ok10 then c.inv_code = INV_REJECT_EXPECTED return end

	local nil_fac: *const cfac.FacadeParams = nil
	if cfac.encode(nil_fac) or cfac.decode(nil_fac) then
		c.inv_code = INV_REJECT_EXPECTED
		return
	end

	c.disable_rejects = c.disable_rejects + 12
end

// ============================================================================
// Shared Core (std/enc/) Verification Under Dual-Canary Sandwich
// ============================================================================

function test_shared_enc_core(c: *CompVaporCap)
	local n: usize = 256
	fill_payload(c.plain_buf, n, 1, 0xE4C01234)

	// 1. rANS (1-way, 4-way + fast, 8-way + fast)
	local counts: [256]u32
	for i in 0 ..< 256 do counts[i] = 0 end
	for i in 0 ..< n do
		local b = c.plain_buf[i] as usize
		counts[b] = counts[b] + 1
	end
	local rnorm: ransc.RansNorm
	if not ransc.normalize_freqs(&counts[0], 256, &rnorm) then c.inv_code = INV_ROUNDTRIP return end

	local enc_t = c.scratch_box as *ransc.RansEncTable
	local dec_t = (&c.scratch_box[8192]) as *ransc.RansDecTable
	local dec_tf = (&c.scratch_box[16384]) as *ransc.RansDecTableFast
	if not ransc.build_enc_table(&rnorm, enc_t) then c.inv_code = INV_ROUNDTRIP return end
	if not ransc.build_dec_table(&rnorm, dec_t) then c.inv_code = INV_ROUNDTRIP return end
	if not ransc.build_dec_table_fast(&rnorm, dec_tf) then c.inv_code = INV_ROUNDTRIP return end

	for mode in 0 ..< 3 do
		local s = sandwich_init(c.src_box, n, 0)
		copy_bytes(s, c.plain_buf, n)
		local d = sandwich_init(c.dst_box, 1024, 0)
		sandwich_poison(d, 1024, 0)
		local rp: HRansFseParams = {
			src = s as u64, src_len = n as u64, dst = d as u64, dst_cap = 1024, table = enc_t as u64
		}
		local rlen: usize = 0
		local rok: bool = false
		if mode == 0 then
			local l0, o0 = ransc.encode_1way((&rp) as *const ransc.RansParams)
			rlen = l0
			rok = o0
		elseif mode == 1 then
			local l1, o1 = ransc.encode_4way((&rp) as *const ransc.RansParams)
			rlen = l1
			rok = o1
		else
			local l2, o2 = ransc.encode_8way((&rp) as *const ransc.RansParams)
			rlen = l2
			rok = o2
		end
		if not sandwich_check(c, c.src_box, n, 0) then return end
		if not sandwich_check(c, c.dst_box, 1024, 0) then return end
		if not rok then c.inv_code = INV_ROUNDTRIP return end

		local out = sandwich_init(c.alt_box, n, 1)
		sandwich_poison(out, n, 1)
		local rdp: HRansFseParams = {
			src = d as u64, src_len = rlen as u64, dst = out as u64, dst_cap = n as u64, table = dec_t as u64
		}
		local dok = false
		if mode == 0 then
			dok = ransc.decode_1way((&rdp) as *const ransc.RansDecParams)
		elseif mode == 1 then
			dok = ransc.decode_4way((&rdp) as *const ransc.RansDecParams)
		else
			dok = ransc.decode_8way((&rdp) as *const ransc.RansDecParams)
		end
		if not sandwich_check(c, c.alt_box, n, 1) then return end
		if (not dok) or (not bytes_equal(out, c.plain_buf, n)) then c.inv_code = INV_ROUNDTRIP return end

		if mode >= 1 then
			sandwich_poison(out, n, 0)
			local rdpf: HRansFseParams = {
				src = d as u64, src_len = rlen as u64, dst = out as u64, dst_cap = n as u64, table = dec_tf as u64
			}
			local dokf = false
			if mode == 1 then
				dokf = ransc.decode_4way_fast((&rdpf) as *const ransc.RansDecParams)
			else
				dokf = ransc.decode_8way_fast((&rdpf) as *const ransc.RansDecParams)
			end
			if not sandwich_check(c, c.alt_box, n, 1) then return end
			if (not dokf) or (not bytes_equal(out, c.plain_buf, n)) then c.inv_code = INV_ROUNDTRIP return end
		end
		c.digest = mix64(c.digest, hash_bytes(out, n))
		c.enc_core_checks = c.enc_core_checks + 1
	end

	// 2. FSE
	local fnorm: fsec.FseNorm
	if not fsec.normalize_counts(&counts[0], 255, 10, &fnorm) then c.inv_code = INV_ROUNDTRIP return end
	local fct = c.scratch_box as *fsec.FseCTable
	local fdt = (&c.scratch_box[32768]) as *fsec.FseDTable
	if not fsec.build_ctable(&fnorm, fct) then c.inv_code = INV_ROUNDTRIP return end
	if not fsec.build_dtable(&fnorm, fdt) then c.inv_code = INV_ROUNDTRIP return end
	local fs = sandwich_init(c.src_box, n, 0)
	copy_bytes(fs, c.plain_buf, n)
	local fd = sandwich_init(c.dst_box, 1024, 0)
	sandwich_poison(fd, 1024, 0)
	local fp_e: HRansFseParams = {
		src = fs as u64, src_len = n as u64, dst = fd as u64, dst_cap = 1024, table = fct as u64
	}
	local flen, fok = fsec.encode((&fp_e) as *const fsec.FseParams)
	if not sandwich_check(c, c.src_box, n, 0) then return end
	if not sandwich_check(c, c.dst_box, 1024, 0) then return end
	if not fok then c.inv_code = INV_ROUNDTRIP return end

	local fout = sandwich_init(c.alt_box, n, 1)
	sandwich_poison(fout, n, 1)
	local fp_d: HRansFseParams = {
		src = fd as u64, src_len = flen as u64, dst = fout as u64, dst_cap = n as u64, table = fdt as u64
	}
	local fn_dec, fdok = fsec.decode((&fp_d) as *const fsec.FseParams)
	if not sandwich_check(c, c.alt_box, n, 1) then return end
	if (not fdok) or fn_dec ~= n or (not bytes_equal(fout, c.plain_buf, n)) then
		c.inv_code = INV_ROUNDTRIP
		return
	end
	c.digest = mix64(c.digest, hash_bytes(fout, fn_dec))
	c.enc_core_checks = c.enc_core_checks + 1

	// 3. Range Coder
	local renc_raw: [8]u64
	local renc = (&renc_raw[0]) as *rcc.RangeEnc
	local rdst = sandwich_init(c.dst_box, 512, 0)
	sandwich_poison(rdst, 512, 0)
	rcc.enc_init(renc, rdst, 512)
	local prob: u16 = 1024
	for i in 0 ..< 32 do
		local bit: u32 = ((i * 7 + 3) & 1) as u32
		if not rcc.enc_bit(renc, &prob, bit) then c.inv_code = INV_ROUNDTRIP return end
	end
	if not rcc.enc_direct(renc, 0x1A5, 9) then c.inv_code = INV_ROUNDTRIP return end
	if not rcc.enc_cum(renc, 3, 5, 16) then c.inv_code = INV_ROUNDTRIP return end
	local rc_len, rc_ok = rcc.enc_finish(renc)
	if not sandwich_check(c, c.dst_box, 512, 0) then return end
	if not rc_ok then c.inv_code = INV_ROUNDTRIP return end

	local rdec_raw: [8]u64
	local rdec = (&rdec_raw[0]) as *rcc.RangeDec
	if not rcc.dec_init(rdec, rdst, rc_len) then c.inv_code = INV_ROUNDTRIP return end
	prob = 1024
	for i in 0 ..< 32 do
		local exp_bit: u32 = ((i * 7 + 3) & 1) as u32
		local got_bit, bok = rcc.dec_bit(rdec, &prob)
		if (not bok) or got_bit ~= exp_bit then c.inv_code = INV_ROUNDTRIP return end
	end
	local dv, dok_d = rcc.dec_direct(rdec, 9)
	if (not dok_d) or dv ~= 0x1A5 then c.inv_code = INV_ROUNDTRIP return end
	local cf, cok_f = rcc.dec_get_freq(rdec, 16)
	if (not cok_f) or cf < 3 or cf >= 8 then c.inv_code = INV_ROUNDTRIP return end
	if not rcc.dec_update(rdec, 3, 5, 16) then c.inv_code = INV_ROUNDTRIP return end
	c.enc_core_checks = c.enc_core_checks + 1

	// 4. Transforms (BWT + MTF + Delta + Shuffle + BCJ x86/A64)
	local bwt_scr = xformc.bwt_scratch_size(n)
	local ts = sandwich_init(c.src_box, n, 0)
	copy_bytes(ts, c.plain_buf, n)
	local td = sandwich_init(c.dst_box, n, 0)
	local tsc = sandwich_init(c.scratch_box, bwt_scr, 0)
	local pidx, bwok = xformc.bwt_forward(ts, n, td, tsc)
	if not sandwich_check(c, c.src_box, n, 0) then return end
	if not sandwich_check(c, c.dst_box, n, 0) then return end
	if not sandwich_check(c, c.scratch_box, bwt_scr, 0) then return end
	if not bwok then c.inv_code = INV_ROUNDTRIP return end

	local tout = sandwich_init(c.alt_box, n, 1)
	local bp: HBwtInvParams = {
		src = td as u64, len = n as u64, primary_idx = pidx as u64, dst = tout as u64, scratch = tsc as u64
	}
	if (not xformc.bwt_inverse((&bp) as *const xformc.BwtInvParams)) or (not bytes_equal(tout, c.plain_buf, n)) then
		c.inv_code = INV_ROUNDTRIP
		return
	end
	if not sandwich_check(c, c.alt_box, n, 1) then return end

	xformc.mtf_encode(ts, n, td)
	xformc.mtf_decode(td, n, tout)
	if not bytes_equal(tout, c.plain_buf, n) then c.inv_code = INV_ROUNDTRIP return end

	xformc.delta_encode(ts, n, td, 4)
	xformc.delta_decode(td, n, tout, 4)
	if not bytes_equal(tout, c.plain_buf, n) then c.inv_code = INV_ROUNDTRIP return end

	xformc.shuffle_encode(ts, n, td, 4)
	xformc.shuffle_decode(td, n, tout, 4)
	if not bytes_equal(tout, c.plain_buf, n) then c.inv_code = INV_ROUNDTRIP return end

	copy_bytes(td, c.plain_buf, n)
	xformc.bcj_x86_encode(td, n, 0x1000)
	xformc.bcj_x86_decode(td, n, 0x1000)
	if not bytes_equal(td, c.plain_buf, n) then c.inv_code = INV_ROUNDTRIP return end

	copy_bytes(td, c.plain_buf, n)
	xformc.bcj_a64_encode(td, n, 0x2000)
	xformc.bcj_a64_decode(td, n, 0x2000)
	if not bytes_equal(td, c.plain_buf, n) then c.inv_code = INV_ROUNDTRIP return end

	c.digest = mix64(c.digest, hash_bytes(tout, n))
	c.enc_core_checks = c.enc_core_checks + 1
end

// ============================================================================
// VAPOR CAP_KIND_CUSTOM Callbacks
// ============================================================================

export function cap_apply_move(eng_raw: *u8, cap_raw: *u8, mv_raw: *const u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CompVaporCap
	local mv = mv_raw as *const vt.VaporMove

	match mv.kind
	when vt.MOVE_SANDSTORM then
		c.f_sandstorm = 1
		c.payload_kind = (c.payload_kind + 1) & 3
	when vt.MOVE_WILL_O_WISP then
		c.f_wisp = 1
		c.wisp_intensity = mv.intensity_pct
	when vt.MOVE_SMOKESCREEN then
		c.f_smoke = 1
	when vt.MOVE_CONFUSE_RAY then
		c.f_confuse = 1
		if c.bug_mode == 0 then
			attack_confuse_ray(c)
		end
	when vt.MOVE_DOUBLE_TEAM then
		c.f_double = 1
		if c.bug_mode == 0 then
			attack_double_team(c)
		end
	when vt.MOVE_TOXIC then
		c.f_toxic = 1
	when vt.MOVE_DISABLE then
		c.f_disable = 1
		if c.bug_mode == 0 then
			attack_disable(c)
		end
	when vt.MOVE_REFRESH then
		c.f_wisp = 0
		c.f_smoke = 0
		c.f_confuse = 0
		c.f_toxic = 0
		c.f_disable = 0
	when vt.MOVE_HEAL_BELL then
		c.f_wisp = 0
		c.f_smoke = 0
		c.f_confuse = 0
		c.f_double = 0
		c.f_toxic = 0
		c.f_disable = 0
	when vt.MOVE_HAZE then
		c.f_sandstorm = 0
		c.f_wisp = 0
		c.f_smoke = 0
		c.f_toxic = 0
	when vt.MOVE_SAFEGUARD then
		c.f_sandstorm = 0
		c.f_wisp = 0
		c.f_smoke = 0
		c.f_confuse = 0
		c.f_double = 0
		c.f_toxic = 0
		c.f_disable = 0
		if c.bug_mode == 0 then
			test_shared_enc_core(c)
		end
	when vt.MOVE_MIST then
		c.digest = mix64(c.digest, c.roundtrips_ok ^ (c.checksum_rejects << 16))
	else
	end
	return 0
end

export function cap_step(eng_raw: *u8, cap_raw: *u8, now_ns: u64): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CompVaporCap
	local step = c.step_idx
	c.step_idx = step + 1

	if c.bug_mode ~= 0 then
		c.digest = mix64(c.digest, (step ^ ((c.f_sandstorm as u64) << 8)) | ((c.f_wisp as u64) << 16))
		if c.f_sandstorm ~= 0 and c.f_wisp ~= 0 then
			if c.inv_code == 0 then
				c.inv_code = INV_SEEDED_INTERACTION
			end
		end
		return 0
	end

	local cid: u32 = (step % (NUM_CODECS as u64)) as u32
	local pkind: u32 = c.payload_kind
	if c.f_sandstorm ~= 0 then
		pkind = ((c.payload_kind as u64 + step) & 3) as u32
	end
	local plen: usize = 512
	if cid <= 4 then plen = 1024 end
	fill_payload(c.plain_buf, plen, pkind, 0x5A990000 ^ (step * 131))

	local enc_scr = codec_scratch_need(cid, false)
	local dec_scr = codec_scratch_need(cid, true)
	local dst_cap: usize = plen * 2 + 4096

	// 1. Compress + Decompress byte-exact round-trip under Dual-Pattern Canary Sandwich!
	local req_e: CodecCall = {
		codec_id = cid, is_dec = 0, extra0 = step as u32, _pad = 0,
		src = c.plain_buf, src_len = plen, dst = nil, dst_cap = dst_cap,
		scr = nil, scr_len = enc_scr, orig_len = plen, save_out = c.comp_buf
	}
	local clen, cok = run_codec_dual(c, &req_e)
	if c.inv_code ~= 0 then return 0 end
	if not cok then
		c.inv_code = INV_ROUNDTRIP
		return 0
	end

	local req_d: CodecCall = {
		codec_id = cid, is_dec = 1, extra0 = step as u32, _pad = 0,
		src = c.comp_buf, src_len = clen, dst = nil, dst_cap = plen + 64,
		scr = nil, scr_len = dec_scr, orig_len = plen, save_out = c.alt_box
	}
	local dlen, dok = run_codec_dual(c, &req_d)
	if c.inv_code ~= 0 then return 0 end
	if (not dok) or dlen ~= plen or (not bytes_equal(c.alt_box, c.plain_buf, plen)) then
		c.inv_code = INV_ROUNDTRIP
		return 0
	end
	c.roundtrips_ok = c.roundtrips_ok + 1

	// 2. Apply active VAPOR adversarial faults to this codec!
	if c.f_wisp ~= 0 then
		attack_will_o_wisp(c, cid, clen, plen, step as u32)
		if c.inv_code ~= 0 then return 0 end
	end
	if c.f_smoke ~= 0 then
		attack_smokescreen(c, cid, clen, plen, step as u32)
		if c.inv_code ~= 0 then return 0 end
	end
	if c.f_toxic ~= 0 then
		attack_toxic(c, cid, clen, plen, step as u32)
		if c.inv_code ~= 0 then return 0 end
	end

	return 0
end

export function cap_check_inv(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CompVaporCap
	return c.inv_code
end

export function cap_snap_hash(eng_raw: *u8, cap_raw: *u8): u64
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CompVaporCap
	local h = c.digest
	h = mix64(h, c.step_idx)
	h = mix64(h, c.roundtrips_ok)
	h = mix64(h, c.checksum_rejects)
	h = mix64(h, c.confuse_rejects)
	h = mix64(h, c.smoke_rejects)
	h = mix64(h, c.toxic_rejects)
	h = mix64(h, c.disable_rejects)
	h = mix64(h, c.double_checks)
	h = mix64(h, c.enc_core_checks)
	return h
end

export function cap_reset(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *CompVaporCap
	c.digest = 0xC0491547A9040001
	c.step_idx = 0
	c.inv_code = 0
	c.payload_kind = 1
	c.f_sandstorm = 0
	c.f_wisp = 0
	c.f_smoke = 0
	c.f_confuse = 0
	c.f_double = 0
	c.f_toxic = 0
	c.f_disable = 0
	c.wisp_intensity = 0
	return 0
end

// ============================================================================
// Main Suite Runner (Episode 1: Full Adversarial Storm + Episode 2: ddmin)
// ============================================================================

export function run_vapor_compress_suite(arena: *u8, cb: *const CompCbTable, rep: *VaporSuiteReport): i32
	local eng = arena as *veng.VaporEngine
	local ev_buf = (&arena[4096]) as *vt.VaporEvent
	local cap_buf = (&arena[36864]) as *vt.VaporCapability
	local c = (&arena[40960]) as *CompVaporCap

	c.plain_buf = &arena[65536]       // 96 KiB
	c.comp_buf = &arena[163840]       // 128 KiB
	c.src_box = &arena[294912]        // 128 KiB
	c.dst_box = &arena[425984]        // 128 KiB
	c.alt_box = &arena[557056]        // 128 KiB
	c.scratch_box = &arena[688128]    // 3 MiB+
	c.canary_checks = 0
	c.dual_runs = 0
	c.roundtrips_ok = 0
	c.checksum_rejects = 0
	c.confuse_rejects = 0
	c.smoke_rejects = 0
	c.toxic_rejects = 0
	c.disable_rejects = 0
	c.double_checks = 0
	c.enc_core_checks = 0
	c.bug_mode = 0

	veng.engine_init(eng, cap_buf, 4, ev_buf, 256)
	veng.engine_set_step_dt(eng, 1000000)

	local vcap: vt.VaporCapability = {
		id = COMP_CAP_ID,
		kind = vt.CAP_KIND_CUSTOM,
		user_ctx = c as u64,
		apply_move_fn = cb.apply_move_fn,
		step_fn = cb.step_fn,
		check_inv_fn = cb.check_inv_fn,
		snap_hash_fn = cb.snap_hash_fn,
		reset_fn = cb.reset_fn,
		..0
	}
	if veng.engine_register_cap(eng, &vcap) ~= 0 then return 1 end

	// Episode 1: 42 steps covering ALL 38 codec slots + ALL Corphish tiers/facades/SEEK + ALL 6 checksummed frames under WillOWisp!
	// Carve move arrays out of arena[45056..65536] to keep AArch64 stack frame tiny!
	local moves = (&arena[45056]) as *vt.VaporMove
	for i in 0 ..< 14 do
		moves[i] = { ..0 }
		moves[i].cap_id = COMP_CAP_ID
		moves[i].target_node = vt.NODE_ALL
	end
	moves[0].at_step = 0
	moves[0].kind = vt.MOVE_WILL_O_WISP
	moves[0].intensity_pct = 50
	moves[1].at_step = 1
	moves[1].kind = vt.MOVE_SANDSTORM
	moves[2].at_step = 3
	moves[2].kind = vt.MOVE_SMOKESCREEN
	moves[3].at_step = 6
	moves[3].kind = vt.MOVE_TOXIC
	moves[4].at_step = 9
	moves[4].kind = vt.MOVE_CONFUSE_RAY
	moves[5].at_step = 12
	moves[5].kind = vt.MOVE_DOUBLE_TEAM
	moves[6].at_step = 16
	moves[6].kind = vt.MOVE_DISABLE
	moves[7].at_step = 21
	moves[7].kind = vt.MOVE_REFRESH
	moves[8].at_step = 24
	moves[8].kind = vt.MOVE_SANDSTORM
	moves[9].at_step = 28
	moves[9].kind = vt.MOVE_SMOKESCREEN
	moves[10].at_step = 32
	moves[10].kind = vt.MOVE_TOXIC
	moves[11].at_step = 36
	moves[11].kind = vt.MOVE_HEAL_BELL
	moves[12].at_step = 38
	moves[12].kind = vt.MOVE_SAFEGUARD
	moves[13].at_step = 40
	moves[13].kind = vt.MOVE_MIST

	local res1: vt.VaporResult
	local rc = veng.engine_run_steps(eng, 0xC049154, 42, moves, 14, &res1)
	rep.last_step = c.step_idx
	if rc ~= 0 or res1.passed == 0 then
		if res1.fail_inv_code ~= 0 then return res1.fail_inv_code end
		return 2
	end
	if c.roundtrips_ok < 38 then return 3 end
	if c.checksum_rejects < 28 then return 4 end
	if c.confuse_rejects < 9 then return 5 end
	if c.double_checks < 15 then return 6 end
	if c.enc_core_checks < 6 then return 7 end

	rep.clean_hash = res1.trace_hash
	rep.canary_checks = c.canary_checks
	rep.dual_runs = c.dual_runs
	rep.roundtrips_ok = c.roundtrips_ok
	rep.checksum_rejects = c.checksum_rejects
	rep.confuse_rejects = c.confuse_rejects

	// Episode 2: 16-move schedule with seeded 2-move fault interaction (Sandstorm + WillOWisp) -> Zeller ddmin shrinks to 2 moves!
	c.bug_mode = 1
	local bug_moves = (&arena[49152]) as *vt.VaporMove
	for i in 0 ..< 16 do
		bug_moves[i] = { ..0 }
		bug_moves[i].cap_id = COMP_CAP_ID
		bug_moves[i].target_node = vt.NODE_ALL
	end
	bug_moves[0].at_step = 1
	bug_moves[0].kind = vt.MOVE_SPIKES
	bug_moves[1].at_step = 2
	bug_moves[1].kind = vt.MOVE_CONFUSE_RAY
	bug_moves[2].at_step = 3
	bug_moves[2].kind = vt.MOVE_TOXIC
	bug_moves[3].at_step = 4
	bug_moves[3].kind = vt.MOVE_TRICK_ROOM
	bug_moves[4].at_step = 5
	bug_moves[4].kind = vt.MOVE_SANDSTORM
	bug_moves[5].at_step = 6
	bug_moves[5].kind = vt.MOVE_WHIRLPOOL
	bug_moves[6].at_step = 7
	bug_moves[6].kind = vt.MOVE_DISABLE
	bug_moves[7].at_step = 8
	bug_moves[7].kind = vt.MOVE_DOUBLE_TEAM
	bug_moves[8].at_step = 9
	bug_moves[8].kind = vt.MOVE_SMOKESCREEN
	bug_moves[9].at_step = 10
	bug_moves[9].kind = vt.MOVE_WILL_O_WISP
	bug_moves[10].at_step = 11
	bug_moves[10].kind = vt.MOVE_SPIKES
	bug_moves[11].at_step = 12
	bug_moves[11].kind = vt.MOVE_TRICK_ROOM
	bug_moves[12].at_step = 13
	bug_moves[12].kind = vt.MOVE_REFRESH
	bug_moves[13].at_step = 14
	bug_moves[13].kind = vt.MOVE_HAZE
	bug_moves[14].at_step = 15
	bug_moves[14].kind = vt.MOVE_SAFEGUARD
	bug_moves[15].at_step = 16
	bug_moves[15].kind = vt.MOVE_MIST

	local out_moves = (&arena[53248]) as *vt.VaporMove
	local scratch_moves = (&arena[57344]) as *vt.VaporMove
	local plan: vscn.VaporShrinkPlan = {
		in_moves = bug_moves,
		out_moves = out_moves,
		scratch_moves = scratch_moves,
		in_count = 16,
		out_count = 0,
		max_iters = 128,
		_pad = 0
	}
	local res2: vt.VaporResult
	rc = vscn.scenario_shrink(eng, 0xC049154, 24, &plan, &res2)
	if rc ~= 0 then return 10 end
	if plan.out_count == 0 or plan.out_count > 3 then return 11 end
	if res2.fail_inv_code ~= INV_SEEDED_INTERACTION then return 12 end

	local has_sand = false
	local has_wisp = false
	for i in 0 ..< (plan.out_count as usize) do
		if out_moves[i].kind == vt.MOVE_SANDSTORM then has_sand = true end
		if out_moves[i].kind == vt.MOVE_WILL_O_WISP then has_wisp = true end
	end
	if (not has_sand) or (not has_wisp) then return 13 end

	rep.ddmin_hash = res2.trace_hash
	rep.ddmin_out_count = plan.out_count
	rep.ddmin_fail_code = res2.fail_inv_code
	return 0
end

end
EOF

"$HYDRO" compile -t portable --reproducible -I "$ROOT" -I "$VAPOR_DIR" -I "$TMP" "$TMP/compress_vapor.hydro" -o "$TMP/compress_vapor.asm"

cat > "$TMP/compress_vapor_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt

import "vapor/lib.asm" as vapor

import "std/compress/corphish.hydro" as corph
import "std/compress/lz4.hydro" as lz4b
import "std/compress/lz4_frame.hydro" as lz4f
import "std/compress/snappy.hydro" as snap
import "std/compress/lzo.hydro" as lzoc
import "std/enc/fse.hydro" as fsec
import "std/compress/lzfse.hydro" as lzfsec
import "std/enc/range_coder.hydro" as rcc
import "std/hash/crc.hydro" as crc
import "std/hash/crc32.hydro" as crc32
import "std/crypto/sha256.hydro" as sha256
import "std/compress/lzma.hydro" as lzmac
import "std/compress/deflate64.hydro" as d64c
import "std/compress/brotli.hydro" as brotlic
import "std/compress/zstd.hydro" as zstd_raw
import "$TMP/zstd_shim.asm" as zstdc
import "std/enc/bitstream.hydro" as bs
import "std/compress/bzip2.hydro" as bzip2c
import "std/compress/deflate.hydro" as deflate
import "std/compress/gzip.hydro" as gzipc

import "std/enc/huffman.hydro" as huff
import "std/compress/legacy/rle.hydro" as rlec
import "std/compress/legacy/lzss.hydro" as lzssc
import "std/compress/legacy/lzw.hydro" as lzwc
import "std/compress/legacy/lz78.hydro" as lz78c
import "std/compress/legacy/shannon_fano.hydro" as sfc
import "std/compress/legacy/adaptive_huffman.hydro" as ahuffc
import "std/compress/legacy/arith.hydro" as arithc
import "std/compress/legacy/lzh.hydro" as lzhc
import "std/compress/legacy/pkzip_legacy.hydro" as pkzipc
import "std/compress/legacy/ppmd.hydro" as ppmdc

import "$TMP/compress_vapor.asm" as cv_mod

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let code @ abi.s0, rep_p @ abi.s1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, locals(cb: cv_mod.CompCbTable, rep: cv_mod.VaporSuiteReport, buf: u8[32]), align 16
			addr_stack @a1, frame.cb
			addr.near @t0, cv_mod.cap_apply_move
			mem64[a1 + cv_mod.CompCbTable.apply_move_fn] = t0
			addr.near @t0, cv_mod.cap_step
			mem64[a1 + cv_mod.CompCbTable.step_fn] = t0
			addr.near @t0, cv_mod.cap_check_inv
			mem64[a1 + cv_mod.CompCbTable.check_inv_fn] = t0
			addr.near @t0, cv_mod.cap_snap_hash
			mem64[a1 + cv_mod.CompCbTable.snap_hash_fn] = t0
			addr.near @t0, cv_mod.cap_reset
			mem64[a1 + cv_mod.CompCbTable.reset_fn] = t0

			addr.near @a0, g_vapor_arena
			addr_stack @a2, frame.rep
			rep_p := a2
			invoke cv_mod.run_vapor_compress_suite
			code := r0
			if code:32 ~= 0 then
				a0 = osio.STDOUT_FD
				addr.near @a1, s_fail
				a2 = 10
				invoke osio.write_all
				addr_stack @a0, frame.buf
				a1 = 32
				a2 := code
				invoke fmt.u64_dec
				a2 := r0
				a0 = osio.STDOUT_FD
				addr_stack @a1, frame.buf
				invoke osio.write_all
				a0 = osio.STDOUT_FD
				addr.near @a1, s_st
				a2 = 6
				invoke osio.write_all
				addr_stack @a0, frame.buf
				a1 = 32
				a2 = mem64[rep_p + cv_mod.VaporSuiteReport.last_step]
				invoke fmt.u64_dec
				a2 := r0
				a0 = osio.STDOUT_FD
				addr_stack @a1, frame.buf
				invoke osio.write_all
				a0 = osio.STDOUT_FD
				addr.near @a1, s_nl
				a2 = 1
				invoke osio.write_all
				a0 = 1
				invoke osproc.exit
			end

			a0 = osio.STDOUT_FD
			addr.near @a1, s_h1
			a2 = 20
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem64[rep_p + cv_mod.VaporSuiteReport.clean_hash]
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_h2
			a2 = 12
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem64[rep_p + cv_mod.VaporSuiteReport.ddmin_hash]
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_dm
			a2 = 13
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem32[rep_p + cv_mod.VaporSuiteReport.ddmin_out_count]
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_cn
			a2 = 10
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem64[rep_p + cv_mod.VaporSuiteReport.canary_checks]
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_dr
			a2 = 11
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem64[rep_p + cv_mod.VaporSuiteReport.dual_runs]
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_rt
			a2 = 4
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem64[rep_p + cv_mod.VaporSuiteReport.roundtrips_ok]
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all

			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit osio.text
emit fmt.text

emit vapor.rodata
emit vapor.text

emit corph.rodata
emit corph.text
emit lz4b.text
emit lz4f.text
emit snap.text
emit lzoc.text
emit fsec.text
emit lzfsec.text
emit rcc.text
emit crc.rodata
emit crc.text
emit crc32.rodata
emit crc32.text
emit sha256.text
emit lzmac.text
emit d64c.rodata
emit d64c.text
emit brotlic.rodata
emit brotlic.text
emit zstd_raw.text
emit zstdc.text
emit bs.text
emit bzip2c.rodata
emit bzip2c.text
emit deflate.rodata
emit deflate.text
emit gzipc.text

emit huff.text
emit rlec.text
emit lzssc.text
emit lzwc.text
emit lz78c.text
emit sfc.text
emit ahuffc.text
emit arithc.text
emit lzhc.text
emit pkzipc.text
emit ppmdc.text

emit cv_mod.text

s_fail: byte "FAIL_CODE="
s_st:   byte " STEP="
s_h1:   byte "COMPRESS_VAPOR_HASH="
s_h2:   byte " DDMIN_HASH="
s_dm:   byte " DDMIN_MOVES="
s_cn:   byte " CANARIES="
s_dr:   byte " DUAL_RUNS="
s_rt:   byte " RT="
s_nl:   byte 10
text_end:
align 4096
g_vapor_arena:
bss_end = g_vapor_arena + 6291456
EOF

"$KY" build -I "$VAPOR_DIR" -I "$TMP" --target sysv_x64 "$TMP/compress_vapor_host.asm" -o "$TMP/compress_vapor_x64"
"$KY" build -I "$VAPOR_DIR" -I "$TMP" --target aapcs64  "$TMP/compress_vapor_host.asm" -o "$TMP/compress_vapor_a64"
chmod +x "$TMP/compress_vapor_x64" "$TMP/compress_vapor_a64"

echo "=== 2. Running Native x86-64 VAPOR Compression Adversarial Suite ==="
set +e
OUT_X64="$(run_x64 "$TMP/compress_vapor_x64" 2>&1)"
RC_X64=$?
set -e
echo "  x86-64:  $OUT_X64"
if [ "$RC_X64" -ne 0 ]; then
	echo "FAIL: x86-64 exited with $RC_X64"
	exit "$RC_X64"
fi

if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
	echo "=== 3. Running QEMU AArch64 VAPOR Compression Adversarial Suite ==="
	set +e
	OUT_A64="$(run_a64 "$TMP/compress_vapor_a64" 2>&1)"
	RC_A64=$?
	set -e
	echo "  aarch64: $OUT_A64"
	if [ "$RC_A64" -ne 0 ]; then
		echo "FAIL: aarch64 exited with $RC_A64"
		exit "$RC_A64"
	fi
	if [ "$OUT_X64" != "$OUT_A64" ]; then
		echo "FAIL: Dual-arch VAPOR TRACE_HASH / DDMIN mismatch!"
		echo "  x86-64:  $OUT_X64"
		echo "  aarch64: $OUT_A64"
		exit 1
	fi
	echo "PASS: Bit-identical COMPRESS_VAPOR_HASH & DDMIN_HASH across x86-64 and AArch64!"
fi

echo "ALL VAPOR COMPRESSION ADVERSARIAL, DUAL-CANARY & DDMIN TESTS PASSED!"
