#!/usr/bin/env bash
# Dual-arch execution, IEEE-754 NaN/-0.0 edge-case, disassembly & advise --intent suite for Issue #158:
#   1. FP expression accumulator (xmm0/xmm1, s0/s1, d0/d1) across chained f32/f64 ops & casts
#   2. Tier-1 FP local promotion (xmm2..xmm5 / s2..s5 / d2..d5) in call-free/asm-free leaf functions
#   3. Fused IEEE-754 NaN-exact float compare-and-branch (all 6 ops x both polarities x f32/f64)
#   4. Pure float copy/load-store module contract soundness (mark_mod_uses_fp)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT_DIR"

source tests/test_common.sh

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/hydro_158.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

# ---- Part A: Pure float copy module (no float literals or arithmetic — tests mark_mod_uses_fp!) ----
cat > "$TMP/pure_copy.hydro" <<'EOF'
region text
export function copy_f32(dst: *f32, src: *const f32, n: u64)
	local i: u64 = 0
	while i < n do
		local v: f32 = src[i]
		dst[i] = v
		i += 1
	end
end
end
EOF

./hydro compile --reproducible "$TMP/pure_copy.hydro" -o "$TMP/pure_copy.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --contracts "$TMP/pure_copy.asm" >/dev/null
echo "  PASS: pure float load/store module passed strict dual-arch contracts (mark_mod_uses_fp)"

# ---- Part B: Main #158 float codegen + NaN / -0.0 / scanline_zbuf / mvp_xform suite ----
cat > "$TMP/prog.hydro" <<'EOF'
region text

// Voidscape-style Z-buffer inner loop (leaf -> promotes z, dz to xmm2/xmm3 / s2/s3!)
export function scanline_zbuf(depth: *f32, color: *u32, idx: u64, n: u64, col: u32, z0: f32): u64
	local z: f32 = z0
	local dz: f32 = 0.25
	local i: u64 = idx
	local hits: u64 = 0
	while i < n do
		if z >= 0.0 and depth[i] > z then
			depth[i] = z
			color[i] = col
			hits += 1
		end
		z += dz
		i += 1
	end
	return hits
end

// Chained FP expression accumulator (a * b + c * d)
export function dot4_f32(ax: f32, ay: f32, bx: f32, by: f32): f32
	return ax * bx + ay * by
end

export function dot4_f64(ax: f64, ay: f64, bx: f64, by: f64): f64
	return (ax * bx + ay * by) - (ax - ay) * 0.5
end

// IEEE-754 -0.0 preservation on unary `-x` (must NOT lower as `0.0 - x`)
export function neg_f32_bits(x: f32): u32
	local y: f32 = -x
	local tmp: [1]f32
	tmp[0] = y
	local p: *const u32 = &tmp[0] as *const u32
	return p[0]
end

export function neg_f64_bits(x: f64): u64
	local y: f64 = -x
	local tmp: [1]f64
	tmp[0] = y
	local p: *const u64 = &tmp[0] as *const u64
	return p[0]
end

// Exhaustive IEEE-754 NaN compare-and-branch tests across all 6 ops & both jump_if_false / jump_if_true (or/and/not)
export function check_nan_f32(nan: f32, x: f32): u64
	// All ordered comparisons & == with NaN MUST be false (jump_if_false skips body)
	if nan < x then return 1 end
	if nan <= x then return 2 end
	if nan > x then return 3 end
	if nan >= x then return 4 end
	if nan == x then return 5 end
	if nan == nan then return 6 end
	if x < nan then return 7 end
	if x <= nan then return 8 end
	if x > nan then return 9 end
	if x >= nan then return 10 end

	// ~= with NaN MUST be true (jump_if_false enters body!)
	local ok: u64 = 0
	if nan ~= x then ok += 1 end
	if nan ~= nan then ok += 1 end
	if x ~= nan then ok += 1 end
	if ok ~= 3 then return 11 end

	// Test jump_if_true polarity via `or` (s_jt == 1 on LHS of `or`!)
	if nan == nan or x < 0.0 then return 12 end
	if nan == x or x < 0.0 then return 13 end
	if nan < x or nan <= x or nan > x or nan >= x then return 14 end
	local ok2: u64 = 0
	if nan ~= nan or x < 0.0 then ok2 += 1 end
	if nan ~= x or x < 0.0 then ok2 += 1 end
	if ok2 ~= 2 then return 15 end

	// Negated (`not`) flips polarity too
	if not (nan ~= nan) then return 16 end
	if not (nan == nan) then ok2 += 1 end
	if ok2 ~= 3 then return 17 end

	return 0
end

export function check_nan_f64(nan: f64, x: f64): u64
	if nan < x then return 21 end
	if nan <= x then return 22 end
	if nan > x then return 23 end
	if nan >= x then return 24 end
	if nan == x then return 25 end
	if nan == nan then return 26 end
	local ok: u64 = 0
	if nan ~= x then ok += 1 end
	if nan ~= nan then ok += 1 end
	if ok ~= 2 then return 27 end
	if nan == nan or x < 0.0 then return 28 end
	if nan ~= nan or x < 0.0 then ok += 1 end
	if ok ~= 3 then return 29 end
	return 0
end

// Carbon regression checks (Bugs #2 & #3): dynamic float ptr field b.data[i] + inline asm inside const if
export struct FloatBuf158
	data: *f32
end

export function read_buf_elem(b: *const FloatBuf158, i: usize): f32
	local x: f32 = b.data[i]
	return x
end

export function const_if_asm_fp(x: f32): f32
	local acc: f32 = x + 1.0
	acc += 2.0
	const if true then
		asm [=[
			if_arch aarch64
				fmov s2, wzr
			elseif_arch x86
				xorps xmm2, xmm2
			end
		]=]
	end
	return acc
end

export function hydro_main(): u64
	// 1. scanline_zbuf test: z starts at -0.25, dz=0.25 -> z = -0.25, 0.0, 0.25, 0.5, 0.75, 1.0
	// depth initialized to 0.6 -> hits at i=1 (z=0.0), i=2 (z=0.25), i=3 (z=0.5) => 3 hits
	local dep: [6]f32
	local col: [6]u32
	local k: u64 = 0
	while k < 6 do
		dep[k] = 0.6
		col[k] = 0
		k += 1
	end
	local hits: u64 = scanline_zbuf(&dep[0], &col[0], 0, 6, 99, -0.25)
	if hits ~= 3 then return 1 end
	if col[0] ~= 0 then return 2 end
	if col[1] ~= 99 then return 3 end
	if col[3] ~= 99 then return 4 end
	if col[4] ~= 0 then return 5 end
	if dep[2] ~= 0.25 then return 6 end

	// 2. Chained FP accumulator & f32 <-> f64 casts
	local d32: f32 = dot4_f32(2.0, 3.0, 4.0, 5.0)
	if d32 ~= 23.0 then return 7 end
	local d64: f64 = dot4_f64(4.0, 2.0, 3.0, 5.0)
	// (4*3 + 2*5) - (4 - 2)*0.5 = 22.0 - 1.0 = 21.0
	if d64 ~= 21.0 then return 8 end
	local wide: f64 = (d32 as f64) + d64
	if wide ~= 44.0 then return 9 end

	// 3. IEEE-754 -0.0 preservation
	local z32: f32 = 0.0
	local n32_bits: u32 = neg_f32_bits(z32)
	if n32_bits ~= 0x80000000 then return 10 end
	local z64: f64 = 0.0
	local n64_bits: u64 = neg_f64_bits(z64)
	if n64_bits ~= 0x8000000000000000 then return 11 end
	// -0.0 == +0.0 must be true, -0.0 < +0.0 must be false
	local nz32: f32 = -z32
	if nz32 ~= z32 then return 12 end
	if nz32 < z32 then return 13 end

	// 4. Exhaustive NaN compare-and-branch tests (f32 and f64)
	local nan32: f32 = z32 / z32
	local rc32: u64 = check_nan_f32(nan32, 1.5)
	if rc32 ~= 0 then return 100 + rc32 end
	local nan64: f64 = z64 / z64
	local rc64: u64 = check_nan_f64(nan64, 1.5)
	if rc64 ~= 0 then return 100 + rc64 end

	// 5. Carbon regression checks: b.data[i] zero-spill FP load & const-if inline asm FP safety
	local fb: FloatBuf158 = { data = &dep[0] }
	local fe: f32 = read_buf_elem(&fb, 2)
	if fe ~= 0.25 then return 14 end
	local ca: f32 = const_if_asm_fp(4.0)
	if ca ~= 7.0 then return 15 end

	return 42
end
end
EOF

# Build cross-arch hydro binaries & verify --reproducible byte-identical output
"$SAPPHIRE" build --target aapcs64 tools/hydro/hydro.asm -o "$TMP/hydro_a64"
"$SAPPHIRE" build --target sysv_x64 tools/hydro/hydro.asm -o "$TMP/hydro_x64"
chmod +x "$TMP/hydro_a64" "$TMP/hydro_x64"

run_a64 "$TMP/hydro_a64" compile --reproducible "$TMP/prog.hydro" -o "$TMP/prog_a64.asm"
run_x64 "$TMP/hydro_x64" compile --reproducible "$TMP/prog.hydro" -o "$TMP/prog_x64.asm"
cmp "$TMP/prog_a64.asm" "$TMP/prog_x64.asm"

# Verify #158 disassembly invariants on scanline_zbuf & dot4_f32
python3 - "$TMP/prog_x64.asm" <<'PY'
import re, sys
src = open(sys.argv[1]).read()

def fn_body(name):
    m = re.search(rf"^{name}:\n(.*?)^\s*ret\b", src, re.M | re.S)
    assert m, f"missing function {name}"
    return m.group(1)

f_z = fn_body("scanline_zbuf")
assert "ucomiss xmm" in f_z and "jb .L" in f_z and "jbe .L" in f_z, "expected fused x86 float compare-and-branch"
assert "fcmp s" in f_z and "b.lt .L" in f_z and "b.le .L" in f_z, "expected fused a64 float compare-and-branch"
assert "setae" not in f_z and "cset" not in f_z, "unexpected unfused setcc/cset in scanline_zbuf"
assert "addss xmm2, xmm3" in f_z and "fadd s2, s2, s3" in f_z, "expected FP-promoted z += dz in xmm2/xmm3 / s2/s3"
assert "frame.e" not in f_z, "unexpected frame.e spill in scanline_zbuf"

f_dot = fn_body("dot4_f32")
assert "mulss" in f_dot and "addss" in f_dot, "expected XMM arithmetic in dot4_f32"
assert f_dot.count("movd @t0") <= 1, f"too many GP bounces in dot4_f32:\n{f_dot}"
print("  PASS: #158 disassembly invariants verified (FP promotion, fused float branches, 0 spills)")
PY

# Audit scanline_zbuf & dot4_f32/f64 with Issue #157 advisor --intent (0 fp-gpr-bounce, 0 unfused-setcc-branch!)
for tgt in sysv_x64 aapcs64; do
	adv="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --check-unemitted --target "$tgt" "$TMP/prog_x64.asm")"
	for bad in "[fp-gpr-bounce]" "[unfused-setcc-branch]"; do
		if printf '%s\n' "$adv" | grep -qF "$bad"; then
			echo "FAIL: $tgt advise --intent reported $bad on #158 output" >&2
			printf '%s\n' "$adv" >&2
			exit 1
		fi
	done
done
echo "  PASS: advise --intent reported 0 [fp-gpr-bounce] and 0 [unfused-setcc-branch] on sysv_x64 & aapcs64"

# Build & execute standalone W^X ELF64 binaries on BOTH sysv_x64 and aapcs64
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "prog_x64.asm" as prog

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss + 4096)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end

emit prog.text
_text_end:
align 0x1000
_bss:
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm" >/dev/null
"$SAPPHIRE" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_x64"
"$SAPPHIRE" build --target aapcs64  -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_x64" "$TMP/run_a64"

set +e
run_x64 "$TMP/run_x64"
rc_x64=$?
run_a64 "$TMP/run_a64"
rc_a64=$?
set -e

[ "$rc_x64" -eq 42 ] || { echo "FAIL: x64 exited $rc_x64 (expected 42)" >&2; exit 1; }
[ "$rc_a64" -eq 42 ] || { echo "FAIL: a64 exited $rc_a64 (expected 42)" >&2; exit 1; }
echo "PASS: test_float_opt_158 (sysv_x64=$rc_x64, aapcs64=$rc_a64, NaN/-0.0 exact, 0 fp-gpr-bounce, 0 unfused-setcc-branch)"
