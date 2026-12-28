#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_std_os_thread_sync_hydro.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Check std/os/thread.hydro and std/os/sync.hydro contracts (sysv_x64, aapcs64) ==="
"$HYDRO" check std/os/thread.hydro
"$HYDRO" check std/os/sync.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted std/os/thread.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted std/os/sync.hydro
echo "  PASS: thread.hydro and sync.hydro contracts proven on sysv_x64 and aapcs64"

echo "=== 2. Compile-fail tests for incompatible worker signatures ==="
if "$HYDRO" check - <<'EOF' >/dev/null 2>&1
import "std/os/thread.hydro" as osthr
region text
function bad_param(x: u64): u64
	return x
end
export function run(t: *osthr.Thread, arg: *u8, st: *const osthr.ThreadStack): i64
	return osthr.spawn(t, bad_param, arg, st)
end
end
EOF
then
	echo "FAIL: expected bad_param worker signature to be rejected"
	exit 1
fi
echo "  PASS: rejected wrong parameter type function(u64): u64"

if "$HYDRO" check - <<'EOF' >/dev/null 2>&1
import "std/os/thread.hydro" as osthr
region text
function bad_ret(arg: *u8)
	local _ = arg
end
export function run(t: *osthr.Thread, arg: *u8, st: *const osthr.ThreadStack): i64
	return osthr.spawn(t, bad_ret, arg, st)
end
end
EOF
then
	echo "FAIL: expected bad_ret worker signature to be rejected"
	exit 1
fi
echo "  PASS: rejected wrong return type function(*u8)"

if "$HYDRO" check - <<'EOF' >/dev/null 2>&1
import "std/os/thread.hydro" as osthr
region text
function bad_arity(arg: *u8, extra: u64): u64
	return (arg as u64) + extra
end
export function run(t: *osthr.Thread, arg: *u8, st: *const osthr.ThreadStack): i64
	return osthr.spawn(t, bad_arity, arg, st)
end
end
EOF
then
	echo "FAIL: expected bad_arity worker signature to be rejected"
	exit 1
fi
echo "  PASS: rejected wrong arity function(*u8, u64): u64"

echo "=== 3. Write Hydro-only runtime test fixture for std/os/thread.hydro + std/os/sync.hydro ==="
cat <<'EOF' > "$TMP/thread_sync_test.hydro"
module_version 1, 0, 0

import "std/os/thread.hydro" as osthr
import "std/os/sync.hydro" as ossync

struct SharedState
	mtx: ossync.Mutex
	cv: ossync.Condvar
	ready: u32
	mode: u32
	counter: u64
	worker_tid: u64
end

region text

function worker_increment(arg: *u8): u64
	local st = arg as *SharedState
	ossync.mutex_lock(&st.mtx)
	st.counter = st.counter + 7
	st.worker_tid = osthr.current_id()
	ossync.mutex_unlock(&st.mtx)
	return 0
end

function worker_signal(arg: *u8): u64
	local st = arg as *SharedState
	ossync.mutex_lock(&st.mtx)
	st.ready = 1
	st.counter = st.counter + 100
	if st.mode == 0 then
		ossync.cond_signal(&st.cv)
	else
		ossync.cond_broadcast(&st.cv)
	end
	ossync.mutex_unlock(&st.mtx)
	return 0
end

export function test_thread_and_sync(): i64
	local st: SharedState
	ossync.mutex_init(&st.mtx)
	ossync.cond_init(&st.cv)
	st.ready = 0
	st.mode = 0
	st.counter = 0
	st.worker_tid = 0

	local thr: osthr.Thread
	local stack_buf: [16384]u8
	local sdesc: osthr.ThreadStack

	// 1. Failed spawn cleanup: undersized stack (< 64 bytes) and null stack base
	osthr.stack_init(&sdesc, &stack_buf[0], 16)
	if osthr.spawn(&thr, worker_increment, (&st) as *u8, &sdesc) >= 0 then
		return 10
	end
	if osthr.is_active(&thr) then
		return 11
	end
	if osthr.join(&thr) >= 0 then
		return 12
	end

	osthr.stack_init(&sdesc, 0 as *u8, 16384)
	if osthr.spawn(&thr, worker_increment, (&st) as *u8, &sdesc) >= 0 then
		return 13
	end
	if osthr.is_active(&thr) then
		return 14
	end

	// 2. Successful spawn/join + caller-owned stack reuse across 3 runs (no cast on worker fn!)
	osthr.stack_init(&sdesc, &stack_buf[0], 16384)
	local run: u32 = 0
	while run < 3 do
		if osthr.spawn(&thr, worker_increment, (&st) as *u8, &sdesc) ~= 0 then
			return 20
		end
		if not osthr.is_active(&thr) then
			return 21
		end
		if osthr.join(&thr) ~= 0 then
			return 22
		end
		if osthr.is_active(&thr) then
			return 23
		end
		// Double-join must fail cleanly
		if osthr.join(&thr) >= 0 then
			return 24
		end
		run = run + 1
	end
	if st.counter ~= 21 then
		return 25
	end
	if st.worker_tid == 0 or st.worker_tid == osthr.current_id() then
		return 26
	end

	// 3. Condvar argument failure vs timeout distinction
	if ossync.cond_wait_timeout(0 as *ossync.Condvar, &st.mtx, 1000000) ~= ossync.WaitStatus.InvalidArg then
		return 30
	end
	if ossync.cond_wait_timeout(&st.cv, 0 as *ossync.Mutex, 1000000) ~= ossync.WaitStatus.InvalidArg then
		return 31
	end

	// 4. Condvar timeout with mutex reacquired on return
	ossync.mutex_lock(&st.mtx)
	local wst = ossync.cond_wait_timeout(&st.cv, &st.mtx, 5000000)
	if wst ~= ossync.WaitStatus.TimedOut then
		ossync.mutex_unlock(&st.mtx)
		return 32
	end
	// Verify mutex was reacquired before returning TimedOut
	if ossync.mutex_trylock(&st.mtx) then
		ossync.mutex_unlock(&st.mtx)
		return 33
	end
	ossync.mutex_unlock(&st.mtx)
	// After unlock, trylock must succeed
	if not ossync.mutex_trylock(&st.mtx) then
		return 34
	end
	ossync.mutex_unlock(&st.mtx)

	// 5. Condvar signal wakeup with mutex reacquired (reusing same Thread + stack_buf)
	st.ready = 0
	st.mode = 0
	if osthr.spawn(&thr, worker_signal, (&st) as *u8, &sdesc) ~= 0 then
		return 40
	end
	ossync.mutex_lock(&st.mtx)
	while st.ready == 0 do
		local sst = ossync.cond_wait_timeout(&st.cv, &st.mtx, 5000000000)
		if sst ~= ossync.WaitStatus.Woken then
			ossync.mutex_unlock(&st.mtx)
			local _ = osthr.join(&thr)
			return 41
		end
	end
	// Mutex must be held after wakeup
	if ossync.mutex_trylock(&st.mtx) then
		ossync.mutex_unlock(&st.mtx)
		local _ = osthr.join(&thr)
		return 42
	end
	local after_sig = st.counter
	ossync.mutex_unlock(&st.mtx)
	if osthr.join(&thr) ~= 0 then
		return 43
	end
	if after_sig ~= 121 then
		return 44
	end

	// 6. Condvar blocking wait + broadcast (reusing same Thread + stack_buf again)
	st.ready = 0
	st.mode = 1
	if osthr.spawn(&thr, worker_signal, (&st) as *u8, &sdesc) ~= 0 then
		return 50
	end
	ossync.mutex_lock(&st.mtx)
	while st.ready == 0 do
		local bst = ossync.cond_wait(&st.cv, &st.mtx)
		if bst ~= ossync.WaitStatus.Woken then
			ossync.mutex_unlock(&st.mtx)
			local _ = osthr.join(&thr)
			return 51
		end
	end
	local after_bcast = st.counter
	ossync.mutex_unlock(&st.mtx)
	if osthr.join(&thr) ~= 0 then
		return 52
	end
	if after_bcast ~= 221 then
		return 53
	end

	return 0
end

end
EOF

"$HYDRO" check "$TMP/thread_sync_test.hydro"

cat <<EOF > "$TMP/driver.asm"
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/thread.asm" as rawthr
import "std/os/sync.asm" as rawsync
import "std/os/thread.hydro" as osthr
import "std/os/sync.hydro" as ossync
import "$TMP/thread_sync_test.hydro" as tmod

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0
		let r0 @ abi.ret0

		invoke tmod.test_thread_and_sync
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end

emit tmod.text
emit osthr.text
emit ossync.text
emit rawthr.text
emit rawsync.text

text_end:
align 0x1000
mem_end:
EOF

echo "=== 4. Build & run on Linux sysv_x64 ==="
"$SAPPHIRE" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/test_x64"
	echo "  PASS: sysv_x64 runtime test"
else
	echo "  SKIP: sysv_x64 runner unavailable"
fi

echo "=== 5. Build & run on Linux aapcs64 ==="
"$SAPPHIRE" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
	run_a64 "$TMP/test_a64"
	echo "  PASS: aapcs64 runtime test"
else
	echo "  SKIP: aapcs64 runner unavailable"
fi

echo "ALL PASS: test_std_os_thread_sync_hydro.sh"
