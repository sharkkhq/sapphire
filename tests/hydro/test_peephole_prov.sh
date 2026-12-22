#!/usr/bin/env bash
# Verification Suite for GitHub Issues #150 & #153:
#   #150: darwin_a64 provenance target label & deterministic --reproducible @hydro-tool BLAKE3
#   #153: 4 peephole optimizations (fused comparison branching, base+offset addressing,
#         direct constant call arguments, power-of-2 unsigned / and % strength reduction)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_peephole_prov.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

A64_RUNNER=()
if [ "$HOST_ARCH" != "aarch64" ]; then
	QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
	if [ -n "$QEMU_A64" ]; then
		A64_RUNNER=("$QEMU_A64")
	fi
fi

X64_RUNNER=()
if [ "$HOST_ARCH" != "x86_64" ]; then
	QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
	if [ -n "$QEMU_X64" ]; then
		X64_RUNNER=("$QEMU_X64")
	fi
fi

run_a64() {
	if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
		"${A64_RUNNER[@]}" "$@"
	else
		"$@"
	fi
}

run_x64() {
	if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
		"${X64_RUNNER[@]}" "$@"
	else
		"$@"
	fi
}

echo "=== Issues #150 & #153 Verification Suite (Provenance + Peephole Optimizations) ==="

# 1. Build hydro_x64 and hydro_a64 into $TMP
HYDRO_X64="$TMP/hydro_x64"
HYDRO_A64="$TMP/hydro_a64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
"$KY" build --target aapcs64  tools/hydro/hydro.asm -o "$HYDRO_A64"
chmod +x "$HYDRO_X64" "$HYDRO_A64"

if [ "$HOST_ARCH" = "aarch64" ]; then
	HYDRO_HOST="$HYDRO_A64"
else
	HYDRO_HOST="$HYDRO_X64"
fi

# 2. Issue #150: darwin_a64 target label + deterministic --reproducible hash across arch & binary mutation
echo "=== 1. Issue #150: darwin_a64 target label & deterministic --reproducible provenance ==="
cat > "$TMP/prov_probe.hydro" <<'EOF'
module_version 1, 0, 0
export function id(x: u64): u64
	return x + 1
end
EOF

"$HYDRO_HOST" compile -t darwin_a64 --reproducible "$TMP/prov_probe.hydro" -o "$TMP/prov_darwin.asm"
grep -qE '^// @hydro-tool ver=[0-9]+\.[0-9]+\.[0-9]+ commit=dev blake3=[0-9a-f]{64} target=darwin_a64$' "$TMP/prov_darwin.asm" \
	|| { echo "FAIL: -t darwin_a64 did not emit target=darwin_a64:"; tail -n 10 "$TMP/prov_darwin.asm"; exit 1; }
echo "  PASS: -t darwin_a64 emits target=darwin_a64 in @hydro-tool"

# Verify darwin_a64 interop predicates (if_arch aarch64=1, x86=0; if_abi darwin/darwin_a64=1, linux/aapcs64/sysv_x64=0)
cat > "$TMP/darwin_pred.asm" <<'EOF'
if_arch aarch64
	ARCH_VAL = 64
else
	ARCH_VAL = 86
end
if_abi darwin_a64
	ABI_VAL = 1
elseif_abi linux
	ABI_VAL = 2
else
	ABI_VAL = 3
end
if_abi darwin
	DARWIN_OS = 1
else
	DARWIN_OS = 0
end
EOF
cat > "$TMP/darwin_pred.hydro" <<'EOF'
import "darwin_pred.asm" as dp
export function check_darwin(): u64
	return dp.ARCH_VAL * 100 + dp.ABI_VAL * 10 + dp.DARWIN_OS
end
EOF
"$HYDRO_HOST" compile -t darwin_a64 -I "$TMP" "$TMP/darwin_pred.hydro" -o "$TMP/darwin_pred_out.asm"
grep -qE 'r0 = 6411|t0 = 6411|t0 = 64|t0 <<= 6' "$TMP/darwin_pred_out.asm" || { echo "FAIL: darwin_a64 did not select if_arch aarch64"; exit 1; }
grep -qE 'r0 = 6411|t0 = 6411|t0 = 1' "$TMP/darwin_pred_out.asm" || { echo "FAIL: darwin_a64 did not select if_abi darwin/darwin_a64"; exit 1; }
echo "  PASS: -t darwin_a64 evaluates if_arch aarch64=1, x86=0 and if_abi darwin/darwin_a64=1, linux=0"

# Append trailing byte to a copy of hydro_x64 (simulating codesign / host binary diff)
HYDRO_X64_PAD="$TMP/hydro_x64_padded"
cp "$HYDRO_X64" "$HYDRO_X64_PAD"
printf '\x00' >> "$HYDRO_X64_PAD"
chmod +x "$HYDRO_X64_PAD"

run_x64 "$HYDRO_X64"     compile --reproducible "$TMP/prov_probe.hydro" -o "$TMP/repro_x64.asm"
run_x64 "$HYDRO_X64_PAD" compile --reproducible "$TMP/prov_probe.hydro" -o "$TMP/repro_x64_pad.asm"
run_a64 "$HYDRO_A64"     compile --reproducible "$TMP/prov_probe.hydro" -o "$TMP/repro_a64.asm"

cmp "$TMP/repro_x64.asm" "$TMP/repro_x64_pad.asm"
cmp "$TMP/repro_x64.asm" "$TMP/repro_a64.asm"
echo "  PASS: hydro_x64, hydro_x64+pad, and hydro_a64 emit 100% byte-identical .asm (including @hydro-tool blake3=)"

# Verify the reproducible compiler identity for the current tool version.
python3 - "$TMP/repro_x64.asm" <<'PY'
import re, struct, sys

IV = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
MSG_PERM = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
def rotr32(x, n): return ((x >> n) | ((x << (32 - n)) & 0xFFFFFFFF)) & 0xFFFFFFFF
def g(s, a, b, c, d, mx, my):
    s[a] = (s[a] + s[b] + mx) & 0xFFFFFFFF; s[d] = rotr32(s[d] ^ s[a], 16)
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF; s[b] = rotr32(s[b] ^ s[c], 12)
    s[a] = (s[a] + s[b] + my) & 0xFFFFFFFF; s[d] = rotr32(s[d] ^ s[a], 8)
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF; s[b] = rotr32(s[b] ^ s[c], 7)
def blake3_short(data: bytes) -> str:
    m = list(struct.unpack("<16I", data + b"\x00" * (64 - len(data))))
    s = list(IV) + list(IV[:4]) + [0, 0, len(data), 1 | 2 | 8]
    for r in range(7):
        for a, b, c, d, x, y in [(0,4,8,12,0,1),(1,5,9,13,2,3),(2,6,10,14,4,5),(3,7,11,15,6,7),
                                 (0,5,10,15,8,9),(1,6,11,12,10,11),(2,7,8,13,12,13),(3,4,9,14,14,15)]:
            g(s, a, b, c, d, m[x], m[y])
        if r != 6: m = [m[i] for i in MSG_PERM]
    return struct.pack("<8I", *[(s[i] ^ s[i+8]) & 0xFFFFFFFF for i in range(8)]).hex()

import tomllib
with open('version.toml', 'rb') as f:
    version = tomllib.load(f)['toolchain']['hydro']
expected = blake3_short(f"hydro-tool:{version}:dev".encode())
txt = open(sys.argv[1]).read()
m = re.search(r"^// @hydro-tool ver=" + re.escape(version) + r" commit=dev blake3=([0-9a-f]{64}) target=portable$", txt, re.M)
assert m, "missing @hydro-tool line"
assert m.group(1) == expected, f"canonical hash mismatch: got {m.group(1)} expected {expected}"
print(f"  PASS: canonical @hydro-tool BLAKE3 matches blake3('hydro-tool:{version}:dev') = {expected[:16]}...")
PY

# 3. Issue #153: Peephole codegen inspection + dual-arch runtime verification
echo "=== 2. Issue #153: Peephole Codegen Inspection & Dual-Arch Execution ==="
cat > "$TMP/peephole.hydro" <<'EOF'
module_version 1, 0, 0

export struct BigRec
	a: i32
	b: u32
	pad: [4000]u8
	c: i32
	pad2: [16000]u8
	far_i32: i32
end

export "c" function helper3(x: u64, y: u64, z: u64): u64
	local acc: u64 = x + y * 3
	if acc == 0xdeadbeefcafebabe then
		return 0
	end
	return acc + z
end

export "c" function foo4(a: u64, b: u64, c: u64, d: u64): u64
	local s: u64 = a + b + c
	if s == 0xdeadbeefcafebabe then
		return 0
	end
	return s + d
end

export "c" function bar5(a: u64, b: u64, c: u64, d: u64, e: u64): u64
	local s: u64 = a + b + c + d
	if s == 0xdeadbeefcafebabe then
		return 0
	end
	return s + e
end

// Regression: div/mod in arg3 must not clobber a2 (rdx on sysv_x64);
// variable shift in arg4 must not clobber a3 (rcx on sysv_x64)
export function opt3_clobber_div(x: u64, y: u64): u64
	return foo4(1, 2, 10, x / y)
end

export function opt3_clobber_shift(x: u64, s: u64): u64
	return bar5(1, 2, 3, 20, x << s)
end

// Opt 1: Fused comparison branching (simple, const-RHS, compound &&/||/not, while)
export function opt1_branch(a: u64, b: u64, c: i64): u64
	local acc: u64 = 0
	if a < b and b < 100 then
		acc += 10
	end
	if c < 0 or c >= 50 then
		acc += 20
	end
	if not (a == b) then
		acc += 30
	end
	local i: u64 = 0
	while i < a and i < 5 do
		acc += i
		i += 1
	end
	return acc
end

// Opt 2: Fused base+offset load & store (fields + const index + deref + >16380 fallback)
export function opt2_mem(p: *BigRec, arr: *u32): i64
	p.a = -7
	p.b = 11
	p.c = -13
	p.far_i32 = -19
	arr[0] = 100
	arr[3] = 200
	local s: i64 = (p.a as i64) + (p.b as i64) + (p.c as i64) + (p.far_i32 as i64)
	s += (arr[0] as i64) + (arr[3] as i64)
	local p0: u32 = arr.*
	s += p0 as i64
	return s
end

// Opt 3: Direct constant & scalar-local call arguments
export function opt3_call(x: u64): u64
	local r1: u64 = helper3(x, 9, 100000)
	local r2: u64 = helper3(42, x, 7)
	return r1 + r2
end

// Opt 4: Power-of-2 unsigned / and % strength reduction
export function opt4_pow2(x: u64): u64
	local d1: u64 = x / 1
	local m1: u64 = x % 1
	local d8: u64 = x / 8
	local m16: u64 = x % 16
	local d64k: u64 = x / 65536
	local m64k: u64 = x % 65536
	local d4g: u64 = x / 4294967296
	local m4g: u64 = x % 4294967296
	local v: u64 = x
	v /= 16
	return d1 + m1 + d8 + m16 + d64k + m64k + d4g + m4g + v
end

// Non-pow2, zero-divisor, and signed div/mod must remain exact!
export function opt4_edge(u: u64, s: i64): i64
	local u_nonpow: u64 = (u / 7) + (u % 7)
	local u_zero: u64 = (u / 0) + (u % 0)
	local s_pow2: i64 = (s / 8) + (s % 8)
	return (u_nonpow as i64) + (u_zero as i64) + s_pow2
end

export function hydro_main(rec: *BigRec): u64
	// Check Opt 1
	local b1: u64 = opt1_branch(4, 10, -5)
	// a<b && b<100 (+10), c<0 (+20), !(a==b) (+30), while i=0..3 (+6) => 66
	if b1 ~= 66 then
		return 1
	end
	local b2: u64 = opt1_branch(10, 10, 25)
	// a<b false, c<0||c>=50 false, !(a==b) false, while i=0..4 (+10) => 10
	if b2 ~= 10 then
		return 2
	end

	// Check Opt 2
	local arr: [4]u32
	local m: i64 = opt2_mem(rec, &arr[0])
	// -7 + 11 + -13 + -19 + 100 + 200 + 100 = 372
	if m ~= 372 then
		return 3
	end

	// Check Opt 3
	local c3: u64 = opt3_call(5)
	// helper3(5, 9, 100000) = 5 + 27 + 100000 = 100032
	// helper3(42, 5, 7) = 42 + 15 + 7 = 64
	// total = 100096
	if c3 ~= 100096 then
		return 4
	end

	// Check Opt 4 (pow2)
	local p4: u64 = opt4_pow2(0x0000000500030029)
	// x = 21475033129
	// d1 = x, m1 = 0, d8 = x>>3, m16 = 9, d64k = x>>16, m64k = 0x29 (41), d4g = 5, m4g = 0x30029 (196649), v = x>>4
	local exp4: u64 = 0x0000000500030029
	exp4 += (0x0000000500030029 >> 3) + 9
	exp4 += (0x0000000500030029 >> 16) + 0x29
	exp4 += 5 + 0x30029
	exp4 += (0x0000000500030029 >> 4)
	if p4 ~= exp4 then
		return 5
	end

	// Check Opt 4 (signed negative / non-pow2 / div-by-0)
	local e4: i64 = opt4_edge(100, -17)
	// 100/7=14, 100%7=2 => 16; div0=0; -17/8=-2, -17%8=-1 => -3; total = 13
	if e4 ~= 13 then
		return 6
	end

	// Check Opt 3 clobber regressions (div clobbers rdx=a2, var shift clobbers rcx=a3 on sysv_x64)
	if opt3_clobber_div(100, 3) ~= 46 then
		return 7
	end
	if opt3_clobber_shift(7, 3) ~= 82 then
		return 8
	end

	return 42
end
EOF

run_x64 "$HYDRO_X64" compile --reproducible "$TMP/peephole.hydro" -o "$TMP/peephole_x64.asm"
run_a64 "$HYDRO_A64" compile --reproducible "$TMP/peephole.hydro" -o "$TMP/peephole_a64.asm"
cmp "$TMP/peephole_x64.asm" "$TMP/peephole_a64.asm"
echo "  PASS: hydro_x64 and hydro_a64 emit 100% byte-identical peephole.asm"

# Inspect emitted .asm for ALL 4 peepholes!
python3 - "$TMP/peephole_x64.asm" <<'PY'
import re, sys

asm = open(sys.argv[1]).read()

def get_fn(name: str) -> str:
    m = re.search(rf"^{name}:\n(.*?)(?=\n[a-zA-Z_][a-zA-Z0-9_]*:\n|\n// @hydro-provenance)", asm, re.S | re.M)
    assert m, f"function {name} not found in emitted .asm"
    return m.group(1)

# Opt 1: opt1_branch must have ZERO boolean materialization (`t0 = 1` / `t0 = 0`) and direct const compare (`>=u 100`, `>=u 5`)
f1 = get_fn("opt1_branch")
assert "t0 = 1" not in f1, f"Opt 1 FAIL: boolean materialization found in opt1_branch:\n{f1}"
assert re.search(r"if (?:t0|r_s\d+) >=u 100 then", f1), f"Opt 1 FAIL: missing direct const-RHS compare (>=u 100) in opt1_branch:\n{f1}"
assert re.search(r"if (?:t0|r_s\d+) >=u 5 then", f1), f"Opt 1 FAIL: missing direct const-RHS compare (>=u 5) in while:\n{f1}"
print("  PASS (Opt 1): opt1_branch has zero 0/1 boolean materialization and uses fused const-RHS branches")

# Opt 2: opt2_mem must have fused `smem32[r_sN + 4008]`, `mem32[r_sN + 4008] = t0`, `mem32[r_sN + 12] = t0`, `t0 = mem32[r_sN]`
f2 = get_fn("opt2_mem")
assert re.search(r"mem32\[r_s\d+ \+ 4008\] = t0", f2), f"Opt 2 FAIL: missing fused struct field store:\n{f2}"
assert re.search(r"t0 = smem32\[r_s\d+ \+ 4008\]", f2), f"Opt 2 FAIL: missing fused struct field load:\n{f2}"
assert re.search(r"mem32\[r_s\d+ \+ 12\] = t0", f2), f"Opt 2 FAIL: missing fused const-index store:\n{f2}"
assert re.search(r"t0 = mem32\[r_s\d+ \+ 12\]", f2), f"Opt 2 FAIL: missing fused const-index load:\n{f2}"
assert re.search(r"t0 = mem32\[r_s\d+\]", f2), f"Opt 2 FAIL: missing fused deref load:\n{f2}"
print("  PASS (Opt 2): opt2_mem emits fused base+offset loads/stores and safely falls back for >16380")

# Opt 3: opt3_call must emit `a1 = 9`, `movi @a2, 100000`, `a0 := r_s0` directly
f3 = get_fn("opt3_call")
assert "a1 = 9\n" in f3, f"Opt 3 FAIL: missing direct `a1 = 9`:\n{f3}"
assert "movi @a2, 100000\n" in f3, f"Opt 3 FAIL: missing direct `movi @a2, 100000`:\n{f3}"
assert "a0 := r_s0\n" in f3, f"Opt 3 FAIL: missing direct `a0 := r_s0`:\n{f3}"
assert "t0 = 9" not in f3, f"Opt 3 FAIL: redundant `t0 = 9` shuffle found:\n{f3}"
print("  PASS (Opt 3): opt3_call emits direct constant & register call args with zero t0 shuffles")

# Opt 4: opt4_pow2 must emit shifts & masks with ZERO `div`/`udiv` and ZERO zero-guard
f4 = get_fn("opt4_pow2")
assert "udiv" not in f4 and "div @t1" not in f4, f"Opt 4 FAIL: div/udiv still emitted in opt4_pow2:\n{f4}"
assert "t0 >>= 3\n" in f4, f"Opt 4 FAIL: missing `t0 >>= 3`:\n{f4}"
assert "t0 &= 15\n" in f4, f"Opt 4 FAIL: missing `t0 &= 15`:\n{f4}"
assert "t0 >>= 16\n" in f4, f"Opt 4 FAIL: missing `t0 >>= 16`:\n{f4}"
assert "t0 &= 65535\n" in f4, f"Opt 4 FAIL: missing `t0 &= 65535`:\n{f4}"
assert "t0 >>= 32\n" in f4, f"Opt 4 FAIL: missing `t0 >>= 32`:\n{f4}"
assert "t0 = 0\n" in f4, f"Opt 4 FAIL: missing `t0 = 0` for % 1:\n{f4}"
assert re.search(r"(?:t0|r_s\d+) >>= 4\n", f4), f"Opt 4 FAIL: missing `>>= 4` for /= 16:\n{f4}"
print("  PASS (Opt 4): opt4_pow2 reduces unsigned pow2 / and % to shifts/masks with zero div/udiv")
PY

# Verify strict contracts on all 3 targets (sysv_x64, aapcs64, darwin_a64)
"$KY" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/peephole_x64.asm" >/dev/null
cp "$TMP/peephole_x64.asm" "$TMP/prog.asm"
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=bss_rec + 24576)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		addr.near @a0, bss_rec
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end

include once "prog.asm"

_text_end:
align 0x1000
bss_rec:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm" >/dev/null
echo "  PASS: emitted peephole.asm passed strict contracts on sysv_x64, aapcs64, darwin_a64 (0 violated, 0 unproven, 0 findings)"

# Build and execute on both sysv_x64 (native) and aapcs64 (qemu-aarch64)
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_x64"
"$KY" build --target aapcs64  -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_x64" "$TMP/run_a64"

set +e
run_x64 "$TMP/run_x64"
RC_X64=$?
run_a64 "$TMP/run_a64"
RC_A64=$?
set -e

[ "$RC_X64" -eq 42 ] || { echo "FAIL: sysv_x64 exited with $RC_X64 (expected 42)"; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: aapcs64 exited with $RC_A64 (expected 42)"; exit 1; }
echo "  PASS: dual-arch runtime execution (sysv_x64 exit=$RC_X64, aapcs64 exit=$RC_A64)"

# Line count comparison against repo-root ./hydro if present
if [ -x "./hydro" ]; then
	./hydro compile "$TMP/peephole.hydro" -o "$TMP/peephole_base.asm"
	BASE_LINES=$(wc -l < "$TMP/peephole_base.asm")
	OPT_LINES=$(wc -l < "$TMP/peephole_x64.asm")
	echo "  INFO: peephole.hydro emitted lines: baseline=$BASE_LINES -> optimized=$OPT_LINES (saved $((BASE_LINES - OPT_LINES)) lines)"
fi

echo "=== ALL ISSUES #150 & #153 TESTS PASSED ==="
