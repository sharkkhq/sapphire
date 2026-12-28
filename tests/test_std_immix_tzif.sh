#!/usr/bin/env bash
# tests/test_std_immix_tzif.sh — Upstream Milestone U3 verification:
#   - 0-byte import & Layer-1 purity across all 6 ABIs for std/alloc/immix.hydro & std/time/tzif.hydro
#   - 6-ABI contract, std-pin, pin-safe, lint & fmt checks (0 findings)
#   - ./hydro check importing std/alloc/immix.hydro & std/time/tzif.hydro
#   - Dual-arch (aapcs64 + sysv_x64) runtime tests:
#     * Immix: init, add_chunk alignment carving, alloc 16B alignment & overflow guards,
#       block_of, mark_lines multi-line & clamping, Minor GC classify_used (free/recyc/full),
#       fragmentation hole-filling via block_next_span, Major GC reset_all_marks + rebuild_all
#     * TZif: real /usr/share/zoneinfo/America/New_York (winter EST -18000 / summer EDT -14400
#       + far-future POSIX TZ footer 2050 EST/EDT), Asia/Tokyo (+32400 JST), UTC (0 UTC),
#       plus strict rejection of corrupt/truncated TZif inputs
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
IMMIX_MOD="std/alloc/immix.hydro"
TZIF_MOD="std/time/tzif.hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_immix_tzif.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer-1 Purity across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/alloc/immix.hydro" as immix
import "std/time/tzif.hydro" as tzif
EOF
for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
for mod in "$IMMIX_MOD" "$TZIF_MOD"; do
	if grep -qE '^\s*(syscall|svc|sys_trap)\b' "$ROOT/$mod"; then
		echo "FAIL: $mod contains OS syscall/svc/sys_trap"
		exit 1
	fi
	if grep -qE 'import\s+"[^"]*os/' "$ROOT/$mod"; then
		echo "FAIL: $mod imports Layer 2 OS module"
		exit 1
	fi
done
echo "PASS: 0-byte import on all 6 ABIs; Layer 1 pure."

echo "=== 2. 6-ABI Check (--check-unemitted --std-pin --pin-safe --lint --fmt) ==="
for mod in "$IMMIX_MOD" "$TZIF_MOD"; do
	out=$("$KY" check --target "$ALL_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$mod" 2>&1)
	for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
		summary=$(printf '%s\n' "$out" | awk -v t="# target: $tgt" '
			$0 == t { in_t = 1; next }
			/^# target: / { in_t = 0 }
			in_t && /^# check summary:/ { print }
		')
		if ! printf '%s\n' "$summary" | grep -q '0 violated, 0 unproven, 0 findings'; then
			echo "FAIL [$mod][$tgt]: $summary"
			printf '%s\n' "$out"
			exit 1
		fi
		echo "PASS [$mod][$tgt]: $summary"
	done
done

echo "=== 3. Hydro FFI Check ==="
cat > "$TMP/hydro_imp.hydro" <<'EOF'
import "std/alloc/immix.hydro" as immix
import "std/time/tzif.hydro" as tzif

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

echo "=== 4. Generate Real & Corrupt TZif Test Vectors ==="
python3 - "$TMP" <<'PYEOF'
import os, struct, sys

tmp = sys.argv[1]

# Copy real zoneinfo files
for name, path in [
    ("ny.tzif", "/usr/share/zoneinfo/America/New_York"),
    ("tokyo.tzif", "/usr/share/zoneinfo/Asia/Tokyo"),
    ("utc.tzif", "/usr/share/zoneinfo/UTC"),
]:
    with open(path, "rb") as f:
        data = f.read()
    with open(os.path.join(tmp, name), "wb") as f:
        f.write(data)

# Corrupt 1: bad magic
with open(os.path.join(tmp, "bad_magic.tzif"), "wb") as f:
    f.write(b"BAD!\x00" + b"\x00" * 50)

# Corrupt 2: valid v1 header but typecnt == 0
hdr_zero_type = b"TZif\x00" + b"\x00" * 15 + struct.pack(">6I", 0, 0, 0, 0, 0, 4) + b"UTC\x00"
with open(os.path.join(tmp, "bad_typecnt0.tzif"), "wb") as f:
    f.write(hdr_zero_type)

# Corrupt 3: v1 with t_indices[0] = 5 >= typecnt (1)
hdr_bad_idx = b"TZif\x00" + b"\x00" * 15 + struct.pack(">6I", 0, 0, 0, 1, 1, 4)
body_bad_idx = struct.pack(">i", 1000) + bytes([5]) + struct.pack(">iBB", 0, 0, 0) + b"UTC\x00"
with open(os.path.join(tmp, "bad_tidx.tzif"), "wb") as f:
    f.write(hdr_bad_idx + body_bad_idx)

# Corrupt 4: v1 with ttinfo[0].abbr_idx = 9 >= charcnt (4)
hdr_bad_abbr = b"TZif\x00" + b"\x00" * 15 + struct.pack(">6I", 0, 0, 0, 0, 1, 4)
body_bad_abbr = struct.pack(">iBB", 0, 0, 9) + b"UTC\x00"
with open(os.path.join(tmp, "bad_abbr.tzif"), "wb") as f:
    f.write(hdr_bad_abbr + body_bad_abbr)
PYEOF

NY_LEN=$(wc -c < "$TMP/ny.tzif")
TOKYO_LEN=$(wc -c < "$TMP/tokyo.tzif")
UTC_LEN=$(wc -c < "$TMP/utc.tzif")
BAD_MAGIC_LEN=$(wc -c < "$TMP/bad_magic.tzif")
BAD_TYPE0_LEN=$(wc -c < "$TMP/bad_typecnt0.tzif")
BAD_TIDX_LEN=$(wc -c < "$TMP/bad_tidx.tzif")
BAD_ABBR_LEN=$(wc -c < "$TMP/bad_abbr.tzif")

echo "=== 5. Dual-Arch Linux Runtime Test (aapcs64 + sysv_x64) ==="
cat > "$TMP/test_rt.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/alloc/immix.hydro" as immix
import "std/time/date.hydro" as date
import "std/time/tzif.hydro" as tzif

VADDR = 0x400000
org VADDR

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

NY_LEN        = ${NY_LEN}
TOKYO_LEN     = ${TOKYO_LEN}
UTC_LEN       = ${UTC_LEN}
BAD_MAGIC_LEN = ${BAD_MAGIC_LEN}
BAD_TYPE0_LEN = ${BAD_TYPE0_LEN}
BAD_TIDX_LEN  = ${BAD_TIDX_LEN}
BAD_ABBR_LEN  = ${BAD_ABBR_LEN}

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

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let heap @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, blk @ abi.s3, info @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		// =====================================================================
		// PART A: Immix Mark-Region Allocator Tests
		// =====================================================================
		addr @heap, g_heap
		a0 := heap
		invoke immix.init

		// 1. add_chunk rejects < 32768 bytes
		a0 := heap
		addr @a1, g_chunk
		movi @a2, 32767
		invoke immix.add_chunk
		if r0 ~= 0 then
			a0 = 1
			invoke exit_with
		end

		// 2. add_chunk with unaligned pointer (g_chunk + 123) and 4*32768 bytes carves 3 aligned blocks
		a0 := heap
		addr @a1, g_chunk
		a1 += 123
		movi @a2, 131072
		invoke immix.add_chunk
		if r0 ~= 3 then
			a0 = 2
			invoke exit_with
		end
		t0 = mem32[heap + immix.ImmixHeap.total_blocks]
		if t0 ~= 3 then
			a0 = 3
			invoke exit_with
		end

		// 3. Verify all 3 blocks on free_head are naturally 32 KiB aligned
		blk = mem64[heap + immix.ImmixHeap.free_head]
		t1 = 0
		while blk ~= 0 do
			movi @t0, immix.BLOCK_MASK
			t0 &= blk
			if t0 ~= 0 then
				a0 = 4
				invoke exit_with
			end
			t1 += 1
			blk = mem64[blk + immix.ImmixBlock.list_next]
		end
		if t1 ~= 3 then
			a0 = 5
			invoke exit_with
		end

		// 4. Reject oversized (> 32640) and u64-overflow allocations
		a0 := heap
		movi @a1, 32641
		invoke immix.alloc
		if r0 ~= 0 then
			a0 = 6
			invoke exit_with
		end
		a0 := heap
		a1 = -1
		invoke immix.alloc
		if r0 ~= 0 then
			a0 = 7
			invoke exit_with
		end

		// 5. Allocate objects: verify 16B alignment, block_of, and >= blk + 128
		a0 := heap
		a1 = 24
		invoke immix.alloc
		if r0 == 0 then
			a0 = 8
			invoke exit_with
		end
		p1 := r0
		t0 = p1
		t0 &= 15
		if t0 ~= 0 then
			a0 = 9
			invoke exit_with
		end
		a0 := p1
		invoke immix.block_of
		blk := r0
		t0 = p1
		t0 -= blk
		if t0 ~= 128 then
			a0 = 10
			invoke exit_with
		end

		// Allocate p2 (200 bytes -> 208 aligned) in same block
		a0 := heap
		a1 = 200
		invoke immix.alloc
		if r0 == 0 then
			a0 = 11
			invoke exit_with
		end
		p2 := r0
		t0 = p2
		t0 &= 15
		if t0 ~= 0 then
			a0 = 12
			invoke exit_with
		end
		t0 = p2
		t0 -= p1
		if t0 ~= 32 then
			a0 = 13
			invoke exit_with
		end

		// 6. Mark p2 (at offset 160, size 200 -> bytes [160..359] -> lines 1 and 2!)
		a0 := p2
		a1 = 200
		invoke immix.mark_lines
		t0 = mem16[blk + immix.ImmixBlock.mark_count]
		if t0 ~= 2 then
			a0 = 14
			invoke exit_with
		end
		// Re-marking same object is idempotent (mark_count stays 2)
		a0 := p2
		a1 = 200
		invoke immix.mark_lines
		t0 = mem16[blk + immix.ImmixBlock.mark_count]
		if t0 ~= 2 then
			a0 = 15
			invoke exit_with
		end

		// 7. Minor GC classify_used: blk has mark_count=2 (<192) -> moves to recyc_head
		a0 := heap
		invoke immix.classify_used
		t0 = mem64[heap + immix.ImmixHeap.cur]
		if t0 ~= 0 then
			a0 = 16
			invoke exit_with
		end
		t0 = mem64[heap + immix.ImmixHeap.recyc_head]
		if t0 ~= blk then
			a0 = 17
			invoke exit_with
		end
		t0 = mem32[blk + immix.ImmixBlock.state]
		if t0 ~= immix.BlockState.RECYC then
			a0 = 18
			invoke exit_with
		end

		// 8. Fragmentation / hole-filling test:
		// Mark line 4 on blk (lines 1,2,4 marked -> line 3 is a 128B hole, lines 5..255 free).
		// Requesting 256B from block_next_span MUST skip the 128B hole at line 3 and land at line 5!
		a0 = blk
		a0 += 512 // line 4 = 4 * 128 = 512
		a1 = 64
		invoke immix.mark_lines
		t0 = mem16[blk + immix.ImmixBlock.mark_count]
		if t0 ~= 3 then
			a0 = 19
			invoke exit_with
		end
		a0 := heap
		a1 := blk
		movi @a2, 256
		invoke immix.block_next_span
		if r0 ~= 1 then
			a0 = 20
			invoke exit_with
		end
		t0 = mem64[heap + immix.ImmixHeap.bump]
		t0 -= blk
		if t0 ~= 640 then // line 5 = 5 * 128 = 640
			a0 = 21
			invoke exit_with
		end

		// 9. Mark 200 lines (>= RECYC_LIMIT 192) on blk -> classify_used marks it FULL
		a0 = blk
		a0 += 128
		movi @a1, 25600 // 200 lines * 128
		invoke immix.mark_lines
		mem64[heap + immix.ImmixHeap.cur] = blk
		a0 := heap
		invoke immix.classify_used
		t0 = mem32[blk + immix.ImmixBlock.state]
		if t0 ~= immix.BlockState.FULL then
			a0 = 22
			invoke exit_with
		end

		// 10. Major GC: reset_all_marks + rebuild_all reclaims FULL block back to free_head!
		a0 := heap
		invoke immix.reset_all_marks
		t0 = mem16[blk + immix.ImmixBlock.mark_count]
		if t0 ~= 0 then
			a0 = 23
			invoke exit_with
		end
		a0 := heap
		invoke immix.rebuild_all
		t0 = mem32[blk + immix.ImmixBlock.state]
		if t0 ~= immix.BlockState.FREE then
			a0 = 24
			invoke exit_with
		end
		// All 3 blocks must be back on free_head (zero leaked blocks!)
		blk = mem64[heap + immix.ImmixHeap.free_head]
		t1 = 0
		while blk ~= 0 do
			t1 += 1
			blk = mem64[blk + immix.ImmixBlock.list_next]
		end
		if t1 ~= 3 then
			a0 = 25
			invoke exit_with
		end

		// =====================================================================
		// PART B: TZif Binary Parser & POSIX TZ Evaluator Tests
		// =====================================================================
		addr @info, g_tzinfo
		addr @p1, g_tzres

		// 11. America/New_York: parse + winter EST (-18000) + summer EDT (-14400)
		addr @a0, bin_ny
		movi @a1, NY_LEN
		a2 := info
		invoke tzif.parse
		if r0 ~= 1 then
			a0 = 30
			invoke exit_with
		end

		// 2026-01-15T12:00:00Z = 1768478400 -> EST (-18000), isdst=0, "EST"
		a0 := info
		movi @a1, 1768478400
		a2 := p1
		invoke tzif.lookup
		if r0 ~= 1 then
			a0 = 31
			invoke exit_with
		end
		t0 = mem32[p1 + tzif.TzifResult.utoff]
		movi @t1, 0xFFFFB9B0 // -18000 as u32
		if t0 ~= t1 then
			a0 = 32
			invoke exit_with
		end
		t0 = mem8[p1 + tzif.TzifResult.isdst]
		if t0 ~= 0 then
			a0 = 33
			invoke exit_with
		end
		t0 = mem16[p1 + tzif.TzifResult.abbr_len]
		if t0 ~= 3 then
			a0 = 34
			invoke exit_with
		end
		t1 = mem64[p1 + tzif.TzifResult.abbr_ptr]
		t0 = mem8[t1]
		if t0 ~= 69 then // 'E'
			a0 = 35
			invoke exit_with
		end
		t0 = mem8[t1 + 1]
		if t0 ~= 83 then // 'S'
			a0 = 36
			invoke exit_with
		end
		t0 = mem8[t1 + 2]
		if t0 ~= 84 then // 'T'
			a0 = 37
			invoke exit_with
		end

		// 2026-07-15T12:00:00Z = 1784116800 -> EDT (-14400), isdst=1, "EDT"
		a0 := info
		movi @a1, 1784116800
		a2 := p1
		invoke tzif.lookup
		if r0 ~= 1 then
			a0 = 38
			invoke exit_with
		end
		t0 = mem32[p1 + tzif.TzifResult.utoff]
		movi @t1, 0xFFFFC7C0 // -14400 as u32
		if t0 ~= t1 then
			a0 = 39
			invoke exit_with
		end
		t0 = mem8[p1 + tzif.TzifResult.isdst]
		if t0 ~= 1 then
			a0 = 40
			invoke exit_with
		end
		t1 = mem64[p1 + tzif.TzifResult.abbr_ptr]
		t0 = mem8[t1 + 1]
		if t0 ~= 68 then // 'D'
			a0 = 41
			invoke exit_with
		end

		// Far-future POSIX TZ footer (EST5EDT,M3.2.0,M11.1.0):
		// 2050-01-15T12:00:00Z = 2525860800 -> EST (-18000), isdst=0
		a0 := info
		movi @a1, 2525860800
		a2 := p1
		invoke tzif.lookup
		if r0 ~= 1 then
			a0 = 42
			invoke exit_with
		end
		t0 = mem32[p1 + tzif.TzifResult.utoff]
		movi @t1, 0xFFFFB9B0
		if t0 ~= t1 then
			a0 = 43
			invoke exit_with
		end
		t0 = mem8[p1 + tzif.TzifResult.isdst]
		if t0 ~= 0 then
			a0 = 44
			invoke exit_with
		end

		// 2050-07-15T12:00:00Z = 2541499200 -> EDT (-14400), isdst=1
		a0 := info
		movi @a1, 2541499200
		a2 := p1
		invoke tzif.lookup
		if r0 ~= 1 then
			a0 = 45
			invoke exit_with
		end
		t0 = mem32[p1 + tzif.TzifResult.utoff]
		movi @t1, 0xFFFFC7C0
		if t0 ~= t1 then
			a0 = 46
			invoke exit_with
		end
		t0 = mem8[p1 + tzif.TzifResult.isdst]
		if t0 ~= 1 then
			a0 = 47
			invoke exit_with
		end

		// 12. Asia/Tokyo: +32400 JST (both 2026 and 2050 via JST-9 footer)
		addr @a0, bin_tokyo
		movi @a1, TOKYO_LEN
		a2 := info
		invoke tzif.parse
		if r0 ~= 1 then
			a0 = 50
			invoke exit_with
		end
		a0 := info
		movi @a1, 1768478400
		a2 := p1
		invoke tzif.lookup
		if r0 ~= 1 then
			a0 = 51
			invoke exit_with
		end
		t0 = mem32[p1 + tzif.TzifResult.utoff]
		movi @t1, 32400
		if t0 ~= t1 then
			a0 = 52
			invoke exit_with
		end
		t0 = mem8[p1 + tzif.TzifResult.isdst]
		if t0 ~= 0 then
			a0 = 53
			invoke exit_with
		end
		t0 = mem16[p1 + tzif.TzifResult.abbr_len]
		if t0 ~= 3 then
			a0 = 54
			invoke exit_with
		end
		t1 = mem64[p1 + tzif.TzifResult.abbr_ptr]
		t0 = mem8[t1]
		if t0 ~= 74 then // 'J'
			a0 = 55
			invoke exit_with
		end

		// 13. UTC: 0 UTC
		addr @a0, bin_utc
		movi @a1, UTC_LEN
		a2 := info
		invoke tzif.parse
		if r0 ~= 1 then
			a0 = 60
			invoke exit_with
		end
		a0 := info
		movi @a1, 1768478400
		a2 := p1
		invoke tzif.lookup
		if r0 ~= 1 then
			a0 = 61
			invoke exit_with
		end
		t0 = mem32[p1 + tzif.TzifResult.utoff]
		if t0 ~= 0 then
			a0 = 62
			invoke exit_with
		end
		t0 = mem8[p1 + tzif.TzifResult.isdst]
		if t0 ~= 0 then
			a0 = 63
			invoke exit_with
		end
		t0 = mem16[p1 + tzif.TzifResult.abbr_len]
		if t0 ~= 3 then
			a0 = 64
			invoke exit_with
		end
		t1 = mem64[p1 + tzif.TzifResult.abbr_ptr]
		t0 = mem8[t1]
		if t0 ~= 85 then // 'U'
			a0 = 65
			invoke exit_with
		end

		// 14. Corrupt / truncated TZif rejection
		// 14a. Bad magic
		addr @a0, bin_bad_magic
		movi @a1, BAD_MAGIC_LEN
		a2 := info
		invoke tzif.parse
		if r0 ~= 0 then
			a0 = 70
			invoke exit_with
		end
		// 14b. Truncated header (20 bytes)
		addr @a0, bin_ny
		a1 = 20
		a2 := info
		invoke tzif.parse
		if r0 ~= 0 then
			a0 = 71
			invoke exit_with
		end
		// 14c. Truncated body (100 bytes of NY)
		addr @a0, bin_ny
		a1 = 100
		a2 := info
		invoke tzif.parse
		if r0 ~= 0 then
			a0 = 72
			invoke exit_with
		end
		// 14d. Missing closing '\n' on footer (NY_LEN - 1)
		addr @a0, bin_ny
		movi @a1, NY_LEN - 1
		a2 := info
		invoke tzif.parse
		if r0 ~= 0 then
			a0 = 73
			invoke exit_with
		end
		// 14e. typecnt == 0
		addr @a0, bin_bad_type0
		movi @a1, BAD_TYPE0_LEN
		a2 := info
		invoke tzif.parse
		if r0 ~= 0 then
			a0 = 74
			invoke exit_with
		end
		// 14f. Out-of-range t_indices[0] >= typecnt
		addr @a0, bin_bad_tidx
		movi @a1, BAD_TIDX_LEN
		a2 := info
		invoke tzif.parse
		if r0 ~= 0 then
			a0 = 75
			invoke exit_with
		end
		// 14g. Out-of-range abbr_idx >= charcnt
		addr @a0, bin_bad_abbr
		movi @a1, BAD_ABBR_LEN
		a2 := info
		invoke tzif.parse
		if r0 ~= 0 then
			a0 = 76
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

emit immix.text
emit date.rodata
emit date.text
emit tzif.text

align 8
bin_ny:        incbin "${TMP}/ny.tzif"
align 8
bin_tokyo:     incbin "${TMP}/tokyo.tzif"
align 8
bin_utc:       incbin "${TMP}/utc.tzif"
align 8
bin_bad_magic: incbin "${TMP}/bad_magic.tzif"
align 8
bin_bad_type0: incbin "${TMP}/bad_typecnt0.tzif"
align 8
bin_bad_tidx:  incbin "${TMP}/bad_tidx.tzif"
align 8
bin_bad_abbr:  incbin "${TMP}/bad_abbr.tzif"

_text_end:
align 4096

align 8
g_heap:
	fill immix.ImmixHeap.SIZE, 0
g_tzinfo:
	fill tzif.TzifInfo.SIZE, 0
g_tzres:
	fill tzif.TzifResult.SIZE, 0
align 16
g_chunk:
	fill 131328, 0

_mem_end:
EOF

"$KY" build --target aapcs64 "$TMP/test_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 runtime test (Immix + TZif) exited 0."

"$KY" build --target sysv_x64 "$TMP/test_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime test (Immix + TZif) exited 0."

echo "ALL TESTS PASSED (std/alloc/immix.hydro + std/time/tzif.hydro)"
