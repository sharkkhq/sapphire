#!/usr/bin/env bash
# tests/test_std_os_lock.sh — std/os/lock.asm verification suite (Issue #290)
# Covers: 0-byte import across 6 ABIs, contract/lint/fmt/pin-safe proofs, Hydro FFI,
# Linux dual-arch (sysv_x64 + aapcs64) multi-process contention/timeout/death/race,
# and native Windows PE32+ x64 fixture (built here, optionally run via WSL2 interop).
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
HYDRO="$(realpath "${HYDRO:-$ROOT/hydro}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_os_lock.XXXXXX)"
WIN_TMP=""
cleanup() {
	rm -rf "$TMP"
	if [ -n "$WIN_TMP" ] && [ -d "$WIN_TMP" ]; then
		rm -rf "$WIN_TMP" 2>/dev/null || true
	fi
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

echo "=== 1. Zero-Byte Import Guarantee Across All 6 OS ABIs ==="
cat > "$TMP/imp_lock.asm" <<'EOF'
import "std/os/lock.asm" as lock

assert lock.Lock.SIZE == 32
assert lock.Lock.ALIGN == 8
assert lock.LockHolder.SIZE == 80
assert lock.LockHolder.ALIGN == 8
assert lock.BUSY == 1
assert lock.UNKNOWN == 2
assert lock.ERR_INVAL == -22
assert lock.ERR_LABEL == -34
assert lock.ERR_PATH == -36
assert lock.STATE_INVALID == 3
EOF
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_lock.asm" -o "$TMP/imp_${target}.bin"
	sz="$(wc -c < "$TMP/imp_${target}.bin" | tr -d ' ')"
	if [ "$sz" -ne 0 ]; then
		fail "import-only std/os/lock.asm emitted $sz bytes on $target (expected 0)"
	fi
done
echo "PASS: 0 bytes emitted on import across all 6 ABIs."

echo "=== 2. Direct 6-ABI Contracts, Lint, Format, Pin-Safe & Alignment Audit ==="
python3 - "$ROOT" <<'PY'
import re, sys
root = sys.argv[1]
files = [
    "std/os/lock.asm",
    "tests/fixtures/lock/linux.asm",
    "tests/windows/lock.asm",
]
label_re = re.compile(r'^\s*[A-Za-z_][A-Za-z0-9_.]*:')
align_re = re.compile(r'^\s*align\b')
for rel in files:
    lines = open(root + "/" + rel).read().splitlines()
    for i, line in enumerate(lines):
        if not align_re.match(line):
            continue
        j = i + 1
        while j < len(lines) and (lines[j].strip() == "" or lines[j].lstrip().startswith("//")):
            j += 1
        if j >= len(lines) or not label_re.match(lines[j]):
            raise SystemExit(f"FAIL: alignment directive not immediately before a label in {rel}:{i+1} -> {line.strip()}")
PY
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64 \
	--check-unemitted --contracts --lint --fmt --pin-safe --failures-only \
	"$ROOT/std/os/lock.asm"
echo "PASS: std/os/lock.asm passed direct 6-ABI gate with 0 findings."

echo "=== 3. Emitted Pin-Safe Contract Proof (all 6 ABIs) ==="
cat > "$TMP/pin_lock.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15, win64_x64:r15, win64_a64:x28
import "std/os/lock.asm" as lock

if_abi darwin
	org 0x100000000
elseif_abi win64
	org 0x1000
else
	org 0x400000
end

emit lock.text
if_abi win64
	emit lock.iat
	emit lock.idt
	emit lock.rdata
end
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64 \
	--contracts "$TMP/pin_lock.asm" > "$TMP/pin_lock.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_lock.out"
clean="$(grep -c '0 violated, 0 unproven, 0 findings' "$TMP/pin_lock.out" || true)"
if [ "$clean" -ne 6 ]; then
	cat "$TMP/pin_lock.out"
	fail "expected 6 clean emitted contract summaries, got $clean"
fi
echo "PASS: self-contained lock.text emitted proof clean on 6/6 targets."

echo "=== 4. Hydro FFI Check ==="
cat > "$TMP/check_lock.hydro" <<'EOF'
import "std/os/lock.asm" as lock

const assert(sizeof(lock.Lock) == 32)
const assert(sizeof(lock.LockHolder) == 80)

region text
	export function exercise_lock(lk: *lock.Lock, lk2: *lock.Lock, path: *const u8, label: *const u8, info: *lock.LockHolder): i64
		local o: i64 = lock.open(lk, path)
		local t0: i64 = lock.try(lk)
		local t1: i64 = lock.try_labeled(lk, label, 5 as usize)
		local a0: i64 = lock.acquire(lk2, 1000000 as u64)
		local a1: i64 = lock.acquire_labeled(lk2, 1000000 as u64, label, 5 as usize)
		local h: i64 = lock.holder(lk2, info)
		local r: i64 = lock.release(lk)
		local c: i64 = lock.close(lk)
		return o + t0 + t1 + a0 + a1 + h + r + c + (lock.BUSY as i64) + (lock.UNKNOWN as i64) + (lock.ERR_INVAL as i64) + (lock.ERR_LABEL as i64) + (lock.STATE_INVALID as i64)
	end
end
EOF
hyd_out="$("$HYDRO" check "$TMP/check_lock.hydro")"
if [ "$hyd_out" != "ok" ]; then
	fail "hydro check returned: $hyd_out"
fi
echo "PASS: Hydro FFI check passed (ok)."

echo "=== 5. Linux Dual-Arch Multi-Process Contention, Timeout, Death & Race Tests ==="
HELPER_X64="$TMP/lock_helper_x64"
HELPER_A64="$TMP/lock_helper_a64"
"$SAPPHIRE" build --target sysv_x64 "$ROOT/tests/fixtures/lock/linux.asm" -o "$HELPER_X64"
chmod +x "$HELPER_X64"
"$SAPPHIRE" build --target aapcs64 "$ROOT/tests/fixtures/lock/linux.asm" -o "$HELPER_A64"
chmod +x "$HELPER_A64"

run_linux_suite() {
	local label="$1"
	local -a cmd=("${@:2}")
	local p="$TMP/$label"
	mkdir -p "$p"

	# Negative API/state checks + timed timeout using two handles in one process.
	"${cmd[@]}" N "$p/neg.lock" || fail "$label: negative API/state checks failed ($?)"
	"${cmd[@]}" W "$p/reuse.lock" || fail "$label: timed acquire timeout check failed ($?)"

	# Paused waiter regression: deadline rechecked after sleep before retry.
	"${cmd[@]}" H "$p/late.lock" late-holder >/dev/null &
	local lhpid=$!
	local lpid="" lok=0
	for _ in $(seq 1 300); do
		if lpid="$("${cmd[@]}" T "$p/late.lock" late-holder 2>/dev/null)"; then
			lok=1
			break
		fi
		sleep 0.01
	done
	[ "$lok" -eq 1 ] || fail "$label: late-test holder never became observable"
	"${cmd[@]}" s "$p/late.lock" late-waiter > "$p/late.out" 2>/dev/null &
	local wpid=$!
	local saw_wait=0
	for _ in $(seq 1 300); do
		if grep -q "WAIT" "$p/late.out" 2>/dev/null; then
			saw_wait=1
			break
		fi
		sleep 0.01
	done
	[ "$saw_wait" -eq 1 ] || fail "$label: timed waiter never printed WAIT"
	sleep 0.05
	kill -STOP "$wpid"
	sleep 0.6
	kill -9 "$lhpid" 2>/dev/null || true
	wait "$lhpid" 2>/dev/null || true
	kill -CONT "$wpid"
	wait "$wpid" || fail "$label: timed waiter failed ($?)"
	grep -q "TIMEOUT" "$p/late.out" || fail "$label: stopped waiter acquired after deadline (got '$(tr -d '\n' < "$p/late.out")')"
	"${cmd[@]}" d "$p/late.lock" || fail "$label: lock not free after stopped waiter timeout"

	# Owner death: SIGKILL must release the OS lock; stale metadata must not lie.
	"${cmd[@]}" H "$p/death.lock" doomed-child >/dev/null &
	local hpid=$!
	local holder_pid="" ok=0
	for _ in $(seq 1 300); do
		if holder_pid="$("${cmd[@]}" T "$p/death.lock" doomed-child 2>/dev/null)"; then
			ok=1
			break
		fi
		sleep 0.01
	done
	[ "$ok" -eq 1 ] || fail "$label: holder never became observable"
	[ "$holder_pid" = "$hpid" ] || fail "$label: holder pid mismatch ($holder_pid != $hpid)"
	kill -9 "$hpid"
	wait "$hpid" 2>/dev/null || true
	"${cmd[@]}" d "$p/death.lock" || fail "$label: holder diagnostics lied after SIGKILL"
	"${cmd[@]}" A "$p/death.lock" after-death || fail "$label: acquire after owner death failed"

	# Graceful handoff: parent blocks until brief child releases, then acquires.
	"${cmd[@]}" h "$p/grace.lock" grace-child >/dev/null &
	local gpid=$!
	holder_pid=""
	ok=0
	for _ in $(seq 1 300); do
		if holder_pid="$("${cmd[@]}" T "$p/grace.lock" grace-child 2>/dev/null)"; then
			ok=1
			break
		fi
		sleep 0.01
	done
	[ "$ok" -eq 1 ] || fail "$label: grace holder never became observable"
	[ "$holder_pid" = "$gpid" ] || fail "$label: grace holder pid mismatch ($holder_pid != $gpid)"
	local wout
	wout="$("${cmd[@]}" w "$p/grace.lock" grace-parent)" || fail "$label: timed wait after graceful release failed"
	[ "$wout" = "ACQUIRED" ] || fail "$label: unexpected timed-wait output '$wout'"
	wait "$gpid" || fail "$label: brief holder exit status nonzero"

	# Mutually exclusive shared counter across 4 contending processes (4 x 50 increments = 200).
	printf '\0\0\0\0\0\0\0\0' > "$p/data.bin"
	local -a wpids=()
	local i
	for i in 1 2 3 4; do
		"${cmd[@]}" C "$p/race.lock" "w$i" "$p/data.bin" &
		wpids+=("$!")
	done
	for i in "${!wpids[@]}"; do
		wait "${wpids[$i]}" || fail "$label: worker $i failed"
	done
	"${cmd[@]}" V "$p/data.bin" || fail "$label: shared counter lost updates under contention"
}

if [ "$X64_CAN_RUN" -eq 1 ]; then
	if [ "$HOST_ARCH" = "x86_64" ]; then
		run_linux_suite sysv_x64 "$HELPER_X64"
	else
		run_linux_suite sysv_x64 "$X64_QEMU" "$HELPER_X64"
	fi
	echo "PASS: Linux sysv_x64 native multi-process suite passed."
else
	echo "INFO: sysv_x64 execution unavailable; skipped."
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	if [ "$HOST_ARCH" = "aarch64" ]; then
		run_linux_suite aapcs64 "$HELPER_A64"
	elif [ -n "$A64_SYSROOT" ]; then
		run_linux_suite aapcs64 "$A64_QEMU" -L "$A64_SYSROOT" "$HELPER_A64"
	else
		run_linux_suite aapcs64 "$A64_QEMU" "$HELPER_A64"
	fi
	echo "PASS: Linux aapcs64 multi-process suite passed."
else
	echo "INFO: aapcs64 execution unavailable; skipped."
fi

echo "=== 6. Windows PE32+ x64 Fixture Build (and Optional WSL Interop Run) ==="
WIN_EXE="$TMP/lock_win64_x64.exe"
"$SAPPHIRE" build --target win64_x64 "$ROOT/tests/windows/lock.asm" -o "$WIN_EXE"
"$SAPPHIRE" check --target win64_x64 --contracts --lint --fmt --failures-only "$ROOT/tests/windows/lock.asm" >/dev/null
echo "PASS: built Windows PE32+ x64 fixture ($(wc -c < "$WIN_EXE" | tr -d ' ') bytes) with clean contracts."

win64_detect
if [ "$WIN64_X64_CAN_RUN" -eq 1 ] || [ "$WIN64_A64_CAN_RUN" -eq 1 ]; then
	WIN_TMP="$(win64_mktemp_dir sapphire_lock)"
	cp "$WIN_EXE" "$WIN_TMP/lock_win64_x64.exe"
	chmod +x "$WIN_TMP/lock_win64_x64.exe"
	OUT="$("$WIN_TMP/lock_win64_x64.exe" | tr -d '\r')"
	if [ "$OUT" != "LOCK_WIN64_OK" ]; then
		fail "native Windows fixture output='$OUT' (expected LOCK_WIN64_OK)"
	fi
	echo "PASS: native Windows x64 fixture passed (LOCK_WIN64_OK)."
else
	echo "INFO: No WSL2 Windows interop detected; native Windows run skipped."
fi

echo "ALL LOCK TESTS PASSED!"
