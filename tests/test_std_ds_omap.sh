#!/usr/bin/env bash
# tests/test_std_ds_omap.sh — Issue #174 verification:
#   - 0-byte import & Layer 1 purity across all 6 ABIs
#   - 6-ABI contract, pin-safety, lint & fmt checks (0 findings)
#   - ./hydro check importing std/ds/omap.hydro
#   - Dual-arch (sysv_x64 + aapcs64) runtime tests:
#     * Murmur3 finalizer (omap_hash_u64) mixing on sequential keys
#     * insertion-order preservation across updates, deletes, and re-inserts
#     * tombstone reuse & in-place compaction in fixed caller buffers
#     * omap_clear + reuse
#     * high-load dynamic 2x growth via omap_init_alloc (backed by std/alloc/seg.hydro) + zero leaks
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
MOD="std/ds/omap.hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_ds_omap.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/ds/omap.hydro" as omap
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
import "std/ds/omap.hydro" as omap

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
cat > "$TMP/test_omap_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/alloc/seg.hydro" as seg
import "std/ds/omap.hydro" as omap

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

// Adapter callbacks bridging OMapHooks -> seg_alloc / seg_free
cb_alloc:
	do
		tail_invoke seg.seg_alloc
	end

cb_free:
	do
		tail_invoke seg.seg_free
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let mp @ abi.s0, i @ abi.s1, cur @ abi.s2, k_out @ abi.s3, v_out @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		addr.near @mp, g_omap
		addr.near @cur, g_cursor
		addr.near @k_out, g_out_k
		addr.near @v_out, g_out_v

		// 1. Hash avalanche check
		a0 = 1
		invoke omap.omap_hash_u64
		i := r0
		a0 = 2
		invoke omap.omap_hash_u64
		if r0 == i then
			a0 = 1
			invoke exit_with
		end

		// 2. Reject non-power-of-2 capacity
		a0 := mp
		addr.near @a1, g_ent
		addr.near @a2, g_idx
		a3 = 6
		invoke omap.omap_init
		if r0 ~= 0 then
			a0 = 2
			invoke exit_with
		end

		// 3. Valid fixed-buffer init (cap = 16)
		a0 := mp
		addr.near @a1, g_ent
		addr.near @a2, g_idx
		a3 = 16
		invoke omap.omap_init
		if r0 == 0 then
			a0 = 3
			invoke exit_with
		end

		// Insert (100,1), (200,2), (300,3), (400,4)
		a0 := mp
		a1 = 100
		a2 = 1
		invoke omap.omap_set
		if r0 == 0 then
			a0 = 4
			invoke exit_with
		end
		a0 := mp
		a1 = 200
		a2 = 2
		invoke omap.omap_set
		a0 := mp
		a1 = 300
		a2 = 3
		invoke omap.omap_set
		a0 := mp
		a1 = 400
		a2 = 4
		invoke omap.omap_set

		// Update 200 -> 22 (must keep position 1, not move to end!)
		a0 := mp
		a1 = 200
		a2 = 22
		invoke omap.omap_set

		// Delete 300, then re-insert 300 -> 33 (must move to end!)
		a0 := mp
		a1 = 300
		invoke omap.omap_del
		if r0 == 0 then
			a0 = 5
			invoke exit_with
		end
		a0 := mp
		a1 = 300
		invoke omap.omap_del
		if r0 ~= 0 then
			a0 = 6
			invoke exit_with
		end
		a0 := mp
		a1 = 300
		a2 = 33
		invoke omap.omap_set

		// Check len == 4
		a0 := mp
		invoke omap.omap_len
		if r0 ~= 4 then
			a0 = 7
			invoke exit_with
		end

		// Verify exact insertion order: (100,1), (200,22), (400,4), (300,33)
		t0 = 0
		mem64[cur] = t0

		a0 := mp
		a1 := cur
		a2 := k_out
		a3 := v_out
		invoke omap.omap_iter_next
		if r0 == 0 then
			a0 = 8
			invoke exit_with
		end
		t0 = mem64[k_out]
		t1 = mem64[v_out]
		if t0 ~= 100 then
			a0 = 9
			invoke exit_with
		end
		if t1 ~= 1 then
			a0 = 10
			invoke exit_with
		end

		a0 := mp
		a1 := cur
		a2 := k_out
		a3 := v_out
		invoke omap.omap_iter_next
		t0 = mem64[k_out]
		t1 = mem64[v_out]
		if t0 ~= 200 then
			a0 = 11
			invoke exit_with
		end
		if t1 ~= 22 then
			a0 = 12
			invoke exit_with
		end

		a0 := mp
		a1 := cur
		a2 := k_out
		a3 := v_out
		invoke omap.omap_iter_next
		t0 = mem64[k_out]
		t1 = mem64[v_out]
		if t0 ~= 400 then
			a0 = 13
			invoke exit_with
		end
		if t1 ~= 4 then
			a0 = 14
			invoke exit_with
		end

		a0 := mp
		a1 := cur
		a2 := k_out
		a3 := v_out
		invoke omap.omap_iter_next
		t0 = mem64[k_out]
		t1 = mem64[v_out]
		if t0 ~= 300 then
			a0 = 15
			invoke exit_with
		end
		if t1 ~= 33 then
			a0 = 16
			invoke exit_with
		end

		// Next must return 0 (end)
		a0 := mp
		a1 := cur
		a2 := k_out
		a3 := v_out
		invoke omap.omap_iter_next
		if r0 ~= 0 then
			a0 = 17
			invoke exit_with
		end

		// 4. Tombstone reuse & in-place compaction in small fixed buffer (cap = 8)
		a0 := mp
		addr.near @a1, g_ent
		addr.near @a2, g_idx
		a3 = 8
		invoke omap.omap_init
		// Insert 0..5, delete 0..3, insert 10..15 -> triggers in-place compaction, final len == 8
		i = 0
		while i <u 6 do
			a0 := mp
			a1 := i
			a2 = i
			a2 += 100
			invoke omap.omap_set
			if r0 == 0 then
				a0 = 18
				invoke exit_with
			end
			i += 1
		end
		i = 0
		while i <u 4 do
			a0 := mp
			a1 := i
			invoke omap.omap_del
			if r0 == 0 then
				a0 = 19
				invoke exit_with
			end
			i += 1
		end
		i = 10
		while i <u 16 do
			a0 := mp
			a1 := i
			a2 = i
			a2 += 100
			invoke omap.omap_set
			if r0 == 0 then
				a0 = 20
				invoke exit_with
			end
			i += 1
		end
		a0 := mp
		invoke omap.omap_len
		if r0 ~= 8 then
			a0 = 21
			invoke exit_with
		end
		// Table is completely full -> inserting another new key must return 0
		a0 := mp
		a1 = 999
		a2 = 999
		invoke omap.omap_set
		if r0 ~= 0 then
			a0 = 22
			invoke exit_with
		end

		// Clear resets len to 0
		a0 := mp
		invoke omap.omap_clear
		a0 := mp
		invoke omap.omap_len
		if r0 ~= 0 then
			a0 = 23
			invoke exit_with
		end

		// 5. High-load dynamic 2x growth via omap_init_alloc backed by std/alloc/seg.hydro
		addr.near @a0, g_seg
		addr.near @a1, g_seg_arena
		movi @a2, 65536
		a3 = 0
		invoke seg.seg_init
		if r0 == 0 then
			a0 = 24
			invoke exit_with
		end

		addr.near @t0, g_hooks
		addr.near @t1, g_seg
		mem64[t0 + omap.OMapHooks.ctx] = t1
		addr.near @t1, cb_alloc
		mem64[t0 + omap.OMapHooks.alloc_fn] = t1
		addr.near @t1, cb_free
		mem64[t0 + omap.OMapHooks.free_fn] = t1

		a0 := mp
		a1 = 8
		a2 := t0
		invoke omap.omap_init_alloc
		if r0 == 0 then
			a0 = 25
			invoke exit_with
		end

		// Insert 200 sequential integer keys 0..199 (triggers growths 8->16->32->64->128->256->512)
		i = 0
		while i <u 200 do
			a0 := mp
			a1 := i
			a2 = i
			a2 <<= 3
			a2 += 7
			invoke omap.omap_set
			if r0 == 0 then
				a0 = 26
				invoke exit_with
			end
			i += 1
		end

		a0 := mp
		invoke omap.omap_len
		if r0 ~= 200 then
			a0 = 27
			invoke exit_with
		end

		// Verify all 200 via omap_get
		i = 0
		while i <u 200 do
			a0 := mp
			a1 := i
			invoke omap.omap_get
			if r1 == 0 then
				a0 = 28
				invoke exit_with
			end
			t0 = i
			t0 <<= 3
			t0 += 7
			if r0 ~= t0 then
				a0 = 29
				invoke exit_with
			end
			i += 1
		end

		// Delete all even keys 0, 2, ..., 198
		i = 0
		while i <u 200 do
			a0 := mp
			a1 := i
			invoke omap.omap_del
			if r0 == 0 then
				a0 = 30
				invoke exit_with
			end
			i += 2
		end

		a0 := mp
		invoke omap.omap_len
		if r0 ~= 100 then
			a0 = 31
			invoke exit_with
		end

		// Iterate and verify exact ascending odd sequence 1, 3, 5, ..., 199
		t0 = 0
		mem64[cur] = t0
		i = 1
		while i <u 200 do
			a0 := mp
			a1 := cur
			a2 := k_out
			a3 := v_out
			invoke omap.omap_iter_next
			if r0 == 0 then
				a0 = 32
				invoke exit_with
			end
			t0 = mem64[k_out]
			if t0 ~= i then
				a0 = 33
				invoke exit_with
			end
			i += 2
		end

		// Destroy OMap and verify zero allocator leaks
		a0 := mp
		invoke omap.omap_destroy
		addr.near @a0, g_seg
		invoke seg.seg_stats
		if r0 ~= 0 then
			a0 = 34
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

emit seg.text
emit omap.text
_text_end:
align 4096

align 16
g_omap:      fill omap.OMap.SIZE, 0
align 16
g_hooks:     fill omap.OMapHooks.SIZE, 0
align 16
g_ent:       fill 384, 0
align 16
g_idx:       fill 64, 0
align 8
g_cursor:    qword 0
g_out_k:     qword 0
g_out_v:     qword 0
align 16
g_seg:       fill seg.SegAlloc.SIZE, 0
align 16
g_seg_arena: fill 65536, 0
_mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_omap_rt.asm" -o "$TMP/test_omap_x64"
chmod +x "$TMP/test_omap_x64"
run_x64 "$TMP/test_omap_x64"
echo "PASS: sysv_x64 runtime test passed."

"$KY" build --target aapcs64 "$TMP/test_omap_rt.asm" -o "$TMP/test_omap_a64"
chmod +x "$TMP/test_omap_a64"
run_a64 "$TMP/test_omap_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test passed."

echo "ALL TESTS PASSED: std/ds/omap.hydro (#174)"
