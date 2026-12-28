#!/usr/bin/env bash
# tests/test_std_alloc_seg.sh — Issue #173 verification:
#   - 0-byte import & Layer 1 purity across all 6 ABIs
#   - 6-ABI contract, pin-safety, lint & fmt checks (0 findings)
#   - ./hydro check importing std/alloc/seg.hydro
#   - Dual-arch (sysv_x64 + aapcs64) runtime tests:
#     * 16B alignment across size classes
#     * immediate bidirectional boundary-tag coalescing
#     * seg_realloc in-place shrink, in-place grow, relocate, NULL/0 edge cases
#     * OOM returns 0 without corrupting state
#     * dynamic multi-segment growth via SegHooks alloc_pages/free_pages + seg_destroy
#     * alloc/free stress with zero leaks (bytes_used == 0)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
MOD="std/alloc/seg.hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_alloc_seg.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/alloc/seg.hydro" as seg
EOF
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
if grep -qE '^\s*(syscall|svc|sys_trap)\b' "$ROOT/$MOD"; then
	echo "FAIL: $MOD contains OS syscall/svc/sys_trap"
	exit 1
fi
if grep -qE 'import\s+"[^"]*os/' "$ROOT/$MOD"; then
	echo "FAIL: $MOD imports Layer 2 OS module"
	exit 1
fi
echo "PASS: 0-byte import on all 6 ABIs; Layer 1 pure."

echo "=== 2. 6-ABI Check (--no-simd --pin-safe --lint --fmt --contracts --check-unemitted) ==="
out=$("$KY" check --target "$ALL_ABIS" --no-simd --pin-safe --lint --fmt --contracts --check-unemitted "$ROOT/$MOD" 2>&1)
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	summary=$(printf '%s\n' "$out" | awk -v t="# target: $tgt" '
		$0 == t { in_t = 1; next }
		/^# target: / { in_t = 0 }
		in_t && /^# check summary:/ { print }
	')
	if ! printf '%s\n' "$summary" | grep -q '0 violated, 0 unproven, 0 findings'; then
		echo "FAIL [$tgt]: $summary"
		printf '%s\n' "$out"
		exit 1
	fi
	echo "PASS [$tgt]: $summary"
done

echo "=== 3. Hydro FFI Check ==="
cat > "$TMP/hydro_imp.hydro" <<'EOF'
import "std/alloc/seg.hydro" as seg

function main(): i32
	return 0
end
EOF
hydro_out=$("$HYDRO" check "$TMP/hydro_imp.hydro" 2>&1)
if [ "$hydro_out" != "ok" ]; then
	echo "FAIL: ./hydro check returned: $hydro_out"
	exit 1
fi
echo "PASS: ./hydro check -> ok."

echo "=== 4. Dual-Arch Linux Runtime Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_seg_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/alloc/seg.hydro" as seg

VADDR = 0x400000
org VADDR

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

contract exit_with
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

exit_with:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

// Mock alloc_pages(ctx, min_bytes) -> (ptr, actual_bytes)
// ctx points to g_hook_state: [0]=alloc_count, [8]=free_count, [16]=last_freed_sz
mock_alloc_pages:
	do
		let ctx @ abi.arg0, min_b @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = mem64[ctx]
		if t0 == 0 then
			t1 = 1
			mem64[ctx] = t1
			addr.near @r0, g_dyn_seg0
			movi @r1, 8192
			ret
		elseif t0 == 1 then
			t1 = 2
			mem64[ctx] = t1
			addr.near @r0, g_dyn_seg1
			movi @r1, 8192
			ret
		end
		r0 = 0
		r1 = 0
		ret
	end

// Mock free_pages(ctx, ptr, size)
mock_free_pages:
	do
		let ctx @ abi.arg0, ptr @ abi.arg1, sz @ abi.arg2
		let t0 @ abi.t0

		t0 = mem64[ctx + 8]
		t0 += 1
		mem64[ctx + 8] = t0
		mem64[ctx + 16] = sz
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let alc @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, i @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		addr.near @alc, g_alloc

		// 1. Invalid init checks
		a0 = 0
		a1 = 0
		a2 = 0
		a3 = 0
		invoke seg.seg_init
		if r0 ~= 0 then
			a0 = 1
			invoke exit_with
		end

		a0 := alc
		addr.near @a1, g_arena
		a2 = 32
		a3 = 0
		invoke seg.seg_init
		if r0 ~= 0 then
			a0 = 2
			invoke exit_with
		end

		// 2. Valid init with 65536B arena, no hooks
		a0 := alc
		addr.near @a1, g_arena
		movi @a2, 65536
		a3 = 0
		invoke seg.seg_init
		if r0 == 0 then
			a0 = 3
			invoke exit_with
		end

		// Initial stats: used == 0, total == 65536 - 32 == 65504
		a0 := alc
		invoke seg.seg_stats
		if r0 ~= 0 then
			a0 = 4
			invoke exit_with
		end
		movi @t0, 65504
		if r1 ~= t0 then
			a0 = 5
			invoke exit_with
		end

		// 3. Allocate 3 blocks A(1000), B(2000), C(1000), check 16B alignment & fill payloads
		a0 := alc
		a1 = 1000
		invoke seg.seg_alloc
		p1 := r0
		if p1 == 0 then
			a0 = 6
			invoke exit_with
		end
		t0 = p1
		t0 &= 15
		if t0 ~= 0 then
			a0 = 7
			invoke exit_with
		end

		a0 := alc
		a1 = 2000
		invoke seg.seg_alloc
		p2 := r0
		if p2 == 0 then
			a0 = 8
			invoke exit_with
		end
		t0 = p2
		t0 &= 15
		if t0 ~= 0 then
			a0 = 9
			invoke exit_with
		end

		a0 := alc
		a1 = 1000
		invoke seg.seg_alloc
		p3 := r0
		if p3 == 0 then
			a0 = 10
			invoke exit_with
		end

		// Fill p1 with 0xAA, p2 with 0xBB, p3 with 0xCC
		i = 0
		while i <u 1000 do
			t0 = 0xAA
			t1 = p1
			t1 += i
			mem8[t1] = t0
			t0 = 0xCC
			t1 = p3
			t1 += i
			mem8[t1] = t0
			i += 1
		end
		i = 0
		while i <u 2000 do
			t0 = 0xBB
			t1 = p2
			t1 += i
			mem8[t1] = t0
			i += 1
		end

		// Verify p1 intact
		i = 0
		while i <u 1000 do
			t1 = p1
			t1 += i
			t0 = mem8[t1]
			if t0 ~= 0xAA then
				a0 = 11
				invoke exit_with
			end
			i += 1
		end

		// 4. Bidirectional coalescing: free p1, free p3, free p2 -> entire 65504B coalesced!
		a0 := alc
		a1 := p1
		invoke seg.seg_free
		a0 := alc
		a1 := p3
		invoke seg.seg_free
		a0 := alc
		a1 := p2
		invoke seg.seg_free

		a0 := alc
		invoke seg.seg_stats
		if r0 ~= 0 then
			a0 = 12
			invoke exit_with
		end

		// Allocate 65000B single block (only possible if full coalescing worked!)
		a0 := alc
		movi @a1, 65000
		invoke seg.seg_alloc
		p1 := r0
		if p1 == 0 then
			a0 = 13
			invoke exit_with
		end

		// OOM check (request 1024B when only ~496B left, no hooks)
		a0 := alc
		a1 = 1024
		invoke seg.seg_alloc
		if r0 ~= 0 then
			a0 = 14
			invoke exit_with
		end

		// Free the 65000B block
		a0 := alc
		a1 := p1
		invoke seg.seg_free

		// 5. Realloc tests: shrink in-place, grow in-place, relocate
		// realloc(al, 0, 1024) -> alloc
		a0 := alc
		a1 = 0
		a2 = 1024
		invoke seg.seg_realloc
		p1 := r0
		if p1 == 0 then
			a0 = 15
			invoke exit_with
		end
		// Write pattern 0..63 into p1
		i = 0
		while i <u 64 do
			t1 = p1
			t1 += i
			mem8[t1] = i
			i += 1
		end

		// In-place shrink 1024 -> 64 (must return same pointer!)
		a0 := alc
		a1 := p1
		a2 = 64
		invoke seg.seg_realloc
		if r0 ~= p1 then
			a0 = 16
			invoke exit_with
		end
		// Verify pattern preserved
		i = 0
		while i <u 64 do
			t1 = p1
			t1 += i
			t0 = mem8[t1]
			if t0 ~= i then
				a0 = 17
				invoke exit_with
			end
			i += 1
		end

		// In-place grow 64 -> 512 (next block is free tail from shrink, must return same pointer!)
		a0 := alc
		a1 := p1
		a2 = 512
		invoke seg.seg_realloc
		if r0 ~= p1 then
			a0 = 18
			invoke exit_with
		end
		i = 0
		while i <u 64 do
			t1 = p1
			t1 += i
			t0 = mem8[t1]
			if t0 ~= i then
				a0 = 19
				invoke exit_with
			end
			i += 1
		end

		// Relocate grow: allocate p2 right after p1, then grow p1 to 2048
		a0 := alc
		a1 = 128
		invoke seg.seg_alloc
		p2 := r0
		if p2 == 0 then
			a0 = 20
			invoke exit_with
		end
		a0 := alc
		a1 := p1
		a2 = 2048
		invoke seg.seg_realloc
		p3 := r0
		if p3 == 0 then
			a0 = 21
			invoke exit_with
		end
		if p3 == p1 then
			a0 = 22
			invoke exit_with
		end
		i = 0
		while i <u 64 do
			t1 = p3
			t1 += i
			t0 = mem8[t1]
			if t0 ~= i then
				a0 = 23
				invoke exit_with
			end
			i += 1
		end

		// realloc(al, p3, 0) -> frees p3, returns 0
		a0 := alc
		a1 := p3
		a2 = 0
		invoke seg.seg_realloc
		if r0 ~= 0 then
			a0 = 24
			invoke exit_with
		end
		a0 := alc
		a1 := p2
		invoke seg.seg_free

		// 6. Stress loop: 128 mixed-size allocations, free evens, realloc odds, free all -> 0 leaks
		addr.near @p2, g_ptrs
		i = 0
		while i <u 128 do
			a0 := alc
			a1 = i
			a1 &= 31
			a1 += 1
			a1 <<= 4
			invoke seg.seg_alloc
			if r0 == 0 then
				a0 = 25
				invoke exit_with
			end
			t0 = r0
			t0 &= 15
			if t0 ~= 0 then
				a0 = 26
				invoke exit_with
			end
			t1 = i
			t1 <<= 3
			t1 += p2
			mem64[t1] = r0
			mem64[r0] = i
			i += 1
		end
		// Free even indices
		i = 0
		while i <u 128 do
			t1 = i
			t1 <<= 3
			t1 += p2
			a0 := alc
			a1 = mem64[t1]
			invoke seg.seg_free
			i += 2
		end
		// Verify odd indices intact and free them
		i = 1
		while i <u 128 do
			t1 = i
			t1 <<= 3
			t1 += p2
			p1 = mem64[t1]
			t0 = mem64[p1]
			if t0 ~= i then
				a0 = 27
				invoke exit_with
			end
			a0 := alc
			a1 := p1
			invoke seg.seg_free
			i += 2
		end

		a0 := alc
		invoke seg.seg_stats
		if r0 ~= 0 then
			a0 = 28
			invoke exit_with
		end

		// 7. Multi-segment dynamic growth via SegHooks + seg_destroy
		addr.near @p3, g_hooks
		addr.near @t0, g_hook_state
		mem64[p3 + seg.SegHooks.ctx] = t0
		addr.near @t0, mock_alloc_pages
		mem64[p3 + seg.SegHooks.alloc_pages] = t0
		addr.near @t0, mock_free_pages
		mem64[p3 + seg.SegHooks.free_pages] = t0

		a0 := alc
		addr.near @a1, g_small_arena
		a2 = 256
		a3 := p3
		invoke seg.seg_init
		if r0 == 0 then
			a0 = 29
			invoke exit_with
		end

		// Allocate two 5000B blocks -> triggers mock_alloc_pages twice
		a0 := alc
		movi @a1, 5000
		invoke seg.seg_alloc
		p1 := r0
		if p1 == 0 then
			a0 = 30
			invoke exit_with
		end
		a0 := alc
		movi @a1, 5000
		invoke seg.seg_alloc
		p2 := r0
		if p2 == 0 then
			a0 = 31
			invoke exit_with
		end
		// Third 5000B block -> mock_alloc_pages returns 0 -> OOM returns 0
		a0 := alc
		movi @a1, 5000
		invoke seg.seg_alloc
		if r0 ~= 0 then
			a0 = 32
			invoke exit_with
		end

		a0 := alc
		a1 := p1
		invoke seg.seg_free
		a0 := alc
		a1 := p2
		invoke seg.seg_free

		a0 := alc
		invoke seg.seg_stats
		if r0 ~= 0 then
			a0 = 33
			invoke exit_with
		end

		// Destroy -> must call mock_free_pages exactly 2 times (for dyn_seg0 & dyn_seg1, NOT g_small_arena)
		a0 := alc
		invoke seg.seg_destroy
		addr.near @t0, g_hook_state
		t1 = mem64[t0]
		if t1 ~= 2 then
			a0 = 34
			invoke exit_with
		end
		t1 = mem64[t0 + 8]
		if t1 ~= 2 then
			a0 = 35
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

emit seg.text
_text_end:
align 4096

align 16
g_alloc:       fill seg.SegAlloc.SIZE, 0
align 16
g_hooks:       fill seg.SegHooks.SIZE, 0
align 16
g_hook_state:  fill 32, 0
align 16
g_ptrs:        fill 1024, 0
align 16
g_small_arena: fill 256, 0
align 16
g_arena:       fill 65536, 0
align 16
g_dyn_seg0:    fill 8192, 0
align 16
g_dyn_seg1:    fill 8192, 0
_mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_seg_rt.asm" -o "$TMP/test_seg_x64"
chmod +x "$TMP/test_seg_x64"
run_x64 "$TMP/test_seg_x64"
echo "PASS: sysv_x64 runtime test passed."

"$KY" build --target aapcs64 "$TMP/test_seg_rt.asm" -o "$TMP/test_seg_a64"
chmod +x "$TMP/test_seg_a64"
run_a64 "$TMP/test_seg_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test passed."

echo "ALL TESTS PASSED: std/alloc/seg.hydro (#173)"
