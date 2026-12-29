#!/usr/bin/env bash
# tests/test_std_parse_f64_exact.sh — Unit 2 verification for std/scan.hydro & std/parse.hydro
# Covers: 0-byte imports (6 ABIs), 6-ABI static checks, dual-arch (x64 + AArch64)
# runtime correctness for scan helpers, parse_f64_exact exact IEEE-754 vectors,
# malformed inputs, and Ryū shortest round-trips.
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_parse_f64_exact.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_parse_f64_exact.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

ALL_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. 0-Byte Import Check (std/scan.hydro & std/parse.hydro, all 6 ABIs) ==="
for mod in scan parse; do
	cat > "$TMP/imp_${mod}.asm" <<EOF
import "std/${mod}.hydro" as m
EOF
	for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
		"$SAPPHIRE" build --target "$tgt" "$TMP/imp_${mod}.asm" -o "$TMP/imp_${mod}_${tgt}.bin" >/dev/null
		sz=$(wc -c < "$TMP/imp_${mod}_${tgt}.bin")
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: importing std/${mod}.hydro emitted ${sz} bytes on ${tgt} (expected 0)"
			exit 1
		fi
	done
	echo "PASS: std/${mod}.hydro emits 0 bytes on all 6 ABIs"
done

echo "=== 2. Standalone 6-ABI Checks (--check-unemitted --std-pin --pin-safe --lint --fmt) ==="
for mod in scan parse; do
	out=$("$SAPPHIRE" check --target "$ALL_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "std/${mod}.hydro" 2>&1) || {
		printf '%s\n' "$out"
		echo "FAIL: sapphire check failed for std/${mod}.hydro"
		exit 1
	}
	if printf '%s\n' "$out" | grep -qE 'VIOLATED|UNPROVEN|\[[a-z-]+\]'; then
		printf '%s\n' "$out"
		echo "FAIL: findings in std/${mod}.hydro"
		exit 1
	fi
	n_ok=$(printf '%s\n' "$out" | grep -cE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$')
	if [ "$n_ok" -ne 6 ]; then
		printf '%s\n' "$out"
		echo "FAIL: expected 6 clean target summaries for std/${mod}.hydro, got ${n_ok}"
		exit 1
	fi
	echo "PASS: std/${mod}.hydro clean on all 6 ABIs (0 findings)"
done

echo "=== 3. Generating Test Vectors & Building Dual-Arch Runner ==="
python3 - "$TMP" <<'PYEOF'
import random, re, struct, sys
from fractions import Fraction

tmp = sys.argv[1]

hard = [
	("0", 0x0000000000000000, 1),
	("-0", 0x8000000000000000, 1),
	("0.0", 0x0000000000000000, 1),
	("-0.0", 0x8000000000000000, 1),
	("1", 0x3FF0000000000000, 1),
	("-1", 0xBFF0000000000000, 1),
	("+1", 0x3FF0000000000000, 1),
	("0.1", 0x3FB999999999999A, 1),
	("0.2", 0x3FC999999999999A, 1),
	("0.3", 0x3FD3333333333333, 1),
	("-0.1", 0xBFB999999999999A, 1),
	("3.141592653589793", 0x400921FB54442D18, 1),
	("5e-324", 0x0000000000000001, 1),
	("2.5e-324", 0x0000000000000001, 1),
	("7.5e-324", 0x0000000000000002, 1),
	("1e-323", 0x0000000000000002, 1),
	("2.2250738585072009e-308", 0x000FFFFFFFFFFFFF, 1),
	("2.2250738585072013e-308", 0x0010000000000000, 1),
	("2.2250738585072014e-308", 0x0010000000000000, 1),
	("1.7976931348623157e308", 0x7FEFFFFFFFFFFFFF, 1),
	("1.7976931348623159e308", 0x7FF0000000000000, 1),
	("-1.7976931348623159e308", 0xFFF0000000000000, 1),
	("9007199254740993", 0x4340000000000000, 1),
	("9007199254740995", 0x4340000000000002, 1),
	("18014398509481984.5", 0x4350000000000000, 1),
	("1.00000000000000011102230246251565404236316680908203125", 0x3FF0000000000000, 1),
	("1.00000000000000033306690738754696212708950042724609375", 0x3FF0000000000002, 1),
	("Infinity", 0x7FF0000000000000, 1),
	("+Infinity", 0x7FF0000000000000, 1),
	("-Infinity", 0xFFF0000000000000, 1),
	("NaN", 0x7FF8000000000000, 1),
	("1e309", 0x7FF0000000000000, 1),
	("1e-400", 0x0000000000000000, 1),
	("0e999999", 0x0000000000000000, 1),
	("-0e999999", 0x8000000000000000, 1),
	(".5", 0x3FE0000000000000, 1),
	("1.", 0x3FF0000000000000, 1),
	("5.", 0x4014000000000000, 1),
	("1e0", 0x3FF0000000000000, 1),
	("1E+2", 0x4059000000000000, 1),
	("1e-2", 0x3F847AE147AE147B, 1),
]

# Exact midpoint between 0 and min subnormal: 2^-1075 = 5^1075 * 10^-1075
scaled = 5 ** 1075
digits = str(scaled)
mid0 = "0." + "0" * (1075 - len(digits)) + digits
hard.append((mid0, 0x0000000000000000, 1))     # exact tie -> even (0)
hard.append((mid0 + "1", 0x0000000000000001, 1))  # just above tie -> 1

bad = ["", ".", "1e", "1e+", "1e-", "+-1", "1.2x", "1.2.3", " 1", "1 ",
       "abc", "+NaN", "-NaN", "--1", "++1", "Infinityx", ".e5", "1..2",
       "1.2.", "1e1e1", "0x1", "nan", "inf"]
for s in bad:
	hard.append((s, 0, 0))

# Verify expected constants against Python's correctly-rounded float parser.
def oracle(s):
	if s == "NaN":
		return 0x7FF8000000000000, 1
	if re.fullmatch(r'[+-]?Infinity', s):
		return (0xFFF0000000000000 if s[0] == '-' else 0x7FF0000000000000), 1
	if not re.fullmatch(r'[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?', s):
		return 0, 0
	v = float(s)
	if v != v:
		return 0x7FF8000000000000, 1
	return struct.unpack('<Q', struct.pack('<d', v))[0], 1

for s, b, ok in hard:
	ob, ook = oracle(s)
	assert (b, ok) == (ob, ook), (s, hex(b), ok, hex(ob), ook)

# Ryū shortest round-trip bits: diverse finite values across all exponent buckets
ryu = [
	0x0000000000000000, 0x8000000000000000,
	0x3FF0000000000000, 0xBFF0000000000000,
	0x3FB999999999999A, 0x400921FB54442D18,
	0x0000000000000001, 0x0000000000000002, 0x0000000000000005,
	0x8000000000000001, 0x000FFFFFFFFFFFFF, 0x0010000000000000,
	0x7FEFFFFFFFFFFFFF, 0xFFEFFFFFFFFFFFFF, 0x8010000000000000,
	0x4024000000000000, 0x3FD5555555555555, 0x4340000000000000,
]
rng = random.Random(0x20261220)
for _ in range(36):
	while True:
		e = rng.randint(0, 2046)
		f = rng.randint(0, (1 << 52) - 1)
		if e == 0 and f == 0:
			continue
		sgn = rng.randint(0, 1)
		ryu.append((sgn << 63) | (e << 52) | f)
		break

lines = []
lines.append(f"NUM_PARSE_CASES = {len(hard)}")
lines.append(f"NUM_RYU = {len(ryu)}")
for i, (s, bits, ok) in enumerate(hard):
	bs = s.encode()
	lines.append(f"str_{i}: byte " + (", ".join(str(x) for x in bs) if bs else "0"))
lines.append('ident_s1: byte "abc_123$XYZ-9"')
lines.append('ident_s2: byte "9abc "')
lines.append('ident_s3: byte "-abc"')
lines.append('ident_s4: byte "_$0A"')
lines.append('msg_pass: byte "PASS: std/scan + parse_f64_exact runtime OK\\n"')
lines.append("align 8")
lines.append("parse_cases:")
for i, (s, bits, ok) in enumerate(hard):
	lines.append(f"\tqword str_{i}, {len(s.encode())}, 0x{bits:016x}, {ok}")
lines.append("align 8")
lines.append("ryu_bits:")
for b in ryu:
	lines.append(f"\tqword 0x{b:016x}")
lines.append("")
with open(tmp + "/vectors.inc", "w") as f:
	f.write("\n".join(lines))
print(f"Generated {len(hard)} parse_f64_exact vectors + {len(ryu)} Ryu round-trips")
PYEOF

cat > "$TMP/driver.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/arch/cpu.asm" as cpu
import "std/scan.hydro" as scan
import "std/parse.hydro" as prs
import "std/fmt_float.hydro" as ff
import "std/os/io.asm" as osio
import "std/abi/linux.asm" as lnx

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

align 4
fail_code:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		if_arch x86_64
			mov edi, @a0:32
			mov eax, lnx.SYS_EXIT
			syscall
		elseif_arch aarch64
			mov x0, @a0
			mov x8, lnx.SYS_EXIT
			svc 0
		end
		ret
	end

// check_ascii_all(ptr, len, expect, has_avx2)
align 4
check_ascii_all:
	do
		let ptr @ abi.s0, slen @ abi.s1, expv @ abi.s2, avx @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ptr := a0
			slen := a1
			expv := a2
			avx := a3
			a0 := ptr
			a1 := slen
			invoke scan.is_ascii_scalar
			if r0 ~= expv then
				movi @a0, 3
				invoke fail_code
			end
			a0 := ptr
			a1 := slen
			invoke scan.is_ascii
			if r0 ~= expv then
				movi @a0, 4
				invoke fail_code
			end
			a0 := ptr
			a1 := slen
			a2 := expv
			a3 := avx
			invoke check_avx2_ascii
		end
		ret
	end

// check_json_all(ptr, len, expect, has_avx2)
align 4
check_json_all:
	do
		let ptr @ abi.s0, slen @ abi.s1, expv @ abi.s2, avx @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ptr := a0
			slen := a1
			expv := a2
			avx := a3
			a0 := ptr
			a1 := slen
			invoke scan.scan_json_escape_scalar
			if r0 ~= expv then
				movi @a0, 6
				invoke fail_code
			end
			a0 := ptr
			a1 := slen
			invoke scan.scan_json_escape_simd
			if r0 ~= expv then
				movi @a0, 7
				invoke fail_code
			end
			a0 := ptr
			a1 := slen
			a2 := expv
			a3 := avx
			invoke check_avx2_json
		end
		ret
	end

// check_ident(ptr, len, expect)
align 4
check_ident:
	do
		let ptr @ abi.s0, slen @ abi.s1, expv @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ptr := a0
			slen := a1
			expv := a2
			a0 := ptr
			a1 := slen
			invoke scan.scan_ident_ascii
			if r0 ~= expv then
				movi @a0, 9
				invoke fail_code
			end
		end
		ret
	end

if_arch x86_64
align 4
check_avx2_ascii:
	do
		let ptr @ abi.s0, slen @ abi.s1, expv @ abi.s2, avx @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ptr := a0
			slen := a1
			expv := a2
			avx := a3
			if avx == 0 then
				goto .aa_done
			end
			a0 := ptr
			a1 := slen
			invoke scan.is_ascii_avx2
			if r0 ~= expv then
				movi @a0, 5
				invoke fail_code
			end
			.aa_done:
		end
		ret
	end

align 4
check_avx2_json:
	do
		let ptr @ abi.s0, slen @ abi.s1, expv @ abi.s2, avx @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ptr := a0
			slen := a1
			expv := a2
			avx := a3
			if avx == 0 then
				goto .aj_done
			end
			a0 := ptr
			a1 := slen
			invoke scan.scan_json_escape_avx2
			if r0 ~= expv then
				movi @a0, 8
				invoke fail_code
			end
			.aj_done:
		end
		ret
	end
elseif_arch aarch64
align 4
check_avx2_ascii:
	do
		ret
	end
align 4
check_avx2_json:
	do
		ret
	end
end

align 4
main:
	do
		let idx @ abi.s0, count @ abi.s1, base @ abi.s2, buf @ abi.s3, aux @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scanbuf: u8[128], res0: u64, res1: u64, rlen: u64, has_avx2: u64, k: u64, pos: u64), align 16
			addr_stack @buf, frame.scanbuf
			invoke cpu.features
			t0 := r0
			t0 &= cpu.FEAT_AVX2
			mem64[stack + frame.has_avx2] = t0

			// ---- Test 1: is_ascii + high-bit sweeps for lengths 0..70 ----
			idx = 0
		.al_loop:
			if idx >u 70 then
				goto .al_done
			end
			t0 = 0
			mem64[stack + frame.k] = t0
		.al_fill:
			t0 = mem64[stack + frame.k]
			if t0 >=u idx then
				goto .al_fill_done
			end
			t1 = 97
			mem8[buf + t0] = t1
			t0 += 1
			mem64[stack + frame.k] = t0
			goto .al_fill
		.al_fill_done:
			a0 := buf
			a1 := idx
			a2 = 1
			a3 = mem64[stack + frame.has_avx2]
			invoke check_ascii_all
			if idx ~= 0 then
				// high bit at byte 0
				t0 = mem8[buf]
				t0 |= 0x80
				mem8[buf] = t0
				a0 := buf
				a1 := idx
				a2 = 0
				a3 = mem64[stack + frame.has_avx2]
				invoke check_ascii_all
				t0 = 97
				mem8[buf] = t0
				// high bit at middle
				mem64[stack + frame.pos] = idx
				t0 = mem64[stack + frame.pos]
				t0 >>= 1
				mem64[stack + frame.pos] = t0
				t1 = mem8[buf + t0]
				t1 |= 0x80
				mem8[buf + t0] = t1
				a0 := buf
				a1 := idx
				a2 = 0
				a3 = mem64[stack + frame.has_avx2]
				invoke check_ascii_all
				t0 = mem64[stack + frame.pos]
				t1 = 97
				mem8[buf + t0] = t1
				// high bit at last byte
				mem64[stack + frame.pos] = idx
				t0 = mem64[stack + frame.pos]
				t0 -= 1
				mem64[stack + frame.pos] = t0
				t1 = mem8[buf + t0]
				t1 |= 0x80
				mem8[buf + t0] = t1
				a0 := buf
				a1 := idx
				a2 = 0
				a3 = mem64[stack + frame.has_avx2]
				invoke check_ascii_all
				t0 = mem64[stack + frame.pos]
				t1 = 97
				mem8[buf + t0] = t1
			end
			// json escape clean string -> len
			a0 := buf
			a1 := idx
			a2 := idx
			a3 = mem64[stack + frame.has_avx2]
			invoke check_json_all
			if idx ~= 0 then
				// last byte triggers: '"', '\', 0x1f, 0x00
				t0 = mem64[stack + frame.pos]
				t0 = idx
				t0 -= 1
				mem64[stack + frame.pos] = t0
				t1 = 34
				mem8[buf + t0] = t1
				a0 := buf
				a1 := idx
				a2 := t0
				a3 = mem64[stack + frame.has_avx2]
				invoke check_json_all
				t0 = mem64[stack + frame.pos]
				t1 = 92
				mem8[buf + t0] = t1
				a0 := buf
				a1 := idx
				a2 := t0
				a3 = mem64[stack + frame.has_avx2]
				invoke check_json_all
				t0 = mem64[stack + frame.pos]
				t1 = 31
				mem8[buf + t0] = t1
				a0 := buf
				a1 := idx
				a2 := t0
				a3 = mem64[stack + frame.has_avx2]
				invoke check_json_all
				t0 = mem64[stack + frame.pos]
				t1 = 0
				mem8[buf + t0] = t1
				a0 := buf
				a1 := idx
				a2 := t0
				a3 = mem64[stack + frame.has_avx2]
				invoke check_json_all
				t0 = mem64[stack + frame.pos]
				t1 = 97
				mem8[buf + t0] = t1
			end
			idx += 1
			goto .al_loop
		.al_done:

			// ---- Test 2: exhaustive 65-byte high-bit & JSON escape positions ----
			t0 = 0
			mem64[stack + frame.k] = t0
		.b65_fill:
			t0 = mem64[stack + frame.k]
			if t0 >=u 65 then
				goto .b65_fill_done
			end
			t1 = 97
			mem8[buf + t0] = t1
			t0 += 1
			mem64[stack + frame.k] = t0
			goto .b65_fill
		.b65_fill_done:
			t0 = 0
			mem64[stack + frame.pos] = t0
		.b65_loop:
			t0 = mem64[stack + frame.pos]
			if t0 >=u 65 then
				goto .b65_done
			end
			// high bit at pos
			t1 = mem8[buf + t0]
			t1 |= 0x80
			mem8[buf + t0] = t1
			a0 := buf
			a1 = 65
			a2 = 0
			a3 = mem64[stack + frame.has_avx2]
			invoke check_ascii_all
			t0 = mem64[stack + frame.pos]
			t1 = 97
			mem8[buf + t0] = t1
			// '"' at pos
			t1 = 34
			mem8[buf + t0] = t1
			a0 := buf
			a1 = 65
			a2 = mem64[stack + frame.pos]
			a3 = mem64[stack + frame.has_avx2]
			invoke check_json_all
			t0 = mem64[stack + frame.pos]
			t1 = 97
			mem8[buf + t0] = t1
			// '\' at pos
			t1 = 92
			mem8[buf + t0] = t1
			a0 := buf
			a1 = 65
			a2 = mem64[stack + frame.pos]
			a3 = mem64[stack + frame.has_avx2]
			invoke check_json_all
			t0 = mem64[stack + frame.pos]
			t1 = 97
			mem8[buf + t0] = t1
			// 0x1f at pos
			t1 = 31
			mem8[buf + t0] = t1
			a0 := buf
			a1 = 65
			a2 = mem64[stack + frame.pos]
			a3 = mem64[stack + frame.has_avx2]
			invoke check_json_all
			t0 = mem64[stack + frame.pos]
			t1 = 97
			mem8[buf + t0] = t1
			// 0x00 at pos
			t1 = 0
			mem8[buf + t0] = t1
			a0 := buf
			a1 = 65
			a2 = mem64[stack + frame.pos]
			a3 = mem64[stack + frame.has_avx2]
			invoke check_json_all
			t0 = mem64[stack + frame.pos]
			t1 = 97
			mem8[buf + t0] = t1
			t0 += 1
			mem64[stack + frame.pos] = t0
			goto .b65_loop
		.b65_done:

			// ---- Test 3: scan_ident_ascii ----
			addr @a0, ident_s1
			a1 = 13
			a2 = 11
			invoke check_ident
			addr @a0, ident_s2
			a1 = 5
			a2 = 4
			invoke check_ident
			addr @a0, ident_s3
			a1 = 4
			a2 = 0
			invoke check_ident
			addr @a0, ident_s4
			a1 = 0
			a2 = 0
			invoke check_ident
			addr @a0, ident_s4
			a1 = 4
			a2 = 4
			invoke check_ident

			// ---- Test 4: parse_f64_exact hard IEEE-754 vectors ----
			addr @base, parse_cases
			idx = 0
			count = NUM_PARSE_CASES
		.pc_loop:
			if idx >=u count then
				goto .pc_done
			end
			t0 := idx
			t0 <<= 5
			a0 = mem64[base + t0]
			t0 += 8
			a1 = mem64[base + t0]
			invoke prs.parse_f64_exact
			mem64[stack + frame.res0] = r0
			mem64[stack + frame.res1] = r1
			t1 := idx
			t1 <<= 5
			t1 += 16
			a2 = mem64[base + t1]
			t1 += 8
			a3 = mem64[base + t1]
			a0 = mem64[stack + frame.res0]
			if a0 ~= a2 then
				movi @a0, 1
				invoke fail_code
			end
			a0 = mem64[stack + frame.res1]
			if a0 ~= a3 then
				movi @a0, 2
				invoke fail_code
			end
			idx += 1
			goto .pc_loop
		.pc_done:

			// ---- Test 5: Ryū write_f64_shortest -> parse_f64_exact round-trip ----
			addr @base, ryu_bits
			idx = 0
			count = NUM_RYU
		.ryu_loop:
			if idx >=u count then
				goto .ryu_done
			end
			t0 := idx
			t0 <<= 3
			aux = mem64[base + t0]
			a0 := aux
			a1 := buf
			a2 = 128
			invoke ff.write_f64_shortest
			if r1 == 0 then
				movi @a0, 10
				invoke fail_code
			end
			mem64[stack + frame.rlen] = r0
			a0 := buf
			a1 = mem64[stack + frame.rlen]
			invoke prs.parse_f64_exact
			if r1 == 0 then
				movi @a0, 11
				invoke fail_code
			end
			if r0 ~= aux then
				movi @a0, 12
				invoke fail_code
			end
			idx += 1
			goto .ryu_loop
		.ryu_done:
			movi @a0, 1
			addr @a1, msg_pass
			movi @a2, 44
			invoke osio.write_all
			r0 = 0
		end
		ret
	end

emit cpu.text
emit scan.rodata
emit scan.text
emit scan.text_simd
if_arch x86_64
emit scan.text_sse41
emit scan.text_avx2
end
emit prs.text
emit ff.text
emit osio.text

EOF

cat "$TMP/vectors.inc" >> "$TMP/driver.asm"
cat >> "$TMP/driver.asm" <<'EOF'
text_end:
align 4096
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/runner_x64"
chmod +x "$TMP/runner_x64"
out_x64=$(run_x64 "$TMP/runner_x64")
if ! printf '%s\n' "$out_x64" | grep -q '^PASS: std/scan + parse_f64_exact runtime OK$'; then
	echo "FAIL: x86_64 runtime output: $out_x64"
	exit 1
fi
echo "PASS: x86_64 runtime tests (scan + parse_f64_exact + Ryu round-trip)"

if [ "$A64_CAN_RUN" != "1" ]; then
	echo "FAIL: AArch64 runtime environment unavailable"
	exit 1
fi
"$SAPPHIRE" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/runner_a64"
chmod +x "$TMP/runner_a64"
out_a64=$(run_a64 "$TMP/runner_a64")
if ! printf '%s\n' "$out_a64" | grep -q '^PASS: std/scan + parse_f64_exact runtime OK$'; then
	echo "FAIL: AArch64 runtime output: $out_a64"
	exit 1
fi
echo "PASS: AArch64 runtime tests (scan + parse_f64_exact + Ryu round-trip)"

echo "ALL Unit 2 std/scan + parse_f64_exact tests passed (x86_64 + AArch64)!"
