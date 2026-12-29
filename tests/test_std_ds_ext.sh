#!/usr/bin/env bash
# Dual-arch verification suite for std/ds/bitset.hydro, std/ds/freelist.hydro, std/ds/heap.hydro (Issue #106)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"

TMP="$(mktemp -d /tmp/opencode/test_std_ds_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Purity ==="
for mod in bitset freelist heap; do
	cat > "$TMP/import_${mod}.asm" <<EOF
import "std/ds/${mod}.hydro" as dsmod
EOF
	for target in sysv_x64 aapcs64 darwin_a64; do
		"$KY" build --target "$target" "$TMP/import_${mod}.asm" -o "$TMP/imp_${mod}_${target}.bin"
		sz=$(wc -c < "$TMP/imp_${mod}_${target}.bin")
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: import-only std/ds/${mod}.hydro emitted $sz bytes on $target (expected 0)"
			exit 1
		fi
	done
	if grep -vE '^[[:space:]]*//' "$ROOT/std/ds/${mod}.hydro" | grep -qE '\b(svc|syscall|sys_trap|import)\b'; then
		echo "FAIL: std/ds/${mod}.hydro must have 0 imports and 0 svc/syscall/sys_trap (Layer 1 freestanding)"
		exit 1
	fi
done
echo "PASS: Import-only emits 0 bytes on sysv_x64, aapcs64, darwin_a64; Layer 1 purity verified."

echo "=== 2. Multi-Target Pin-Safe Contract, Lint, Format & --no-simd Check ==="
cat > "$TMP/check_ds_ext.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28
import "std/ds/bitset.hydro" as bs
import "std/ds/freelist.hydro" as fl
import "std/ds/heap.hydro" as hp

org 0x400000

emit bs.text
emit fl.text
emit hp.text
EOF

set +e
OUT=$("$KY" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_ds_ext.asm" 2>&1)
RC=$?
set -e
if [ "$RC" -ne 0 ]; then
	printf '%s\n' "$OUT"
	echo "FAIL: sapphire check exited with status $RC"
	exit 1
fi
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
	printf '%s\n' "$OUT"
	echo "FAIL: sapphire check reported VIOLATED or UNPROVEN"
	exit 1
fi
# 10 (bitset) + 7 (freelist including helpers) + 7 (heap) = 24 per target -> 72 across 3 targets
ZERO_CNT=$(printf '%s\n' "$OUT" | grep -c "24 proven, 0 violated, 0 unproven, 0 findings" || true)
if [ "$ZERO_CNT" -ne 3 ]; then
	printf '%s\n' "$OUT"
	echo "FAIL: expected 3 targets with '24 proven, 0 violated, 0 unproven, 0 findings' (got $ZERO_CNT)"
	exit 1
fi
for mod_f in std/ds/bitset.hydro std/ds/freelist.hydro std/ds/heap.hydro; do
	"$KY" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$mod_f" > "$TMP/lint.out" 2>&1 || {
		cat "$TMP/lint.out"
		echo "FAIL: direct lint/fmt/pin-safe check failed for $mod_f"
		exit 1
	}
done
echo "PASS: sapphire check (sysv_x64, aapcs64, darwin_a64, --no-simd, --contracts --lint --fmt, pin-safe) -> 72 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 3. Build & Run Dual-Arch Freestanding W^X ELF64 Runtime Suite ==="
cat > "$TMP/test_ds_ext.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/ds/bitset.hydro" as bs
import "std/ds/freelist.hydro" as fl
import "std/ds/heap.hydro" as hp

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit bs.text
emit fl.text
emit hp.text

contract sys_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract expect_eq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract _start
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
	stack_max 512
	noreturn
end

align 16
sys_exit:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

// expect_eq(arg0=got, arg1=want, arg2=fail_code)
expect_eq:
	do
		let got @ abi.arg0, want @ abi.arg1, code @ abi.arg2
		if got ~= want then
			got = code
			tail_invoke sys_exit
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			// ========================================================
			// Part A: Bitset (exit codes 10..39)
			// ========================================================
			// Null checks
			a0 = 0
			addr.near @a1, bs_words
			a2 = 200
			invoke bs.init
			a0 := r0
			a1 = 0
			a2 = 10
			invoke expect_eq

			addr.near @a0, bs_hdr
			a1 = 0
			a2 = 200
			invoke bs.init
			a0 := r0
			a1 = 0
			a2 = 11
			invoke expect_eq

			// Poison backing words before init(200 bits -> 4 words)
			addr.near @p0, bs_words
			p1 = -1
			mem64[p0] = p1
			mem64[p0 + 8] = p1
			mem64[p0 + 16] = p1
			mem64[p0 + 24] = p1

			addr.near @p1, bs_hdr
			a0 = p1
			a1 = p0
			a2 = 200
			invoke bs.init
			a0 := r0
			a1 = 1
			a2 = 12
			invoke expect_eq

			// Verify word_count == 4, count_set == 0, words zeroed
			a0 = mem64[p1 + bs.Bitset.word_count]
			a1 = 4
			a2 = 13
			invoke expect_eq

			a0 = p1
			invoke bs.popcount
			a0 := r0
			a1 = 0
			a2 = 14
			invoke expect_eq

			a0 = mem64[p0 + 24]
			a1 = 0
			a2 = 15
			invoke expect_eq

			// find_next_set on empty bitset -> -1
			a0 = p1
			a1 = 0
			invoke bs.find_next_set
			a0 := r0
			a1 = -1
			a2 = 16
			invoke expect_eq

			// set/test/clear across word boundaries (0, 63, 64, 199)
			a0 = p1
			a1 = 5
			invoke bs.set
			a0 := r0
			a1 = 0
			a2 = 17
			invoke expect_eq

			a0 = p1
			a1 = 5
			invoke bs.set
			a0 := r0
			a1 = 1
			a2 = 18
			invoke expect_eq

			a0 = p1
			a1 = 190
			invoke bs.set
			a0 := r0
			a1 = 0
			a2 = 19
			invoke expect_eq

			// find_next_set skips zero words
			a0 = p1
			a1 = 0
			invoke bs.find_next_set
			a0 := r0
			a1 = 5
			a2 = 20
			invoke expect_eq

			a0 = p1
			a1 = 6
			invoke bs.find_next_set
			a0 := r0
			a1 = 190
			a2 = 21
			invoke expect_eq

			a0 = p1
			a1 = 191
			invoke bs.find_next_set
			a0 := r0
			a1 = -1
			a2 = 22
			invoke expect_eq

			// Out-of-bounds safety
			a0 = p1
			a1 = 200
			invoke bs.test
			a0 := r0
			a1 = 0
			a2 = 23
			invoke expect_eq

			a0 = p1
			a1 = 200
			invoke bs.set
			a0 := r0
			a1 = 0
			a2 = 24
			invoke expect_eq

			a0 = p1
			invoke bs.popcount
			a0 := r0
			a1 = 2
			a2 = 25
			invoke expect_eq

			a0 = p1
			a1 = 5
			invoke bs.clear
			a0 := r0
			a1 = 1
			a2 = 26
			invoke expect_eq

			a0 = p1
			a1 = 5
			invoke bs.clear
			a0 := r0
			a1 = 0
			a2 = 27
			invoke expect_eq

			a0 = p1
			invoke bs.clear_all
			a0 = p1
			invoke bs.popcount
			a0 := r0
			a1 = 0
			a2 = 28
			invoke expect_eq

			// alloc_first_zero exhaustion (0..199, then -1)
			p2 = 0
			while p2 <u 200 do
				a0 = p1
				invoke bs.alloc_first_zero
				a0 := r0
				a1 = p2
				a2 = 29
				invoke expect_eq
				p2 += 1
			end

			a0 = p1
			invoke bs.alloc_first_zero
			a0 := r0
			a1 = -1
			a2 = 30
			invoke expect_eq

			a0 = p1
			invoke bs.popcount
			a0 := r0
			a1 = 200
			a2 = 31
			invoke expect_eq

			// free_run + cross-word alloc_run (bits 60..70)
			a0 = p1
			a1 = 60
			a2 = 11
			invoke bs.free_run

			a0 = p1
			invoke bs.popcount
			a0 := r0
			a1 = 189
			a2 = 32
			invoke expect_eq

			a0 = p1
			a1 = 0
			invoke bs.alloc_run
			a0 := r0
			a1 = -1
			a2 = 33
			invoke expect_eq

			a0 = p1
			a1 = 12
			invoke bs.alloc_run
			a0 := r0
			a1 = -1
			a2 = 34
			invoke expect_eq

			a0 = p1
			a1 = 11
			invoke bs.alloc_run
			a0 := r0
			a1 = 60
			a2 = 35
			invoke expect_eq

			a0 = p1
			invoke bs.popcount
			a0 := r0
			a1 = 200
			a2 = 36
			invoke expect_eq

			// Clamped free_run past end (195..199 = 5 bits) + alloc_run(5)
			a0 = p1
			a1 = 195
			a2 = 50
			invoke bs.free_run

			a0 = p1
			invoke bs.popcount
			a0 := r0
			a1 = 195
			a2 = 37
			invoke expect_eq

			a0 = p1
			a1 = 6
			invoke bs.alloc_run
			a0 := r0
			a1 = -1
			a2 = 38
			invoke expect_eq

			a0 = p1
			a1 = 5
			invoke bs.alloc_run
			a0 := r0
			a1 = 195
			a2 = 39
			invoke expect_eq

			// Multi-word alloc_run spanning 3 words (bits 11..140)
			a0 = p1
			invoke bs.clear_all
			a0 = p1
			a1 = 10
			invoke bs.set
			a0 = p1
			a1 = 130
			invoke bs.alloc_run
			a0 := r0
			a1 = 11
			a2 = 40
			invoke expect_eq
			a0 = p1
			a1 = 140
			invoke bs.test
			a0 := r0
			a1 = 1
			a2 = 41
			invoke expect_eq
			a0 = p1
			a1 = 141
			invoke bs.test
			a0 := r0
			a1 = 0
			a2 = 42
			invoke expect_eq

			// ========================================================
			// Part B: FreeList (exit codes 45..74)
			// ========================================================
			addr.near @p0, fl_hdr
			addr.near @p1, fl_extents
			a0 = p0
			a1 = p1
			a2 = 8
			invoke fl.init

			a0 = p0
			invoke fl.available
			a0 := r0
			a1 = 0
			a2 = 45
			invoke expect_eq

			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 0
			a2 = 46
			invoke expect_eq

			// Overflow & zero-size free rejection
			a0 = p0
			a1 = 0x1000
			a2 = 0
			invoke fl.free
			a0 := r0
			a1 = 0
			a2 = 47
			invoke expect_eq

			a0 = p0
			movi @a1, 0xfffffffffffffff7
			a2 = 32
			invoke fl.free
			a0 := r0
			a1 = 0
			a2 = 48
			invoke expect_eq

			// Initial region [0x1000, 0x101000)
			a0 = p0
			movi @a1, 0x1000
			movi @a2, 0x100000
			invoke fl.free
			a0 := r0
			a1 = 1
			a2 = 49
			invoke expect_eq

			// Overlap rejection
			a0 = p0
			movi @a1, 0x2000
			movi @a2, 0x1000
			invoke fl.free
			a0 := r0
			a1 = 0
			a2 = 50
			invoke expect_eq

			a0 = p0
			movi @a1, 0x500
			movi @a2, 0x1000
			invoke fl.free
			a0 := r0
			a1 = 0
			a2 = 51
			invoke expect_eq

			// Aligned alloc (align=65536) splits into 2 extents
			a0 = p0
			movi @a1, 0x1000
			movi @a2, 0x10000
			a3 = 0
			invoke fl.alloc
			p2 := r0
			p3 := r1
			a0 = p3
			a1 = 1
			a2 = 52
			invoke expect_eq
			a0 = p2
			movi @a1, 0x10000
			a2 = 53
			invoke expect_eq

			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 2
			a2 = 54
			invoke expect_eq

			// Non-power-of-two align rejected
			a0 = p0
			a1 = 64
			a2 = 3
			a3 = 0
			invoke fl.alloc
			a0 := r1
			a1 = 0
			a2 = 55
			invoke expect_eq

			// max_addr (< 4 GiB DMA limit) constraint
			a0 = p0
			a1 = p1
			a2 = 8
			invoke fl.init

			a0 = p0
			movi @a1, 0x200000000
			movi @a2, 0x100000
			invoke fl.free
			a0 := r0
			a1 = 1
			a2 = 56
			invoke expect_eq

			a0 = p0
			movi @a1, 0x1000
			movi @a2, 0x1000
			movi @a3, 0x100000000
			invoke fl.alloc
			a0 := r1
			a1 = 0
			a2 = 57
			invoke expect_eq

			a0 = p0
			movi @a1, 0x1000
			movi @a2, 0x1000
			a3 = 0
			invoke fl.alloc
			p2 := r0
			p3 := r1
			a0 = p3
			a1 = 1
			a2 = 58
			invoke expect_eq
			a0 = p2
			movi @a1, 0x200000000
			a2 = 59
			invoke expect_eq

			// Fragmentation + 3-way coalescing (left, right, bridge-both)
			a0 = p0
			a1 = p1
			a2 = 8
			invoke fl.init

			a0 = p0
			movi @a1, 0x1000
			movi @a2, 0x1000
			invoke fl.free
			a0 = p0
			movi @a1, 0x3000
			movi @a2, 0x1000
			invoke fl.free
			a0 = p0
			movi @a1, 0x5000
			movi @a2, 0x1000
			invoke fl.free
			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 3
			a2 = 60
			invoke expect_eq

			// Right-coalesce [0x2800, 0x3000) with [0x3000, 0x4000)
			a0 = p0
			movi @a1, 0x2800
			movi @a2, 0x800
			invoke fl.free
			a0 := r0
			a1 = 1
			a2 = 61
			invoke expect_eq
			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 3
			a2 = 62
			invoke expect_eq

			// Left-coalesce [0x2000, 0x2400) with [0x1000, 0x2000)
			a0 = p0
			movi @a1, 0x2000
			movi @a2, 0x400
			invoke fl.free
			a0 := r0
			a1 = 1
			a2 = 63
			invoke expect_eq
			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 3
			a2 = 64
			invoke expect_eq

			// 3-way bridge [0x2400, 0x2800) joins [0x1000, 0x2400) & [0x2800, 0x4000)
			a0 = p0
			movi @a1, 0x2400
			movi @a2, 0x400
			invoke fl.free
			a0 := r0
			a1 = 1
			a2 = 65
			invoke expect_eq
			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 2
			a2 = 66
			invoke expect_eq

			// Bridge second gap [0x4000, 0x5000) -> single [0x1000, 0x6000)
			a0 = p0
			movi @a1, 0x4000
			movi @a2, 0x1000
			invoke fl.free
			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 1
			a2 = 67
			invoke expect_eq
			a0 = p0
			invoke fl.available
			a0 := r0
			movi @a1, 0x5000
			a2 = 68
			invoke expect_eq

			// Exact-fit alloc drains entire list
			a0 = p0
			movi @a1, 0x5000
			movi @a2, 0x1000
			a3 = 0
			invoke fl.alloc
			p2 := r0
			p3 := r1
			a0 = p3
			a1 = 1
			a2 = 69
			invoke expect_eq
			a0 = p2
			movi @a1, 0x1000
			a2 = 70
			invoke expect_eq
			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 0
			a2 = 71
			invoke expect_eq

			// Cap exhaustion rollback (cap=1, middle split must fail without mutating state)
			a0 = p0
			a1 = p1
			a2 = 1
			invoke fl.init

			a0 = p0
			movi @a1, 0x1000
			movi @a2, 0x20000
			invoke fl.free

			a0 = p0
			movi @a1, 0x1000
			movi @a2, 0x10000
			a3 = 0
			invoke fl.alloc
			a0 := r1
			a1 = 0
			a2 = 72
			invoke expect_eq

			a0 = p0
			invoke fl.available
			a0 := r0
			movi @a1, 0x20000
			a2 = 73
			invoke expect_eq

			a0 = p0
			invoke fl.extent_count
			a0 := r0
			a1 = 1
			a2 = 74
			invoke expect_eq

			// ========================================================
			// Part C: Binary MinHeap (exit codes 75..99)
			// ========================================================
			addr.near @p0, hp_hdr
			addr.near @p1, hp_items
			addr.near @p4, hp_out

			a0 = p0
			a1 = p1
			a2 = 16
			invoke hp.init

			a0 = p0
			invoke hp.is_empty
			a0 := r0
			a1 = 1
			a2 = 75
			invoke expect_eq

			a0 = p0
			a1 = p4
			invoke hp.peek
			a0 := r0
			a1 = 0
			a2 = 76
			invoke expect_eq

			a0 = p0
			a1 = p4
			invoke hp.pop
			a0 := r0
			a1 = 0
			a2 = 77
			invoke expect_eq

			// Push unsorted + duplicate keys
			a0 = p0
			a1 = 50
			a2 = 500
			invoke hp.push
			a0 = p0
			a1 = 10
			a2 = 100
			invoke hp.push
			a0 = p0
			a1 = 30
			a2 = 300
			invoke hp.push
			a0 = p0
			a1 = 10
			a2 = 101
			invoke hp.push
			a0 = p0
			a1 = 20
			a2 = 200
			invoke hp.push
			a0 = p0
			a1 = 5
			a2 = 50
			invoke hp.push
			a0 = p0
			a1 = 40
			a2 = 400
			invoke hp.push
			a0 = p0
			a1 = 5
			a2 = 51
			invoke hp.push

			a0 = p0
			invoke hp.len
			a0 := r0
			a1 = 8
			a2 = 78
			invoke expect_eq

			a0 = p0
			a1 = p4
			invoke hp.peek
			a0 := r0
			a1 = 1
			a2 = 79
			invoke expect_eq
			a0 = mem64[p4 + hp.HeapItem.key]
			a1 = 5
			a2 = 80
			invoke expect_eq

			// Pop all 8, verify sorted order & sum of values == 1702
			p2 = 0
			p3 = 0
			while p2 <u 8 do
				a0 = p0
				a1 = p4
				invoke hp.pop
				a0 := r0
				a1 = 1
				a2 = 81
				invoke expect_eq
				a0 = mem64[p4 + hp.HeapItem.value]
				p3 += a0
				a0 = mem64[p4 + hp.HeapItem.key]
				if p2 == 0 then
					a1 = 5
				elseif p2 == 1 then
					a1 = 5
				elseif p2 == 2 then
					a1 = 10
				elseif p2 == 3 then
					a1 = 10
				elseif p2 == 4 then
					a1 = 20
				elseif p2 == 5 then
					a1 = 30
				elseif p2 == 6 then
					a1 = 40
				else
					a1 = 50
				end
				a2 = 82
				invoke expect_eq
				p2 += 1
			end

			a0 = p3
			a1 = 1702
			a2 = 83
			invoke expect_eq

			a0 = p0
			invoke hp.is_empty
			a0 := r0
			a1 = 1
			a2 = 84
			invoke expect_eq

			// Full capacity check (cap=3)
			a0 = p0
			a1 = p1
			a2 = 3
			invoke hp.init
			a0 = p0
			a1 = 3
			a2 = 30
			invoke hp.push
			a0 = p0
			a1 = 1
			a2 = 10
			invoke hp.push
			a0 = p0
			a1 = 2
			a2 = 20
			invoke hp.push
			a0 = p0
			a1 = 0
			a2 = 0
			invoke hp.push
			a0 := r0
			a1 = 0
			a2 = 85
			invoke expect_eq

			// remove_at: middle sift-up, root sift-down, last element, OOB
			a0 = p0
			a1 = p1
			a2 = 16
			invoke hp.init

			// Push [10, 100, 20, 110, 120, 25, 30]
			a0 = p0
			a1 = 10
			a2 = 1
			invoke hp.push
			a0 = p0
			a1 = 100
			a2 = 2
			invoke hp.push
			a0 = p0
			a1 = 20
			a2 = 3
			invoke hp.push
			a0 = p0
			a1 = 110
			a2 = 4
			invoke hp.push
			a0 = p0
			a1 = 120
			a2 = 5
			invoke hp.push
			a0 = p0
			a1 = 25
			a2 = 6
			invoke hp.push
			a0 = p0
			a1 = 30
			a2 = 7
			invoke hp.push

			// Remove idx 3 (110) -> swaps last (30) into idx 3, forces sift-up past 100!
			a0 = p0
			a1 = 3
			a2 = p4
			invoke hp.remove_at
			a0 := r0
			a1 = 1
			a2 = 86
			invoke expect_eq
			a0 = mem64[p4 + hp.HeapItem.key]
			a1 = 110
			a2 = 87
			invoke expect_eq

			// Remove idx 0 (root 10) -> forces sift-down
			a0 = p0
			a1 = 0
			a2 = p4
			invoke hp.remove_at
			a0 := r0
			a1 = 1
			a2 = 88
			invoke expect_eq
			a0 = mem64[p4 + hp.HeapItem.key]
			a1 = 10
			a2 = 89
			invoke expect_eq

			// Remove last element (idx 4)
			a0 = p0
			a1 = 4
			a2 = p4
			invoke hp.remove_at
			a0 := r0
			a1 = 1
			a2 = 90
			invoke expect_eq

			// OOB remove_at(4) -> 0
			a0 = p0
			a1 = 4
			a2 = p4
			invoke hp.remove_at
			a0 := r0
			a1 = 0
			a2 = 91
			invoke expect_eq

			// Pop remaining 4 and verify non-decreasing order
			p2 = 0
			p3 = 0
			while p2 <u 4 do
				a0 = p0
				a1 = p4
				invoke hp.pop
				a0 := r0
				a1 = 1
				a2 = 92
				invoke expect_eq
				a0 = mem64[p4 + hp.HeapItem.key]
				if a0 <u p3 then
					a0 = 93
					invoke sys_exit
				end
				p3 = a0
				p2 += 1
			end

			a0 = p0
			invoke hp.is_empty
			a0 := r0
			a1 = 1
			a2 = 94
			invoke expect_eq

			a0 = 0
			invoke sys_exit
		end
	end

text_end:
region bss, nobits, align=0x1000
bs_hdr:
	reserve u8[32]
bs_words:
	reserve u8[64]
fl_hdr:
	reserve u8[32]
fl_extents:
	reserve u8[128]
hp_hdr:
	reserve u8[24]
hp_items:
	reserve u8[256]
hp_out:
	reserve u8[16]
end
emit bss
mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_ds_ext.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/test_x64"
	echo "PASS: sysv_x64 runtime suite exited 0."
else
	echo "SKIP: sysv_x64 execution unavailable on this host."
fi

"$KY" build --target aapcs64 "$TMP/test_ds_ext.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/test_a64"
	echo "PASS: aapcs64 runtime suite exited 0."
else
	echo "SKIP: aapcs64 execution unavailable on this host."
fi

echo "ALL std/ds ext (bitset, freelist, heap) TESTS PASSED."
