#!/usr/bin/env bash
# Verification suite for Issue #139:
#   std/os/poll.asm (open_with_storage, wakeup, POLL_WAKEUP, SCRATCH_PER_SLOT, 6-ABI parity)
#   std/os/time.asm (clock_monotonic_ns, clock_realtime_ns, sleep_ns, sleep_until_ns, 6-ABI parity)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
HYDRO="$(realpath "${HYDRO:-$ROOT/hydro}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_os_time_poll.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_os_time_poll.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee (all 6 OS ABIs) ==="
cat > "$TMP/imp_only.asm" <<'EOF'
import "std/os/poll.asm" as poll
import "std/os/time.asm" as os_time

assert poll.POLL_READ == 1
assert poll.POLL_WRITE == 2
assert poll.POLL_ERR == 4
assert poll.POLL_HUP == 8
assert poll.POLL_WAKEUP == 16
assert poll.MAX_SLOTS == 64
assert poll.SCRATCH_PER_SLOT == 24
assert poll.PollEvent.SIZE == 16
EOF

for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_only.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across all 6 OS ABIs."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe Gates (all 6 OS ABIs) ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --no-simd --contracts --lint --fmt --pin-safe "$ROOT/std/os/poll.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --no-simd --contracts --lint --fmt --pin-safe "$ROOT/std/os/time.asm"
echo "PASS: Direct 6-ABI --contracts --lint --fmt --pin-safe gates passed with 0 findings."

echo "=== 3. Combined 6-ABI Emitted Pin-Safe Contract Proofs ==="
cat > "$TMP/pin_6abi.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15, win64_x64:r15, win64_a64:x28
import "std/atomic.asm" as atom
import "std/os/sync.asm" as os_sync
import "std/os/io.asm" as os_io
import "std/os/poll.asm" as poll
import "std/os/time.asm" as os_time
import "std/os/proc.asm" as os_proc
import "std/os/thread.asm" as os_thr

if_abi darwin
	org 0x100000000
elseif_abi win64
	org 0x1000
else
	org 0x400000
end

emit atom.text
emit os_sync.text
emit os_io.text
emit poll.text
emit os_time.text
emit os_proc.text
emit os_thr.text

if_abi win64
	emit os_sync.iat
	emit os_io.iat
	emit poll.iat
	emit os_time.iat
	emit os_proc.iat
	emit os_thr.iat
	emit os_sync.idt
	emit os_io.idt
	emit poll.idt
	emit os_time.idt
	emit os_proc.idt
	emit os_thr.idt
	emit os_sync.rdata
	emit os_io.rdata
	emit poll.rdata
	emit os_time.rdata
	emit os_proc.rdata
	emit os_thr.rdata
end
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --no-simd --contracts "$TMP/pin_6abi.asm" > "$TMP/pin_6abi.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_6abi.out"
echo "PASS: Combined 6-ABI emitted pin-safe contract proofs passed (0 violated, 0 unproven, 0 findings)."

echo "=== 4. Hydro FFI Verification (./hydro check on all 12 poll + time functions) ==="
cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/os/poll.asm" as poll
import "std/os/time.asm" as os_time

region text
	function test_all(p: *poll.Poller, scratch: *u8, ev: *poll.PollEvent): i64
		local t0: u64 = os_time.clock_monotonic_ns()
		local t1: u64 = os_time.clock_realtime_ns()
		local r0: i64 = os_time.sleep_ns(1000)
		local r1: i64 = os_time.sleep_until_ns(t0 + 1000)
		local r2: i64 = poll.open(p)
		local r3: i64 = poll.open_with_storage(p, scratch, 256)
		local r4: i64 = poll.add(p, 3, 1, 1)
		local r5: i64 = poll.modify(p, 3, 2, 2)
		local r6: i64 = poll.remove(p, 3)
		local r7: i64 = poll.wait(p, ev, 4, 0)
		local r8: i64 = poll.wakeup(p)
		local r9: i64 = poll.close(p)
		if t1 == 0 then
			return -1
		end
		return r0 + r1 + r2 + r3 + r4 + r5 + r6 + r7 + r8 + r9
	end
end
EOF

hydro_out="$("$HYDRO" check "$TMP/check_hydro.hydro")"
if [ "$hydro_out" != "ok" ]; then
	echo "FAIL: ./hydro check returned: $hydro_out"
	exit 1
fi
echo "PASS: ./hydro check importing std/os/poll.asm & std/os/time.asm -> ok."

echo "=== 5. Dual-Arch Runtime Test: realtime, sleep_ns, sleep_until_ns & cross-thread poll.wakeup ==="
cat > "$TMP/rt_time_poll.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/os/sync.asm" as sync
import "std/os/poll.asm" as poll
import "std/os/time.asm" as os_time
import "std/os/thread.asm" as thr
import "std/os/proc.asm" as proc
import "std/os/io.asm" as os_io

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit atom.text
emit sync.text
emit os_io.text
emit os_time.text
emit poll.text
emit thr.text
emit proc.text

// Worker thread: sleeps 10 ms then calls poll.wakeup(poller_ptr)
align 16
waker_fn:
	do
		let a0 @ abi.arg0, s_p @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_p = a0
			movi @a0, 10000000
			invoke os_time.sleep_ns
			a0 = s_p
			invoke poll.wakeup
		end
		ret
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_t0 @ abi.s0, s_t1 @ abi.s1, s_deadline @ abi.s2

		frame locals(poller: poll.Poller, evs: u8[128], scratch: u8[64], ctid: u32), align 16
			// 1. clock_realtime_ns sanity (> 2023-11-14 = 1.7e18 ns, < 2033-05-18 = 2.0e18 ns)
			invoke os_time.clock_realtime_ns
			movi @t0, 1700000000000000000
			if rv <u t0 then
				a0 = 10
				invoke proc.exit
			end
			movi @t0, 2000000000000000000
			if rv >u t0 then
				a0 = 11
				invoke proc.exit
			end

			// 2. sleep_ns(0) returns 0
			a0 = 0
			invoke os_time.sleep_ns
			if rv ~= 0 then
				a0 = 12
				invoke proc.exit
			end

			// 3. sleep_ns(5_000_000) sleeps >= 4 ms
			invoke os_time.clock_monotonic_ns
			s_t0 = rv
			movi @a0, 5000000
			invoke os_time.sleep_ns
			if rv ~= 0 then
				a0 = 13
				invoke proc.exit
			end
			invoke os_time.clock_monotonic_ns
			s_t1 = rv
			s_t1 -= s_t0
			movi @t0, 4000000
			if s_t1 <u t0 then
				a0 = 14
				invoke proc.exit
			end

			// 4. sleep_until_ns(now + 5_000_000) wakes at/after deadline
			invoke os_time.clock_monotonic_ns
			movi @t0, 5000000
			s_deadline = rv
			s_deadline += t0
			a0 = s_deadline
			invoke os_time.sleep_until_ns
			if rv ~= 0 then
				a0 = 15
				invoke proc.exit
			end
			invoke os_time.clock_monotonic_ns
			if rv <u s_deadline then
				a0 = 16
				invoke proc.exit
			end

			// 5. Negative wakeup(0) check
			a0 = 0
			invoke poll.wakeup
			if rv >=s 0 then
				a0 = 17
				invoke proc.exit
			end

			// 6. open_with_storage succeeds
			addr_stack @a0, frame.poller
			addr_stack @a1, frame.scratch
			a2 = 256
			invoke poll.open_with_storage
			if rv ~= 0 then
				a0 = 18
				invoke proc.exit
			end

			// 7. Cross-thread wakeup unblocks blocking poll.wait(..., 5000) within < 200 ms
			t0 = 0
			mem32[stack + frame.ctid] = t0:32
			invoke os_time.clock_monotonic_ns
			s_t0 = rv

			addr.near @a0, waker_fn
			addr_stack @a1, frame.poller
			addr.near @a2, worker_stack_top
			addr_stack @a3, frame.ctid
			invoke thr.spawn_raw
			if rv <s 0 then
				a0 = 19
				invoke proc.exit
			end

			addr_stack @a0, frame.poller
			addr_stack @a1, frame.evs
			a2 = 8
			a3 = 5000
			invoke poll.wait
			if rv ~= 1 then
				a0 = 20
				invoke proc.exit
			end

			invoke os_time.clock_monotonic_ns
			s_t1 = rv
			s_t1 -= s_t0
			// Must have unblocked well before the 5000 ms timeout (< 500 ms even under qemu)
			movi @t0, 500000000
			if s_t1 >=u t0 then
				a0 = 21
				invoke proc.exit
			end

			// Event must be POLL_WAKEUP with fd == -1
			t0:32 = mem32[stack + frame.evs + poll.PollEvent.events]
			if t0 ~= poll.POLL_WAKEUP then
				a0 = 22
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.evs + poll.PollEvent.fd]
			t0 = sext32(t0)
			t1 = -1
			if t0 ~= t1 then
				a0 = 23
				invoke proc.exit
			end

			// wake_fd must have been drained: non-blocking wait returns 0
			addr_stack @a0, frame.poller
			addr_stack @a1, frame.evs
			a2 = 8
			a3 = 0
			invoke poll.wait
			if rv ~= 0 then
				a0 = 24
				invoke proc.exit
			end

			// Join worker thread
			addr_stack @a0, frame.ctid
			invoke thr.join_raw

			// Close poller; wakeup after close must return < 0 (-EBADF)
			addr_stack @a0, frame.poller
			invoke poll.close
			if rv ~= 0 then
				a0 = 25
				invoke proc.exit
			end
			addr_stack @a0, frame.poller
			invoke poll.wakeup
			if rv >=s 0 then
				a0 = 26
				invoke proc.exit
			end

			a0 = os_io.STDOUT_FD
			addr.near @a1, s_ok
			a2 = 13
			invoke os_io.write_all
			a0 = 0
			invoke proc.exit
		end
	end

s_ok:
	byte "TIME_POLL_OK", 10

text_end:
align 0x1000
region bss, nobits
	worker_stack:     reserve u8[16384]
	worker_stack_top:
	mem_end:
end
emit bss
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/rt_time_poll.asm" -o "$TMP/rt_x64"
chmod +x "$TMP/rt_x64"
out_x64="$(run_x64 "$TMP/rt_x64")"
if [ "$out_x64" != "TIME_POLL_OK" ]; then
	echo "FAIL: sysv_x64 output was '$out_x64' (expected TIME_POLL_OK)"
	exit 1
fi
echo "PASS: sysv_x64 realtime + sleep_ns + sleep_until_ns + cross-thread poll.wakeup passed ($out_x64)."

"$SAPPHIRE" build --target aapcs64 "$TMP/rt_time_poll.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_a64"
out_a64="$(run_a64 "$TMP/rt_a64")"
if [ "$out_a64" != "TIME_POLL_OK" ]; then
	echo "FAIL: aapcs64 output was '$out_a64' (expected TIME_POLL_OK)"
	exit 1
fi
echo "PASS: aapcs64 realtime + sleep_ns + sleep_until_ns + cross-thread poll.wakeup passed ($out_a64)."

echo "=== 6. Native x86_64 Execution of Win64 poll.open_with_storage (256-slot dynamic storage) ==="
# Assemble real win64_x64 std/os/poll.asm with a fixed jump table + mock IAT stubs so we can execute
# Win64 open_with_storage(p, scratch, 256), add x256, add #257 -> -ENOSPC, modify, remove, re-add, close!
cat > "$TMP/win64_poll_blob.asm" <<'EOF'
import "std/os/poll.asm" as poll

org 0x500000

// Header table at 0x500000: function pointers + IAT patch address
qword poll.open_with_storage
qword poll.add
qword poll.modify
qword poll.remove
qword poll.close
qword poll.iat_socket
qword poll.Poller.SIZE
qword poll.SCRATCH_PER_SLOT

align 16
emit poll.text
align 16
emit poll.iat
emit poll.idt
emit poll.rdata
EOF

"$SAPPHIRE" build --target win64_x64 "$TMP/win64_poll_blob.asm" -o "$TMP/win64_poll_blob.bin"

cat > "$TMP/run_win64_slots.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/io.asm" as os_io
import "std/os/proc.asm" as proc

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit os_io.text
emit proc.text

align 16
stub_socket_fail:
	mov rax, -1
	ret

align 16
_start:
	// Map 0x500000 RWX (64 KiB)
	mov rdi, 0x500000
	mov rsi, 0x10000
	mov edx, sys.PROT_READ | sys.PROT_WRITE | sys.PROT_EXEC
	mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS | sys.MAP_FIXED
	mov r8, -1
	xor r9d, r9d
	mov eax, sys.SYS_MMAP
	syscall
	cmp rax, 0x500000
	jne .fail1

	// Open blob file and read into 0x500000
	mov edi, sys.AT_FDCWD
	lea rsi, [rel blob_path]
	xor edx, edx
	xor r10d, r10d
	mov eax, sys.SYS_OPENAT
	syscall
	test rax, rax
	js .fail2
	mov r12, rax

	mov rdi, r12
	mov rsi, 0x500000
	mov edx, 0x10000
	mov eax, sys.SYS_READ
	syscall
	test rax, rax
	jle .fail3

	mov rdi, r12
	mov eax, sys.SYS_CLOSE
	syscall

	// Patch Win64 poll.iat_socket -> stub_socket_fail (returns INVALID_SOCKET = -1)
	mov rbx, 0x500000
	mov rcx, [rbx + 40]             // &poll.iat_socket
	lea rax, [rel stub_socket_fail]
	mov [rcx], rax

	// Call Win64 open_with_storage(rcx=&poller, rdx=&scratch, r8d=256)
	sub rsp, 48
	lea rcx, [rel w_poller]
	lea rdx, [rel w_scratch]
	mov r8d, 256
	call qword [rbx + 0]
	test rax, rax
	jnz .fail4

	// Add 256 sockets (fd = 1000..1255, user_data = 0x10000 + i)
	xor r13d, r13d
.add_lp:
	cmp r13d, 256
	jae .add_done
	lea rcx, [rel w_poller]
	lea rdx, [r13 + 1000]
	mov r8d, 1                      // POLL_READ
	lea r9, [r13 + 0x10000]
	call qword [rbx + 8]            // poll.add
	test rax, rax
	jnz .fail5
	inc r13
	jmp .add_lp
.add_done:

	// 257th socket must return -ENOSPC (-28)
	lea rcx, [rel w_poller]
	mov rdx, 9999
	mov r8d, 1
	mov r9, 0x9999
	call qword [rbx + 8]
	cmp rax, -28
	jne .fail6

	// Modify slot 255 (fd = 1255)
	lea rcx, [rel w_poller]
	mov rdx, 1255
	mov r8d, 3                      // POLL_READ | POLL_WRITE
	mov r9, 0xBEEF
	call qword [rbx + 16]           // poll.modify
	test rax, rax
	jnz .fail7

	// Remove fd = 1100
	lea rcx, [rel w_poller]
	mov rdx, 1100
	call qword [rbx + 24]           // poll.remove
	test rax, rax
	jnz .fail8

	// Now adding fd = 9999 must succeed (0)
	lea rcx, [rel w_poller]
	mov rdx, 9999
	mov r8d, 1
	mov r9, 0x9999
	call qword [rbx + 8]
	test rax, rax
	jnz .fail9

	// Close poller
	lea rcx, [rel w_poller]
	call qword [rbx + 32]           // poll.close
	test rax, rax
	jnz .fail10
	add rsp, 48

	mov rdi, os_io.STDOUT_FD
	lea rsi, [rel s_ok]
	mov edx, 14
	call os_io.write_all
	xor edi, edi
	call proc.exit

.fail1:  mov edi, 1
	call proc.exit
.fail2:  mov edi, 2
	call proc.exit
.fail3:  mov edi, 3
	call proc.exit
.fail4:  mov edi, 4
	call proc.exit
.fail5:  mov edi, 5
	call proc.exit
.fail6:  mov edi, 6
	call proc.exit
.fail7:  mov edi, 7
	call proc.exit
.fail8:  mov edi, 8
	call proc.exit
.fail9:  mov edi, 9
	call proc.exit
.fail10: mov edi, 10
	call proc.exit

blob_path:
	byte "$TMP/win64_poll_blob.bin", 0
s_ok:
	byte "WIN64_256_OK!", 10, 0

text_end:
align 0x1000
region bss, nobits
	w_poller:  reserve u8[2048]
	w_scratch: reserve u8[256 * 24]
	mem_end:
end
emit bss
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/run_win64_slots.asm" -o "$TMP/run_win64_slots"
chmod +x "$TMP/run_win64_slots"
out_w64="$(run_x64 "$TMP/run_win64_slots")"
if [ "$out_w64" != "WIN64_256_OK!" ]; then
	echo "FAIL: win64 256-slot test output was '$out_w64' (expected WIN64_256_OK!)"
	exit 1
fi
echo "PASS: Native x86_64 execution of win64_x64 poll.open_with_storage(256 slots) passed ($out_w64)."

echo "ALL std/os/time & std/os/poll (Issue #139) TESTS PASSED!"
