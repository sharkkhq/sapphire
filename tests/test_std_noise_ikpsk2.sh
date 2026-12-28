#!/usr/bin/env bash
# tests/test_std_noise_ikpsk2.sh — Dual-Arch WireGuard Noise IKpsk2 BLAKE2s Suite
# Verifies std/crypto/noise_ikpsk2.{hydro,asm} against independent Go/Python-generated
# WireGuard handshake vectors, plus negative/tamper/bounds, no-partial-output, secret-scrub
# and lifecycle (reset/split) checks on aapcs64 and sysv_x64.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
FIXTURE="tests/fixtures/noise_ikpsk2_vectors.json"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP=$(mktemp -d "$TMP_BASE/sapphire_noise_ikpsk2.XXXXXX")
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte Import, Layers, Co-Location & Reproducible Hydro Compile ==="
sapphire_zero_import "$SAPPHIRE" "std/crypto/noise_ikpsk2.hydro" "$TMP"
echo "PASS: import-only emits 0 bytes on all 6 ABIs"

if sed 's://.*::' std/crypto/noise_ikpsk2.hydro | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b|sys_trap'; then
    echo "FAIL: std/crypto/noise_ikpsk2.hydro contains OS dependency or syscall/svc"
    exit 1
fi
if sed 's://.*::' std/crypto/noise_ikpsk2.hydro | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b|sys_trap'; then
    echo "FAIL: std/crypto/noise_ikpsk2.hydro contains OS dependency or syscall/svc"
    exit 1
fi
if grep -q '^region rodata' std/crypto/noise_ikpsk2.hydro; then
    echo "FAIL: std/crypto/noise_ikpsk2.hydro unexpectedly contains rodata"
    exit 1
fi
if [ ! -f std/crypto/noise_ikpsk2.hydro ] || [ ! -f std/crypto/noise_ikpsk2.hydro ]; then
    echo "FAIL: missing co-located std/crypto/noise_ikpsk2.{hydro,asm}"
    exit 1
fi
"$HYDRO" check std/crypto/noise_ikpsk2.hydro >/dev/null
"$HYDRO" compile --reproducible std/crypto/noise_ikpsk2.hydro -o "$TMP/noise_ikpsk2.asm"
if ! cmp -s "$TMP/noise_ikpsk2.asm" std/crypto/noise_ikpsk2.hydro; then
    echo "FAIL: checked-in std/crypto/noise_ikpsk2.hydro is stale vs ./hydro compile --reproducible"
    exit 1
fi
echo "PASS: Layer 1 freestanding, zero rodata, reproducible hydro pair"

echo "=== 2. Pin-Safe Contracts, Formatting & Unemitted Checks (sysv_x64 + aapcs64) ==="
OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt std/crypto/noise_ikpsk2.hydro 2>&1)
echo "$OUT"
if echo "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)|[1-9][0-9]* findings'; then
    echo "FAIL: noise_ikpsk2.asm strict check reported findings"
    exit 1
fi
NSUM=$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$NSUM" -ne 2 ]; then
    echo "FAIL: expected clean check summaries for sysv_x64 and aapcs64 (got $NSUM)"
    exit 1
fi
echo "PASS: 0 violated, 0 unproven, 0 findings on sysv_x64 & aapcs64"

echo "=== 3. Generate Fixture Record Table from Independent Vectors ==="
if [ ! -f "$FIXTURE" ]; then
    echo "FAIL: missing fixture $FIXTURE"
    exit 1
fi
python3 - "$FIXTURE" "$TMP/fixture.inc" <<'PYEOF'
import json, struct, sys

src, dst = sys.argv[1], sys.argv[2]
data = json.load(open(src))
vectors = data.get("vectors", [])
if len(vectors) < 2:
    raise SystemExit("fixture needs at least two vectors")

REC_SIZE = 672
def hx(v, name, n):
    raw = bytes.fromhex(v[name])
    if len(raw) != n:
        raise SystemExit(f"{v.get('name', '?')}: {name} length {len(raw)} != {n}")
    return raw

lines = ["align 16", "noise_ikpsk2_vectors:"]
for idx, v in enumerate(vectors):
    rec = bytearray(REC_SIZE)
    def put(off, raw):
        rec[off:off + len(raw)] = raw
    put(0, hx(v, "initiator_static_private", 32))
    put(32, hx(v, "initiator_static_public", 32))
    put(64, hx(v, "responder_static_private", 32))
    put(96, hx(v, "responder_static_public", 32))
    put(128, hx(v, "initiator_ephemeral_private", 32))
    put(160, hx(v, "responder_ephemeral_private", 32))
    put(192, hx(v, "psk", 32))
    put(224, hx(v, "timestamp", 12))
    cookie = bytes.fromhex(v.get("cookie", ""))
    if len(cookie) not in (0, 16):
        raise SystemExit(f"{v['name']}: cookie length {len(cookie)}")
    if cookie:
        put(236, cookie)
    struct.pack_into(
        "<III", rec, 252,
        1 if cookie else 0,
        int(v["initiator_index"]), int(v["responder_index"]),
    )
    put(264, hx(v, "initiation", 148))
    put(412, hx(v, "response", 92))
    put(504, hx(v, "handshake_hash", 32))
    put(536, hx(v, "initiator_tx_key", 32))
    put(568, hx(v, "initiator_rx_key", 32))
    put(600, hx(v, "responder_tx_key", 32))
    put(632, hx(v, "responder_rx_key", 32))
    lines.append(f"\t// vector {idx}: {v.get('name', 'unnamed')}")
    for off in range(0, REC_SIZE, 16):
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in rec[off:off + 16]))
lines.append(f"VECTOR_COUNT = {len(vectors)}")
open(dst, "w").write("\n".join(lines) + "\n")
print(f"fixture records generated: {len(vectors)} vectors")
PYEOF
echo "PASS: fixture record table generated"

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/harness.hydro" <<'HYDRO'
// Runtime harness for WireGuard Noise IKpsk2 BLAKE2s module, driven by independent fixtures.
import "std/crypto/noise_ikpsk2.hydro" as noise

const REC_SIZE: usize = 672

const OFF_SI_PRIV: usize = 0
const OFF_SI_PUB: usize = 32
const OFF_SR_PRIV: usize = 64
const OFF_SR_PUB: usize = 96
const OFF_EI_PRIV: usize = 128
const OFF_PSK: usize = 192
const OFF_TS: usize = 224
const OFF_COOKIE: usize = 236
const OFF_HAS_COOKIE: usize = 252
const OFF_I_INDEX: usize = 256
const OFF_R_INDEX: usize = 260
const OFF_INITIATION: usize = 264
const OFF_RESPONSE: usize = 412
const OFF_HASH: usize = 504
const OFF_I_TX: usize = 536
const OFF_I_RX: usize = 568
const OFF_R_TX: usize = 600
const OFF_R_RX: usize = 632

region text

function _cadd(base: *const u8, off: usize): *const u8
	return ((base as u64) + (off as u64)) as *const u8
end

function _rd32(p: *const u8, off: usize): u32
	local b0: u32 = p[off] as u32
	local b1: u32 = p[off + 1] as u32
	local b2: u32 = p[off + 2] as u32
	local b3: u32 = p[off + 3] as u32
	return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
end

function _eq(a: *const u8, b: *const u8, n: usize): bool
	local i: usize = 0
	while i < n do
		if a[i] ~= b[i] then
			return false
		end
		i += 1
	end
	return true
end

function _copy(dst: *u8, src: *const u8, n: usize)
	local i: usize = 0
	while i < n do
		dst[i] = src[i]
		i += 1
	end
end

function _all_zero(src: *const u8, n: usize): bool
	local i: usize = 0
	while i < n do
		if src[i] ~= 0 then
			return false
		end
		i += 1
	end
	return true
end

function _fill(dst: *u8, n: usize, v: u8)
	local i: usize = 0
	while i < n do
		dst[i] = v
		i += 1
	end
end

function _all_byte(src: *const u8, n: usize, v: u8): bool
	local i: usize = 0
	while i < n do
		if src[i] ~= v then
			return false
		end
		i += 1
	end
	return true
end

function _set_cookie(sp: *noise.SendParams, rec: *const u8)
	if _rd32(rec, OFF_HAS_COOKIE) ~= 0 then
		sp.cookie = _cadd(rec, OFF_COOKIE)
	else
		sp.cookie = 0 as *const u8
	end
end

function _run_vector(rec: *const u8): u64
	local hs_i: noise.Handshake
	local hs_r: noise.Handshake
	local sp: noise.SendParams
	local msg1: [148]u8
	local msg2: [92]u8
	local ts_out: [12]u8
	local tx: [32]u8
	local rx: [32]u8
	local rtx: [32]u8
	local rrx: [32]u8

	local psk_ptr: *const u8 = _cadd(rec, OFF_PSK)
	if _all_zero(psk_ptr, 32) then
		psk_ptr = 0 as *const u8
	end

	if not noise.init_initiator(&hs_i, _cadd(rec, OFF_SI_PRIV), _cadd(rec, OFF_SR_PUB), psk_ptr) then
		return 1
	end
	if not _eq(&hs_i.s_pub[0], _cadd(rec, OFF_SI_PUB), 32) then
		return 2
	end
	if not _eq(&hs_i.rs[0], _cadd(rec, OFF_SR_PUB), 32) then
		return 3
	end
	if not noise.init_responder(&hs_r, _cadd(rec, OFF_SR_PRIV), psk_ptr) then
		return 4
	end
	if not _eq(&hs_r.s_pub[0], _cadd(rec, OFF_SR_PUB), 32) then
		return 5
	end

	local i_index: u32 = _rd32(rec, OFF_I_INDEX)
	local r_index: u32 = _rd32(rec, OFF_R_INDEX)
	sp.local_index = i_index
	sp._pad0 = 0
	sp.ephemeral_priv = _cadd(rec, OFF_EI_PRIV)
	sp.timestamp = _cadd(rec, OFF_TS)
	_set_cookie(&sp, rec)
	sp.dst = &msg1[0]
	sp.dst_cap = 148
	if not noise.write_initiation(&hs_i, &sp) then
		return 6
	end
	if not _eq(&msg1[0], _cadd(rec, OFF_INITIATION), 148) then
		return 7
	end
	if hs_i.local_index ~= i_index then
		return 8
	end
	if noise.write_initiation(&hs_i, &sp) then
		return 9
	end

	if not noise.read_initiation(&hs_r, &msg1[0], 148, &ts_out[0]) then
		return 10
	end
	if not _eq(&ts_out[0], _cadd(rec, OFF_TS), 12) then
		return 11
	end
	if not _eq(&hs_r.rs[0], _cadd(rec, OFF_SI_PUB), 32) then
		return 12
	end
	if hs_r.remote_index ~= i_index then
		return 13
	end
	if noise.read_initiation(&hs_r, &msg1[0], 148, &ts_out[0]) then
		return 14
	end

	sp.local_index = r_index
	sp.ephemeral_priv = _cadd(rec, 160)
	sp.timestamp = 0 as *const u8
	_set_cookie(&sp, rec)
	sp.dst = &msg2[0]
	sp.dst_cap = 92
	if not noise.write_response(&hs_r, &sp) then
		return 15
	end
	if not _eq(&msg2[0], _cadd(rec, OFF_RESPONSE), 92) then
		return 16
	end
	if not _eq(&hs_r.h[0], _cadd(rec, OFF_HASH), 32) then
		return 17
	end
	if hs_r.local_index ~= r_index then
		return 18
	end
	if noise.write_response(&hs_r, &sp) then
		return 19
	end

	if not noise.read_response(&hs_i, &msg2[0], 92) then
		return 20
	end
	if not _eq(&hs_i.h[0], _cadd(rec, OFF_HASH), 32) then
		return 21
	end
	if hs_i.remote_index ~= r_index then
		return 22
	end
	if noise.read_response(&hs_i, &msg2[0], 92) then
		return 23
	end

	if not noise.split(&hs_i, &tx[0], &rx[0]) then
		return 24
	end
	if not _eq(&tx[0], _cadd(rec, OFF_I_TX), 32) then
		return 25
	end
	if not _eq(&rx[0], _cadd(rec, OFF_I_RX), 32) then
		return 26
	end
	if not noise.split(&hs_r, &rtx[0], &rrx[0]) then
		return 27
	end
	if not _eq(&rtx[0], _cadd(rec, OFF_R_TX), 32) then
		return 28
	end
	if not _eq(&rrx[0], _cadd(rec, OFF_R_RX), 32) then
		return 29
	end
	if noise.split(&hs_i, &tx[0], &rx[0]) then
		return 30
	end
	// split() scrubs every secret (chain key, transcript, static/ephemeral scalars, PSK) and
	// retains only public identity, so a consumed handshake cannot be re-split or re-keyed.
	if hs_i.step ~= noise.STEP_SPLIT or hs_r.step ~= noise.STEP_SPLIT then
		return 31
	end
	if not _all_zero(&hs_i.ck[0], 32) or not _all_zero(&hs_i.h[0], 32) then
		return 32
	end
	if not _all_zero(&hs_i.s_priv[0], 32) or not _all_zero(&hs_i.e_priv[0], 32) then
		return 33
	end
	if not _all_zero(&hs_r.ck[0], 32) or not _all_zero(&hs_r.h[0], 32) then
		return 34
	end
	if not _all_zero(&hs_r.s_priv[0], 32) or not _all_zero(&hs_r.e_priv[0], 32) then
		return 35
	end
	if not _all_zero(&hs_i.psk[0], 32) or not _all_zero(&hs_r.psk[0], 32) then
		return 36
	end
	// ... while the public static identity stays available to the caller.
	if not _eq(&hs_i.s_pub[0], _cadd(rec, OFF_SI_PUB), 32) then
		return 37
	end
	if not _eq(&hs_r.rs[0], _cadd(rec, OFF_SI_PUB), 32) then
		return 38
	end
	return 0
end

function _setup_pair(rec: *const u8, hs_i: *noise.Handshake, hs_r: *noise.Handshake, msg1: *u8, msg2: *u8, psk_i: *const u8, psk_r: *const u8): u64
	local sp: noise.SendParams
	local ts_out: [12]u8
	if not noise.init_initiator(hs_i, _cadd(rec, OFF_SI_PRIV), _cadd(rec, OFF_SR_PUB), psk_i) then
		return 1
	end
	if not noise.init_responder(hs_r, _cadd(rec, OFF_SR_PRIV), psk_r) then
		return 2
	end
	sp.local_index = _rd32(rec, OFF_I_INDEX)
	sp._pad0 = 0
	sp.ephemeral_priv = _cadd(rec, OFF_EI_PRIV)
	sp.timestamp = _cadd(rec, OFF_TS)
	sp.cookie = 0 as *const u8
	sp.dst = msg1
	sp.dst_cap = 148
	if not noise.write_initiation(hs_i, &sp) then
		return 3
	end
	if not noise.read_initiation(hs_r, msg1, 148, &ts_out[0]) then
		return 4
	end
	sp.local_index = _rd32(rec, OFF_R_INDEX)
	sp.ephemeral_priv = _cadd(rec, 160)
	sp.timestamp = 0 as *const u8
	sp.dst = msg2
	sp.dst_cap = 92
	if not noise.write_response(hs_r, &sp) then
		return 5
	end
	return 0
end

function _run_negative(rec: *const u8): u64
	local hs_i: noise.Handshake
	local hs_r: noise.Handshake
	local sp: noise.SendParams
	local msg1: [148]u8
	local msg2: [92]u8
	local bad: [148]u8
	local ts_out: [12]u8
	local psk_bad: [32]u8
	local wrong_priv: [32]u8
	local tx: [32]u8
	local rx: [32]u8

	// 1. Write capacity guards and uninitialised-state rejection.
	sp.local_index = _rd32(rec, OFF_I_INDEX)
	sp._pad0 = 0
	sp.ephemeral_priv = _cadd(rec, OFF_EI_PRIV)
	sp.timestamp = _cadd(rec, OFF_TS)
	sp.cookie = 0 as *const u8
	sp.dst = &msg1[0]
	sp.dst_cap = 147
	if not noise.init_initiator(&hs_i, _cadd(rec, OFF_SI_PRIV), _cadd(rec, OFF_SR_PUB), 0 as *const u8) then
		return 1
	end
	if noise.write_initiation(&hs_i, &sp) then
		return 2
	end
	sp.dst_cap = 148
	if not noise.write_initiation(&hs_i, &sp) then
		return 3
	end
	if noise.split(&hs_i, &tx[0], &rx[0]) then
		return 4
	end

	// 2. Bad lengths, bad type and tampered handshake bytes.
	if not noise.init_responder(&hs_r, _cadd(rec, OFF_SR_PRIV), 0 as *const u8) then
		return 5
	end
	if noise.read_initiation(&hs_r, &msg1[0], 147, &ts_out[0]) then
		return 6
	end
	if noise.read_initiation(&hs_r, &msg1[0], 149, &ts_out[0]) then
		return 7
	end
	_copy(&bad[0], &msg1[0], 148)
	bad[0] = 2
	if noise.read_initiation(&hs_r, &bad[0], 148, &ts_out[0]) then
		return 8
	end
	_copy(&bad[0], &msg1[0], 148)
	bad[40] = bad[40] ^ 1
	if noise.read_initiation(&hs_r, &bad[0], 148, &ts_out[0]) then
		return 9
	end
	_copy(&bad[0], &msg1[0], 148)
	bad[100] = bad[100] ^ 1
	if noise.read_initiation(&hs_r, &bad[0], 148, &ts_out[0]) then
		return 10
	end
	_copy(&bad[0], &msg1[0], 148)
	bad[116] = bad[116] ^ 1
	if noise.read_initiation(&hs_r, &bad[0], 148, &ts_out[0]) then
		return 11
	end
	// Every rejected initiation leaves the responder uncommitted.
	if hs_r.step ~= noise.STEP_INIT then
		return 61
	end
	if not _all_zero(&hs_r.rs[0], 32) or not _all_zero(&hs_r.re[0], 32) then
		return 62
	end
	if hs_r.remote_index ~= 0 then
		return 63
	end
	if noise.write_response(&hs_r, &sp) then
		return 13
	end
	if not noise.read_initiation(&hs_r, &msg1[0], 148, &ts_out[0]) then
		return 12
	end
	sp.local_index = _rd32(rec, OFF_R_INDEX)
	sp.ephemeral_priv = _cadd(rec, 160)
	sp.timestamp = 0 as *const u8
	sp.dst = &msg2[0]
	// A rejected response must not touch the caller's buffer either.
	_fill(&msg2[0], 92, 0x5A)
	sp.dst_cap = 91
	if noise.write_response(&hs_r, &sp) then
		return 14
	end
	if not _all_byte(&msg2[0], 92, 0x5A) then
		return 60
	end
	sp.dst_cap = 92
	if not noise.write_response(&hs_r, &sp) then
		return 15
	end
	if noise.read_response(&hs_i, &msg2[0], 91) then
		return 16
	end
	if noise.read_response(&hs_i, &msg2[0], 93) then
		return 17
	end
	_copy(&bad[0], &msg2[0], 92)
	bad[0] = 1
	if noise.read_response(&hs_i, &bad[0], 92) then
		return 18
	end
	_copy(&bad[0], &msg2[0], 92)
	bad[50] = bad[50] ^ 1
	if noise.read_response(&hs_i, &bad[0], 92) then
		return 19
	end
	if not noise.read_response(&hs_i, &msg2[0], 92) then
		return 20
	end
	if not noise.split(&hs_i, &tx[0], &rx[0]) then
		return 21
	end

	// 3. Valid MAC1 but wrong receiver index on the response.
	if not noise.init_responder(&hs_r, _cadd(rec, OFF_SR_PRIV), 0 as *const u8) then
		return 22
	end
	if not noise.init_initiator(&hs_i, _cadd(rec, OFF_SI_PRIV), _cadd(rec, OFF_SR_PUB), 0 as *const u8) then
		return 23
	end
	sp.local_index = _rd32(rec, OFF_I_INDEX)
	sp.ephemeral_priv = _cadd(rec, OFF_EI_PRIV)
	sp.timestamp = _cadd(rec, OFF_TS)
	sp.cookie = 0 as *const u8
	sp.dst = &msg1[0]
	sp.dst_cap = 148
	if not noise.write_initiation(&hs_i, &sp) then
		return 24
	end
	if not noise.read_initiation(&hs_r, &msg1[0], 148, &ts_out[0]) then
		return 25
	end
	hs_r.remote_index = _rd32(rec, OFF_I_INDEX) + 1
	sp.local_index = _rd32(rec, OFF_R_INDEX)
	sp.ephemeral_priv = _cadd(rec, 160)
	sp.timestamp = 0 as *const u8
	sp.dst = &msg2[0]
	sp.dst_cap = 92
	if not noise.write_response(&hs_r, &sp) then
		return 26
	end
	if noise.read_response(&hs_i, &msg2[0], 92) then
		return 27
	end

	// 4. Mismatched PSK passes initiation, fails response authentication.
	_copy(&psk_bad[0], _cadd(rec, OFF_PSK), 32)
	psk_bad[0] = psk_bad[0] ^ 0x80
	_copy(&msg1[0], _cadd(rec, OFF_INITIATION), 148)
	if not noise.init_responder(&hs_r, _cadd(rec, OFF_SR_PRIV), &psk_bad[0]) then
		return 28
	end
	if not noise.read_initiation(&hs_r, &msg1[0], 148, &ts_out[0]) then
		return 29
	end
	sp.local_index = _rd32(rec, OFF_R_INDEX)
	sp.ephemeral_priv = _cadd(rec, 160)
	sp.timestamp = 0 as *const u8
	sp.cookie = 0 as *const u8
	sp.dst = &msg2[0]
	sp.dst_cap = 92
	if not noise.write_response(&hs_r, &sp) then
		return 30
	end
	_copy(&msg1[0], _cadd(rec, OFF_INITIATION), 148)
	if not noise.init_initiator(&hs_i, _cadd(rec, OFF_SI_PRIV), _cadd(rec, OFF_SR_PUB), 0 as *const u8) then
		return 31
	end
	sp.local_index = _rd32(rec, OFF_I_INDEX)
	sp.ephemeral_priv = _cadd(rec, OFF_EI_PRIV)
	sp.timestamp = _cadd(rec, OFF_TS)
	sp.dst = &msg1[0]
	sp.dst_cap = 148
	if not noise.write_initiation(&hs_i, &sp) then
		return 32
	end
	if noise.read_response(&hs_i, &msg2[0], 92) then
		return 33
	end
	if noise.split(&hs_i, &tx[0], &rx[0]) then
		return 34
	end

	// 5. Wrong responder static private fails MAC1 binding.
	_copy(&wrong_priv[0], _cadd(rec, OFF_SR_PRIV), 32)
	wrong_priv[0] = wrong_priv[0] ^ 0x08
	if not noise.init_responder(&hs_r, &wrong_priv[0], 0 as *const u8) then
		return 35
	end
	_copy(&msg1[0], _cadd(rec, OFF_INITIATION), 148)
	if noise.read_initiation(&hs_r, &msg1[0], 148, &ts_out[0]) then
		return 36
	end

	// 6. Null arguments are rejected explicitly.
	if noise.init_initiator(0 as *noise.Handshake, _cadd(rec, OFF_SI_PRIV), _cadd(rec, OFF_SR_PUB), 0 as *const u8) then
		return 37
	end
	if noise.init_responder(0 as *noise.Handshake, _cadd(rec, OFF_SR_PRIV), 0 as *const u8) then
		return 38
	end
	if noise.split(&hs_i, 0 as *u8, &rx[0]) then
		return 39
	end

	// 7. End-to-end with nonzero PSK from fixture when present.
	if not _all_zero(_cadd(rec, OFF_PSK), 32) then
		local rc: u64 = _setup_pair(rec, &hs_i, &hs_r, &msg1[0], &msg2[0], _cadd(rec, OFF_PSK), _cadd(rec, OFF_PSK))
		if rc ~= 0 then
			return 40 + rc
		end
		if not noise.read_response(&hs_i, &msg2[0], 92) then
			return 46
		end
		if not noise.split(&hs_i, &tx[0], &rx[0]) then
			return 47
		end
		if not noise.split(&hs_r, &tx[0], &rx[0]) then
			return 48
		end
	end

	// 8. A failed write_initiation (low-order remote static) must not emit partial output or
	// commit ephemeral/chain state, and the handshake stays unusable for split().
	local zrs: [32]u8
	_fill(&zrs[0], 32, 0)
	if not noise.init_initiator(&hs_i, _cadd(rec, OFF_SI_PRIV), &zrs[0], 0 as *const u8) then
		return 49
	end
	_fill(&msg1[0], 148, 0xA5)
	sp.local_index = _rd32(rec, OFF_I_INDEX)
	sp._pad0 = 0
	sp.ephemeral_priv = _cadd(rec, OFF_EI_PRIV)
	sp.timestamp = _cadd(rec, OFF_TS)
	sp.cookie = 0 as *const u8
	sp.dst = &msg1[0]
	sp.dst_cap = 148
	if noise.write_initiation(&hs_i, &sp) then
		return 50
	end
	if not _all_byte(&msg1[0], 148, 0xA5) then
		return 51
	end
	if hs_i.step ~= noise.STEP_INIT then
		return 52
	end
	if hs_i.local_index ~= 0 or hs_i.e_priv[0] ~= 0 then
		return 53
	end
	if noise.split(&hs_i, &tx[0], &rx[0]) then
		return 54
	end

	// 9. reset() scrubs all 304 bytes of a mid-handshake state and blocks every later step.
	_copy(&msg1[0], _cadd(rec, OFF_INITIATION), 148)
	if not noise.init_responder(&hs_r, _cadd(rec, OFF_SR_PRIV), 0 as *const u8) then
		return 55
	end
	if not noise.read_initiation(&hs_r, &msg1[0], 148, &ts_out[0]) then
		return 56
	end
	// Secret material is present before the reset.
	if _all_zero(&hs_r.s_priv[0], 32) or _all_zero(&hs_r.ck[0], 32) then
		return 57
	end
	if not noise.reset(&hs_r) then
		return 58
	end
	if not _all_zero(&hs_r as *const u8, sizeof(noise.Handshake)) then
		return 59
	end
	if noise.split(&hs_r, &tx[0], &rx[0]) then
		return 67
	end
	if noise.write_response(&hs_r, &sp) then
		return 68
	end
	if noise.read_initiation(&hs_r, &msg1[0], 148, &ts_out[0]) then
		return 69
	end
	if noise.reset(0 as *noise.Handshake) then
		return 70
	end
	return 0
end

export function run_all(recs: *const u8, count: usize): u64
	local i: usize = 0
	while i < count do
		local rec: *const u8 = _cadd(recs, i * REC_SIZE)
		local rc: u64 = _run_vector(rec)
		if rc ~= 0 then
			return 1000 + (i as u64) * 100 + rc
		end
		i += 1
	end
	if count ~= 0 then
		local nr: u64 = _run_negative(recs)
		if nr ~= 0 then
			return 10000 + nr
		end
	end
	return 0
end

end

HYDRO

"$HYDRO" compile "$TMP/harness.hydro" -o "$TMP/harness.asm"

cat > "$TMP/driver.asm" <<'ASM'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/blake2s.hydro" as blake2s
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/x25519.hydro" as x25519
import "std/crypto/chacha20_poly1305.hydro" as cc
import "std/crypto/noise_ikpsk2.hydro" as noise_ikpsk2
import "harness.asm" as harness

org 0x400000
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

contract exit_code
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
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

align 16
_start:
    if_arch x86
        and rsp, -16
    end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let rv0 @ abi.ret0
        addr.near @a0, noise_ikpsk2_vectors
        a1 = VECTOR_COUNT
        invoke harness.run_all
        a0 := rv0
        invoke exit_code
        a0 = 0
        invoke exit_code
    end

emit blake2s.text
emit fe.text
emit x25519.text
emit cc.text
emit noise_ikpsk2.text
emit harness.text

align 16
ASM
cat "$TMP/fixture.inc" >> "$TMP/driver.asm"
cat >> "$TMP/driver.asm" <<'ASM'
text_end:
align 0x1000
rw_start:
dummy:
    fill 16, 0
file_end:
mem_end:
ASM

"$SAPPHIRE" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/test_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_x64" "$TMP/test_a64"

set +e
run_x64 "$TMP/test_x64"
X64_STATUS=$?
set -e
if [ "$X64_STATUS" -ne 0 ]; then
    echo "FAIL: sysv_x64 runtime exited with $X64_STATUS"
    exit 1
fi
echo "PASS: sysv_x64 runtime (independent handshake/split vectors + tamper/bounds/negative checks)"

set +e
run_a64 "$TMP/test_a64"
A64_STATUS=$?
set -e
if [ "$A64_STATUS" -ne 0 ]; then
    echo "FAIL: aapcs64 runtime exited with $A64_STATUS"
    exit 1
fi
echo "PASS: aapcs64 runtime (independent handshake/split vectors + tamper/bounds/negative checks)"

echo "ALL TESTS PASSED!"
