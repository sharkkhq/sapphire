#!/usr/bin/env bash
# tests/hydro/test_m7_gp_spills.sh — Milestone 7 GP Register Coloring, Zero-Spill RHS/Stores & Store-Reload Peephole Suite
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_m7.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Compile M7 Comprehensive Correctness + Spill Elimination Suite ==="
cat > "$TMP/m7.hydro" <<'EOF'
module_version 1, 0, 0

export struct DictEntry
	hash: u64
	key:  u64
	val:  u64
end

export struct Dict
	entries: *DictEntry
	mask:    u64
	cap:     u64
	len:     u64
end

export struct VecPair
	pos: f32x4
	x:   f32
	y:   f32
end

region text

// 1. Disjoint-lifetime register coloring: 12 sequential/phased locals with max_live <= 4
// MUST share r_s0..r_s4 with ZERO frame.l* stack spills!
export "c" function test_disjoint_coloring(a: u64, b: u64): u64
	// Phase 1
	local p1: u64 = a + 1
	local p2: u64 = b + 2
	local p3: u64 = p1 * 3 + p2
	local r1: u64 = p3 ^ 0x55
	// Phase 2 (p1, p2, p3 are dead!)
	local q1: u64 = r1 + 10
	local q2: u64 = q1 * 2
	local q3: u64 = q2 + r1
	local r2: u64 = q3 - 7
	// Phase 3 (r1, q1, q2, q3 are dead!)
	local s1: u64 = r2 + 100
	local s2: u64 = s1 ^ 0xaa
	local s3: u64 = s2 + r2
	return s3
end

// 2. Carbon Trap 3B: `for i in 0 ..< n` where `n`'s last use is `hi` (i must NOT clobber n!)
export function test_for_hi_no_clobber(x: u64): u64
	local n: u64 = x + 3
	local acc: u64 = 0
	for i in 0 ..< n do
		acc += i
	end
	return acc
end

// 3. Carbon Trap 3A: `defer` must keep deferred local live until function exit (not stolen by later locals!)
function add_to(dst: *u64, v: u64)
	dst.* += v
end

export function test_defer_liveness(out: *u64, x: u64): u64
	local keep: u64 = x * 10 + 7
	defer add_to(out, keep)
	// Many sequential locals after defer to tempt register reuse
	local t1: u64 = x + 1
	local t2: u64 = t1 + 2
	local t3: u64 = t2 + 3
	local t4: u64 = t3 + 4
	local t5: u64 = t4 + 5
	local t6: u64 = t5 + 6
	return t1 + t2 + t3 + t4 + t5 + t6
end

// 4. Carbon Trap 3C: uninitialized outer local assigned mid-loop must NOT share reg with loop temps
export function test_outer_loop_liveness(n: u64): u64
	local acc: u64 = 0
	local saved: u64 = 0
	local set_flag: u64 = 0
	local i: u64 = 0
	while i < n do
		local a: u64 = i * 3 + 1
		local b: u64 = a + 5
		local c: u64 = b * 2
		acc += c
		if i == 2 then
			saved = c
			set_flag = 1
		end
		i += 1
	end
	if set_flag ~= 0 then
		return acc + saved
	end
	return acc
end

// 5. Carbon Opt 2 Trap #1 & #2: vector swizzle RHS (`p.pos.y`) & float `if (u + v) < p.x`
export function test_vec_swizzle_and_fp_cmp(p: *const VecPair, u: f32, v: f32): u64
	local sum: f32 = u + p.pos.y
	if (u + v) < p.x then
		return (sum as u64) + 100
	end
	return sum as u64
end

// 6. Chai dict_get_str-style probe loop (tests base+off RHS `e.hash == hash` + zero-spill coloring)
export "c" function dict_probe(d: *const Dict, hash: u64, key: u64): u64
	local mask: u64 = d.mask
	local idx: u64 = hash & mask
	local entries: *DictEntry = d.entries
	local steps: u64 = 0
	while steps <= mask do
		local e: *DictEntry = &entries[idx]
		if e.hash == hash and e.key == key then
			return e.val
		end
		if e.hash == 0 then
			return 0
		end
		idx = (idx + 1) & mask
		steps += 1
	end
	return 0
end

// 7. Carbon Opt 1 & Opt 5 traps: 2-deep INL_STMTS with `r_sBase[idx] = inl_local`,
// `r_sBase.field += inl_param`, and `if/else` assigning inline local before `return`
function _inner_add(a: u64, b: u64): u64
	local res: u64 = 0
	if a < b then
		res = b - a
	else
		res = a - b
	end
	return res
end

function _outer_mutate(d: *Dict, arr: *u64, idx: u64, delta: u64): u64
	local v: u64 = _inner_add(idx, delta)
	arr[idx] = v
	d.len += delta
	return v
end

export function test_inl_edge_cases(d: *Dict, arr: *u64): u64
	local r1: u64 = _outer_mutate(d, arr, 2, 10)
	local r2: u64 = _outer_mutate(d, arr, 3, 1)
	return r1 + r2 + arr[2] + arr[3] + d.len
end

export function hydro_main(): u64
	// 1. Disjoint coloring: a=4,b=5 -> p1=5,p2=7,p3=22,r1=22^85=67; q1=77,q2=154,q3=221,r2=214; s1=314,s2=314^170=400,s3=614
	if test_disjoint_coloring(4, 5) ~= 614 then return 1 end
	// 2. for hi no clobber: n=7 -> 0+1+2+3+4+5+6 == 21
	if test_for_hi_no_clobber(4) ~= 21 then return 2 end
	// 3. defer liveness: x=5 -> keep=57; t1=6,t2=8,t3=11,t4=15,t5=20,t6=26 -> sum=86, out=57
	local dout: u64 = 0
	local dr: u64 = test_defer_liveness(&dout, 5)
	if dr ~= 86 or dout ~= 57 then return 3 end
	// 4. outer loop liveness: n=5 -> i=0:12, i=1:18, i=2:24(saved=24), i=3:30, i=4:36 -> acc=120, +24 = 144
	if test_outer_loop_liveness(5) ~= 144 then return 4 end
	// 5. vec swizzle & fp cmp: pos=(1,9,3,4), x=10.0; u=2,v=3 -> sum=11, 5<10 -> 111
	local vp: VecPair = { pos = f32x4(1.0, 9.0, 3.0, 4.0), x = 10.0, y = 20.0 }
	if test_vec_swizzle_and_fp_cmp(&vp, 2.0, 3.0) ~= 111 then return 5 end
	if test_vec_swizzle_and_fp_cmp(&vp, 8.0, 5.0) ~= 17 then return 6 end
	// 6. dict_probe
	local ents: [4]DictEntry
	ents[0] = { hash = 0, key = 0, val = 0 }
	ents[1] = { hash = 0x101, key = 77, val = 555 }
	ents[2] = { hash = 0x201, key = 88, val = 999 }
	ents[3] = { hash = 0, key = 0, val = 0 }
	local dict: Dict = { entries = &ents[0], mask = 3, cap = 4, len = 2 }
	if dict_probe(&dict, 0x201, 88) ~= 999 then return 7 end
	if dict_probe(&dict, 0x301, 99) ~= 0 then return 8 end
	// 7. 2-deep INL_STMTS edge cases: r1=|2-10|=8, arr[2]=8, len=12; r2=|3-1|=2, arr[3]=2, len=13 -> 8+2+8+2+13 = 33
	local arr: [4]u64
	if test_inl_edge_cases(&dict, &arr[0]) ~= 33 then return 9 end
	return 42
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/m7.hydro" -o "$TMP/m7.asm"

echo "=== 2. Verify Strict 6-ABI Contracts & Codegen Spill Reduction Invariants ==="
"$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts "$TMP/m7.asm" >/dev/null
echo "  PASS: m7.asm passes ALL 6 ABIs with 0 violations!"

python3 - "$TMP/m7.asm" <<'PY'
import re, sys
asm = open(sys.argv[1]).read()
def get_fn(name):
    m = re.search(rf"^{name}:\n(.*?)(?=\n[a-zA-Z_][a-zA-Z0-9_]*:\n|\n// @hydro-provenance)", asm, re.S | re.M)
    assert m, f"missing {name}"
    return m.group(1)

f_dis = get_fn("test_disjoint_coloring")
assert "frame.l" not in f_dis, f"FAIL: 12 disjoint-lifetime locals still spilled to frame.l*:\n{f_dis}"
f_dp = get_fn("dict_probe")
assert "frame.e" not in f_dp, f"FAIL: dict_probe still has frame.e* expression spills:\n{f_dp}"
# Check ZERO consecutive `mem64[stack + frame.X] = t0` -> `t0 = mem64[stack + frame.X]` across entire module
for m in re.finditer(r"mem64\[stack \+ frame\.([el]\d+)\] = t0\n(?:\s*//[^\n]*\n)*\s*t0 = mem64\[stack \+ frame\.\1\]", asm):
    raise AssertionError(f"FAIL: consecutive store->reload not eliminated: {m.group(0)!r}")
print("  PASS: 12 disjoint locals = 0 frame.l* spills; dict_probe = 0 frame.e* spills; 0 redundant store->reload pairs!")
PY

echo "=== 3. Dual-Arch Native x86-64 & QEMU AArch64 Execution ==="
cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "$TMP/m7.asm" as prog

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_end, mem_end=_mem_end)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT
	end

emit prog.text
_end:
align 4096
_mem_end:
EOF

"$SAP" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/m7_x64"
"$SAP" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/m7_a64"
chmod +x "$TMP/m7_x64" "$TMP/m7_a64"
set +e
run_x64 "$TMP/m7_x64"; RC_X64=$?
run_a64 "$TMP/m7_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: m7_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: m7_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: m7_x64 (NATIVE) == 42 and m7_a64 (QEMU) == 42"

echo "=== ALL MILESTONE 7 GP SPILL & COLORING TESTS PASSED ==="
