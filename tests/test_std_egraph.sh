#!/usr/bin/env bash
# tests/test_std_egraph.sh — Dual-Arch (aapcs64 + sysv_x64) Freestanding L1 E-Graph Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP=$(mktemp -d /tmp/opencode/test_std_egraph.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_egraph.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 1 Freestanding & 0-Byte Import Check (aapcs64 + sysv_x64) ==="
MOD="std/ds/egraph.hydro"
if grep -qE 'std/os/|unown/' "$MOD"; then
	echo "FAIL: $MOD must not import std/os/* or unown/* (Layer 1 freestanding)"
	exit 1
fi
if grep -qE '^\s*region\s+(data|bss)\b' "$MOD"; then
	echo "FAIL: $MOD must have zero mutable globals"
	exit 1
fi
if ! grep -qE '^module_version 1, 0, 0$' "$MOD"; then
	echo "FAIL: $MOD must declare module_version 1, 0, 0"
	exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/ds/egraph.hydro" as eg
EOF

for tgt in aapcs64 sysv_x64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$SZ" -ne 0 ]; then
		echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding checks passed on aapcs64 & sysv_x64"

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Verification ==="
"$SAPPHIRE" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt "$MOD" >/dev/null
echo "PASS: 6-ABI pin-safe check passed for $MOD"

echo "=== 3. Dual-Arch Runtime Verification (sysv_x64 + aapcs64) ==="
cat > "$TMP/driver.hydro" <<'EOF'
module_version 1, 0, 0

import "std/alloc/seg.hydro" as seg
import "std/ds/egraph.hydro" as eg

region text

function _contains(out: *const u32, len: u32, tok: u32): bool
	local i: u32 = 0
	while i < len do
		if out[i] == tok then
			return true
		end
		i = i + 1
	end
	return false
end

export function run_tests(): i64
	local pool: [65536]u8
	local al: seg.SegAlloc
	if not seg.seg_init(&al, &pool[0], 65536, 0 as *const seg.SegHooks) then
		return 10
	end

	local g: eg.EGraph
	if not eg.init(&g, &al) then
		return 11
	end
	if eg.num_nodes(&g) ~= 0 then
		return 12
	end
	if eg.scope_depth(&g) ~= 0 then
		return 13
	end

	// --- Leaves & invalid bounds ---
	local a = eg.add_leaf(&g, 1)
	local b = eg.add_leaf(&g, 2)
	local c = eg.add_leaf(&g, 3)
	local d = eg.add_leaf(&g, 4)
	if (a == eg.ID_NONE) or (b == eg.ID_NONE) or (c == eg.ID_NONE) or (d == eg.ID_NONE) then
		return 14
	end
	if (a == b) or (b == c) or (c == d) then
		return 15
	end
	if eg.add_leaf(&g, 1) ~= a then
		return 16
	end
	if eg.num_nodes(&g) ~= 4 then
		return 17
	end
	if eg.find(&g, a) ~= a then
		return 18
	end
	if eg.find(&g, 999999) ~= eg.ID_NONE then
		return 19
	end

	// --- Multi-arity add_app + dedup + negative args ---
	local ua: [1]u32
	local ub: [1]u32
	local uc: [1]u32
	local ud: [1]u32
	local ufa: [1]u32
	local badarg: [1]u32
	ua[0] = a
	ub[0] = b
	uc[0] = c
	ud[0] = d
	badarg[0] = 777

	local fa = eg.add_app(&g, 10, &ua[0], 1)
	local fb = eg.add_app(&g, 10, &ub[0], 1)
	if (fa == eg.ID_NONE) or (fb == eg.ID_NONE) or (fa == fb) then
		return 20
	end
	if eg.add_app(&g, 10, &ua[0], 1) ~= fa then
		return 21
	end
	if eg.add_app(&g, 10, 0 as *const u32, 1) ~= eg.ID_NONE then
		return 22
	end
	if eg.add_app(&g, 10, &ua[0], 0) ~= eg.ID_NONE then
		return 23
	end
	if eg.add_app(&g, 10, &badarg[0], 1) ~= eg.ID_NONE then
		return 24
	end

	// Ternary apps that become congruent when a == b
	local t1a: [3]u32
	local t2a: [3]u32
	t1a[0] = a
	t1a[1] = b
	t1a[2] = d
	t2a[0] = b
	t2a[1] = b
	t2a[2] = d
	local t1 = eg.add_app(&g, 20, &t1a[0], 3)
	local t2 = eg.add_app(&g, 20, &t2a[0], 3)
	if (t1 == eg.ID_NONE) or (t2 == eg.ID_NONE) or (t1 == t2) then
		return 25
	end

	// Nested congruence: g(f(a), b) vs g(c, a)
	local g1a: [2]u32
	local g2a: [2]u32
	g1a[0] = fa
	g1a[1] = b
	g2a[0] = c
	g2a[1] = a
	local g1 = eg.add_app(&g, 30, &g1a[0], 2)
	local g2 = eg.add_app(&g, 30, &g2a[0], 2)
	if (g1 == eg.ID_NONE) or (g2 == eg.ID_NONE) or (g1 == g2) then
		return 26
	end

	// Unary apps on fa and d for nested signature-table rollback test
	ufa[0] = fa
	local hfa = eg.add_app(&g, 40, &ufa[0], 1)
	local hd = eg.add_app(&g, 40, &ud[0], 1)
	if (hfa == eg.ID_NONE) or (hd == eg.ID_NONE) or (hfa == hd) then
		return 27
	end

	// Baseline: nothing equal yet
	if eg.are_equal(&g, a, b) or eg.are_equal(&g, fa, fb) or eg.are_equal(&g, t1, t2) then
		return 28
	end
	if eg.are_equal(&g, g1, g2) or eg.are_equal(&g, hfa, hd) then
		return 29
	end
	local baseline_nodes = eg.num_nodes(&g)
	local out: [16]u32

	// === Scope 1: merge(a, b) propagates congruence ===
	if not eg.scope_push(&g) then
		return 30
	end
	if eg.scope_depth(&g) ~= 1 then
		return 31
	end
	if not eg.merge(&g, a, b, 11) then
		return 32
	end
	if not eg.are_equal(&g, a, b) then
		return 33
	end
	if not eg.are_equal(&g, fa, fb) then
		return 34
	end
	if not eg.are_equal(&g, t1, t2) then
		return 35
	end
	if eg.are_equal(&g, c, fa) then
		return 36
	end
	if eg.are_equal(&g, g1, g2) then
		return 37
	end
	local n1, ok1 = eg.explain(&g, fa, fb, &out[0], 16)
	if (not ok1) or (n1 ~= 1) or (out[0] ~= 11) then
		return 38
	end
	local n2, ok2 = eg.explain(&g, t1, t2, &out[0], 16)
	if (not ok2) or (n2 ~= 1) or (out[0] ~= 11) then
		return 39
	end
	if not eg.merge(&g, a, a, 99) then
		return 40
	end
	local n3, ok3 = eg.explain(&g, a, a, &out[0], 16)
	if (not ok3) or (n3 ~= 0) then
		return 41
	end

	// === Scope 2: merge(c, fa) completes nested congruence ===
	if not eg.scope_push(&g) then
		return 50
	end
	if eg.scope_depth(&g) ~= 2 then
		return 51
	end
	if not eg.merge(&g, c, fa, 12) then
		return 52
	end
	if not eg.are_equal(&g, c, fa) then
		return 53
	end
	if not eg.are_equal(&g, g1, g2) then
		return 54
	end
	local n4, ok4 = eg.explain(&g, g1, g2, &out[0], 16)
	if (not ok4) or (n4 ~= 2) then
		return 55
	end
	if (not _contains(&out[0], n4, 11)) or (not _contains(&out[0], n4, 12)) then
		return 56
	end
	local n5, ok5 = eg.explain(&g, g1, g2, &out[0], 1)
	if ok5 then
		return 57
	end

	// === Scope 3: merge(d, fa) propagates to hd == hfa, then rollback ===
	if not eg.scope_push(&g) then
		return 58
	end
	if eg.scope_depth(&g) ~= 3 then
		return 59
	end
	if not eg.merge(&g, d, fa, 13) then
		return 60
	end
	if not eg.are_equal(&g, hd, hfa) then
		return 61
	end
	local n6, ok6 = eg.explain(&g, hd, hfa, &out[0], 16)
	if (not ok6) or (n6 ~= 1) or (out[0] ~= 13) then
		return 62
	end
	if not eg.scope_pop(&g) then
		return 63
	end
	if eg.scope_depth(&g) ~= 2 then
		return 64
	end
	if eg.are_equal(&g, d, fa) then
		return 65
	end
	if eg.are_equal(&g, hd, hfa) then
		return 66
	end
	// Signature table entries must split back cleanly
	if eg.add_app(&g, 40, &ud[0], 1) ~= hd then
		return 67
	end
	if eg.add_app(&g, 40, &ufa[0], 1) ~= hfa then
		return 68
	end

	// === Pop Scope 2: c == fa undone, a == b must remain ===
	if not eg.scope_pop(&g) then
		return 69
	end
	if eg.scope_depth(&g) ~= 1 then
		return 70
	end
	if eg.are_equal(&g, c, fa) then
		return 71
	end
	if eg.are_equal(&g, g1, g2) then
		return 72
	end
	if not eg.are_equal(&g, a, b) then
		return 73
	end
	if not eg.are_equal(&g, fa, fb) then
		return 74
	end
	local n7, ok7 = eg.explain(&g, fa, fb, &out[0], 16)
	if (not ok7) or (n7 ~= 1) or (out[0] ~= 11) then
		return 75
	end
	if eg.add_app(&g, 30, &g1a[0], 2) ~= g1 then
		return 76
	end
	if eg.add_app(&g, 30, &g2a[0], 2) ~= g2 then
		return 77
	end
	if eg.are_equal(&g, g1, g2) then
		return 78
	end

	// === Pop Scope 1: everything restored ===
	if not eg.scope_pop(&g) then
		return 80
	end
	if eg.scope_depth(&g) ~= 0 then
		return 81
	end
	if eg.scope_pop(&g) then
		return 82
	end
	if eg.are_equal(&g, a, b) or eg.are_equal(&g, fa, fb) or eg.are_equal(&g, t1, t2) then
		return 83
	end
	if eg.num_nodes(&g) ~= baseline_nodes then
		return 84
	end
	if eg.add_app(&g, 10, &ua[0], 1) ~= fa then
		return 85
	end
	if eg.add_app(&g, 10, &ub[0], 1) ~= fb then
		return 86
	end
	if eg.add_app(&g, 20, &t1a[0], 3) ~= t1 then
		return 87
	end
	if eg.add_app(&g, 20, &t2a[0], 3) ~= t2 then
		return 88
	end
	if eg.num_nodes(&g) ~= baseline_nodes then
		return 89
	end

	// === Deduplicated explain across transitive merges with same token ===
	local x = eg.add_leaf(&g, 5)
	local y = eg.add_leaf(&g, 6)
	local z = eg.add_leaf(&g, 7)
	if eg.scope_push(&g) then
		if not eg.merge(&g, x, y, 77) then
			return 90
		end
		if not eg.merge(&g, y, z, 77) then
			return 91
		end
		if not eg.are_equal(&g, x, z) then
			return 92
		end
		local n8, ok8 = eg.explain(&g, x, z, &out[0], 16)
		if (not ok8) or (n8 ~= 1) or (out[0] ~= 77) then
			return 93
		end
		if not eg.scope_pop(&g) then
			return 94
		end
	else
		return 95
	end
	if eg.are_equal(&g, x, z) then
		return 96
	end

	// === Negative explain / merge bounds ===
	if eg.merge(&g, 999999, a, 1) then
		return 97
	end
	local n9, ok9 = eg.explain(&g, a, d, &out[0], 16)
	if ok9 then
		return 98
	end

	// === Nodes added after a merge inside a scope keep exact signatures on pop ===
	if not eg.scope_push(&g) then
		return 110
	end
	if not eg.merge(&g, a, b, 20) then
		return 111
	end
	local pa = eg.add_app(&g, 60, &ua[0], 1)
	local pb = eg.add_app(&g, 60, &ub[0], 1)
	if (pa == eg.ID_NONE) or (pb ~= pa) then
		return 112
	end
	if not eg.scope_pop(&g) then
		return 113
	end
	if eg.are_equal(&g, a, b) then
		return 114
	end
	if eg.add_app(&g, 60, &ua[0], 1) ~= pa then
		return 115
	end
	local pb2 = eg.add_app(&g, 60, &ub[0], 1)
	if (pb2 == eg.ID_NONE) or (pb2 == pa) then
		return 116
	end
	if eg.are_equal(&g, pa, pb2) then
		return 117
	end
	// Regression P0-1: after scope_pop, merging `a == c` MUST still propagate congruence to `pa` (added inside popped scope)!
	local uc2: [1]u32
	uc2[0] = c
	local pc2 = eg.add_app(&g, 60, &uc2[0], 1)
	if (pc2 == eg.ID_NONE) or eg.are_equal(&g, pa, pc2) then
		return 118
	end
	if not eg.scope_push(&g) then
		return 119
	end
	if not eg.merge(&g, a, c, 901) then
		return 120
	end
	if not eg.are_equal(&g, pa, pc2) then
		return 121
	end
	if not eg.scope_pop(&g) then
		return 122
	end
	if eg.are_equal(&g, pa, pc2) then
		return 123
	end
	// Regression P0-2: huge arity must be rejected cleanly without u32 wraparound!
	if eg.add_app(&g, 61, &ua[0], 0xffffffff) ~= eg.ID_NONE then
		return 124
	end

	// === Dynamic grow-by-2x: nodes, args_buf, signature table ===
	local i: u32 = 0
	while i < 200 do
		local nd = eg.add_leaf(&g, 1000 + i)
		if nd == eg.ID_NONE then
			return 100
		end
		i = i + 1
	end
	local one: [1]u32
	one[0] = x
	i = 0
	while i < 100 do
		local nd = eg.add_app(&g, 2000 + i, &one[0], 1)
		if nd == eg.ID_NONE then
			return 101
		end
		i = i + 1
	end
	if eg.num_nodes(&g) < 300 then
		return 102
	end

	eg.destroy(&g)
	if al.bytes_used ~= 0 then
		return 103
	end
	return 0
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/runner.asm" <<EOF
import "std/host_exe.asm" as host
import "std/alloc/seg.hydro" as seg
import "std/mem.hydro" as smem
import "std/ds/egraph.hydro" as eg
import "$TMP/driver.asm" as drv

org host.ORG_BASE

emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke drv.run_tests
	end

emit seg.text
emit smem.text
emit eg.text
emit drv.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/runner.asm" -o "$TMP/runner_x64"
chmod +x "$TMP/runner_x64"
run_x64 "$TMP/runner_x64"
echo "PASS: sysv_x64 runtime verification passed"

"$SAPPHIRE" build --target aapcs64 "$TMP/runner.asm" -o "$TMP/runner_a64"
chmod +x "$TMP/runner_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$A64_QEMU" ]; then
	run_a64 "$TMP/runner_a64"
	echo "PASS: aapcs64 runtime verification passed"
else
	echo "PASS: aapcs64 binary assembled cleanly (no qemu-aarch64 on host)"
fi

echo "ALL std/ds/egraph TESTS PASSED"
