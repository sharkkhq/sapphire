#!/usr/bin/env bash
# Verification suite for Issue #148:
#   std/os/watch.asm + Layer 0 ABI additions in std/abi/{linux,darwin,win32}.asm
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_os_watch.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_os_watch.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee (all 6 OS ABIs) ==="
cat > "$TMP/imp_only.asm" <<'EOF'
import "std/os/watch.asm" as watch

assert watch.WATCH_CREATE == 1
assert watch.WATCH_MODIFY == 2
assert watch.WATCH_RENAME == 4
assert watch.WATCH_REMOVE == 8
assert watch.WATCH_OVERFLOW == 16
assert watch.MIN_SCRATCH_BYTES == 4096
assert watch.WatchEvent.SIZE == 280
assert watch.Watcher.SIZE == 64
EOF

for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_only.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64."

echo "=== 2. Direct --no-simd --contracts --lint --fmt --pin-safe Gate (all 6 ABIs) ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --no-simd --contracts --lint --fmt --pin-safe "$ROOT/std/os/watch.asm"
echo "PASS: Direct 6-ABI check passed with 0 findings."

echo "=== 3. Combined 6-ABI Emitted Pin-Safe Contract Proofs ==="
cat > "$TMP/pin_ld.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15
import "std/os/watch.asm" as watch

if_abi darwin
	org 0x100000000
else
	org 0x400000
end

emit watch.text
EOF

LD_OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64 --contracts "$TMP/pin_ld.asm" 2>&1)
printf '%s\n' "$LD_OUT" | grep -E '^# (target:|check summary:)'
LD_OK=$(printf '%s\n' "$LD_OUT" | grep -c '6 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$LD_OK" -ne 4 ]; then
	printf '%s\n' "$LD_OUT"
	echo "FAIL: Linux/Darwin pin-safe contract proofs failed (expected 4 targets with 6 proven)"
	exit 1
fi

cat > "$TMP/pin_w64.asm" <<'EOF'
import "std/os/watch.asm" as watch

org 0x1000
emit watch.text
align 8
emit watch.iat
align 4
emit watch.idt
align 8
emit watch.rdata
EOF

W64_OUT=$("$SAPPHIRE" check --target win64_x64,win64_a64 --contracts "$TMP/pin_w64.asm" 2>&1)
printf '%s\n' "$W64_OUT" | grep -E '^# (target:|check summary:)'
W64_OK=$(printf '%s\n' "$W64_OUT" | grep -c '8 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$W64_OK" -ne 2 ]; then
	printf '%s\n' "$W64_OUT"
	echo "FAIL: Win64 contract proofs failed (expected 2 targets with 8 proven)"
	exit 1
fi
echo "PASS: All 6 ABIs proven with 0 violated, 0 unproven, 0 findings."

echo "=== 4. Hydro FFI Verification (./hydro check) ==="
if [ -x "$ROOT/hydro" ]; then
	cat > "$TMP/check_watch.hydro" <<'EOF'
import "std/os/watch.asm" as watch

region text
	function smoke(w: *watch.Watcher, scratch: *u8, path: *const u8, ev: *watch.WatchEvent): i64
		local rc: i64 = watch.open(w, scratch, 4096)
		if rc < 0 then
			return rc
		end
		local wd: i64 = watch.add(w, path, 15)
		local fd: i64 = watch.poll_fd(w)
		local got: i64 = watch.next_event(w, ev, 0)
		local rm: i64 = watch.remove(w, wd)
		local cl: i64 = watch.close(w)
		return wd + fd + got + rm + cl
	end
end
EOF
	hydro_out=$("$ROOT/hydro" check "$TMP/check_watch.hydro")
	if [ "$hydro_out" != "ok" ]; then
		echo "FAIL: ./hydro check returned: $hydro_out"
		exit 1
	fi
	echo "PASS: ./hydro check passed for all 6 exported watch.* functions (ok)!"
else
	echo "FAIL: ./hydro binary not found at $ROOT/hydro"
	exit 1
fi

echo "=== 5. Live Dual-Arch Integration Test (sysv_x64 native + aapcs64 qemu) ==="
WATCH_DIR="$TMP/wdir"
mkdir -p "$WATCH_DIR"

cat > "$TMP/watch_e2e.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/watch.asm" as watch
import "std/os/poll.asm" as poll
import "std/os/proc.asm" as proc
import "std/os/vm.asm" as vm
import "std/str.hydro" as str_lib

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit watch.text
emit poll.text
emit proc.text
emit vm.text
emit str_lib.text

align 8
s_dir:       byte "$WATCH_DIR", 0
s_file1:     byte "$WATCH_DIR/hello.txt", 0
s_file2:     byte "$WATCH_DIR/world.txt", 0
s_name1:     byte "hello.txt", 0
s_name2:     byte "world.txt", 0
s_payload:   byte "sapphire-watch-ok\n"
PAYLOAD_LEN = 18

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let wd @ abi.s0, wfd @ abi.s1, ffd @ abi.s2, rcookie @ abi.s3, sbuf @ abi.s4

		frame locals(w: watch.Watcher, ev: watch.WatchEvent, p: poll.Poller, pev: poll.PollEvent), align 16
			// Allocate 4096-byte caller-owned scratch buffer via vm.alloc_rw
			movi @a0, 4096
			invoke vm.alloc_rw
			if rv == 0 then
				a0 = 9
				invoke proc.exit
			end
			sbuf = rv

			// 1. Validation & negative checks
			a0 = 0
			a1 = sbuf
			movi @a2, 4096
			invoke watch.open
			if rv >=s 0 then
				a0 = 10
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			a1 = 0
			movi @a2, 4096
			invoke watch.open
			if rv >=s 0 then
				a0 = 11
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			a1 = sbuf
			a2 = 1024
			invoke watch.open
			if rv >=s 0 then
				a0 = 12
				invoke proc.exit
			end

			a0 = 0
			invoke watch.poll_fd
			t0 = -1
			if rv ~= t0 then
				a0 = 13
				invoke proc.exit
			end

			// 2. Open watcher + add directory watch
			addr_stack @a0, frame.w
			a1 = sbuf
			movi @a2, 4096
			invoke watch.open
			if rv ~= 0 then
				a0 = 20
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			invoke watch.poll_fd
			if rv <s 0 then
				a0 = 21
				invoke proc.exit
			end
			wfd = rv

			addr_stack @a0, frame.w
			addr.near @a1, s_dir
			a2 = watch.WATCH_CREATE | watch.WATCH_MODIFY | watch.WATCH_RENAME | watch.WATCH_REMOVE
			invoke watch.add
			if rv <s 0 then
				a0 = 22
				invoke proc.exit
			end
			wd = rv

			// 3. Idle timeout_ms == 0 and timeout_ms == 5 return 0
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 0
			invoke watch.next_event
			if rv ~= 0 then
				a0 = 23
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 5
			invoke watch.next_event
			if rv ~= 0 then
				a0 = 24
				invoke proc.exit
			end

			// 4. Integrate poll_fd with std/os/poll.asm
			addr_stack @a0, frame.p
			invoke poll.open
			if rv ~= 0 then
				a0 = 25
				invoke proc.exit
			end

			addr_stack @a0, frame.p
			a1 = wfd
			a2 = poll.POLL_READ
			movi @a3, 0xCAFE
			invoke poll.add
			if rv ~= 0 then
				a0 = 26
				invoke proc.exit
			end

			// Poller idle check -> 0
			addr_stack @a0, frame.p
			addr_stack @a1, frame.pev
			a2 = 1
			a3 = 0
			invoke poll.wait
			if rv ~= 0 then
				a0 = 27
				invoke proc.exit
			end

			// 5. Create file hello.txt -> poll.wait == 1, next_event == WATCH_CREATE
			a0 = sys.AT_FDCWD
			addr.near @a1, s_file1
			movi @a2, sys.O_WRCREAT
			movi @a3, 0644
			sys_trap sys.SYS_OPENAT
			if rv <s 0 then
				a0 = 30
				invoke proc.exit
			end
			ffd = rv

			// Verify std/os/poll wakes up with user_data == 0xCAFE
			addr_stack @a0, frame.p
			addr_stack @a1, frame.pev
			a2 = 1
			a3 = 100
			invoke poll.wait
			if rv ~= 1 then
				a0 = 31
				invoke proc.exit
			end
			t0 = mem64[stack + frame.pev + poll.PollEvent.user_data]
			movi @t1, 0xCAFE
			if t0 ~= t1 then
				a0 = 32
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 100
			invoke watch.next_event
			if rv ~= 1 then
				a0 = 33
				invoke proc.exit
			end
			t0 = mem64[stack + frame.ev + watch.WatchEvent.watch_id]
			if t0 ~= wd then
				a0 = 34
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.ev + watch.WatchEvent.mask]
			t0 &= watch.WATCH_CREATE
			if t0 == 0 then
				a0 = 35
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.ev + watch.WatchEvent.name_len]
			if t0 ~= 9 then
				a0 = 36
				invoke proc.exit
			end
			addr_stack @a0, frame.ev + watch.WatchEvent.name
			addr.near @a1, s_name1
			invoke str_lib.eq
			if rv ~= 1 then
				a0 = 37
				invoke proc.exit
			end

			// 6. Write to hello.txt -> WATCH_MODIFY
			a0 = ffd
			addr.near @a1, s_payload
			a2 = PAYLOAD_LEN
			sys_trap sys.SYS_WRITE
			if rv ~= PAYLOAD_LEN then
				a0 = 40
				invoke proc.exit
			end
			a0 = ffd
			sys_trap sys.SYS_CLOSE

			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 100
			invoke watch.next_event
			if rv ~= 1 then
				a0 = 41
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.ev + watch.WatchEvent.mask]
			t0 &= watch.WATCH_MODIFY
			if t0 == 0 then
				a0 = 42
				invoke proc.exit
			end
			addr_stack @a0, frame.ev + watch.WatchEvent.name
			addr.near @a1, s_name1
			invoke str_lib.eq
			if rv ~= 1 then
				a0 = 43
				invoke proc.exit
			end

			// 7. Rename hello.txt -> world.txt -> two WATCH_RENAME events with matching cookie
			a0 = sys.AT_FDCWD
			addr.near @a1, s_file1
			a2 = sys.AT_FDCWD
			addr.near @a3, s_file2
			if_arch x86
				mov r10, @a3
				xor r8d, r8d
			elseif_arch aarch64
				mov x4, 0
			end
			sys_trap sys.SYS_RENAMEAT2
			if rv ~= 0 then
				a0 = 50
				invoke proc.exit
			end

			// First rename event (MOVED_FROM: hello.txt)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 100
			invoke watch.next_event
			if rv ~= 1 then
				a0 = 51
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.ev + watch.WatchEvent.mask]
			t0 &= watch.WATCH_RENAME
			if t0 == 0 then
				a0 = 52
				invoke proc.exit
			end
			rcookie:32 = mem32[stack + frame.ev + watch.WatchEvent.cookie]
			if rcookie == 0 then
				a0 = 53
				invoke proc.exit
			end
			addr_stack @a0, frame.ev + watch.WatchEvent.name
			addr.near @a1, s_name1
			invoke str_lib.eq
			if rv ~= 1 then
				a0 = 54
				invoke proc.exit
			end

			// Second rename event (MOVED_TO: world.txt, same cookie)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 100
			invoke watch.next_event
			if rv ~= 1 then
				a0 = 55
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.ev + watch.WatchEvent.mask]
			t0 &= watch.WATCH_RENAME
			if t0 == 0 then
				a0 = 56
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.ev + watch.WatchEvent.cookie]
			if t0 ~= rcookie then
				a0 = 57
				invoke proc.exit
			end
			addr_stack @a0, frame.ev + watch.WatchEvent.name
			addr.near @a1, s_name2
			invoke str_lib.eq
			if rv ~= 1 then
				a0 = 58
				invoke proc.exit
			end

			// 8. Unlink world.txt -> WATCH_REMOVE
			a0 = sys.AT_FDCWD
			addr.near @a1, s_file2
			a2 = 0
			sys_trap sys.SYS_UNLINKAT
			if rv ~= 0 then
				a0 = 60
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 100
			invoke watch.next_event
			if rv ~= 1 then
				a0 = 61
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.ev + watch.WatchEvent.mask]
			t0 &= watch.WATCH_REMOVE
			if t0 == 0 then
				a0 = 62
				invoke proc.exit
			end
			addr_stack @a0, frame.ev + watch.WatchEvent.name
			addr.near @a1, s_name2
			invoke str_lib.eq
			if rv ~= 1 then
				a0 = 63
				invoke proc.exit
			end

			// 9. Remove watch (IN_IGNORED must be skipped so next_event returns 0)
			addr_stack @a0, frame.w
			a1 = wd
			invoke watch.remove
			if rv ~= 0 then
				a0 = 70
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 0
			invoke watch.next_event
			if rv ~= 0 then
				a0 = 71
				invoke proc.exit
			end

			// 9b. Truncated/oversized InotifyEvent at end of 4096-byte page (must NOT OOB-read)
			t0 = sbuf
			movi @t1, 4080
			t0 += t1
			t1 = 1
			mem32[t0 + sys.InotifyEvent.wd] = t1:32
			movi @t1, sys.IN_CREATE
			mem32[t0 + sys.InotifyEvent.mask] = t1:32
			t1 = 0
			mem32[t0 + sys.InotifyEvent.cookie] = t1:32
			movi @t1, 256
			mem32[t0 + sys.InotifyEvent.len] = t1:32
			movi @t1, 4080
			mem64[stack + frame.w + watch.Watcher.buf_pos] = t1
			movi @t1, 4096
			mem64[stack + frame.w + watch.Watcher.buf_len] = t1

			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			a2 = 0
			invoke watch.next_event
			if rv ~= 0 then
				a0 = 76
				invoke proc.exit
			end
			t0 = mem64[stack + frame.w + watch.Watcher.buf_len]
			if t0 ~= 0 then
				a0 = 77
				invoke proc.exit
			end

			// 10. Close poller + idempotent watch.close
			addr_stack @a0, frame.p
			invoke poll.close
			if rv ~= 0 then
				a0 = 72
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			invoke watch.close
			if rv ~= 0 then
				a0 = 73
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			invoke watch.close
			if rv ~= 0 then
				a0 = 74
				invoke proc.exit
			end

			addr_stack @a0, frame.w
			invoke watch.poll_fd
			t0 = -1
			if rv ~= t0 then
				a0 = 75
				invoke proc.exit
			end

			a0 = sbuf
			movi @a1, 4096
			invoke vm.free

			a0 = 0
			invoke proc.exit
		end
	end

text_end:
align 4096
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/watch_e2e.asm" -o "$TMP/watch_e2e_x64"
chmod +x "$TMP/watch_e2e_x64"
run_x64 "$TMP/watch_e2e_x64"
echo "PASS: sysv_x64 native inotify E2E (create, modify, rename, remove, poll_fd, timeout, idempotent close)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/watch_e2e.asm" -o "$TMP/watch_e2e_a64"
chmod +x "$TMP/watch_e2e_a64"
run_a64 "$TMP/watch_e2e_a64"
echo "PASS: aapcs64 qemu-aarch64 inotify E2E (create, modify, rename, remove, poll_fd, timeout, idempotent close)!"

echo "ALL std/os/watch.asm TESTS PASSED!"
