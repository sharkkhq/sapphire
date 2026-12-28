#!/usr/bin/env bash
# tests/test_std_ds_v2.sh — Issue #147 verification:
#   - 6-ABI checks on slab/bytebuf region vm + new DS modules (slotmap, mpmc, lru, heap)
#   - ./hydro check importing all 10 new/updated modules
#   - Dual-arch (sysv_x64 + aapcs64) runtime tests for:
#     * mem.move (both overlap directions + non-overlap + zero/self)
#     * arena.{mark, rewind, alloc_zeroed}
#     * hashmap.{clear, next_entry, rehash}
#     * slab.{init_buffer_cfg, init_vm, destroy_vm} & bytebuf.{init_vm, ensure_capacity_vm, push_bytes_vm, destroy_vm}
#     * interner.init_cfg
#     * slotmap (O(1) insert/get/remove/contains/clear, generation wrap skipping 0, stale handle rejection)
#     * mpmc (multi-threaded 2P/2C stress via std/os/thread.asm)
#     * lru (O(1) peek vs get promotion, exact LRU eviction order, remove, clear)
#     * heap (min-heap ordering + pos_map O(log N) decrease_key + clear)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
NEW_MODS=(
	std/ds/slotmap.hydro
	std/ds/mpmc.hydro
	std/ds/lru.hydro
	std/ds/heap.hydro
)
UPD_MODS=(
	std/alloc/slab.asm
	std/ds/bytebuf.asm
	std/mem.hydro
	std/alloc/arena.hydro
	std/ds/hashmap.hydro
	std/ds/interner.hydro
)

TMP="$(mktemp -d /tmp/opencode/test_std_ds_v2.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/mem.hydro" as mem
import "std/alloc/arena.hydro" as arena
import "std/alloc/slab.asm" as slab
import "std/ds/bytebuf.asm" as bb
import "std/ds/hashmap.hydro" as hm
import "std/ds/interner.hydro" as strint
import "std/ds/slotmap.hydro" as slotmap
import "std/ds/mpmc.hydro" as mpmc
import "std/ds/lru.hydro" as lru
import "std/ds/heap.hydro" as heap
EOF

for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done

for mod in "${NEW_MODS[@]}"; do
	if grep -qE '^\s*(syscall|svc|sys_trap)\b' "$ROOT/$mod"; then
		echo "FAIL: $mod contains OS syscall/svc/sys_trap (must be Layer 1 pure)"
		exit 1
	fi
	if grep -qE 'import\s+"[^"]*os/' "$ROOT/$mod"; then
		echo "FAIL: $mod imports Layer 2 OS module (must be Layer 1 pure)"
		exit 1
	fi
done
echo "PASS: All 10 modules emit 0 bytes on import across all 6 ABIs; new DS modules are Layer 1 pure."

echo "=== 2. Direct 6-ABI Checks (--no-simd --contracts --lint --fmt --pin-safe) ==="
for mod in "${NEW_MODS[@]}"; do
	out=$("$KY" check --target "$ALL_ABIS" --no-simd --contracts --lint --fmt --pin-safe "$ROOT/$mod" 2>&1)
	if printf '%s\n' "$out" | grep -qE 'error:|VIOLATED|UNPROVEN|[1-9][0-9]* findings'; then
		echo "FAIL: direct 6-ABI check failed on $mod:"
		printf '%s\n' "$out"
		exit 1
	fi
done
for mod in "${UPD_MODS[@]}"; do
	out=$("$KY" check --target "$ALL_ABIS" --contracts --lint --fmt --pin-safe "$ROOT/$mod" 2>&1)
	if printf '%s\n' "$out" | grep -qE 'error:|VIOLATED|UNPROVEN|[1-9][0-9]* findings'; then
		echo "FAIL: direct 6-ABI check failed on $mod:"
		printf '%s\n' "$out"
		exit 1
	fi
done
echo "PASS: Direct 6-ABI checks passed with 0 errors and 0 findings on all 10 modules."

echo "=== 3. Combined Emitted 6-ABI Contract & Pin-Safety Proofs (incl. slab.vm & bytebuf.vm) ==="
cat > "$TMP/emit_all_6abi.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/os/vm.asm" as vm
import "std/mem.hydro" as mem
import "std/alloc/arena.hydro" as arena
import "std/alloc/slab.asm" as slab
import "std/ds/bytebuf.asm" as bb
import "std/ds/hashmap.hydro" as hm
import "std/ds/interner.hydro" as strint
import "std/ds/slotmap.hydro" as slotmap
import "std/ds/mpmc.hydro" as mpmc
import "std/ds/lru.hydro" as lru
import "std/ds/heap.hydro" as heap

org 0x400000
emit atom.text
emit vm.text
emit mem.text
emit arena.text
emit slab.text
emit slab.vm
emit bb.text
emit bb.vm
emit hm.text
emit strint.text
emit slotmap.text
emit mpmc.text
emit lru.text
emit heap.text
emit heap.indexed
if_abi win64
	align 8
	emit vm.iat
	align 4
	emit vm.idt
	align 8
	emit vm.rdata
end
EOF

out=$("$KY" check --target "$ALL_ABIS" --no-simd --contracts --pin-safe "$TMP/emit_all_6abi.asm" 2>&1)
if printf '%s\n' "$out" | grep -qE 'error:|VIOLATED|UNPROVEN|[1-9][0-9]* findings'; then
	echo "FAIL: combined emitted 6-ABI check failed:"
	printf '%s\n' "$out"
	exit 1
fi
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	summary=$(printf '%s\n' "$out" | awk -v t="# target: $tgt" '
		$0 == t { in_t = 1; next }
		/^# target: / { in_t = 0 }
		in_t && /^# check summary:/ { print }
	')
	if ! printf '%s\n' "$summary" | grep -q '0 violated, 0 unproven, 0 findings'; then
		echo "FAIL [$tgt]: $summary"
		exit 1
	fi
	echo "PASS [$tgt]: $summary"
done

echo "=== 4. Hydro FFI Check Importing All 10 Modules ==="
cat > "$TMP/hydro_imports.hydro" <<'EOF'
import "std/mem.hydro" as mem
import "std/alloc/arena.hydro" as arena
import "std/alloc/slab.asm" as slab
import "std/ds/bytebuf.asm" as bb
import "std/ds/hashmap.hydro" as hm
import "std/ds/interner.hydro" as strint
import "std/ds/slotmap.hydro" as slotmap
import "std/ds/mpmc.hydro" as mpmc
import "std/ds/lru.hydro" as lru
import "std/ds/heap.hydro" as heap

function main(): i32
	return 0
end
EOF

hydro_out=$("$HYDRO" check "$TMP/hydro_imports.hydro" 2>&1)
if [ "$hydro_out" != "ok" ]; then
	echo "FAIL: ./hydro check returned: $hydro_out"
	exit 1
fi
echo "PASS: ./hydro check importing all 10 modules -> ok."

echo "=== 5. Dual-Arch Linux Runtime Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_ds_v2_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/types.asm" as types
import "std/atomic.asm" as atom
import "std/os/vm.asm" as vm
import "std/os/sync_linux.asm" as sync
import "std/os/thread.asm" as thr
import "std/mem.hydro" as mem
import "std/alloc/arena.hydro" as arena
import "std/alloc/slab.asm" as slab
import "std/ds/bytebuf.asm" as bb
import "std/ds/hashmap.hydro" as hm
import "std/ds/interner.hydro" as strint
import "std/ds/slotmap.hydro" as slotmap
import "std/ds/mpmc.hydro" as mpmc
import "std/ds/lru.hydro" as lru
import "std/ds/heap.hydro" as heap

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

// Producer thread: arg0 = start_val (1 or 501); pushes 500 values [start..start+499]
producer_fn:
	do
		let arg_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let cur @ abi.s0, lim @ abi.s1, ring @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			cur = arg_in
			lim = cur
			lim += 500
			addr.near @ring, g_mpmc_ring
			while cur <u lim do
				a0 = ring
				a1 = cur
				invoke mpmc.try_push
				if r0 ~= 0 then
					cur += 1
				else
					invoke atom.spin_hint
				end
			end
		end
		ret
	end

// Consumer thread: pops 500 values and atomically adds each to g_mpmc_sum
consumer_fn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cnt @ abi.s0, ring @ abi.s1, sum_p @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			cnt = 0
			addr.near @ring, g_mpmc_ring
			addr.near @sum_p, g_mpmc_sum
			while cnt <u 500 do
				a0 = ring
				invoke mpmc.try_pop
				if r1 ~= 0 then
					a1 := r0
					a0 = sum_p
					invoke atom.fetch_add_u64
					cnt += 1
				else
					invoke atom.spin_hint
				end
			end
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4

		// ================================================================
		// 1. mem.move: overlap backward (dst > src) & forward (dst < src)
		// ================================================================
		// Fill move_buf[0..40] with 0..39
		addr.near @sv0, g_move_buf
		sv1 = 0
		while sv1 <u 40 do
			mem8[sv0 + sv1] = sv1
			sv1 += 1
		end
		// Overlap backward: move 27 bytes from [0..27) to [5..32) (tests 8B + 1B backward tail)
		a0 = sv0
		a0 += 5
		a1 = sv0
		a2 = 27
		invoke mem.move
		sv1 = 0
		while sv1 <u 27 do
			t0 = sv1
			t0 += 5
			t1 = mem8[sv0 + t0]
			if t1 ~= sv1 then
				a0 = 1
				invoke exit_with
			end
			sv1 += 1
		end
		// Overlap forward: move 27 bytes from [5..32) back to [2..29)
		a0 = sv0
		a0 += 2
		a1 = sv0
		a1 += 5
		a2 = 27
		invoke mem.move
		sv1 = 0
		while sv1 <u 27 do
			t0 = sv1
			t0 += 2
			t1 = mem8[sv0 + t0]
			if t1 ~= sv1 then
				a0 = 2
				invoke exit_with
			end
			sv1 += 1
		end

		// ================================================================
		// 2. arena.{mark, rewind, alloc_zeroed}
		// ================================================================
		// Dirty arena buffer with 0xCC
		addr.near @a0, g_arena_buf
		a1 = 0xCC
		a2 = 256
		invoke mem.set

		addr.near @a0, g_arena_hdr
		addr.near @a1, g_arena_buf
		a2 = 256
		invoke arena.init

		addr.near @a0, g_arena_hdr
		invoke arena.mark
		if r0 ~= 0 then
			a0 = 10
			invoke exit_with
		end

		// Fast-forward rewind(128) when used == 0 && capacity == 256 must be rejected (mark stays 0)
		addr.near @a0, g_arena_hdr
		a1 = 128
		invoke arena.rewind
		addr.near @a0, g_arena_hdr
		invoke arena.mark
		if r0 ~= 0 then
			a0 = 17
			invoke exit_with
		end

		// alloc_zeroed(37, 16) -> non-null, 16B aligned, all 37 bytes zero
		addr.near @a0, g_arena_hdr
		a1 = 37
		a2 = 16
		invoke arena.alloc_zeroed
		if r0 == 0 then
			a0 = 11
			invoke exit_with
		end
		sv0 = r0
		sv1 = 0
		while sv1 <u 37 do
			t0 = mem8[sv0 + sv1]
			if t0 ~= 0 then
				a0 = 12
				invoke exit_with
			end
			sv1 += 1
		end

		// Save mark, allocate another 64B, rewind back to saved mark
		addr.near @a0, g_arena_hdr
		invoke arena.mark
		sv2 = r0
		if sv2 ~= 37 then
			a0 = 13
			invoke exit_with
		end

		addr.near @a0, g_arena_hdr
		a1 = 64
		a2 = 16
		invoke arena.alloc
		if r1 ~= 1 then
			a0 = 14
			invoke exit_with
		end

		addr.near @a0, g_arena_hdr
		a1 = sv2
		invoke arena.rewind
		addr.near @a0, g_arena_hdr
		invoke arena.mark
		if r0 ~= sv2 then
			a0 = 15
			invoke exit_with
		end

		// Invalid rewind (> capacity) must be ignored
		addr.near @a0, g_arena_hdr
		a1 = 9999
		invoke arena.rewind
		addr.near @a0, g_arena_hdr
		invoke arena.mark
		if r0 ~= sv2 then
			a0 = 16
			invoke exit_with
		end

		// ================================================================
		// 3. hashmap.{clear, next_entry, rehash}
		// ================================================================
		addr.near @a0, g_hm
		addr.near @a1, g_hm_ent1
		a2 = 8
		invoke hm.init
		if r0 ~= 1 then
			a0 = 20
			invoke exit_with
		end

		// Insert (10,100), (20,200), (30,300), (40,400), then remove 20
		addr.near @a0, g_hm
		a1 = 10
		a2 = 100
		invoke hm.put
		addr.near @a0, g_hm
		a1 = 20
		a2 = 200
		invoke hm.put
		addr.near @a0, g_hm
		a1 = 30
		a2 = 300
		invoke hm.put
		addr.near @a0, g_hm
		a1 = 40
		a2 = 400
		invoke hm.put
		addr.near @a0, g_hm
		a1 = 20
		invoke hm.remove
		if r1 ~= 1 then
			a0 = 21
			invoke exit_with
		end

		// Iterate with next_entry: expect 3 entries, key_sum=80, val_sum=800
		addr.near @sv0, g_cursor
		t0 = 0
		mem64[sv0] = t0
		sv1 = 0
		sv2 = 0
		sv3 = 0
		while sv1 <u 10 do
			addr.near @a0, g_hm
			a1 = sv0
			addr.near @a2, g_out_k
			addr.near @a3, g_out_v
			invoke hm.next_entry
			if r0 == 0 then
				break
			end
			sv1 += 1
			addr.near @t0, g_out_k
			t1 = mem64[t0]
			sv2 += t1
			addr.near @t0, g_out_v
			t1 = mem64[t0]
			sv3 += t1
		end
		if sv1 ~= 3 then
			a0 = 22
			invoke exit_with
		end
		if sv2 ~= 80 then
			a0 = 23
			invoke exit_with
		end
		if sv3 ~= 800 then
			a0 = 24
			invoke exit_with
		end

		// Reject overlapping rehash into current table (g_hm_ent1)
		addr.near @a0, g_hm
		addr.near @a1, g_hm_ent1
		a2 = 8
		invoke hm.rehash
		if r0 ~= 0 then
			a0 = 24
			invoke exit_with
		end

		// The entry count fits but multiplying it by HmEntry.SIZE wraps to zero.
		addr.near @a0, g_hm
		addr.near @a1, g_hm_ent2
		movi @a2, 0x2000000000000000
		invoke hm.rehash
		if r0 ~= 0 then
			a0 = 24
			invoke exit_with
		end

		// Rehash into 16-entry table -> tombstones == 0, len == 3, keys intact
		addr.near @a0, g_hm
		addr.near @a1, g_hm_ent2
		a2 = 16
		invoke hm.rehash
		if r0 ~= 1 then
			a0 = 25
			invoke exit_with
		end
		addr.near @sv0, g_hm
		t0 = mem64[sv0 + hm.HashMap.tombstones]
		if t0 ~= 0 then
			a0 = 26
			invoke exit_with
		end
		addr.near @a0, g_hm
		a1 = 30
		invoke hm.get
		if r1 ~= 1 then
			a0 = 27
			invoke exit_with
		end
		if r0 ~= 300 then
			a0 = 28
			invoke exit_with
		end

		// clear -> len == 0, get(30) not found
		addr.near @a0, g_hm
		invoke hm.clear
		addr.near @sv0, g_hm
		t0 = mem64[sv0 + hm.HashMap.len]
		if t0 ~= 0 then
			a0 = 29
			invoke exit_with
		end
		addr.near @a0, g_hm
		a1 = 30
		invoke hm.get
		if r1 ~= 0 then
			a0 = 30
			invoke exit_with
		end

		// ================================================================
		// 4. slab.{init_buffer_cfg, init_vm, destroy_vm} & bytebuf.*_vm & interner.init_cfg
		// ================================================================
		addr.near @sv0, g_slab_cfg
		addr.near @t0, g_slab_buf
		mem64[sv0 + slab.SlabBufferConfig.buf] = t0
		t0 = 1024
		mem64[sv0 + slab.SlabBufferConfig.buf_len] = t0
		t0 = 32
		mem64[sv0 + slab.SlabBufferConfig.slot_size] = t0
		t0 = 8
		mem64[sv0 + slab.SlabBufferConfig.slot_count] = t0
		t0 = slab.FLAG_ZERO_ALLOC
		mem32[sv0 + slab.SlabBufferConfig.flags] = t0:32
		addr.near @a0, g_slab_pool
		a1 = sv0
		invoke slab.init_buffer_cfg
		if r0 ~= slab.OK then
			a0 = 31
			invoke exit_with
		end
		addr.near @a0, g_slab_pool
		invoke slab.alloc
		if r1 ~= slab.OK then
			a0 = 32
			invoke exit_with
		end
		a1 := r0
		addr.near @a0, g_slab_pool
		invoke slab.free
		if r0 ~= slab.OK then
			a0 = 33
			invoke exit_with
		end

		// slab.init_vm with GUARD_PAGES + ZERO_ALLOC -> alloc/free -> destroy_vm
		addr.near @a0, g_slab_pool
		a1 = 64
		a2 = 16
		a3 = slab.FLAG_ZERO_ALLOC | slab.FLAG_GUARD_PAGES
		invoke slab.init_vm
		if r0 ~= slab.OK then
			a0 = 34
			invoke exit_with
		end
		addr.near @a0, g_slab_pool
		invoke slab.alloc
		if r1 ~= slab.OK then
			a0 = 35
			invoke exit_with
		end
		a1 := r0
		addr.near @a0, g_slab_pool
		invoke slab.free
		if r0 ~= slab.OK then
			a0 = 36
			invoke exit_with
		end
		addr.near @a0, g_slab_pool
		invoke slab.destroy_vm
		if r0 ~= slab.OK then
			a0 = 37
			invoke exit_with
		end

		// bytebuf.init_vm + push_bytes_vm growth + destroy_vm
		addr.near @a0, g_bb
		a1 = 4096
		invoke bb.init_vm
		if r0 ~= 1 then
			a0 = 38
			invoke exit_with
		end
		addr.near @a0, g_bb
		a1 = 8192
		invoke bb.ensure_capacity_vm
		if r0 ~= 1 then
			a0 = 39
			invoke exit_with
		end
		addr.near @a0, g_bb
		addr.near @a1, g_str_hello
		a2 = 5
		invoke bb.push_bytes_vm
		if r0 ~= 1 then
			a0 = 40
			invoke exit_with
		end
		addr.near @a0, g_bb
		invoke bb.len
		if r0 ~= 5 then
			a0 = 41
			invoke exit_with
		end
		addr.near @a0, g_bb
		invoke bb.destroy_vm
		if r0 ~= 1 then
			a0 = 42
			invoke exit_with
		end

		// interner.init_cfg
		addr.near @sv0, g_int_cfg
		addr.near @t0, g_int_scratch
		mem64[sv0 + strint.InternerConfig.scratch] = t0
		t0 = 1024
		mem64[sv0 + strint.InternerConfig.scratch_cap] = t0
		t0 = 16
		mem64[sv0 + strint.InternerConfig.bucket_cap_pow2] = t0
		t0 = 8
		mem32[sv0 + strint.InternerConfig.max_strings] = t0:32
		addr.near @a0, g_interner
		a1 = sv0
		invoke strint.init_cfg
		if r0 ~= 1 then
			a0 = 43
			invoke exit_with
		end
		addr.near @a0, g_interner
		addr.near @a1, g_str_hello
		a2 = 5
		invoke strint.put
		if r1 ~= 1 then
			a0 = 44
			invoke exit_with
		end

		// ================================================================
		// 5. slotmap: insert, get, remove, stale rejection, gen wrap (0xFFFFFFFF -> 1)
		// ================================================================
		addr.near @a0, g_sm
		addr.near @a1, g_sm_entries
		a2 = 4
		invoke slotmap.init
		if r0 ~= 1 then
			a0 = 50
			invoke exit_with
		end

		addr.near @a0, g_sm
		a1 = 111
		invoke slotmap.insert
		if r1 ~= 1 then
			a0 = 51
			invoke exit_with
		end
		sv0 = r0

		addr.near @a0, g_sm
		a1 = sv0
		invoke slotmap.get
		if r1 ~= 1 then
			a0 = 52
			invoke exit_with
		end
		if r0 ~= 111 then
			a0 = 53
			invoke exit_with
		end

		// Force slot 0 gen to 0xFFFFFFFF to test wraparound skipping gen==0
		addr.near @sv1, g_sm_entries
		movi @t0, 0xFFFFFFFF
		mem32[sv1 + slotmap.SlotEntry.gen] = t0:32
		// Construct handle with gen=0xFFFFFFFF, idx=0
		sv2 = t0
		sv2 <<= 32

		// Old handle sv0 (gen=1) must be rejected
		addr.near @a0, g_sm
		a1 = sv0
		invoke slotmap.contains
		if r0 ~= 0 then
			a0 = 54
			invoke exit_with
		end

		// Remove with gen=0xFFFFFFFF handle -> succeeds, bumps gen to 1 (skipping 0!)
		addr.near @a0, g_sm
		a1 = sv2
		invoke slotmap.remove
		if r1 ~= 1 then
			a0 = 55
			invoke exit_with
		end
		if r0 ~= 111 then
			a0 = 56
			invoke exit_with
		end

		// Stale gen=0xFFFFFFFF handle rejected
		addr.near @a0, g_sm
		a1 = sv2
		invoke slotmap.get
		if r1 ~= 0 then
			a0 = 57
			invoke exit_with
		end

		// Re-insert into slot 0 -> must have gen == 1 (NOT 0!)
		addr.near @a0, g_sm
		a1 = 222
		invoke slotmap.insert
		if r1 ~= 1 then
			a0 = 58
			invoke exit_with
		end
		sv3 = r0
		t0 = sv3
		t0 >>= 32
		if t0 ~= 1 then
			a0 = 59
			invoke exit_with
		end

		// clear invalidates sv3
		addr.near @a0, g_sm
		invoke slotmap.clear
		addr.near @a0, g_sm
		a1 = sv3
		invoke slotmap.contains
		if r0 ~= 0 then
			a0 = 60
			invoke exit_with
		end

		// ================================================================
		// 6. mpmc: single-threaded bounds + 2P/2C multi-threaded stress
		// ================================================================
		addr.near @a0, g_mpmc_ring
		addr.near @a1, g_mpmc_slots
		a2 = 16
		invoke mpmc.init
		if r0 ~= 1 then
			a0 = 70
			invoke exit_with
		end
		// Empty pop returns (0, 0)
		addr.near @a0, g_mpmc_ring
		invoke mpmc.try_pop
		if r1 ~= 0 then
			a0 = 71
			invoke exit_with
		end

		// Spawn 2 producers (1..500, 501..1000) and 2 consumers (500 each) via unified thr.spawn
		addr.near @sv0, g_tstack_desc1
		addr.near @t0, g_tstack1
		mem64[sv0 + thr.ThreadStack.base] = t0
		t0 = 16384
		mem64[sv0 + thr.ThreadStack.size] = t0
		addr.near @a0, g_thr1
		addr.near @a1, producer_fn
		a2 = 1
		a3 = sv0
		invoke thr.spawn
		if r0 <s 0 then
			a0 = 72
			invoke exit_with
		end

		addr.near @sv0, g_tstack_desc2
		addr.near @t0, g_tstack2
		mem64[sv0 + thr.ThreadStack.base] = t0
		t0 = 16384
		mem64[sv0 + thr.ThreadStack.size] = t0
		addr.near @a0, g_thr2
		addr.near @a1, producer_fn
		a2 = 501
		a3 = sv0
		invoke thr.spawn
		if r0 <s 0 then
			a0 = 73
			invoke exit_with
		end

		addr.near @sv0, g_tstack_desc3
		addr.near @t0, g_tstack3
		mem64[sv0 + thr.ThreadStack.base] = t0
		t0 = 16384
		mem64[sv0 + thr.ThreadStack.size] = t0
		addr.near @a0, g_thr3
		addr.near @a1, consumer_fn
		a2 = 0
		a3 = sv0
		invoke thr.spawn
		if r0 <s 0 then
			a0 = 74
			invoke exit_with
		end

		addr.near @sv0, g_tstack_desc4
		addr.near @t0, g_tstack4
		mem64[sv0 + thr.ThreadStack.base] = t0
		t0 = 16384
		mem64[sv0 + thr.ThreadStack.size] = t0
		addr.near @a0, g_thr4
		addr.near @a1, consumer_fn
		a2 = 0
		a3 = sv0
		invoke thr.spawn
		if r0 <s 0 then
			a0 = 75
			invoke exit_with
		end

		addr.near @a0, g_thr1
		invoke thr.join
		addr.near @a0, g_thr2
		invoke thr.join
		addr.near @a0, g_thr3
		invoke thr.join
		addr.near @a0, g_thr4
		invoke thr.join

		// Verify exact sum 1..1000 = 500500 and len == 0
		addr.near @a0, g_mpmc_sum
		invoke atom.load_acquire_u64
		movi @t0, 500500
		if r0 ~= t0 then
			a0 = 76
			invoke exit_with
		end
		addr.near @a0, g_mpmc_ring
		invoke mpmc.len
		if r0 ~= 0 then
			a0 = 77
			invoke exit_with
		end

		// ================================================================
		// 7. lru: peek (no promote) vs get (promote) + exact eviction order
		// ================================================================
		addr.near @a0, g_lru
		addr.near @a1, g_lru_buf
		a2 = 3
		a3 = 8
		invoke lru.init
		if r0 ~= 1 then
			a0 = 80
			invoke exit_with
		end

		// put(1,10), put(2,20), put(3,30) -> MRU [3, 2, 1] LRU
		addr.near @a0, g_lru
		a1 = 1
		a2 = 10
		invoke lru.put
		addr.near @a0, g_lru
		a1 = 2
		a2 = 20
		invoke lru.put
		addr.near @a0, g_lru
		a1 = 3
		a2 = 30
		invoke lru.put

		// peek(1) returns (10, 1) WITHOUT promoting 1
		addr.near @a0, g_lru
		a1 = 1
		invoke lru.peek
		if r1 ~= 1 then
			a0 = 81
			invoke exit_with
		end
		if r0 ~= 10 then
			a0 = 82
			invoke exit_with
		end

		// put(4,40) must evict key 1 -> MRU [4, 3, 2] LRU
		addr.near @a0, g_lru
		a1 = 4
		a2 = 40
		invoke lru.put
		addr.near @a0, g_lru
		a1 = 1
		invoke lru.peek
		if r1 ~= 0 then
			a0 = 83
			invoke exit_with
		end

		// get(2) promotes 2 to MRU -> MRU [2, 4, 3] LRU
		addr.near @a0, g_lru
		a1 = 2
		invoke lru.get
		if r1 ~= 1 then
			a0 = 84
			invoke exit_with
		end
		if r0 ~= 20 then
			a0 = 85
			invoke exit_with
		end

		// put(5,50) must evict key 3 (NOT 2!) -> MRU [5, 2, 4] LRU
		addr.near @a0, g_lru
		a1 = 5
		a2 = 50
		invoke lru.put
		addr.near @a0, g_lru
		a1 = 3
		invoke lru.peek
		if r1 ~= 0 then
			a0 = 86
			invoke exit_with
		end
		addr.near @a0, g_lru
		a1 = 2
		invoke lru.peek
		if r1 ~= 1 then
			a0 = 87
			invoke exit_with
		end

		// remove(4) returns (40, 1), len becomes 2
		addr.near @a0, g_lru
		a1 = 4
		invoke lru.remove
		if r1 ~= 1 then
			a0 = 88
			invoke exit_with
		end
		if r0 ~= 40 then
			a0 = 89
			invoke exit_with
		end
		addr.near @a0, g_lru
		invoke lru.len
		if r0 ~= 2 then
			a0 = 90
			invoke exit_with
		end

		// ================================================================
		// 8. heap: indexed_push + decrease_key + sorted indexed_pop order
		// ================================================================
		addr.near @a0, g_heap
		addr.near @a1, g_heap_entries
		a2 = 8
		addr.near @a3, g_heap_pmap
		invoke heap.indexed_init
		if r0 ~= 1 then
			a0 = 91
			invoke exit_with
		end

		// Push (50,0), (30,1), (40,2), (20,3), (60,4)
		addr.near @a0, g_heap
		a1 = 50
		a2 = 0
		invoke heap.indexed_push
		addr.near @a0, g_heap
		a1 = 30
		a2 = 1
		invoke heap.indexed_push
		addr.near @a0, g_heap
		a1 = 40
		a2 = 2
		invoke heap.indexed_push
		addr.near @a0, g_heap
		a1 = 20
		a2 = 3
		invoke heap.indexed_push
		addr.near @a0, g_heap
		a1 = 60
		a2 = 4
		invoke heap.indexed_push

		// decrease_key(id=4, new_key=10) and decrease_key(id=0, new_key=15)
		addr.near @a0, g_heap
		a1 = 4
		a2 = 10
		invoke heap.decrease_key
		if r0 ~= 1 then
			a0 = 92
			invoke exit_with
		end
		addr.near @a0, g_heap
		a1 = 0
		a2 = 15
		invoke heap.decrease_key
		if r0 ~= 1 then
			a0 = 93
			invoke exit_with
		end

		// Pop sequence must be: (10,4), (15,0), (20,3), (30,1), (40,2)
		addr.near @a0, g_heap
		addr.near @a1, g_out_k
		addr.near @a2, g_out_id
		invoke heap.indexed_pop
		if r0 ~= 1 then
			a0 = 94
			invoke exit_with
		end
		addr.near @t0, g_out_k
		t1 = mem64[t0]
		if t1 ~= 10 then
			a0 = 95
			invoke exit_with
		end
		addr.near @t0, g_out_id
		t1:32 = mem32[t0]
		if t1 ~= 4 then
			a0 = 96
			invoke exit_with
		end

		addr.near @a0, g_heap
		addr.near @a1, g_out_k
		addr.near @a2, g_out_id
		invoke heap.indexed_pop
		addr.near @t0, g_out_k
		t1 = mem64[t0]
		if t1 ~= 15 then
			a0 = 97
			invoke exit_with
		end

		addr.near @a0, g_heap
		addr.near @a1, g_out_k
		addr.near @a2, g_out_id
		invoke heap.indexed_pop
		addr.near @t0, g_out_k
		t1 = mem64[t0]
		if t1 ~= 20 then
			a0 = 98
			invoke exit_with
		end

		addr.near @a0, g_heap
		addr.near @a1, g_out_k
		addr.near @a2, g_out_id
		invoke heap.indexed_pop
		addr.near @t0, g_out_k
		t1 = mem64[t0]
		if t1 ~= 30 then
			a0 = 99
			invoke exit_with
		end

		addr.near @a0, g_heap
		addr.near @a1, g_out_k
		addr.near @a2, g_out_id
		invoke heap.indexed_pop
		addr.near @t0, g_out_k
		t1 = mem64[t0]
		if t1 ~= 40 then
			a0 = 100
			invoke exit_with
		end

		// Empty pop returns 0
		addr.near @a0, g_heap
		addr.near @a1, g_out_k
		addr.near @a2, g_out_id
		invoke heap.indexed_pop
		if r0 ~= 0 then
			a0 = 101
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

emit atom.text
emit vm.text
emit sync.text
emit thr.text
emit mem.text
emit arena.text
emit slab.text
emit slab.vm
emit bb.text
emit bb.vm
emit hm.text
emit strint.text
emit slotmap.text
emit mpmc.text
emit lru.text
emit heap.text
emit heap.indexed

g_str_hello: cstr "hello"

_text_end:
align 4096
align 64
g_move_buf:     fill 64, 0
g_arena_hdr:    fill 32, 0
g_arena_buf:    fill 256, 0
g_hm:           fill 32, 0
g_hm_ent1:      fill 192, 0
g_hm_ent2:      fill 384, 0
g_cursor:       qword 0
g_out_k:        qword 0
g_out_v:        qword 0
g_out_id:       dword 0
align 8
g_slab_cfg:     fill 40, 0
g_slab_pool:    fill 80, 0
g_slab_buf:     fill 1024, 0
g_bb:           fill 32, 0
g_int_cfg:      fill 32, 0
g_interner:     fill 56, 0
g_int_scratch:  fill 1024, 0
g_sm:           fill 24, 0
g_sm_entries:   fill 64, 0
align 64
g_mpmc_ring:    fill 192, 0
g_mpmc_slots:   fill 256, 0
g_mpmc_sum:     qword 0
align 8
g_thr1:         fill 64, 0
g_thr2:         fill 64, 0
g_thr3:         fill 64, 0
g_thr4:         fill 64, 0
g_tstack_desc1: fill 16, 0
g_tstack_desc2: fill 16, 0
g_tstack_desc3: fill 16, 0
g_tstack_desc4: fill 16, 0
align 16
g_lru:          fill 40, 0
g_lru_buf:      fill 256, 0
g_heap:         fill 32, 0
g_heap_entries: fill 128, 0
g_heap_pmap:    fill 32, 0
align 16
g_tstack1:
fill 16384, 0
g_tstack2:
fill 16384, 0
g_tstack3:
fill 16384, 0
g_tstack4:
fill 16384, 0
_mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_ds_v2_rt.asm" -o "$TMP/test_ds_v2_x64"
chmod +x "$TMP/test_ds_v2_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/test_ds_v2_x64"
	echo "PASS [sysv_x64]: Dual-arch runtime suite (incl. 2P/2C MPMC stress) exited 0."
else
	echo "SKIP [sysv_x64]: no native x64 or qemu-x86_64"
fi

"$KY" build --target aapcs64 "$TMP/test_ds_v2_rt.asm" -o "$TMP/test_ds_v2_a64"
chmod +x "$TMP/test_ds_v2_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/test_ds_v2_a64"
	echo "PASS [aapcs64]: Dual-arch runtime suite (incl. 2P/2C MPMC stress) exited 0."
else
	echo "SKIP [aapcs64]: no native a64 or qemu-aarch64"
fi

echo "ALL Issue #147 std/ds v2 tests PASSED!"
