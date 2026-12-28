#!/usr/bin/env bash
# tests/test_std_jit_slab.sh — Dual-Arch verification of std/alloc/jit_slab.asm (Milestone U1, Unit 2)
#   - 0-byte import across all 6 ABIs
#   - Standalone contract, std-pin, pin-safe, lint & fmt checks (sysv_x64, aapcs64, darwin_a64)
#   - Dual-arch (sysv_x64 + aapcs64) runtime tests:
#     * Shared 64 KiB RX slab packing of two native functions, W^X sealing, exact execution
#     * Oversize (> 32 KiB) dedicated mapping publish / execute / free
#     * Slab refcounting on free, warm zero-syscall reuse, multi-slab reclaim
#     * Slab-table-full fallback to direct mapping
#     * Negative inputs, overflow rejection, destroy + stats
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

MOD="std/alloc/jit_slab.asm"

TMP="$(mktemp -d /tmp/opencode/test_std_jit_slab.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_jit_slab.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee (all 6 ABIs) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/alloc/jit_slab.asm" as jslab
EOF
for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified on all 6 ABIs."

echo "=== 2. Standalone Check (--check-unemitted --std-pin --pin-safe --lint --fmt, all 6 ABIs) ==="
out=$("$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$MOD" 2>&1)
for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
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

echo "=== 3. Dual-Arch Runtime Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/vm.asm" as osvm
import "std/mem.hydro" as mem
import "std/alloc/jit_slab.asm" as jslab

VADDR = 0x400000
org VADDR

if_arch x86_64
	CODE1_LEN = 6
	CODE2_LEN = 4
	OV_LEN = 6
	FN2_EXPECT = 15
	FN2_SEED7_EXPECT = 21
elseif_arch aarch64
	CODE1_LEN = 8
	CODE2_LEN = 12
	OV_LEN = 8
	FN2_EXPECT = 20
	FN2_SEED7_EXPECT = 28
end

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

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let pool_p @ abi.s0, val1 @ abi.s1, val2 @ abi.s2, val3 @ abi.s3, val4 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16

			// -------------------------------------------------------------
			// init: 4 caller-owned slab descriptors, no Darwin JitProcs
			// -------------------------------------------------------------
			addr @pool_p, g_pool
			a0 := pool_p
			addr @a1, g_slabs
			a2 = 4
			a3 = 0
			invoke jslab.init

			addr @t0, g_slabs
			t1 = mem64[pool_p + jslab.JitSlabPool.slabs]
			if t1 ~= t0 then
				a0 = 1
				invoke exit_with
			end
			t1 = mem32[pool_p + jslab.JitSlabPool.slab_cap]
			if t1 ~= 4 then
				a0 = 2
				invoke exit_with
			end
			t1 = mem32[pool_p + jslab.JitSlabPool.active_slabs]
			if t1 ~= 0 then
				a0 = 3
				invoke exit_with
			end
			t1 = mem64[pool_p + jslab.JitSlabPool.bytes_mapped]
			if t1 ~= 0 then
				a0 = 4
				invoke exit_with
			end
			t1 = mem64[pool_p + jslab.JitSlabPool.jit_procs]
			if t1 ~= 0 then
				a0 = 5
				invoke exit_with
			end

			// All slab descriptors zeroed
			addr @val4, g_slabs
			t1 = 0
			while t1 <u 4 do
				t0 = mem64[val4 + jslab.JitSlab.base]
				if t0 ~= 0 then
					a0 = 6
					invoke exit_with
				end
				val4 += jslab.JitSlab.SIZE
				t1 += 1
			end

			// stats initially (0, 0)
			a0 := pool_p
			invoke jslab.stats
			if res ~= 0 then
				a0 = 7
				invoke exit_with
			end
			if res1 ~= 0 then
				a0 = 8
				invoke exit_with
			end

			// -------------------------------------------------------------
			// Publish two small native functions into the SAME 64 KiB slab
			// -------------------------------------------------------------
			a0 := pool_p
			addr @a1, code_1
			a2 = CODE1_LEN
			invoke jslab.publish
			if res1 ~= 0 then
				a0 = 9
				invoke exit_with
			end
			if res == 0 then
				a0 = 10
				invoke exit_with
			end
			val1 = res
			t0 = val1
			t0 &= 15
			if t0 ~= 0 then
				a0 = 11
				invoke exit_with
			end

			// stats: published 16, mapped 65536
			a0 := pool_p
			invoke jslab.stats
			if res ~= 16 then
				a0 = 12
				invoke exit_with
			end
			movi @t0, 65536
			if res1 ~= t0 then
				a0 = 13
				invoke exit_with
			end
			t0 = mem32[pool_p + jslab.JitSlabPool.active_slabs]
			if t0 ~= 1 then
				a0 = 14
				invoke exit_with
			end
			addr @t0, g_slabs
			t1 = mem64[t0 + jslab.JitSlab.base]
			if t1 ~= val1 then
				a0 = 15
				invoke exit_with
			end
			t1 = mem32[t0 + jslab.JitSlab.used]
			if t1 ~= 16 then
				a0 = 16
				invoke exit_with
			end
			t1 = mem32[t0 + jslab.JitSlab.live_count]
			if t1 ~= 1 then
				a0 = 17
				invoke exit_with
			end

			// Second function packs at offset 16 in the same slab
			a0 := pool_p
			addr @a1, code_2
			a2 = CODE2_LEN
			invoke jslab.publish
			if res1 ~= 0 then
				a0 = 18
				invoke exit_with
			end
			if res == 0 then
				a0 = 19
				invoke exit_with
			end
			val2 = res
			t0 = val1
			t0 += 16
			if val2 ~= t0 then
				a0 = 20
				invoke exit_with
			end
			t0 = val2
			t0 -= val1
			movi @t1, 65536
			if t0 >=u t1 then
				a0 = 21
				invoke exit_with
			end
			a0 := pool_p
			invoke jslab.stats
			if res ~= 32 then
				a0 = 22
				invoke exit_with
			end
			movi @t0, 65536
			if res1 ~= t0 then
				a0 = 23
				invoke exit_with
			end
			t0 = mem32[pool_p + jslab.JitSlabPool.active_slabs]
			if t0 ~= 1 then
				a0 = 24
				invoke exit_with
			end
			addr @t0, g_slabs
			t1 = mem32[t0 + jslab.JitSlab.used]
			if t1 ~= 32 then
				a0 = 25
				invoke exit_with
			end
			t1 = mem32[t0 + jslab.JitSlab.live_count]
			if t1 ~= 2 then
				a0 = 26
				invoke exit_with
			end

			// Execute fn1(1) -> 42
			a0 = 1
			t0 = val1
			invoke_ind @t0
			if res ~= 42 then
				a0 = 27
				invoke exit_with
			end

			// Execute fn2(5) -> 15 on x86-64, 20 on AArch64
			a0 = 5
			t0 = val2
			invoke_ind @t0
			if res ~= FN2_EXPECT then
				a0 = 28
				invoke exit_with
			end

			// -------------------------------------------------------------
			// Oversize (> 32 KiB) dedicated mapping publish / execute / free
			// -------------------------------------------------------------
			addr @a0, g_oversize
			addr @a1, code_ov
			a2 = OV_LEN
			invoke mem.copy

			a0 := pool_p
			addr @a1, g_oversize
			movi @a2, 40960
			invoke jslab.publish
			movi @t0, 40960
			if res1 ~= t0 then
				a0 = 30
				invoke exit_with
			end
			if res == 0 then
				a0 = 31
				invoke exit_with
			end
			val3 = res
			a0 := pool_p
			invoke jslab.stats
			movi @t0, 106496
			if res1 ~= t0 then
				a0 = 32
				invoke exit_with
			end

			// Execute oversize stub at offset 0: 9 + 7 -> 16
			a0 = 9
			t0 = val3
			invoke_ind @t0
			if res ~= 16 then
				a0 = 33
				invoke exit_with
			end

			// Free oversize mapping with handle_sz == 40960
			a0 := pool_p
			a1 := val3
			movi @a2, 40960
			invoke jslab.free
			if res ~= 0 then
				a0 = 34
				invoke exit_with
			end
			a0 := pool_p
			invoke jslab.stats
			movi @t0, 65536
			if res1 ~= t0 then
				a0 = 35
				invoke exit_with
			end

			// -------------------------------------------------------------
			// Refcounted free: freeing fn1 keeps slab alive for fn2
			// -------------------------------------------------------------
			a0 := pool_p
			a1 := val1
			a2 = 0
			invoke jslab.free
			if res ~= 0 then
				a0 = 40
				invoke exit_with
			end
			addr @t0, g_slabs
			t1 = mem32[t0 + jslab.JitSlab.live_count]
			if t1 ~= 1 then
				a0 = 41
				invoke exit_with
			end
			t1 = mem32[t0 + jslab.JitSlab.used]
			if t1 ~= 32 then
				a0 = 42
				invoke exit_with
			end
			a0 = 7
			t0 = val2
			invoke_ind @t0
			if res ~= FN2_SEED7_EXPECT then
				a0 = 43
				invoke exit_with
			end

			// Freeing fn2 drops live_count to 0 and resets used for warm reuse
			a0 := pool_p
			a1 := val2
			a2 = 0
			invoke jslab.free
			if res ~= 0 then
				a0 = 44
				invoke exit_with
			end
			addr @t0, g_slabs
			t1 = mem64[t0 + jslab.JitSlab.base]
			if t1 ~= val1 then
				a0 = 45
				invoke exit_with
			end
			t1 = mem32[t0 + jslab.JitSlab.used]
			if t1 ~= 0 then
				a0 = 46
				invoke exit_with
			end
			t1 = mem32[t0 + jslab.JitSlab.live_count]
			if t1 ~= 0 then
				a0 = 47
				invoke exit_with
			end
			t1 = mem32[pool_p + jslab.JitSlabPool.active_slabs]
			if t1 ~= 1 then
				a0 = 48
				invoke exit_with
			end
			t1 = mem64[pool_p + jslab.JitSlabPool.bytes_mapped]
			movi @t0, 65536
			if t1 ~= t0 then
				a0 = 49
				invoke exit_with
			end

			// Warm zero-syscall reuse returns the same slab base
			a0 := pool_p
			addr @a1, code_1
			a2 = CODE1_LEN
			invoke jslab.publish
			if res1 ~= 0 then
				a0 = 50
				invoke exit_with
			end
			if res ~= val1 then
				a0 = 51
				invoke exit_with
			end
			t0 = res
			a0 = 1
			invoke_ind @t0
			if res ~= 42 then
				a0 = 52
				invoke exit_with
			end
			a0 := pool_p
			a1 := val1
			a2 = 0
			invoke jslab.free
			if res ~= 0 then
				a0 = 53
				invoke exit_with
			end
			addr @t0, g_slabs
			t1 = mem32[t0 + jslab.JitSlab.used]
			if t1 ~= 0 then
				a0 = 54
				invoke exit_with
			end

			// -------------------------------------------------------------
			// Negative inputs & overflow rejection
			// -------------------------------------------------------------
			a0 := pool_p
			addr @a1, g_oversize
			a2 = 0
			invoke jslab.publish
			if res ~= 0 then
				a0 = 60
				invoke exit_with
			end
			if res1 ~= 0 then
				a0 = 61
				invoke exit_with
			end

			a0 := pool_p
			a1 = 0
			a2 = 16
			invoke jslab.publish
			if res ~= 0 then
				a0 = 62
				invoke exit_with
			end
			if res1 ~= 0 then
				a0 = 63
				invoke exit_with
			end

			a0 = 0
			addr @a1, g_oversize
			a2 = 16
			invoke jslab.publish
			if res ~= 0 then
				a0 = 64
				invoke exit_with
			end
			if res1 ~= 0 then
				a0 = 65
				invoke exit_with
			end

			// Mapping-size overflow rejected before mmap
			a0 := pool_p
			addr @a1, g_oversize
			a2 = -1
			invoke jslab.publish
			if res ~= 0 then
				a0 = 66
				invoke exit_with
			end
			if res1 ~= 0 then
				a0 = 67
				invoke exit_with
			end

			a0 := pool_p
			a1 = 0
			a2 = 0
			invoke jslab.free
			if res ~= 0 then
				a0 = 68
				invoke exit_with
			end
			a0 = 0
			a1 := val1
			a2 = 0
			invoke jslab.free
			if res ~= 0 then
				a0 = 69
				invoke exit_with
			end
			a0 := pool_p
			a1 = 4096
			a2 = 0
			invoke jslab.free
			movi @t0, -1
			if res ~= t0 then
				a0 = 70
				invoke exit_with
			end

			a0 = 0
			invoke jslab.stats
			if res ~= 0 then
				a0 = 71
				invoke exit_with
			end
			if res1 ~= 0 then
				a0 = 72
				invoke exit_with
			end
			a0 = 0
			invoke jslab.destroy

			// -------------------------------------------------------------
			// Multi-slab active reclaim when active_slabs > 1
			// -------------------------------------------------------------
			// Fill slab0 with two 32768-byte shared allocations
			a0 := pool_p
			addr @a1, g_oversize
			movi @a2, 32768
			invoke jslab.publish
			if res1 ~= 0 then
				a0 = 80
				invoke exit_with
			end
			if res == 0 then
				a0 = 81
				invoke exit_with
			end
			val1 = res
			a0 := pool_p
			addr @a1, g_oversize
			movi @a2, 32768
			invoke jslab.publish
			if res1 ~= 0 then
				a0 = 82
				invoke exit_with
			end
			if res == 0 then
				a0 = 83
				invoke exit_with
			end
			val2 = res
			t0 = val1
			movi @t1, 32768
			t0 += t1
			if val2 ~= t0 then
				a0 = 84
				invoke exit_with
			end

			// Third small allocation spills into a second 64 KiB slab
			a0 := pool_p
			addr @a1, code_1
			a2 = CODE1_LEN
			invoke jslab.publish
			if res1 ~= 0 then
				a0 = 85
				invoke exit_with
			end
			if res == 0 then
				a0 = 86
				invoke exit_with
			end
			val3 = res
			t0 = mem32[pool_p + jslab.JitSlabPool.active_slabs]
			if t0 ~= 2 then
				a0 = 87
				invoke exit_with
			end
			t0 = mem64[pool_p + jslab.JitSlabPool.bytes_mapped]
			movi @t1, 131072
			if t0 ~= t1 then
				a0 = 88
				invoke exit_with
			end

			// Free sole allocation in slab1 -> unmapped + slot cleared
			a0 := pool_p
			a1 := val3
			a2 = 0
			invoke jslab.free
			if res ~= 0 then
				a0 = 89
				invoke exit_with
			end
			t0 = mem32[pool_p + jslab.JitSlabPool.active_slabs]
			if t0 ~= 1 then
				a0 = 90
				invoke exit_with
			end
			t0 = mem64[pool_p + jslab.JitSlabPool.bytes_mapped]
			movi @t1, 65536
			if t0 ~= t1 then
				a0 = 91
				invoke exit_with
			end
			addr @t0, g_slabs
			t0 += jslab.JitSlab.SIZE
			t1 = mem64[t0 + jslab.JitSlab.base]
			if t1 ~= 0 then
				a0 = 92
				invoke exit_with
			end

			// Free both 32768-byte allocations on slab0 -> warm-reset it
			a0 := pool_p
			a1 := val1
			a2 = 0
			invoke jslab.free
			if res ~= 0 then
				a0 = 93
				invoke exit_with
			end
			a0 := pool_p
			a1 := val2
			a2 = 0
			invoke jslab.free
			if res ~= 0 then
				a0 = 94
				invoke exit_with
			end
			addr @t0, g_slabs
			t1 = mem32[t0 + jslab.JitSlab.used]
			if t1 ~= 0 then
				a0 = 95
				invoke exit_with
			end
			t1 = mem32[t0 + jslab.JitSlab.live_count]
			if t1 ~= 0 then
				a0 = 96
				invoke exit_with
			end

			// -------------------------------------------------------------
			// destroy: unmaps remaining slab, zeroes counters & entries
			// -------------------------------------------------------------
			a0 := pool_p
			invoke jslab.destroy
			t0 = mem32[pool_p + jslab.JitSlabPool.active_slabs]
			if t0 ~= 0 then
				a0 = 100
				invoke exit_with
			end
			t0 = mem64[pool_p + jslab.JitSlabPool.bytes_mapped]
			if t0 ~= 0 then
				a0 = 101
				invoke exit_with
			end
			a0 := pool_p
			invoke jslab.stats
			movi @t0, 106560
			if res ~= t0 then
				a0 = 102
				invoke exit_with
			end
			if res1 ~= 0 then
				a0 = 103
				invoke exit_with
			end
			addr @val4, g_slabs
			t1 = 0
			while t1 <u 4 do
				t0 = mem64[val4 + jslab.JitSlab.base]
				if t0 ~= 0 then
					a0 = 104
					invoke exit_with
				end
				val4 += jslab.JitSlab.SIZE
				t1 += 1
			end
			// Idempotent destroy
			a0 := pool_p
			invoke jslab.destroy

			// -------------------------------------------------------------
			// Slab table full -> graceful direct mapping fallback
			// -------------------------------------------------------------
			a0 := pool_p
			addr @a1, g_slabs
			a2 = 1
			a3 = 0
			invoke jslab.init

			// Two 16 KiB allocations fill the single 64 KiB slab
			a0 := pool_p
			addr @a1, g_oversize
			movi @a2, 32768
			invoke jslab.publish
			if res1 ~= 0 then
				a0 = 110
				invoke exit_with
			end
			val1 = res
			a0 := pool_p
			addr @a1, g_oversize
			movi @a2, 32768
			invoke jslab.publish
			if res1 ~= 0 then
				a0 = 111
				invoke exit_with
			end

			// Slab table full: small publish falls through to a 4096B direct map
			a0 := pool_p
			addr @a1, code_1
			a2 = CODE1_LEN
			invoke jslab.publish
			if res == 0 then
				a0 = 112
				invoke exit_with
			end
			movi @t0, 4096
			if res1 ~= t0 then
				a0 = 113
				invoke exit_with
			end
			val2 = res
			a0 = 1
			t0 = val2
			invoke_ind @t0
			if res ~= 42 then
				a0 = 114
				invoke exit_with
			end
			a0 := pool_p
			invoke jslab.stats
			movi @t0, 69632
			if res1 ~= t0 then
				a0 = 115
				invoke exit_with
			end

			// Free direct map then the slab and destroy
			a0 := pool_p
			a1 := val2
			a2 = 4096
			invoke jslab.free
			if res ~= 0 then
				a0 = 116
				invoke exit_with
			end
			a0 := pool_p
			invoke jslab.stats
			movi @t0, 65536
			if res1 ~= t0 then
				a0 = 117
				invoke exit_with
			end
			a0 := pool_p
			invoke jslab.destroy
			t0 = mem32[pool_p + jslab.JitSlabPool.active_slabs]
			if t0 ~= 0 then
				a0 = 118
				invoke exit_with
			end
			t0 = mem64[pool_p + jslab.JitSlabPool.bytes_mapped]
			if t0 ~= 0 then
				a0 = 119
				invoke exit_with
			end

			a0 = 0
			invoke exit_with
		end
	end

emit osvm.text
emit osvm.text_jit
emit mem.text
emit jslab.text

if_arch x86_64
align 16
code_1:
	byte 0x89, 0xF8, 0x83, 0xC0, 0x29, 0xC3 // mov eax, edi; add eax, 41; ret
code_2:
	byte 0x6B, 0xC7, 0x03, 0xC3 // imul eax, edi, 3; ret
code_ov:
	byte 0x89, 0xF8, 0x83, 0xC0, 0x07, 0xC3 // mov eax, edi; add eax, 7; ret
elseif_arch aarch64
align 16
code_1:
	byte 0x00, 0xA4, 0x00, 0x11, 0xC0, 0x03, 0x5F, 0xD6 // add w0, w0, #41; ret
code_2:
	byte 0x00, 0x00, 0x00, 0x0B, 0x00, 0x00, 0x00, 0x0B, 0xC0, 0x03, 0x5F, 0xD6 // add w0,w0,w0; add w0,w0,w0; ret
code_ov:
	byte 0x00, 0x1C, 0x00, 0x11, 0xC0, 0x03, 0x5F, 0xD6 // add w0, w0, #7; ret
end

_text_end:
align 4096
align 8
g_pool:
	fill jslab.JitSlabPool.SIZE, 0
align 8
g_slabs:
	fill 64, 0
align 16
g_oversize:
	fill 40960, 0

_mem_end:
EOF

"$KY" build --target aapcs64 "$TMP/test_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if ! run_a64 "$TMP/test_a64"; then
	echo "FAIL: aapcs64 runtime test exited nonzero"
	exit 1
fi
echo "PASS: aapcs64 runtime test exited 0."

"$KY" build --target sysv_x64 "$TMP/test_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if ! run_x64 "$TMP/test_x64"; then
	echo "FAIL: sysv_x64 runtime test exited nonzero"
	exit 1
fi
echo "PASS: sysv_x64 runtime test exited 0."

echo "ALL TESTS PASSED (std/alloc/jit_slab.asm)"
