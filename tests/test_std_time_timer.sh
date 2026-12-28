#!/usr/bin/env bash
# tests/test_std_time_timer.sh — Verification for std/time/timer.hydro:
#   - 0-byte import & Layer 1 purity across all 6 ABIs
#   - 6-ABI contract, pin-safety, lint & fmt checks (0 findings)
#   - ./hydro check importing std/time/timer.hydro
#   - Dual-arch (sysv_x64 + aapcs64) runtime tests:
#     * out-of-order nanosecond scheduling & earliest-deadline pop ordering
#     * periodic timer rescheduling via tq_schedule_with_id
#     * cancellation: root, middle (sift-up & sift-down), leaf, unknown/zero/duplicate IDs
#     * fixed-buffer capacity enforcement
#     * u64 deadline saturation (no wraparound)
#     * dynamic 2x growth across 150 out-of-order timers (backed by std/alloc/seg.hydro) + zero leaks
#     * Stopwatch strict monotonicity & backward clock-jump clamping
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
MOD="std/time/timer.hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_time_timer.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/time/timer.hydro" as timer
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
import "std/time/timer.hydro" as timer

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
cat > "$TMP/test_timer_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/alloc/seg.hydro" as seg
import "std/time/timer.hydro" as timer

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

// Adapter callbacks bridging TimerHooks -> seg_alloc / seg_free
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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		let tq @ abi.s0, out @ abi.s1, i @ abi.s2, prev @ abi.s3, cnt @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		addr.near @tq, g_tq
		addr.near @out, g_entry

		// ================================================================
		// 1. Fixed-buffer init, empty checks, out-of-order scheduling
		// ================================================================
		a0 := tq
		addr.near @a1, g_buf
		a2 = 8
		invoke timer.tq_init

		a0 := tq
		invoke timer.tq_len
		if r0 ~= 0 then
			a0 = 1
			invoke exit_with
		end

		a0 := tq
		invoke timer.tq_peek_deadline
		if r1 ~= 0 then
			a0 = 2
			invoke exit_with
		end

		a0 := tq
		movi @a1, 999999
		a2 := out
		invoke timer.tq_pop_ready
		if r0 ~= 0 then
			a0 = 3
			invoke exit_with
		end

		// Schedule 5 out-of-order timers: deadlines 5000, 1000, 3000, 2000, 4000
		a0 := tq
		a1 = 1000
		a2 = 4000
		a3 = 0
		a4 = 55
		invoke timer.tq_schedule
		if r0 == 0 then
			a0 = 4
			invoke exit_with
		end

		a0 := tq
		a1 = 500
		a2 = 500
		a3 = 250
		a4 = 11
		invoke timer.tq_schedule
		if r0 == 0 then
			a0 = 5
			invoke exit_with
		end

		a0 := tq
		a1 = 0
		a2 = 3000
		a3 = 0
		a4 = 33
		invoke timer.tq_schedule

		a0 := tq
		a1 = 1500
		a2 = 500
		a3 = 0
		a4 = 22
		invoke timer.tq_schedule

		a0 := tq
		a1 = 2000
		a2 = 2000
		a3 = 0
		a4 = 44
		invoke timer.tq_schedule

		a0 := tq
		invoke timer.tq_len
		if r0 ~= 5 then
			a0 = 6
			invoke exit_with
		end

		// Earliest deadline must be 1000
		a0 := tq
		invoke timer.tq_peek_deadline
		if r1 == 0 then
			a0 = 7
			invoke exit_with
		end
		if r0 ~= 1000 then
			a0 = 8
			invoke exit_with
		end

		// Not ready at now = 999
		a0 := tq
		a1 = 999
		a2 := out
		invoke timer.tq_pop_ready
		if r0 ~= 0 then
			a0 = 9
			invoke exit_with
		end

		// Pop 1st at now = 1000 -> deadline 1000, interval 250, user_data 11
		a0 := tq
		a1 = 1000
		a2 := out
		invoke timer.tq_pop_ready
		if r0 == 0 then
			a0 = 10
			invoke exit_with
		end
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 1000 then
			a0 = 11
			invoke exit_with
		end
		t0 = mem64[out + timer.TimerEntry.interval_ns]
		if t0 ~= 250 then
			a0 = 12
			invoke exit_with
		end
		t0 = mem64[out + timer.TimerEntry.user_data]
		if t0 ~= 11 then
			a0 = 13
			invoke exit_with
		end

		// Reschedule periodic timer using tq_schedule_with_id at deadline 1250
		a0 := tq
		a1 = mem32[out + timer.TimerEntry.id]
		a2 = 1250
		a3 = 250
		a4 = 11
		invoke timer.tq_schedule_with_id
		if r0 == 0 then
			a0 = 14
			invoke exit_with
		end

		// Pop remaining 5 timers at now = 10000: expect 1250, 2000, 3000, 4000, 5000
		a0 := tq
		movi @a1, 10000
		a2 := out
		invoke timer.tq_pop_ready
		if r0 == 0 then
			a0 = 15
			invoke exit_with
		end
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 1250 then
			a0 = 16
			invoke exit_with
		end

		a0 := tq
		movi @a1, 10000
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 2000 then
			a0 = 17
			invoke exit_with
		end

		a0 := tq
		movi @a1, 10000
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 3000 then
			a0 = 18
			invoke exit_with
		end

		a0 := tq
		movi @a1, 10000
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 4000 then
			a0 = 19
			invoke exit_with
		end

		a0 := tq
		movi @a1, 10000
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		movi @t1, 5000
		if t0 ~= t1 then
			a0 = 20
			invoke exit_with
		end

		a0 := tq
		invoke timer.tq_len
		if r0 ~= 0 then
			a0 = 21
			invoke exit_with
		end

		// ================================================================
		// 2. Cancellation (root, middle sift-up/sift-down, leaf, unknown)
		//    & fixed-buffer full check + u64 saturation
		// ================================================================
		a0 := tq
		addr.near @a1, g_buf
		a2 = 8
		invoke timer.tq_init

		// Insert 8 timers filling fixed buffer completely:
		// IDs 1..8 with deadlines: 100, 500, 200, 600, 700, 300, 400, 150
		a0 := tq
		a1 = 0
		a2 = 100
		a3 = 0
		a4 = 1
		invoke timer.tq_schedule
		if r0 ~= 1 then
			a0 = 22
			invoke exit_with
		end

		a0 := tq
		a1 = 0
		a2 = 500
		a3 = 0
		a4 = 2
		invoke timer.tq_schedule

		a0 := tq
		a1 = 0
		a2 = 200
		a3 = 0
		a4 = 3
		invoke timer.tq_schedule

		a0 := tq
		a1 = 0
		a2 = 600
		a3 = 0
		a4 = 4
		invoke timer.tq_schedule

		a0 := tq
		a1 = 0
		a2 = 700
		a3 = 0
		a4 = 5
		invoke timer.tq_schedule

		a0 := tq
		a1 = 0
		a2 = 300
		a3 = 0
		a4 = 6
		invoke timer.tq_schedule

		a0 := tq
		a1 = 0
		a2 = 400
		a3 = 0
		a4 = 7
		invoke timer.tq_schedule

		a0 := tq
		a1 = 0
		a2 = 150
		a3 = 0
		a4 = 8
		invoke timer.tq_schedule

		// Buffer is full (8/8) -> next schedule must return 0
		a0 := tq
		a1 = 0
		a2 = 50
		a3 = 0
		a4 = 99
		invoke timer.tq_schedule
		if r0 ~= 0 then
			a0 = 23
			invoke exit_with
		end

		// Cancel unknown ID 999 -> false, ID 0 -> false
		a0 := tq
		a1 = 999
		invoke timer.tq_cancel
		if r0 ~= 0 then
			a0 = 24
			invoke exit_with
		end
		a0 := tq
		a1 = 0
		invoke timer.tq_cancel
		if r0 ~= 0 then
			a0 = 25
			invoke exit_with
		end

		// Cancel root (id 1, deadline 100)
		a0 := tq
		a1 = 1
		invoke timer.tq_cancel
		if r0 == 0 then
			a0 = 26
			invoke exit_with
		end
		// Duplicate cancel of id 1 -> false
		a0 := tq
		a1 = 1
		invoke timer.tq_cancel
		if r0 ~= 0 then
			a0 = 27
			invoke exit_with
		end

		// Cancel middle (id 4, deadline 600) and (id 3, deadline 200)
		a0 := tq
		a1 = 4
		invoke timer.tq_cancel
		if r0 == 0 then
			a0 = 28
			invoke exit_with
		end
		a0 := tq
		a1 = 3
		invoke timer.tq_cancel
		if r0 == 0 then
			a0 = 29
			invoke exit_with
		end

		// Cancel leaf (id 5, deadline 700)
		a0 := tq
		a1 = 5
		invoke timer.tq_cancel
		if r0 == 0 then
			a0 = 30
			invoke exit_with
		end

		// Schedule a saturating u64 deadline timer: now = UINT64_MAX - 15, delay = 100
		a0 := tq
		movi @a1, 0xFFFFFFFFFFFFFFF0
		a2 = 100
		a3 = 0
		a4 = 888
		invoke timer.tq_schedule
		if r0 == 0 then
			a0 = 31
			invoke exit_with
		end

		// Remaining 5 timers must pop in exact order: 150, 300, 400, 500, 0xFFFFFFFFFFFFFFFF
		a0 := tq
		movi @a1, 0xFFFFFFFFFFFFFFFF
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 150 then
			a0 = 32
			invoke exit_with
		end

		a0 := tq
		movi @a1, 0xFFFFFFFFFFFFFFFF
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 300 then
			a0 = 33
			invoke exit_with
		end

		a0 := tq
		movi @a1, 0xFFFFFFFFFFFFFFFF
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 400 then
			a0 = 34
			invoke exit_with
		end

		a0 := tq
		movi @a1, 0xFFFFFFFFFFFFFFFF
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		if t0 ~= 500 then
			a0 = 35
			invoke exit_with
		end

		a0 := tq
		movi @a1, 0xFFFFFFFFFFFFFFFF
		a2 := out
		invoke timer.tq_pop_ready
		t0 = mem64[out + timer.TimerEntry.deadline_ns]
		movi @t1, 0xFFFFFFFFFFFFFFFF
		if t0 ~= t1 then
			a0 = 36
			invoke exit_with
		end

		// ================================================================
		// 3. Dynamic 2x growth across 150 timers via std/alloc/seg.hydro
		// ================================================================
		addr.near @a0, g_seg
		addr.near @a1, g_seg_arena
		movi @a2, 65536
		a3 = 0
		invoke seg.seg_init
		if r0 == 0 then
			a0 = 37
			invoke exit_with
		end

		addr.near @t0, g_hooks
		addr.near @t1, cb_alloc
		mem64[t0 + timer.TimerHooks.alloc_fn] = t1
		addr.near @t1, cb_free
		mem64[t0 + timer.TimerHooks.free_fn] = t1
		addr.near @t1, g_seg
		mem64[t0 + timer.TimerHooks.ctx] = t1

		a0 := tq
		a1 := t0
		invoke timer.tq_init_alloc

		// Schedule 150 timers with pseudo-scrambled deadlines (triggers growths 0->16->32->64->128->256)
		// deadline_ns = ((i * 73 + 19) & 0xFF) * 1000 + i
		i = 0
		while i <u 150 do
			t0 = i
			t1 = 73
			t0 *= t1
			t0 += 19
			t0 &= 255
			t1 = 1000
			t0 *= t1
			t0 += i
			a0 := tq
			a1 = 0
			a2 := t0
			a3 = 0
			a4 := i
			invoke timer.tq_schedule
			if r0 == 0 then
				a0 = 38
				invoke exit_with
			end
			i += 1
		end

		a0 := tq
		invoke timer.tq_len
		if r0 ~= 150 then
			a0 = 39
			invoke exit_with
		end

		// Cancel every 3rd ID: 3, 6, 9, ..., 150 (50 cancellations, 100 remaining)
		i = 3
		while i <=u 150 do
			a0 := tq
			a1 := i
			invoke timer.tq_cancel
			if r0 == 0 then
				a0 = 40
				invoke exit_with
			end
			i += 3
		end

		a0 := tq
		invoke timer.tq_len
		if r0 ~= 100 then
			a0 = 41
			invoke exit_with
		end

		// Pop all 100 remaining timers and verify strict non-decreasing deadline order
		prev = 0
		cnt = 0
		while cnt <u 100 do
			a0 := tq
			movi @a1, 0xFFFFFFFFFFFFFFFF
			a2 := out
			invoke timer.tq_pop_ready
			if r0 == 0 then
				a0 = 42
				invoke exit_with
			end
			t0 = mem64[out + timer.TimerEntry.deadline_ns]
			if t0 <u prev then
				a0 = 43
				invoke exit_with
			end
			prev := t0
			cnt += 1
		end

		a0 := tq
		invoke timer.tq_len
		if r0 ~= 0 then
			a0 = 44
			invoke exit_with
		end

		// Destroy dynamic queue and verify zero allocator leaks
		a0 := tq
		invoke timer.tq_destroy
		addr.near @a0, g_seg
		invoke seg.seg_stats
		if r0 ~= 0 then
			a0 = 45
			invoke exit_with
		end

		// ================================================================
		// 4. Stopwatch strict monotonicity & backward clock-jump clamping
		// ================================================================
		addr.near @tq, g_sw
		a0 := tq
		movi @a1, 10000
		invoke timer.sw_init

		// At origin -> 0
		a0 := tq
		movi @a1, 10000
		invoke timer.sw_elapsed_ns
		if r0 ~= 0 then
			a0 = 46
			invoke exit_with
		end

		// Forward -> 2500
		a0 := tq
		movi @a1, 12500
		invoke timer.sw_elapsed_ns
		if r0 ~= 2500 then
			a0 = 47
			invoke exit_with
		end

		// Backward jump (still > origin) -> clamped to 2500
		a0 := tq
		movi @a1, 11000
		invoke timer.sw_elapsed_ns
		if r0 ~= 2500 then
			a0 = 48
			invoke exit_with
		end

		// Backward jump before origin -> clamped to 2500 (no underflow!)
		a0 := tq
		movi @a1, 5000
		invoke timer.sw_elapsed_ns
		if r0 ~= 2500 then
			a0 = 49
			invoke exit_with
		end

		// Forward again -> 10000
		a0 := tq
		movi @a1, 20000
		invoke timer.sw_elapsed_ns
		movi @t0, 10000
		if r0 ~= t0 then
			a0 = 50
			invoke exit_with
		end

		// Full u64 range check
		a0 := tq
		a1 = 10
		invoke timer.sw_init
		a0 := tq
		movi @a1, 0xFFFFFFFFFFFFFFFF
		invoke timer.sw_elapsed_ns
		movi @t0, 0xFFFFFFFFFFFFFFF5
		if r0 ~= t0 then
			a0 = 51
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

emit seg.text
emit timer.text
_text_end:
align 4096

align 16
g_tq:        fill timer.TimerQueue.SIZE, 0
align 16
g_hooks:     fill timer.TimerHooks.SIZE, 0
align 16
g_entry:     fill timer.TimerEntry.SIZE, 0
align 16
g_sw:        fill timer.Stopwatch.SIZE, 0
align 16
g_buf:       fill 256, 0
align 16
g_seg:       fill seg.SegAlloc.SIZE, 0
align 16
g_seg_arena: fill 65536, 0
_mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_timer_rt.asm" -o "$TMP/test_timer_x64"
chmod +x "$TMP/test_timer_x64"
run_x64 "$TMP/test_timer_x64"
echo "PASS: sysv_x64 runtime test passed."

"$KY" build --target aapcs64 "$TMP/test_timer_rt.asm" -o "$TMP/test_timer_a64"
chmod +x "$TMP/test_timer_a64"
run_a64 "$TMP/test_timer_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test passed."

echo "ALL TESTS PASSED: std/time/timer.hydro"
