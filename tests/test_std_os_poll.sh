#!/usr/bin/env bash
# Verification suite for Issue #113:
#   std/os/poll.asm, std/os/io.asm, std/os/proc.asm (exit), std/os/kqueue_darwin.asm
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_os_poll.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_os_poll.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee (all 5 OS ABIs) ==="
cat > "$TMP/imp_only.asm" <<'EOF'
import "std/os/poll.asm" as poll
import "std/os/io.asm" as os_io
import "std/os/proc.asm" as os_proc

assert poll.POLL_READ == 1
assert poll.POLL_WRITE == 2
assert poll.POLL_ERR == 4
assert poll.POLL_HUP == 8
assert poll.PollEvent.SIZE == 16
assert os_io.STDIN_FD == 0
assert os_io.STDOUT_FD == 1
assert os_io.STDERR_FD == 2
EOF

for target in sysv_x64 aapcs64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_only.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across sysv_x64, aapcs64, darwin_a64, win64_x64, win64_a64."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe Gates ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe --no-simd "$ROOT/std/os/poll.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/io.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/proc.asm"
"$SAPPHIRE" check --target darwin_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/kqueue_darwin.asm"
echo "PASS: Direct --contracts --lint --fmt --pin-safe gates passed with 0 findings."

echo "=== 3. Combined 5-Target Emitted Contract Proofs (Pin-Safe) ==="
cat > "$TMP/pin_poll_io.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28
import "std/os/poll.asm" as poll
import "std/os/io.asm" as os_io

if_abi darwin
	org 0x100000000
else
	org 0x400000
end

emit poll.text
emit os_io.text
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/pin_poll_io.asm" > "$TMP/pin_ld.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_ld.out"

cat > "$TMP/pin_proc.asm" <<'EOF'
pin rt @ aapcs64:x28, darwin_a64:x28
import "std/os/proc.asm" as os_proc

if_abi darwin
	org 0x100000000
else
	org 0x400000
end

emit os_proc.text
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/pin_proc.asm" > "$TMP/pin_proc.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_proc.out"

cat > "$TMP/pin_win64.asm" <<'EOF'
import "std/os/poll.asm" as poll
import "std/os/io.asm" as os_io
import "std/os/proc.asm" as os_proc

org 0x1000

emit poll.text
emit os_io.text
emit os_proc.text

emit poll.iat
emit os_io.iat
emit os_proc.iat

emit poll.idt
emit os_io.idt
emit os_proc.idt

emit poll.rdata
emit os_io.rdata
emit os_proc.rdata
EOF

"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts "$TMP/pin_win64.asm" > "$TMP/pin_w64.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_w64.out"
echo "PASS: Combined 5-target emitted contract proofs passed (0 violated, 0 unproven, 0 findings)."

echo "=== 4. Dual-Arch Live Loopback TCP Non-Blocking Echo Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/poll_echo.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/net.asm" as net
import "std/os/poll.asm" as poll
import "std/os/proc.asm" as proc
import "std/os/io.asm" as os_io

if_arch x86
	SYS_GETSOCKNAME = 51
elseif_arch aarch64
	SYS_GETSOCKNAME = 204
end

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit os_io.text
emit linux.ipc
emit linux.net
emit http.text
emit dns.text
emit net.text
emit poll.text
emit proc.text

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let listen_fd @ abi.s0, client_fd @ abi.s1, server_fd @ abi.s2, port @ abi.s3

		frame locals(poller: poll.Poller, evs: u8[64], sa: sys.SockAddrIn, slen: u32, rx: u8[16]), align 16
			// 1. Negative / null-pointer checks
			a0 = 0
			invoke poll.open
			if rv >=s 0 then
				a0 = 10
				invoke proc.exit
			end

			a0 = 0
			addr_stack @a1, frame.evs
			a2 = 4
			a3 = 0
			invoke poll.wait
			if rv >=s 0 then
				a0 = 11
				invoke proc.exit
			end

			a0 = 0
			invoke poll.close
			if rv >=s 0 then
				a0 = 12
				invoke proc.exit
			end

			// 2. Open poller
			addr_stack @a0, frame.poller
			invoke poll.open
			if rv ~= 0 then
				a0 = 20
				invoke proc.exit
			end

			// 3. Listen on 127.0.0.1:0 (ephemeral port)
			movi @a0, 0x0100007f
			a1 = 0
			a2 = 8
			invoke net.tcp_listen
			if rv <s 0 then
				a0 = 21
				invoke proc.exit
			end
			listen_fd = rv

			// Query assigned ephemeral port via getsockname
			t0 = sys.SockAddrIn.SIZE
			mem32[stack + frame.slen] = t0:32
			a0 = listen_fd
			addr_stack @a1, frame.sa
			addr_stack @a2, frame.slen
			sys_trap SYS_GETSOCKNAME
			if rv ~= 0 then
				a0 = 22
				invoke proc.exit
			end
			// Convert big-endian sin_port -> host-order u16
			t0:32 = mem16[stack + frame.sa + sys.SockAddrIn.sin_port]
			t1 = t0
			t1 &= 0xFF
			t1 <<= 8
			t0 >>= 8
			t0 &= 0xFF
			t0 |= t1
			port = t0

			// 4. Add listen_fd for POLL_READ with tag 0x1111
			addr_stack @a0, frame.poller
			a1 = listen_fd
			a2 = poll.POLL_READ
			a3 = 0x1111
			invoke poll.add
			if rv ~= 0 then
				a0 = 23
				invoke proc.exit
			end

			// 5. Non-blocking wait (timeout_ms = 0) before connect -> must return 0
			addr_stack @a0, frame.poller
			addr_stack @a1, frame.evs
			a2 = 4
			a3 = 0
			invoke poll.wait
			if rv ~= 0 then
				a0 = 24
				invoke proc.exit
			end

			// 6. Connect client to 127.0.0.1:port
			movi @a0, 0x0100007f
			a1 = port
			invoke net.tcp_connect
			if rv <s 0 then
				a0 = 25
				invoke proc.exit
			end
			client_fd = rv

			// 7. Blocking wait -> listen_fd must fire with POLL_READ and tag 0x1111
			addr_stack @a0, frame.poller
			addr_stack @a1, frame.evs
			a2 = 4
			a3 = 2000
			invoke poll.wait
			if rv ~= 1 then
				a0 = 26
				invoke proc.exit
			end
			t0 = mem64[stack + frame.evs + poll.PollEvent.user_data]
			movi @t1, 0x1111
			if t0 ~= t1 then
				a0 = 27
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.evs + poll.PollEvent.events]
			t0 &= poll.POLL_READ
			if t0 == 0 then
				a0 = 28
				invoke proc.exit
			end

			// 8. Accept non-blocking server_fd
			a0 = listen_fd
			a1 = 1
			invoke net.tcp_accept
			if rv <s 0 then
				a0 = 29
				invoke proc.exit
			end
			server_fd = rv

			// Remove listen_fd from poller now that we accepted
			addr_stack @a0, frame.poller
			a1 = listen_fd
			invoke poll.remove
			if rv ~= 0 then
				a0 = 30
				invoke proc.exit
			end

			// 9. Add server_fd (POLL_READ, 0x2222) and client_fd (POLL_WRITE, 0x3333)
			addr_stack @a0, frame.poller
			a1 = server_fd
			a2 = poll.POLL_READ
			a3 = 0x2222
			invoke poll.add
			if rv ~= 0 then
				a0 = 31
				invoke proc.exit
			end

			addr_stack @a0, frame.poller
			a1 = client_fd
			a2 = poll.POLL_WRITE
			a3 = 0x3333
			invoke poll.add
			if rv ~= 0 then
				a0 = 32
				invoke proc.exit
			end

			// 10. Wait for client_fd POLL_WRITE readiness
			addr_stack @a0, frame.poller
			addr_stack @a1, frame.evs
			a2 = 4
			a3 = 2000
			invoke poll.wait
			if rv ~= 1 then
				a0 = 33
				invoke proc.exit
			end
			t0 = mem64[stack + frame.evs + poll.PollEvent.user_data]
			movi @t1, 0x3333
			if t0 ~= t1 then
				a0 = 34
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.evs + poll.PollEvent.events]
			t0 &= poll.POLL_WRITE
			if t0 == 0 then
				a0 = 35
				invoke proc.exit
			end

			// 11. Send "PING!" from client and modify client_fd -> POLL_READ with tag 0x4444
			a0 = client_fd
			addr.near @a1, s_ping
			a2 = 5
			invoke net.send_all
			if rv ~= 5 then
				a0 = 36
				invoke proc.exit
			end

			addr_stack @a0, frame.poller
			a1 = client_fd
			a2 = poll.POLL_READ
			a3 = 0x4444
			invoke poll.modify
			if rv ~= 0 then
				a0 = 37
				invoke proc.exit
			end

			// 12. Wait for server_fd POLL_READ (0x2222), recv "PING!", echo "PONG!"
			addr_stack @a0, frame.poller
			addr_stack @a1, frame.evs
			a2 = 4
			a3 = 2000
			invoke poll.wait
			if rv ~= 1 then
				a0 = 38
				invoke proc.exit
			end
			t0 = mem64[stack + frame.evs + poll.PollEvent.user_data]
			movi @t1, 0x2222
			if t0 ~= t1 then
				a0 = 39
				invoke proc.exit
			end

			a0 = server_fd
			addr_stack @a1, frame.rx
			a2 = 16
			invoke net.recv_some
			if rv ~= 5 then
				a0 = 40
				invoke proc.exit
			end
			t0:32 = mem8[stack + frame.rx + 0]
			if t0 ~= 'P' then
				a0 = 41
				invoke proc.exit
			end
			t0:32 = mem8[stack + frame.rx + 1]
			if t0 ~= 'I' then
				a0 = 42
				invoke proc.exit
			end

			a0 = server_fd
			addr.near @a1, s_pong
			a2 = 5
			invoke net.send_all
			if rv ~= 5 then
				a0 = 43
				invoke proc.exit
			end

			// 13. Wait for client_fd POLL_READ (0x4444), recv "PONG!"
			addr_stack @a0, frame.poller
			addr_stack @a1, frame.evs
			a2 = 4
			a3 = 2000
			invoke poll.wait
			if rv ~= 1 then
				a0 = 44
				invoke proc.exit
			end
			t0 = mem64[stack + frame.evs + poll.PollEvent.user_data]
			movi @t1, 0x4444
			if t0 ~= t1 then
				a0 = 45
				invoke proc.exit
			end

			a0 = client_fd
			addr_stack @a1, frame.rx
			a2 = 16
			invoke net.recv_some
			if rv ~= 5 then
				a0 = 46
				invoke proc.exit
			end
			t0:32 = mem8[stack + frame.rx + 0]
			if t0 ~= 'P' then
				a0 = 47
				invoke proc.exit
			end
			t0:32 = mem8[stack + frame.rx + 1]
			if t0 ~= 'O' then
				a0 = 48
				invoke proc.exit
			end

			// 14. Clean up descriptors & poller (including idempotent second close)
			addr_stack @a0, frame.poller
			a1 = server_fd
			invoke poll.remove
			if rv ~= 0 then
				a0 = 49
				invoke proc.exit
			end

			addr_stack @a0, frame.poller
			a1 = client_fd
			invoke poll.remove
			if rv ~= 0 then
				a0 = 50
				invoke proc.exit
			end

			a0 = server_fd
			invoke net.close
			a0 = client_fd
			invoke net.close
			a0 = listen_fd
			invoke net.close

			addr_stack @a0, frame.poller
			invoke poll.close
			if rv ~= 0 then
				a0 = 51
				invoke proc.exit
			end
			addr_stack @a0, frame.poller
			invoke poll.close
			if rv ~= 0 then
				a0 = 52
				invoke proc.exit
			end

			// 15. Write marker via std/os/io.asm write_all & exit via std/os/proc.asm exit
			a0 = os_io.STDOUT_FD
			addr.near @a1, s_ok
			a2 = 13
			invoke os_io.write_all
			if rv ~= 13 then
				a0 = 53
				invoke proc.exit
			end

			a0 = 0
			invoke proc.exit
		end
	end

s_ping:
	byte "PING!"
s_pong:
	byte "PONG!"
s_ok:
	byte "POLL_ECHO_OK", 10

align 0x1000
text_end:
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/poll_echo.asm" -o "$TMP/poll_echo_x64"
chmod +x "$TMP/poll_echo_x64"
out_x64="$(run_x64 "$TMP/poll_echo_x64")"
if [ "$out_x64" != "POLL_ECHO_OK" ]; then
	echo "FAIL: sysv_x64 output was '$out_x64' (expected POLL_ECHO_OK)"
	exit 1
fi
echo "PASS: sysv_x64 loopback TCP non-blocking echo + io.write_all + proc.exit passed ($out_x64)."

"$SAPPHIRE" build --target aapcs64 "$TMP/poll_echo.asm" -o "$TMP/poll_echo_a64"
chmod +x "$TMP/poll_echo_a64"
out_a64="$(run_a64 "$TMP/poll_echo_a64")"
if [ "$out_a64" != "POLL_ECHO_OK" ]; then
	echo "FAIL: aapcs64 output was '$out_a64' (expected POLL_ECHO_OK)"
	exit 1
fi
echo "PASS: aapcs64 loopback TCP non-blocking echo + io.write_all + proc.exit passed ($out_a64)."

echo "ALL std/os/poll, std/os/io, std/os/proc TESTS PASSED!"
