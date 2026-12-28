#!/usr/bin/env bash
# tests/test_std_core_enc.sh — Dual-Arch Verification Suite for Core Crypto & Encoding Modules
# Modules: std/crypto/ct.hydro, std/enc/varint.hydro, std/enc/range_coder.hydro, std/enc/transforms.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_core_enc.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_core_enc.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/ct.hydro
	std/enc/varint.hydro
	std/enc/range_coder.hydro
	std/enc/transforms.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/ct.hydro" as ct
import "std/enc/varint.hydro" as varint
import "std/enc/range_coder.hydro" as rc
import "std/enc/transforms.hydro" as tr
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
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
	printf '%s: %s\n' "$m" "$(printf '%s\n' "$out" | grep '# check summary:' | head -n 1)"
done
echo "PASS: all 4 modules passed direct 4-ABI proof with 0 violated, 0 unproven, 0 findings."

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Check Importing All 4 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/ct.hydro" as ct
import "std/enc/bitstream.hydro" as bs
import "std/enc/varint.hydro" as varint
import "std/enc/range_coder.hydro" as rc
import "std/enc/transforms.hydro" as tr

region text
export function check_all(
	src: *const u8,
	dst: *u8,
	scratch: *u8,
	u32s: *u32
): u64
	local bw: bs.BitWriter
	local br: bs.BitReader
	local enc: rc.RangeEnc
	local dec: rc.RangeDec
	local prob: u16 = 1024
	local bwt_p: tr.BwtInvParams

	local b0: bool = ct.eq(src, src, 16)
	local q0: u64 = ct.eq_u64(1, 2)
	local q1: u64 = ct.lt_u64(1, 2)
	local q2: u64 = ct.mask_nonzero(q0)
	local q3: u64 = ct.select_u64(q2, q0, q1)
	ct.cmov(dst, src, 16, q3)
	ct.memzero(dst, 16)

	local zz: u64 = varint.zigzag_encode(-42)
	local zi: i64 = varint.zigzag_decode(zz)
	local ulen: usize, uok: bool = varint.uleb128_encode(zz, dst, 16)
	local uval: u64, ucons: usize = varint.uleb128_decode(src, 16)
	local slen: usize, sok: bool = varint.sleb128_encode(zi, dst, 16)
	local sval: i64, scons: usize = varint.sleb128_decode(src, 16)
	local gw: bool = varint.elias_gamma_write(&bw, 5)
	local gv: u64, gok: bool = varint.elias_gamma_read(&br)
	local dw: bool = varint.elias_delta_write(&bw, 5)
	local dv: u64, dok: bool = varint.elias_delta_read(&br)
	local rw: bool = varint.rice_write(&bw, 5, 3)
	local rv: u64, rok: bool = varint.rice_read(&br, 3)
	local sve: usize, svok: bool = varint.streamvbyte_encode(u32s, 4, dst, 32)
	local svd: usize, svdok: bool = varint.streamvbyte_decode(src, 32, u32s, 4)

	rc.enc_init(&enc, dst, 64)
	local eb: bool = rc.enc_bit(&enc, &prob, 1)
	local ed: bool = rc.enc_direct(&enc, 7, 3)
	local ec: bool = rc.enc_cum(&enc, 0, 1, 4)
	local efin: usize, efok: bool = rc.enc_finish(&enc)
	local di: bool = rc.dec_init(&dec, src, 64)
	local dir: bool = rc.dec_init_raw(&dec, src, 64)
	local db: u32, dbok: bool = rc.dec_bit(&dec, &prob)
	local dd: u32, ddok: bool = rc.dec_direct(&dec, 3)
	local df: u32, dfok: bool = rc.dec_get_freq(&dec, 4)
	local du: bool = rc.dec_update(&dec, 0, 1, 4)

	tr.mtf_encode(src, 16, dst)
	tr.mtf_decode(src, 16, dst)
	tr.delta_encode(src, 16, dst, 4)
	tr.delta_decode(src, 16, dst, 4)
	tr.shuffle_encode(src, 16, dst, 4)
	tr.shuffle_decode(src, 16, dst, 4)
	tr.bcj_x86_encode(dst, 16, 0)
	tr.bcj_x86_decode(dst, 16, 0)
	tr.bcj_a64_encode(dst, 16, 0)
	tr.bcj_a64_decode(dst, 16, 0)
	local bss: usize = tr.bwt_scratch_size(16)
	local bpi: usize, bok: bool = tr.bwt_forward(src, 16, dst, scratch)
	local biok: bool = tr.bwt_inverse(&bwt_p)

	if b0 and uok and sok and gw and gok and dw and dok and rw and rok and svok and svdok and eb and ed and ec and efok and di and dir and dbok and ddok and dfok and du and bok and biok then
		return (ulen as u64) + uval + (ucons as u64) + (slen as u64) + (scons as u64) + gv + dv + rv + (sve as u64) + (svd as u64) + (efin as u64) + (bss as u64) + (bpi as u64) + (db as u64) + (dd as u64) + (df as u64)
	end
	return (sval as u64)
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed for all 4 modules!"
fi

echo "=== 4. Build & Run Dual-Arch Runtime Test Suite (x86_64 native + aarch64 QEMU) ==="
cat > "$TMP/test_runtime.hydro" <<'EOF'
import "std/crypto/ct.hydro" as ct
import "std/enc/bitstream.hydro" as bs
import "std/enc/varint.hydro" as varint
import "std/enc/range_coder.hydro" as rc
import "std/enc/transforms.hydro" as tr

region text

function xorshift64(state: *u64): u64
	local x: u64 = state[0]
	x = x ^ (x << 13)
	x = x ^ (x >> 7)
	x = x ^ (x << 17)
	state[0] = x
	return x
end

function test_ct(buf_a: *u8, buf_b: *u8): u64
	// eq_u64 edge cases
	local umax: u64 = 0 - 1
	local sign: u64 = (1 as u64) << 63
	local smax: u64 = sign - 1
	if ct.eq_u64(0, 0) ~= 1 then return 101 end
	if ct.eq_u64(0, 1) ~= 0 then return 102 end
	if ct.eq_u64(umax, umax) ~= 1 then return 103 end
	if ct.eq_u64(umax, 0) ~= 0 then return 104 end
	if ct.eq_u64(sign, sign) ~= 1 then return 105 end
	if ct.eq_u64(sign, 0) ~= 0 then return 106 end
	if ct.eq_u64(smax, sign) ~= 0 then return 107 end

	// lt_u64 edge cases (including sign-bit flips)
	if ct.lt_u64(0, 0) ~= 0 then return 110 end
	if ct.lt_u64(0, 1) ~= 1 then return 111 end
	if ct.lt_u64(1, 0) ~= 0 then return 112 end
	if ct.lt_u64(smax, sign) ~= 1 then return 113 end
	if ct.lt_u64(sign, smax) ~= 0 then return 114 end
	if ct.lt_u64(sign, 0) ~= 0 then return 115 end
	if ct.lt_u64(0, sign) ~= 1 then return 116 end
	if ct.lt_u64(umax - 1, umax) ~= 1 then return 117 end
	if ct.lt_u64(umax, umax) ~= 0 then return 118 end
	if ct.lt_u64(0, umax) ~= 1 then return 119 end
	if ct.lt_u64(umax, 0) ~= 0 then return 120 end

	// mask_nonzero & select_u64
	if ct.mask_nonzero(0) ~= 0 then return 121 end
	if ct.mask_nonzero(1) ~= umax then return 122 end
	if ct.mask_nonzero(sign) ~= umax then return 123 end
	if ct.mask_nonzero(umax) ~= umax then return 124 end
	if ct.select_u64(0, 0x1111, 0x2222) ~= 0x2222 then return 125 end
	if ct.select_u64(umax, 0x1111, 0x2222) ~= 0x1111 then return 126 end
	if ct.select_u64(0x00FF, 0x1234, 0xABCD) ~= 0xAB34 then return 127 end

	// eq, cmov, memzero
	local i: usize = 0
	while i < 64 do
		buf_a[i] = (i as u8)
		buf_b[i] = (i as u8)
		i = i + 1
	end
	if not ct.eq(buf_a, buf_b, 64) then return 130 end
	if not ct.eq(buf_a, buf_b, 0) then return 131 end
	buf_b[63] = buf_b[63] ^ 1
	if ct.eq(buf_a, buf_b, 64) then return 132 end
	buf_b[63] = buf_b[63] ^ 1
	buf_b[0] = buf_b[0] ^ 0x80
	if ct.eq(buf_a, buf_b, 64) then return 133 end

	// cmov cond == 0 leaves dst untouched
	ct.cmov(buf_a, buf_b, 64, 0)
	if buf_a[0] ~= 0 then return 134 end
	// cmov cond ~= 0 copies src to dst
	ct.cmov(buf_a, buf_b, 64, sign)
	if not ct.eq(buf_a, buf_b, 64) then return 135 end

	// memzero
	ct.memzero(buf_a, 64)
	i = 0
	while i < 64 do
		if buf_a[i] ~= 0 then return 136 end
		i = i + 1
	end
	return 0
end

function test_varint(buf: *u8, vals_in: *u32, vals_out: *u32): u64
	local umax: u64 = 0 - 1
	local smin_u: u64 = (1 as u64) << 63
	local smax_u: u64 = smin_u - 1
	local smin: i64 = (smin_u as i64)
	local smax: i64 = (smax_u as i64)

	// Zigzag
	if varint.zigzag_encode(0) ~= 0 then return 201 end
	if varint.zigzag_encode(-1) ~= 1 then return 202 end
	if varint.zigzag_encode(1) ~= 2 then return 203 end
	if varint.zigzag_encode(-2) ~= 3 then return 204 end
	if varint.zigzag_encode(smax) ~= umax - 1 then return 205 end
	if varint.zigzag_encode(smin) ~= umax then return 206 end
	if varint.zigzag_decode(0) ~= 0 then return 207 end
	if varint.zigzag_decode(1) ~= -1 then return 208 end
	if varint.zigzag_decode(umax - 1) ~= smax then return 209 end
	if varint.zigzag_decode(umax) ~= smin then return 210 end

	// ULEB128 boundaries
	local ucases: [8]u64
	ucases[0] = 0
	ucases[1] = 1
	ucases[2] = 127
	ucases[3] = 128
	ucases[4] = 16384
	ucases[5] = smax_u
	ucases[6] = smin_u
	ucases[7] = umax
	local idx: usize = 0
	while idx < 8 do
		local n: usize, ok: bool = varint.uleb128_encode(ucases[idx], buf, 16)
		if (not ok) or n == 0 or n > 10 then return 211 end
		local dv: u64, dc: usize = varint.uleb128_decode(buf, n)
		if dc ~= n or dv ~= ucases[idx] then return 212 end
		// Truncated stream must fail (dc == 0)
		if n > 1 then
			local tv: u64, tc: usize = varint.uleb128_decode(buf, n - 1)
			if tc ~= 0 then return 213 end
		end
		// Tight dst_cap must fail
		if n > 1 then
			local fn: usize, fok: bool = varint.uleb128_encode(ucases[idx], buf, n - 1)
			if fok then return 214 end
		end
		idx = idx + 1
	end
	// ULEB128 10th-byte overflow rejection (9 x 0xFF + 0x02)
	idx = 0
	while idx < 9 do
		buf[idx] = 0xFF
		idx = idx + 1
	end
	buf[9] = 0x02
	local ov: u64, oc: usize = varint.uleb128_decode(buf, 10)
	if oc ~= 0 then return 215 end

	// SLEB128 boundaries
	local scases: [10]i64
	scases[0] = 0
	scases[1] = 1
	scases[2] = -1
	scases[3] = 63
	scases[4] = 64
	scases[5] = -64
	scases[6] = -65
	scases[7] = -128
	scases[8] = smax
	scases[9] = smin
	idx = 0
	while idx < 10 do
		local n: usize, ok: bool = varint.sleb128_encode(scases[idx], buf, 16)
		if (not ok) or n == 0 or n > 10 then return 220 end
		local dv: i64, dc: usize = varint.sleb128_decode(buf, n)
		if dc ~= n or dv ~= scases[idx] then return 221 end
		if n > 1 then
			local tv: i64, tc: usize = varint.sleb128_decode(buf, n - 1)
			if tc ~= 0 then return 222 end
		end
		idx = idx + 1
	end
	// SLEB128 10th-byte overflow rejection (9 x 0xFF + 0x01)
	buf[9] = 0x01
	local sov: i64, soc: usize = varint.sleb128_decode(buf, 10)
	if soc ~= 0 then return 223 end

	// Elias Gamma & Delta & Golomb-Rice
	local bw_mem: [64]u8
	local br_mem: [64]u8
	local bw: *bs.BitWriter = (&bw_mem[0]) as *bs.BitWriter
	local br: *bs.BitReader = (&br_mem[0]) as *bs.BitReader
	bs.writer_init(bw, buf, 512)
	if varint.elias_gamma_write(bw, 0) then return 230 end
	if varint.elias_delta_write(bw, 0) then return 231 end

	local gcases: [7]u64
	gcases[0] = 1
	gcases[1] = 2
	gcases[2] = 3
	gcases[3] = 127
	gcases[4] = 65536
	gcases[5] = smax_u
	gcases[6] = umax
	idx = 0
	while idx < 7 do
		if not varint.elias_gamma_write(bw, gcases[idx]) then return 232 end
		if not varint.elias_delta_write(bw, gcases[idx]) then return 233 end
		idx = idx + 1
	end
	if not varint.rice_write(bw, 0, 0) then return 234 end
	if not varint.rice_write(bw, 5, 0) then return 235 end
	if not varint.rice_write(bw, 100, 3) then return 236 end
	if not varint.rice_write(bw, 123456789, 20) then return 237 end
	if not varint.rice_write(bw, 0x0000123456789ABC, 40) then return 238 end

	local written: usize = bs.flush_msb(bw)
	if written == 0 then return 239 end

	bs.reader_init(br, buf, written)
	idx = 0
	while idx < 7 do
		local gv: u64, gok: bool = varint.elias_gamma_read(br)
		if (not gok) or gv ~= gcases[idx] then return 240 end
		local dv: u64, dok: bool = varint.elias_delta_read(br)
		if (not dok) or dv ~= gcases[idx] then return 241 end
		idx = idx + 1
	end
	local r0: u64, rok0: bool = varint.rice_read(br, 0)
	if (not rok0) or r0 ~= 0 then return 242 end
	local r1: u64, rok1: bool = varint.rice_read(br, 0)
	if (not rok1) or r1 ~= 5 then return 243 end
	local r2: u64, rok2: bool = varint.rice_read(br, 3)
	if (not rok2) or r2 ~= 100 then return 244 end
	local r3: u64, rok3: bool = varint.rice_read(br, 20)
	if (not rok3) or r3 ~= 123456789 then return 245 end
	local r4: u64, rok4: bool = varint.rice_read(br, 40)
	if (not rok4) or r4 ~= 0x0000123456789ABC then return 246 end

	// StreamVByte round-trip (non-multiple count = 17, 1/2/3/4-byte values)
	vals_in[0] = 0
	vals_in[1] = 255
	vals_in[2] = 256
	vals_in[3] = 65535
	vals_in[4] = 65536
	vals_in[5] = 16777215
	vals_in[6] = 16777216
	vals_in[7] = 0xFFFFFFFF
	idx = 8
	while idx < 17 do
		vals_in[idx] = ((idx * 9973) as u32)
		idx = idx + 1
	end
	local sv_n: usize, sv_ok: bool = varint.streamvbyte_encode(vals_in, 17, buf, 512)
	if (not sv_ok) or sv_n == 0 then return 250 end
	local sv_d: usize, sv_dok: bool = varint.streamvbyte_decode(buf, sv_n, vals_out, 17)
	if (not sv_dok) or sv_d ~= sv_n then return 251 end
	idx = 0
	while idx < 17 do
		if vals_out[idx] ~= vals_in[idx] then return 252 end
		idx = idx + 1
	end
	// Truncated StreamVByte must fail
	local sv_td: usize, sv_tdok: bool = varint.streamvbyte_decode(buf, sv_n - 1, vals_out, 17)
	if sv_tdok then return 253 end
	// Overflow dst_cap must fail
	local sv_tn: usize, sv_tnok: bool = varint.streamvbyte_encode(vals_in, 17, buf, sv_n - 1)
	if sv_tnok then return 254 end

	return 0
end

function test_range_coder(buf: *u8): u64
	local enc_mem: [64]u8
	local dec_mem: [64]u8
	local enc: *rc.RangeEnc = (&enc_mem[0]) as *rc.RangeEnc
	local dec: *rc.RangeDec = (&dec_mem[0]) as *rc.RangeDec
	local prob_enc: u16 = 1024
	local prob_dec: u16 = 1024

	// 1. Mixed binary + direct + multi-symbol + 10,000 all-0 + 10,000 all-1 carry stress
	rc.enc_init(enc, buf, 65536)
	local i: u32 = 0
	while i < 200 do
		local bit: u32 = ((i * 7 + 3) >> 2) & 1
		if not rc.enc_bit(enc, &prob_enc, bit) then return 301 end
		i = i + 1
	end
	// 10,000 all-0 bits
	i = 0
	while i < 10000 do
		if not rc.enc_bit(enc, &prob_enc, 0) then return 302 end
		i = i + 1
	end
	// 10,000 all-1 bits (triggers heavy carry propagation!)
	i = 0
	while i < 10000 do
		if not rc.enc_bit(enc, &prob_enc, 1) then return 303 end
		i = i + 1
	end
	// Direct bits
	if not rc.enc_direct(enc, 0xDEADBEEF, 32) then return 304 end
	if not rc.enc_direct(enc, 0x15, 5) then return 305 end
	if not rc.enc_direct(enc, 1, 1) then return 306 end
	// Multi-symbol coding (total = 10000: sym0=[0,9990), sym1=[9990,9999), sym2=[9999,10000))
	if not rc.enc_cum(enc, 9999, 1, 10000) then return 307 end
	if not rc.enc_cum(enc, 0, 9990, 10000) then return 308 end
	if not rc.enc_cum(enc, 9990, 9, 10000) then return 309 end
	if not rc.enc_cum(enc, 9999, 1, 10000) then return 310 end

	local csz: usize, fok: bool = rc.enc_finish(enc)
	if (not fok) or csz < 5 then return 311 end

	// Decode & verify bit-for-bit
	if not rc.dec_init(dec, buf, csz) then return 312 end
	i = 0
	while i < 200 do
		local exp: u32 = ((i * 7 + 3) >> 2) & 1
		local b: u32, bok: bool = rc.dec_bit(dec, &prob_dec)
		if (not bok) or b ~= exp then return 313 end
		i = i + 1
	end
	i = 0
	while i < 10000 do
		local b: u32, bok: bool = rc.dec_bit(dec, &prob_dec)
		if (not bok) or b ~= 0 then return 314 end
		i = i + 1
	end
	i = 0
	while i < 10000 do
		local b: u32, bok: bool = rc.dec_bit(dec, &prob_dec)
		if (not bok) or b ~= 1 then return 315 end
		i = i + 1
	end
	local d0: u32, dok0: bool = rc.dec_direct(dec, 32)
	if (not dok0) or d0 ~= 0xDEADBEEF then return 316 end
	local d1: u32, dok1: bool = rc.dec_direct(dec, 5)
	if (not dok1) or d1 ~= 0x15 then return 317 end
	local d2: u32, dok2: bool = rc.dec_direct(dec, 1)
	if (not dok2) or d2 ~= 1 then return 318 end

	// Multi-symbol decode
	local f0: u32, fok0: bool = rc.dec_get_freq(dec, 10000)
	if (not fok0) or f0 ~= 9999 then return 319 end
	if not rc.dec_update(dec, 9999, 1, 10000) then return 320 end

	local f1: u32, fok1: bool = rc.dec_get_freq(dec, 10000)
	if (not fok1) or f1 >= 9990 then return 321 end
	if not rc.dec_update(dec, 0, 9990, 10000) then return 322 end

	local f2: u32, fok2: bool = rc.dec_get_freq(dec, 10000)
	if (not fok2) or f2 < 9990 or f2 >= 9999 then return 323 end
	if not rc.dec_update(dec, 9990, 9, 10000) then return 324 end

	local f3: u32, fok3: bool = rc.dec_get_freq(dec, 10000)
	if (not fok3) or f3 ~= 9999 then return 325 end
	if not rc.dec_update(dec, 9999, 1, 10000) then return 326 end

	// Negative tests: truncated init, non-zero leading byte, dst_cap overflow
	if rc.dec_init(dec, buf, 4) then return 330 end
	buf[0] = 1
	if rc.dec_init(dec, buf, csz) then return 331 end
	rc.enc_init(enc, buf, 4)
	prob_enc = 1024
	local ov_ok: bool = true
	i = 0
	while i < 64 do
		if not rc.enc_bit(enc, &prob_enc, i & 1) then
			ov_ok = false
			break
		end
		i = i + 1
	end
	if ov_ok then
		local ovsz: usize, ovfin: bool = rc.enc_finish(enc)
		if ovfin then return 332 end
	end
	return 0
end

function test_transforms(a: *u8, b: *u8, c: *u8, scratch: *u8): u64
	local rng: u64 = 0x123456789ABCDEF1
	local i: usize = 0
	while i < 4096 do
		local r: u64 = xorshift64(&rng)
		a[i] = (r as u8)
		i = i + 1
	end

	// 1. MTF separate + in-place
	tr.mtf_encode(a, 512, b)
	tr.mtf_decode(b, 512, c)
	if not ct.eq(a, c, 512) then return 401 end
	tr.mtf_encode(c, 512, c)
	tr.mtf_decode(c, 512, c)
	if not ct.eq(a, c, 512) then return 402 end

	// 2. Delta strides 1, 2, 4, 8 (separate + in-place)
	local strides: [4]usize
	strides[0] = 1
	strides[1] = 2
	strides[2] = 4
	strides[3] = 8
	local si: usize = 0
	while si < 4 do
		tr.delta_encode(a, 517, b, strides[si])
		tr.delta_decode(b, 517, c, strides[si])
		if not ct.eq(a, c, 517) then return 403 end
		tr.delta_encode(c, 517, c, strides[si])
		tr.delta_decode(c, 517, c, strides[si])
		if not ct.eq(a, c, 517) then return 404 end
		si = si + 1
	end

	// 3. Shuffle elem_size 2, 4, 8 on multiple (512) and non-multiple (517)
	local esizes: [3]usize
	esizes[0] = 2
	esizes[1] = 4
	esizes[2] = 8
	si = 0
	while si < 3 do
		tr.shuffle_encode(a, 512, b, esizes[si])
		tr.shuffle_decode(b, 512, c, esizes[si])
		if not ct.eq(a, c, 512) then return 405 end
		tr.shuffle_encode(a, 517, b, esizes[si])
		tr.shuffle_decode(b, 517, c, esizes[si])
		if not ct.eq(a, c, 517) then return 406 end
		si = si + 1
	end

	// 4. BCJ x86: real E8/E9 opcodes + 4096B dense adversarial random bytes
	i = 0
	while i < 4096 do
		local r: u64 = xorshift64(&rng)
		local sel: u64 = r & 7
		if sel == 0 then
			b[i] = 0xE8
		elseif sel == 1 then
			b[i] = 0xE9
		elseif sel == 2 then
			b[i] = 0x00
		elseif sel == 3 then
			b[i] = 0xFF
		else
			b[i] = ((r >> 8) as u8)
		end
		a[i] = b[i]
		i = i + 1
	end
	// Plant a real CALL rel32 = +0x100 at offset 0
	a[0] = 0xE8
	a[1] = 0x00
	a[2] = 0x01
	a[3] = 0x00
	a[4] = 0x00
	b[0] = 0xE8
	b[1] = 0x00
	b[2] = 0x01
	b[3] = 0x00
	b[4] = 0x00
	tr.bcj_x86_encode(b, 4096, 0x1000)
	// Offset 0 CALL rel32=0x100 with ip=0x1000 -> dest = 0x100 + 0x1000 + 5 = 0x1105
	if b[1] ~= 0x05 or b[2] ~= 0x11 or b[3] ~= 0x00 or b[4] ~= 0x00 then return 410 end
	tr.bcj_x86_decode(b, 4096, 0x1000)
	if not ct.eq(a, b, 4096) then return 411 end

	// 5. BCJ A64: real BL & ADRP + 4096B random bytes
	i = 0
	while i < 4096 do
		local r: u64 = xorshift64(&rng)
		a[i] = (r as u8)
		b[i] = a[i]
		i = i + 1
	end
	// Plant BL (+0x10 words) = 0x94000010 at offset 0
	a[0] = 0x10
	a[1] = 0x00
	a[2] = 0x00
	a[3] = 0x94
	// Plant ADRP x0, +2 pages (immlo=2, immhi=0 -> 0xD0000000) at offset 4
	a[4] = 0x00
	a[5] = 0x00
	a[6] = 0x00
	a[7] = 0xD0
	i = 0
	while i < 8 do
		b[i] = a[i]
		i = i + 1
	end
	tr.bcj_a64_encode(b, 4096, 0x4000)
	// BL at pc=0x4000: 0x10 + (0x4000 >> 2) = 0x1010 -> 0x94001010
	if b[0] ~= 0x10 or b[1] ~= 0x10 or b[2] ~= 0x00 or b[3] ~= 0x94 then return 412 end
	tr.bcj_a64_decode(b, 4096, 0x4000)
	if not ct.eq(a, b, 4096) then return 413 end

	// 6. BWT: empty, 1-byte, "banana", binary 1024B, adversarial 16 KiB all-'A'
	local pi0: usize, ok0: bool = tr.bwt_forward(a, 0, b, scratch)
	if (not ok0) or pi0 ~= 0 then return 420 end

	a[0] = 0x5A
	local pi1: usize, ok1: bool = tr.bwt_forward(a, 1, b, scratch)
	if (not ok1) or pi1 ~= 0 or b[0] ~= 0x5A then return 421 end

	// "banana" -> "nnbaaa", primary_idx == 3
	a[0] = 98
	a[1] = 97
	a[2] = 110
	a[3] = 97
	a[4] = 110
	a[5] = 97
	local pib: usize, okb: bool = tr.bwt_forward(a, 6, b, scratch)
	if (not okb) or pib ~= 3 then return 422 end
	if b[0] ~= 110 or b[1] ~= 110 or b[2] ~= 98 or b[3] ~= 97 or b[4] ~= 97 or b[5] ~= 97 then return 423 end
	local invp_mem: [64]u8
	local invp: *tr.BwtInvParams = (&invp_mem[0]) as *tr.BwtInvParams
	local invp_u: *usize = (&invp_mem[0]) as *usize
	invp_u[0] = (b as usize)
	invp_u[1] = 6
	invp_u[2] = pib
	invp_u[3] = (c as usize)
	invp_u[4] = (scratch as usize)
	if not tr.bwt_inverse(invp) then return 424 end
	if not ct.eq(a, c, 6) then return 425 end

	// Binary 1024B round-trip
	i = 0
	while i < 1024 do
		a[i] = (xorshift64(&rng) as u8)
		i = i + 1
	end
	local pir: usize, okr: bool = tr.bwt_forward(a, 1024, b, scratch)
	if not okr then return 426 end
	invp_u[0] = (b as usize)
	invp_u[1] = 1024
	invp_u[2] = pir
	invp_u[3] = (c as usize)
	invp_u[4] = (scratch as usize)
	if not tr.bwt_inverse(invp) then return 427 end
	if not ct.eq(a, c, 1024) then return 428 end

	// Adversarial 16 KiB repeated 'A' (must stay O(n log n)!)
	i = 0
	while i < 16384 do
		a[i] = 65
		i = i + 1
	end
	local pia: usize, oka: bool = tr.bwt_forward(a, 16384, b, scratch)
	if not oka then return 429 end
	invp_u[0] = (b as usize)
	invp_u[1] = 16384
	invp_u[2] = pia
	invp_u[3] = (c as usize)
	invp_u[4] = (scratch as usize)
	if not tr.bwt_inverse(invp) then return 430 end
	if not ct.eq(a, c, 16384) then return 431 end

	return 0
end

export function run_all_tests(work: *u8): u64
	local rc0: u64 = test_ct(work, &work[256])
	if rc0 ~= 0 then return rc0 end
	local rc1: u64 = test_varint(work, (&work[1024]) as *u32, (&work[2048]) as *u32)
	if rc1 ~= 0 then return rc1 end
	local rc2: u64 = test_range_coder(work)
	if rc2 ~= 0 then return rc2 end
	local rc3: u64 = test_transforms(work, &work[32768], &work[65536], &work[98304])
	if rc3 ~= 0 then return rc3 end
	return 0
end

end
EOF

"$HYDRO" compile "$TMP/test_runtime.hydro" -o "$TMP/test_runtime_mod.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/crypto/ct.hydro" as ct
import "std/enc/bitstream.hydro" as bs
import "std/enc/varint.hydro" as varint
import "std/enc/range_coder.hydro" as rc
import "std/enc/transforms.hydro" as tr
import "$TMP/test_runtime_mod.asm" as suite

BASE = 0x400000
org BASE

WORK_CAP = 524288

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + WORK_CAP)

emit ct.text
emit bs.text
emit varint.text
emit rc.text
emit tr.text
emit suite.text

_start:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0
		addr.near @a0, bss_base
		invoke suite.run_all_tests
		a0 := res
		sys_trap sys.SYS_EXIT
	end

align 4096
file_end:
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$TMP/test_x64"
echo "PASS: x86_64 native runtime tests passed (exit 0)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aarch64 QEMU runtime tests passed (exit 0)!"

echo "ALL TESTS PASSED!"
