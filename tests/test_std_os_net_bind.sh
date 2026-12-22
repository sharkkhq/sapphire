#!/usr/bin/env bash
# tests/test_std_os_net_bind.sh — Issue #294:
#   Portable exclusive fast-restart listeners, explicit shared opt-in,
#   normalized ERR_ADDR_IN_USE, IPv4/IPv6, 6-ABI proofs, native Linux runtime,
#   and self-contained Windows x64 PE fixture.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
HYDRO="$(realpath "${HYDRO:-$ROOT/hydro}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_os_net_bind.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_os_net_bind.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee Across All 6 ABIs ==="
cat > "$TMP/imp_net.asm" <<'EOF'
import "std/os/net.asm" as net

assert net.ERR_ADDR_IN_USE == -98
assert net.TCP_LISTEN_EXCLUSIVE == 0
assert net.TCP_LISTEN_SHARED == 1
assert net.SO_EXCLUSIVEADDRUSE == -5
EOF

for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_net.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/os/net.asm import emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across all 6 ABI profiles."

echo "=== 2. Direct Strict Contracts/Lint/Fmt/Pin-Safe Across All 6 ABIs ==="
check_mod() {
	local targets="$1" file="$2" expected
	expected=$(awk -F, '{print NF}' <<< "$targets")
	local out
	out=$("$SAPPHIRE" check --target "$targets" --check-unemitted --contracts --lint --fmt --pin-safe "$file")
	printf '%s\n' "$out" > "$TMP/check.out"
	if [ "$(grep -c '0 violated, 0 unproven, 0 findings' "$TMP/check.out")" -ne "$expected" ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed for $file on $targets"
		exit 1
	fi
}

check_mod "sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64" "$ROOT/std/os/net.asm"
check_mod "sysv_x64,aapcs64" "$ROOT/std/os/net_linux.asm"
check_mod "darwin_a64,darwin_x64" "$ROOT/std/os/net_darwin.asm"
check_mod "win64_x64,win64_a64" "$ROOT/std/os/net_win32.asm"
echo "PASS: direct checks report 0 violations, 0 unproven, 0 findings across all 6 ABIs."

echo "=== 3. Emitted Pin-Safe Contract Proofs Across All 6 ABIs ==="
cat > "$TMP/pin_linux.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/os/net.asm" as net
org 0x400000
emit net.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_linux.asm" > "$TMP/pin_linux.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_linux.out"
if [ "$(grep -c '32 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pin_linux.out")" -ne 2 ]; then
	echo "FAIL: expected 32 proven listener contracts on sysv_x64 and aapcs64"
	exit 1
fi

cat > "$TMP/pin_darwin.asm" <<'EOF'
pin rt @ darwin_a64:x28, darwin_x64:r15
import "std/os/net.asm" as net
org 0x100000000
emit net.text
emit net.dns_text
EOF
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts "$TMP/pin_darwin.asm" > "$TMP/pin_darwin.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_darwin.out"
if [ "$(grep -c '32 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pin_darwin.out")" -ne 2 ]; then
	echo "FAIL: expected 32 proven listener contracts on darwin_a64 and darwin_x64"
	exit 1
fi

cat > "$TMP/pin_win64.asm" <<'EOF'
pin rt @ win64_x64:r15, win64_a64:x28
import "std/os/net.asm" as net
org 0x1000
emit net.text
emit net.iat
emit net.idt
emit net.rdata
EOF
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts "$TMP/pin_win64.asm" > "$TMP/pin_win64.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_win64.out"
if [ "$(grep -c '30 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pin_win64.out")" -ne 2 ]; then
	echo "FAIL: expected 30 proven listener contracts on win64_x64 and win64_a64"
	exit 1
fi
echo "PASS: emitted pin-safe contracts proven across all 6 ABIs."

echo "=== 4. Hydro FFI Surface Check ==="
if [ -x "$HYDRO" ]; then
	cat > "$TMP/net_bind_ffi.hydro" <<'EOF'
import "std/os/net.asm" as net

region text
	export function check_bind_ffi(addr: *const u8, ip: u32): i64
		local a: i64 = net.tcp_listen(ip, 0 as u16, 8 as i32)
		local b: i64 = net.tcp_listen_shared(ip, 0 as u16, 8 as i32)
		local c: i64 = net.tcp_listen_ex(ip, 0 as u16, 8 as i32, net.TCP_LISTEN_SHARED as u32)
		local d: i64 = net.tcp_listen6(addr, 0 as u16, 8 as i32)
		local e: i64 = net.tcp_listen6_shared(addr, 0 as u16, 8 as i32)
		local f: i64 = net.tcp_listen6_ex(addr, 0 as u16, 8 as i32, net.TCP_LISTEN_SHARED as u32)
		return a + b + c + d + e + f
	end
end
EOF
	"$HYDRO" check "$TMP/net_bind_ffi.hydro"
	echo "PASS: Hydro FFI annotations compile for all new IPv4/IPv6 listener APIs."
else
	echo "SKIP: ./hydro not built"
fi

echo "=== 5. Native Linux Loopback Runtime (sysv_x64 + aapcs64) ==="
cat > "$TMP/net_bind_live.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/net.asm" as net

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit net.text

s_v6_loop: byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1
s_ping:    byte "PING"

align 16
exit_code:
	do
		sys_trap sys.SYS_EXIT
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame locals(lfd: i64, lfd2: i64, lfd3: i64, cfd: i64, sfd: i64, port: i64, rx: u8[16]), align 16
			// ---- 1. Default IPv4 exclusive listener + competing listener ----
			movi @a0, 0x0100007f
			a1 = 0
			a2 = 8
			invoke net.tcp_listen
			if rv <s 0 then
				a0 = 10
				invoke exit_code
			end
			mem64[stack + frame.lfd] = rv
			a0 = rv
			invoke net.local_port
			if rv <=s 0 then
				a0 = 11
				invoke exit_code
			end
			mem64[stack + frame.port] = rv

			// Real competing default listener -> normalized -98.
			movi @a0, 0x0100007f
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen
			movi @t0, net.ERR_ADDR_IN_USE
			if rv ~= t0 then
				a0 = 12
				invoke exit_code
			end

			// Explicit shared listener also refused while exclusive owner listens.
			movi @a0, 0x0100007f
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen_shared
			movi @t0, net.ERR_ADDR_IN_USE
			if rv ~= t0 then
				a0 = 13
				invoke exit_code
			end

			// Connect + accept + exchange so restart tests real TIME_WAIT.
			movi @a0, 0x0100007f
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			invoke net.tcp_connect
			if rv <s 0 then
				a0 = 14
				invoke exit_code
			end
			mem64[stack + frame.cfd] = rv

			t0 = mem64[stack + frame.lfd]
			a0 = t0
			a1 = 0
			invoke net.tcp_accept
			if rv <s 0 then
				a0 = 15
				invoke exit_code
			end
			mem64[stack + frame.sfd] = rv

			t0 = mem64[stack + frame.cfd]
			a0 = t0
			addr.near @a1, s_ping
			a2 = 4
			invoke net.send_all
			if rv ~= 4 then
				a0 = 16
				invoke exit_code
			end
			t0 = mem64[stack + frame.sfd]
			a0 = t0
			addr_stack @a1, frame.rx
			a2 = 4
			invoke net.recv_some
			if rv ~= 4 then
				a0 = 17
				invoke exit_code
			end

			// Close server-side accepted socket (active closer) then client and listener.
			t0 = mem64[stack + frame.sfd]
			a0 = t0
			invoke net.close
			t0 = mem64[stack + frame.cfd]
			a0 = t0
			invoke net.close
			t0 = mem64[stack + frame.lfd]
			a0 = t0
			invoke net.close

			// Fast restart on the same port with default exclusive API.
			movi @a0, 0x0100007f
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen
			if rv <s 0 then
				a0 = 18
				invoke exit_code
			end
			mem64[stack + frame.lfd] = rv
			a0 = rv
			invoke net.local_port
			t0 = mem64[stack + frame.port]
			if rv ~= t0 then
				a0 = 19
				invoke exit_code
			end
			t0 = mem64[stack + frame.lfd]
			a0 = t0
			invoke net.close

			// ---- 2. Explicit IPv4 shared listeners ----
			movi @a0, 0x0100007f
			a1 = 0
			a2 = 8
			invoke net.tcp_listen_shared
			if rv <s 0 then
				a0 = 20
				invoke exit_code
			end
			mem64[stack + frame.lfd] = rv
			a0 = rv
			invoke net.local_port
			if rv <=s 0 then
				a0 = 21
				invoke exit_code
			end
			mem64[stack + frame.port] = rv

			movi @a0, 0x0100007f
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen_shared
			if rv <s 0 then
				a0 = 22
				invoke exit_code
			end
			mem64[stack + frame.lfd2] = rv

			movi @a0, 0x0100007f
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			a3 = net.TCP_LISTEN_SHARED
			invoke net.tcp_listen_ex
			if rv <s 0 then
				a0 = 23
				invoke exit_code
			end
			mem64[stack + frame.lfd3] = rv

			// Default and mode=0 listeners must be refused on the shared port.
			movi @a0, 0x0100007f
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen
			movi @t0, net.ERR_ADDR_IN_USE
			if rv ~= t0 then
				a0 = 24
				invoke exit_code
			end
			movi @a0, 0x0100007f
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			a3 = net.TCP_LISTEN_EXCLUSIVE
			invoke net.tcp_listen_ex
			movi @t0, net.ERR_ADDR_IN_USE
			if rv ~= t0 then
				a0 = 25
				invoke exit_code
			end

			t0 = mem64[stack + frame.lfd]
			a0 = t0
			invoke net.close
			t0 = mem64[stack + frame.lfd2]
			a0 = t0
			invoke net.close
			t0 = mem64[stack + frame.lfd3]
			a0 = t0
			invoke net.close

			// ---- 3. Default IPv6 exclusive listener + competing/restart ----
			addr.near @a0, s_v6_loop
			a1 = 0
			a2 = 8
			invoke net.tcp_listen6
			if rv <s 0 then
				a0 = 30
				invoke exit_code
			end
			mem64[stack + frame.lfd] = rv
			a0 = rv
			invoke net.local_port
			if rv <=s 0 then
				a0 = 31
				invoke exit_code
			end
			mem64[stack + frame.port] = rv

			addr.near @a0, s_v6_loop
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen6
			movi @t0, net.ERR_ADDR_IN_USE
			if rv ~= t0 then
				a0 = 32
				invoke exit_code
			end

			addr.near @a0, s_v6_loop
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen6_shared
			movi @t0, net.ERR_ADDR_IN_USE
			if rv ~= t0 then
				a0 = 33
				invoke exit_code
			end

			t0 = mem64[stack + frame.lfd]
			a0 = t0
			invoke net.close
			addr.near @a0, s_v6_loop
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen6
			if rv <s 0 then
				a0 = 34
				invoke exit_code
			end
			t0 = rv
			a0 = t0
			invoke net.close

			// ---- 4. Explicit shared IPv6 listeners ----
			addr.near @a0, s_v6_loop
			a1 = 0
			a2 = 8
			invoke net.tcp_listen6_shared
			if rv <s 0 then
				a0 = 40
				invoke exit_code
			end
			mem64[stack + frame.lfd] = rv
			a0 = rv
			invoke net.local_port
			if rv <=s 0 then
				a0 = 41
				invoke exit_code
			end
			mem64[stack + frame.port] = rv

			addr.near @a0, s_v6_loop
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen6_shared
			if rv <s 0 then
				a0 = 42
				invoke exit_code
			end
			mem64[stack + frame.lfd2] = rv

			addr.near @a0, s_v6_loop
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			a3 = net.TCP_LISTEN_SHARED
			invoke net.tcp_listen6_ex
			if rv <s 0 then
				a0 = 43
				invoke exit_code
			end
			mem64[stack + frame.lfd3] = rv

			addr.near @a0, s_v6_loop
			t0 = mem64[stack + frame.port]
			a1:32 = t0:32
			a2 = 8
			invoke net.tcp_listen6
			movi @t0, net.ERR_ADDR_IN_USE
			if rv ~= t0 then
				a0 = 44
				invoke exit_code
			end

			t0 = mem64[stack + frame.lfd]
			a0 = t0
			invoke net.close
			t0 = mem64[stack + frame.lfd2]
			a0 = t0
			invoke net.close
			t0 = mem64[stack + frame.lfd3]
			a0 = t0
			invoke net.close

			// ---- 5. IPv6 NULL pointer wildcard bind ----
			a0 = 0
			a1 = 0
			a2 = 8
			invoke net.tcp_listen6
			if rv <s 0 then
				a0 = 50
				invoke exit_code
			end
			t0 = rv
			a0 = t0
			invoke net.close

			a0 = 0
			invoke exit_code
		end
	end

text_end:
align 0x1000
mem_end:
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target sysv_x64 "$TMP/net_bind_live.asm" -o "$TMP/net_bind_x64"
	chmod +x "$TMP/net_bind_x64"
	run_x64 "$TMP/net_bind_x64"
	echo "PASS: sysv_x64 live loopback bind/restart/sharing/IPv4/IPv6 runtime passed."
else
	echo "SKIP: no x86_64 runtime runner"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/net_bind_live.asm" -o "$TMP/net_bind_a64"
	chmod +x "$TMP/net_bind_a64"
	run_a64 "$TMP/net_bind_a64"
	echo "PASS: aapcs64 live loopback bind/restart/sharing/IPv4/IPv6 runtime passed."
else
	echo "SKIP: no aarch64 runtime runner"
fi

echo "=== 6. Self-Contained Windows x64 PE Fixture ==="
"$SAPPHIRE" build --target win64_x64 "$ROOT/tests/fixtures/win64_net_bind.asm" -o "$TMP/win64_net_bind.exe"
echo "PASS: Windows x64 fixture built; tests/windows/run.ps1 executes it on Windows."

echo "ALL Issue #294 NET BIND TESTS PASSED!"
