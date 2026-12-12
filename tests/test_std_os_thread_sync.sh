#!/usr/bin/env bash
# tests/test_std_os_thread_sync.sh — Issue #140: Unified Cross-OS std/os/thread.asm & std/os/sync.asm
# Verifies 0-byte import, 6-ABI pin-safe contract proofs, unmodified 6-ABI compilation,
# and live dual-arch (sysv_x64 native + aapcs64 qemu) multi-producer worker tests in both .asm and .hydro.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
HYDRO="$(realpath "${HYDRO:-$ROOT/hydro}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_std_os_thread_sync.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee Across All 6 ABIs ==="
cat > "$TMP/imp_zero.asm" <<'EOF'
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr

assert thr.Thread.SIZE == 64
assert thr.ThreadStack.SIZE == 16
assert sync.Mutex.SIZE == 8
assert sync.Condvar.SIZE == 8
assert sync.RwLock.SIZE == 16
assert sync.Semaphore.SIZE == 8
assert sync.Once.SIZE == 8
EOF

for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/imp_zero.asm" -o "$TMP/imp_${tgt}.bin"
	sz="$(wc -c < "$TMP/imp_${tgt}.bin" | tr -d ' ')"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: $tgt emitted $sz bytes on import (expected 0)" >&2
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across all 6 ABIs & uniform struct sizes asserted."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe on All 8 Modules ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/sync_linux.asm" >/dev/null
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/thread_linux.asm" >/dev/null
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/sync_darwin.asm" >/dev/null
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/thread_darwin.asm" >/dev/null
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/sync_win32.asm" >/dev/null
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/win32_proc.asm" >/dev/null
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/sync.asm" >/dev/null
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/thread.asm" >/dev/null
echo "PASS: All 8 modules passed direct --contracts --lint --fmt --pin-safe with 0 findings."

echo "=== 3. Combined 6-ABI Pin-Safe Contract Proof ==="
cat > "$TMP/pin_6abi.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15, win64_x64:r15, win64_a64:x28

import "std/atomic.asm" as atom
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr

if_abi linux
	org 0x400000
	emit atom.text
	emit sync.text
	emit thr.text
elseif_abi darwin
	org 0x100000000
	emit atom.text
	emit sync.text
	emit thr.text
elseif_abi win64
	org 0x1000
	emit sync.text
	emit sync.futex_text
	emit thr.text
	emit sync.iat
	emit sync.futex_iat
	emit thr.iat
	emit sync.idt
	emit sync.futex_idt
	emit thr.idt
	emit sync.rdata
	emit sync.futex_rdata
	emit thr.rdata
end
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts "$TMP/pin_6abi.asm" > "$TMP/pin_6abi.out"
grep '# check summary:' "$TMP/pin_6abi.out"
CLEAN_CNT="$(grep -c '0 violated, 0 unproven, 0 findings' "$TMP/pin_6abi.out" || true)"
if [ "$CLEAN_CNT" -ne 6 ]; then
	echo "FAIL: expected 6 clean summaries across all 6 ABIs, got $CLEAN_CNT" >&2
	cat "$TMP/pin_6abi.out" >&2
	exit 1
fi
echo "PASS: Combined 6-ABI pin-safe contract proof clean (6/6 targets, 0 violated, 0 unproven, 0 findings)."

echo "=== 4. Single Portable .asm Multi-Producer Worker Test (Compiles on All 6 ABIs, Runs Dual-Arch Linux) ==="
cat > "$TMP/portable_worker_core.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr

struct SharedState, layout=c
	mtx:        sync.Mutex      // +0
	cv:         sync.Condvar    // +8
	rw:         sync.RwLock     // +16
	sem:        sync.Semaphore  // +32
	once:       sync.Once       // +40
	counter:    u64             // +48
	rw_sum:     u64             // +56
	once_runs:  u64             // +64
	parent_tid: u64             // +72
	child_tid:  u64             // +80
	cv_ready:   u32             // +88
	futex_word: u32             // +92
	produced:   u32             // +96
	_pad:       u32             // +100
end

contract worker_fn
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 192
	stack_net 0
end

contract run_portable_suite
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 384
	stack_net 0
end

region text, align=16

// worker_fn(arg0=SharedState*)
worker_fn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0
		let st @ abi.s0, i @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			st = a0

			// Record child thread ID via unified thr.current_id()
			invoke thr.current_id
			mem64[st + SharedState.child_tid] = res

			// 1. Mutex contention: 500 locked increments
			i = 500
			while i ~= 0 do
				a0 = st
				a0 += SharedState.mtx
				invoke sync.mutex_lock
				t0 = mem64[st + SharedState.counter]
				t0 += 1
				mem64[st + SharedState.counter] = t0
				a0 = st
				a0 += SharedState.mtx
				invoke sync.mutex_unlock
				i -= 1
			end

			// 2. Once race
			a0 = st
			a0 += SharedState.once
			invoke sync.once_begin
			if res:32 ~= 0 then
				t0 = mem64[st + SharedState.once_runs]
				t0 += 1
				mem64[st + SharedState.once_runs] = t0
				a0 = st
				a0 += SharedState.once
				invoke sync.once_finish
			end

			// 3. RwLock: writer increment + reader observation
			a0 = st
			a0 += SharedState.rw
			invoke sync.rwlock_wlock
			t0 = mem64[st + SharedState.rw_sum]
			t0 += 17
			mem64[st + SharedState.rw_sum] = t0
			a0 = st
			a0 += SharedState.rw
			invoke sync.rwlock_wunlock

			a0 = st
			a0 += SharedState.rw
			invoke sync.rwlock_rlock
			a0 = st
			a0 += SharedState.rw
			invoke sync.rwlock_runlock

			// 4. Semaphore producer: post 2 tokens
			a0 = st
			a0 += SharedState.sem
			invoke sync.sem_post
			a0 = st
			a0 += SharedState.sem
			invoke sync.sem_post

			// 5. Condvar producer: increment produced and signal
			a0 = st
			a0 += SharedState.mtx
			invoke sync.mutex_lock
			t0:32 = mem32[st + SharedState.produced]
			t0:32 += 1
			mem32[st + SharedState.produced] = t0:32
			if t0:32 == 2 then
				t0 = 1
				mem32[st + SharedState.cv_ready] = t0:32
				a0 = st
				a0 += SharedState.cv
				invoke sync.cond_broadcast
			else
				a0 = st
				a0 += SharedState.cv
				invoke sync.cond_signal
			end
			a0 = st
			a0 += SharedState.mtx
			invoke sync.mutex_unlock

			// 6. Futex waker: set futex_word = 1 and wake
			a0 = st
			a0 += SharedState.futex_word
			a1 = 1
			invoke atom.store_release_u32
			a0 = st
			a0 += SharedState.futex_word
			invoke sync.futex_wake_one
		end
		ret
	end

// run_portable_suite(arg0=SharedState*, arg1=const ThreadStack* desc0, arg2=const ThreadStack* desc1) -> ret0=0 on pass, >0 error code
run_portable_suite:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0
		let st @ abi.s0, desc0 @ abi.s1, desc1 @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(t_a: thr.Thread, t_b: thr.Thread), align 16
			st = a0
			desc0 = a1
			desc1 = a2

			// Zero SharedState counters
			t0 = 0
			mem64[st + SharedState.counter] = t0
			mem64[st + SharedState.rw_sum] = t0
			mem64[st + SharedState.once_runs] = t0
			mem64[st + SharedState.child_tid] = t0
			mem32[st + SharedState.cv_ready] = t0:32
			mem32[st + SharedState.futex_word] = t0:32
			mem32[st + SharedState.produced] = t0:32

			// Initialize all sync primitives via std/os/sync.asm
			a0 = st
			a0 += SharedState.mtx
			invoke sync.mutex_init
			a0 = st
			a0 += SharedState.cv
			invoke sync.cond_init
			a0 = st
			a0 += SharedState.rw
			invoke sync.rwlock_init
			a0 = st
			a0 += SharedState.sem
			a1 = 0
			invoke sync.sem_init
			a0 = st
			a0 += SharedState.once
			invoke sync.once_init

			// Negative check: spawn(NULL, ...) < 0 and join(NULL) < 0
			a0 = 0
			addr.near @a1, worker_fn
			a2 = st
			a3 = desc0
			invoke thr.spawn
			if res >=s 0 then
				res = 1
				goto .done
			end
			a0 = 0
			invoke thr.join
			if res >=s 0 then
				res = 2
				goto .done
			end

			// Verify current_id() != 0
			invoke thr.current_id
			if res == 0 then
				res = 3
				goto .done
			end
			mem64[st + SharedState.parent_tid] = res

			// Verify mutex_trylock acquires uncontended lock and fails while held
			a0 = st
			a0 += SharedState.mtx
			invoke sync.mutex_trylock
			if res:32 == 0 then
				res = 4
				goto .done
			end
			a0 = st
			a0 += SharedState.mtx
			invoke sync.mutex_trylock
			if res:32 ~= 0 then
				res = 5
				goto .done
			end

			// Verify cond_wait_timeout_ns returns 0 on 1ms timeout when unsignaled
			a0 = st
			a0 += SharedState.cv
			a1 = st
			a1 += SharedState.mtx
			movi @a2, 1000000
			invoke sync.cond_wait_timeout_ns
			if res ~= 0 then
				res = 6
				goto .done
			end
			a0 = st
			a0 += SharedState.mtx
			invoke sync.mutex_unlock

			// Verify sem_trywait returns 0 when count == 0
			a0 = st
			a0 += SharedState.sem
			invoke sync.sem_trywait
			if res:32 ~= 0 then
				res = 7
				goto .done
			end

			// Spawn 2 producer workers via unified thr.spawn()
			addr_stack @a0, frame.t_a
			addr.near @a1, worker_fn
			a2 = st
			a3 = desc0
			invoke thr.spawn
			if res ~= 0 then
				res = 8
				goto .done
			end

			addr_stack @a0, frame.t_b
			addr.near @a1, worker_fn
			a2 = st
			a3 = desc1
			invoke thr.spawn
			if res ~= 0 then
				res = 9
				goto .done
			end

			// Wait on condvar until both workers finish producing
			a0 = st
			a0 += SharedState.mtx
			invoke sync.mutex_lock
			while st ~= 0 do
				t0:32 = mem32[st + SharedState.cv_ready]
				if t0:32 ~= 0 then
					break
				end
				a0 = st
				a0 += SharedState.cv
				a1 = st
				a1 += SharedState.mtx
				invoke sync.cond_wait
			end
			a0 = st
			a0 += SharedState.mtx
			invoke sync.mutex_unlock

			// Wait on futex_word until a worker sets it to 1
			while st ~= 0 do
				a0 = st
				a0 += SharedState.futex_word
				invoke atom.load_acquire_u32
				if res:32 ~= 0 then
					break
				end
				a0 = st
				a0 += SharedState.futex_word
				a1 = 0
				invoke sync.futex_wait
			end
			a0 = st
			a0 += SharedState.futex_word
			invoke sync.futex_wake_all

			// Consume all 4 semaphore tokens (2 per worker)
			a0 = st
			a0 += SharedState.sem
			invoke sync.sem_wait
			a0 = st
			a0 += SharedState.sem
			invoke sync.sem_wait
			a0 = st
			a0 += SharedState.sem
			invoke sync.sem_wait
			a0 = st
			a0 += SharedState.sem
			invoke sync.sem_wait

			// Main participates in once_begin too
			a0 = st
			a0 += SharedState.once
			invoke sync.once_begin
			if res:32 ~= 0 then
				t0 = mem64[st + SharedState.once_runs]
				t0 += 1
				mem64[st + SharedState.once_runs] = t0
				a0 = st
				a0 += SharedState.once
				invoke sync.once_finish
			end

			// Join both workers
			addr_stack @a0, frame.t_a
			invoke thr.join
			if res ~= 0 then
				res = 10
				goto .done
			end
			addr_stack @a0, frame.t_b
			invoke thr.join
			if res ~= 0 then
				res = 11
				goto .done
			end

			// Close semaphore cleanly
			a0 = st
			a0 += SharedState.sem
			invoke sync.sem_close

			// Verify invariants: counter == 1000, rw_sum == 34, once_runs == 1, child_tid != parent_tid
			t0 = mem64[st + SharedState.counter]
			if t0 ~= 1000 then
				res = 12
				goto .done
			end
			t0 = mem64[st + SharedState.rw_sum]
			if t0 ~= 34 then
				res = 13
				goto .done
			end
			t0 = mem64[st + SharedState.once_runs]
			if t0 ~= 1 then
				res = 14
				goto .done
			end
			t0 = mem64[st + SharedState.child_tid]
			if t0 == 0 then
				res = 15
				goto .done
			end
			res = mem64[st + SharedState.parent_tid]
			if t0 == res then
				res = 16
				goto .done
			end

			res = 0
		.done:
		end
		ret
	end

end
EOF

# 4a. Verify unmodified portable_worker_core.asm compiles cleanly on ALL 6 ABIs
cat > "$TMP/compile_6abi.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "portable_worker_core.asm" as core

if_abi linux
	org 0x400000
	emit atom.text
	emit sync.text
	emit thr.text
	emit core.text
elseif_abi darwin
	org 0x100000000
	emit atom.text
	emit sync.text
	emit thr.text
	emit core.text
elseif_abi win64
	org 0x1000
	emit atom.text
	emit sync.text
	emit sync.futex_text
	emit thr.text
	emit core.text
	emit sync.iat
	emit sync.futex_iat
	emit thr.iat
	emit sync.idt
	emit sync.futex_idt
	emit thr.idt
	emit sync.rdata
	emit sync.futex_rdata
	emit thr.rdata
end
EOF

for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" -I "$TMP" "$TMP/compile_6abi.asm" -o "$TMP/core_${tgt}.bin"
	test -s "$TMP/core_${tgt}.bin"
done
echo "PASS: Unmodified portable_worker_core.asm compiled cleanly on all 6 ABIs."

# 4b. Run portable_worker_core.asm live on sysv_x64 (native) & aapcs64 (qemu-aarch64)
cat > "$TMP/run_asm_linux.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "portable_worker_core.asm" as core

org 0x400000
emit elf_exe.wx_data(entry=_start, text_end=_text_end, data_end=_mem_end, mem_end=_mem_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0
		frame save abi.lr, locals(d0: thr.ThreadStack, d1: thr.ThreadStack), align 16
			addr.near @t0, stack_buf0
			mem64[stack + frame.d0 + thr.ThreadStack.base] = t0
			movi @t0, 16384
			mem64[stack + frame.d0 + thr.ThreadStack.size] = t0

			addr.near @t0, stack_buf1
			mem64[stack + frame.d1 + thr.ThreadStack.base] = t0
			movi @t0, 16384
			mem64[stack + frame.d1 + thr.ThreadStack.size] = t0

			addr.near @a0, g_state
			addr_stack @a1, frame.d0
			addr_stack @a2, frame.d1
			invoke core.run_portable_suite
			a0 := res
			sys_trap sys.SYS_EXIT_GROUP
		end
	end

emit atom.text
emit sync.text
emit thr.text
emit core.text

align 4096
_text_end:

align 64
g_state:
	fill 128, 0
align 16
stack_buf0:
	fill 16384, 0
align 16
stack_buf1:
	fill 16384, 0
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 -I "$TMP" "$TMP/run_asm_linux.asm" -o "$TMP/run_asm_x64"
"$SAPPHIRE" build --target aapcs64 -I "$TMP" "$TMP/run_asm_linux.asm" -o "$TMP/run_asm_a64"
chmod +x "$TMP/run_asm_x64" "$TMP/run_asm_a64"

run_x64 "$TMP/run_asm_x64"
echo "PASS: Portable .asm multi-producer worker suite passed on sysv_x64 (exit 0)."
run_a64 "$TMP/run_asm_a64"
echo "PASS: Portable .asm multi-producer worker suite passed on aapcs64 (exit 0)."

echo "=== 5. Hydro FFI Check & Dual-Arch Compiled Multi-Producer Worker Test ==="
cat > "$TMP/worker_app.hydro" <<'EOF'
import "std/atomic.asm" as atom
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr

export struct HydroShared
	mtx:        sync.Mutex
	cv:         sync.Condvar
	rw:         sync.RwLock
	sem:        sync.Semaphore
	once:       sync.Once
	counter:    u64
	rw_sum:     u64
	once_runs:  u64
	parent_tid: u64
	child_tid:  u64
	cv_ready:   u32
	futex_word: u32
	produced:   u32
	_pad:       u32
end

region text
	export function worker_entry(raw: *u8)
		local st: *HydroShared = raw as *HydroShared
		st.child_tid = thr.current_id()

		// 1. Mutex contention: 200 locked increments
		local i: u64 = 0
		while i < 200 do
			sync.mutex_lock(&st.mtx)
			st.counter = st.counter + 1
			sync.mutex_unlock(&st.mtx)
			i = i + 1
		end

		// 2. Once race
		if sync.once_begin(&st.once) then
			st.once_runs = st.once_runs + 1
			sync.once_finish(&st.once)
		end

		// 3. RwLock write + read
		sync.rwlock_wlock(&st.rw)
		st.rw_sum = st.rw_sum + 25
		sync.rwlock_wunlock(&st.rw)

		sync.rwlock_rlock(&st.rw)
		sync.rwlock_runlock(&st.rw)

		// 4. Semaphore post
		sync.sem_post(&st.sem)

		// 5. Condvar signal / broadcast
		sync.mutex_lock(&st.mtx)
		st.produced = st.produced + 1
		if st.produced == 2 then
			st.cv_ready = 1
			sync.cond_broadcast(&st.cv)
		else
			sync.cond_signal(&st.cv)
		end
		sync.mutex_unlock(&st.mtx)

		// 6. Futex wake
		atom.store_release_u32(&st.futex_word, 1 as u32)
		sync.futex_wake_one(&st.futex_word)
	end

	export function run_hydro_suite(st: *HydroShared, entry_fn: *const u8, d0: *const thr.ThreadStack, d1: *const thr.ThreadStack): u64
		st.counter = 0
		st.rw_sum = 0
		st.once_runs = 0
		st.child_tid = 0
		st.cv_ready = 0
		st.futex_word = 0
		st.produced = 0

		sync.mutex_init(&st.mtx)
		sync.cond_init(&st.cv)
		sync.rwlock_init(&st.rw)
		sync.sem_init(&st.sem, 0 as u32)
		sync.once_init(&st.once)

		local pid: u64 = thr.current_id()
		if pid == 0 then
			return 1
		end
		st.parent_tid = pid

		if not sync.mutex_trylock(&st.mtx) then
			return 2
		end
		if sync.mutex_trylock(&st.mtx) then
			return 3
		end
		local tw: i64 = sync.cond_wait_timeout_ns(&st.cv, &st.mtx, 1000000 as u64)
		if tw ~= 0 then
			return 4
		end
		sync.mutex_unlock(&st.mtx)

		if sync.sem_trywait(&st.sem) then
			return 5
		end

		local t0: thr.Thread
		local t1: thr.Thread
		local rc0: i64 = thr.spawn(&t0, entry_fn, st as *u8, d0)
		if rc0 ~= 0 then
			return 6
		end
		local rc1: i64 = thr.spawn(&t1, entry_fn, st as *u8, d1)
		if rc1 ~= 0 then
			return 7
		end

		sync.mutex_lock(&st.mtx)
		while st.cv_ready == 0 do
			sync.cond_wait(&st.cv, &st.mtx)
		end
		sync.mutex_unlock(&st.mtx)

		while atom.load_acquire_u32(&st.futex_word) == 0 do
			sync.futex_wait(&st.futex_word, 0 as u32)
		end
		sync.futex_wake_all(&st.futex_word)

		sync.sem_wait(&st.sem)
		sync.sem_wait(&st.sem)

		if sync.once_begin(&st.once) then
			st.once_runs = st.once_runs + 1
			sync.once_finish(&st.once)
		end

		if thr.join(&t0) ~= 0 then
			return 8
		end
		if thr.join(&t1) ~= 0 then
			return 9
		end

		sync.sem_close(&st.sem)

		if st.counter ~= 400 then
			return 10
		end
		if st.rw_sum ~= 50 then
			return 11
		end
		if st.once_runs ~= 1 then
			return 12
		end
		if st.child_tid == 0 or st.child_tid == st.parent_tid then
			return 13
		end

		return 0
	end
end
EOF

"$HYDRO" check "$TMP/worker_app.hydro"
"$HYDRO" compile "$TMP/worker_app.hydro" -o "$TMP/worker_app.asm"
echo "PASS: ./hydro check & ./hydro compile succeeded on worker_app.hydro."

cat > "$TMP/run_hydro_linux.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "worker_app.asm" as app

org 0x400000
emit elf_exe.wx_data(entry=_start, text_end=_text_end, data_end=_mem_end, mem_end=_mem_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0
		frame save abi.lr, locals(d0: thr.ThreadStack, d1: thr.ThreadStack), align 16
			addr.near @t0, h_stack0
			mem64[stack + frame.d0 + thr.ThreadStack.base] = t0
			movi @t0, 16384
			mem64[stack + frame.d0 + thr.ThreadStack.size] = t0

			addr.near @t0, h_stack1
			mem64[stack + frame.d1 + thr.ThreadStack.base] = t0
			movi @t0, 16384
			mem64[stack + frame.d1 + thr.ThreadStack.size] = t0

			addr.near @a0, h_state
			addr.near @a1, app.worker_entry
			addr_stack @a2, frame.d0
			addr_stack @a3, frame.d1
			invoke app.run_hydro_suite
			a0 := res
			sys_trap sys.SYS_EXIT_GROUP
		end
	end

emit atom.text
emit sync.text
emit thr.text
emit app.text

align 4096
_text_end:

align 64
h_state:
	fill 128, 0
align 16
h_stack0:
	fill 16384, 0
align 16
h_stack1:
	fill 16384, 0
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 -I "$TMP" "$TMP/run_hydro_linux.asm" -o "$TMP/run_hydro_x64"
"$SAPPHIRE" build --target aapcs64 -I "$TMP" "$TMP/run_hydro_linux.asm" -o "$TMP/run_hydro_a64"
chmod +x "$TMP/run_hydro_x64" "$TMP/run_hydro_a64"

run_x64 "$TMP/run_hydro_x64"
echo "PASS: Compiled Hydro multi-producer worker suite passed on sysv_x64 (exit 0)."
run_a64 "$TMP/run_hydro_a64"
echo "PASS: Compiled Hydro multi-producer worker suite passed on aapcs64 (exit 0)."

echo "=== ALL STD/OS/THREAD & STD/OS/SYNC UNIFIED TESTS PASSED ==="
