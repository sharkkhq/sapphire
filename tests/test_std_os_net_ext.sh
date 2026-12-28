#!/usr/bin/env bash
# Verification suite for Issue #141:
#   std/os/net.asm, std/os/net_linux.asm, std/os/net_darwin.asm, std/os/net_win32.asm
#   (macOS darwin_a64+darwin_x64 SO_NOSIGPIPE/TCP_NODELAY, local_port, 2-arg set_nonblock,
#    tcp_connect_nonblock + socket_error, tcp_accept_peer, set_sockopt/get_sockopt,
#    /etc/hosts + /etc/resolv.conf DNS with random TXID, and complete // hydro: FFI annotations)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
HYDRO="$(realpath "${HYDRO:-$ROOT/hydro}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_os_net_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_os_net_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee Across All 6 ABIs ==="
cat > "$TMP/imp_net.asm" <<'EOF'
import "std/os/net.asm" as net

assert net.IPPROTO_TCP == 6
assert net.TCP_NODELAY == 1
EOF

for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_net.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/os/net.asm import emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across all 6 ABIs."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe Across All 6 ABIs ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net_linux.asm"
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net_darwin.asm"
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net_win32.asm"
echo "PASS: Direct --contracts --lint --fmt --pin-safe passed with 0 findings across all 6 ABIs."

echo "=== 3. Emitted Pin-Safe Contract Proofs Across All 6 ABIs ==="
cat > "$TMP/pin_linux.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/os/linux.asm" as linux
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/net.asm" as net
org 0x400000
emit linux.text
emit linux.ipc
emit linux.net
emit http.text
emit dns.text
emit net.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_linux.asm" > "$TMP/pin_linux.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_linux.out"

cat > "$TMP/pin_darwin.asm" <<'EOF'
pin rt @ darwin_a64:x28, darwin_x64:r15
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/net.asm" as net
org 0x100000000
emit http.text
emit dns.text
emit net.text
emit net.dns_text
EOF
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts "$TMP/pin_darwin.asm" > "$TMP/pin_darwin.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_darwin.out"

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
echo "PASS: All 6 ABI emitted contracts proven under pin-safety."

echo "=== 4. Hydro FFI Check Importing std/os/net.asm ==="
cat > "$TMP/net_ffi.hydro" <<'EOF'
import "std/os/net.asm" as net

region text
	export function check_net_ffi(host: *const u8, buf: *u8, peer: *u8, out_opt: *i32): i64
		local ip: i64 = net.resolve_ipv4(host)
		ip = net.resolve_ipv4_timeout(host, 25)
		if ip < 0 then
			return -1
		end
		local lfd: i64 = net.tcp_listen(ip as u32, 0 as u16, 8 as i32)
		if lfd < 0 then
			return -2
		end
		local port: i64 = net.local_port(lfd)
		if port <= 0 then
			local _c0: i32 = net.close(lfd as i32)
			return -3
		end
		local cfd: i64 = net.tcp_connect_nonblock(ip as u32, port as u16)
		if cfd < 0 then
			local _c1: i32 = net.close(lfd as i32)
			return -4
		end
		local sfd: i64 = net.tcp_accept_peer(lfd, 0 as u32, peer)
		if sfd < 0 then
			local _c2: i32 = net.close(cfd as i32)
			local _c3: i32 = net.close(lfd as i32)
			return -5
		end
		local nb1: i64 = net.set_nonblock(sfd, 1 as u32)
		local nb0: i64 = net.set_nonblock(sfd, 0 as u32)
		local so: i64 = net.set_sockopt(sfd, net.SOL_SOCKET as u32, net.SO_KEEPALIVE as u32, 1 as i32)
		local go: i64 = net.get_sockopt(sfd, net.SOL_SOCKET as u32, net.SO_KEEPALIVE as u32, out_opt)
		local se: i64 = net.socket_error(cfd)
		local sent: isize = net.send_all(cfd, buf as *const u8, 4 as usize)
		local got: isize = net.recv_some(sfd, buf, 4 as usize)
		local ufd: i32 = net.udp_socket()
		local ub: i32 = net.udp_bind(ufd, ip as u32, 0 as u16)
		local us: isize = net.udp_sendto(ufd, buf as *const u8, 1 as usize, peer as *const u8)
		local ur: isize = net.udp_recvfrom(ufd, buf, 1 as usize, peer)
		local _sh: i32 = net.shutdown(cfd as i32, 2 as i32)
		local _c4: i32 = net.close(ufd)
		local _c5: i32 = net.close(sfd as i32)
		local _c6: i32 = net.close(cfd as i32)
		local _c7: i32 = net.close(lfd as i32)
		return nb1 + nb0 + so + go + se + (sent as i64) + (got as i64) + (ub as i64) + (us as i64) + (ur as i64)
	end
end
EOF
if [ -x "$HYDRO" ]; then
	"$HYDRO" check "$TMP/net_ffi.hydro"
	echo "PASS: ./hydro check passed for std/os/net.asm aliased FFI."
else
	echo "FAIL: ./hydro binary not found at $HYDRO"
	exit 1
fi

echo "=== 5. Dual-Arch Live Loopback Runtime Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/net_ext_live.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/net.asm" as net
import "std/os/poll.asm" as poll
import "std/os/proc.asm" as proc

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit linux.text
emit linux.ipc
emit linux.net
emit http.text
emit dns.text
emit net.text
emit poll.text
emit proc.text

s_loop_ip:   byte "127.0.0.1", 0
s_localhost: byte "localhost", 0
s_ping:      byte "PING", 0

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let lfd @ abi.s0, cfd @ abi.s1, sfd @ abi.s2, port @ abi.s3

		frame locals(poller: poll.Poller, evs: u8[64], peer: sys.SockAddrIn, rx: u8[16], optv: i32), align 16
			// 1. Offline resolve_ipv4("127.0.0.1") & resolve_ipv4("localhost")
			addr.near @a0, s_loop_ip
			a1 = 0
			invoke net.resolve_ipv4_timeout
			t0 = -110
			if rv ~= t0 then
				a0 = 12
				invoke proc.exit
			end
			addr.near @a0, s_localhost
			a1 = 25
			invoke net.resolve_ipv4_timeout
			movi @t0, 0x0100007f
			if rv ~= t0 then
				a0 = 13
				invoke proc.exit
			end
			addr.near @a0, s_loop_ip
			invoke net.resolve_ipv4
			movi @t0, 0x0100007f
			if rv ~= t0 then
				a0 = 10
				invoke proc.exit
			end

			addr.near @a0, s_localhost
			invoke net.resolve_ipv4
			movi @t0, 0x0100007f
			if rv ~= t0 then
				a0 = 11
				invoke proc.exit
			end

			// 2. tcp_listen(127.0.0.1, 0, 8) + local_port(lfd) -> real ephemeral port > 0
			movi @a0, 0x0100007f
			a1 = 0
			a2 = 8
			invoke net.tcp_listen
			if rv <s 0 then
				a0 = 20
				invoke proc.exit
			end
			lfd = rv

			a0 = lfd
			invoke net.local_port
			if rv <=s 0 then
				a0 = 21
				invoke proc.exit
			end
			movi @t0, 65535
			if rv >u t0 then
				a0 = 22
				invoke proc.exit
			end
			port = rv

			// 3. Open poller + tcp_connect_nonblock + POLL_WRITE + socket_error == 0
			addr_stack @a0, frame.poller
			invoke poll.open
			if rv ~= 0 then
				a0 = 30
				invoke proc.exit
			end

			movi @a0, 0x0100007f
			a1 = port
			invoke net.tcp_connect_nonblock
			if rv <s 0 then
				a0 = 31
				invoke proc.exit
			end
			cfd = rv

			addr_stack @a0, frame.poller
			a1 = cfd
			a2 = poll.POLL_WRITE
			movi @a3, 0xCAFE
			invoke poll.add
			if rv ~= 0 then
				a0 = 32
				invoke proc.exit
			end

			addr_stack @a0, frame.poller
			addr_stack @a1, frame.evs
			a2 = 4
			a3 = 2000
			invoke poll.wait
			if rv <s 1 then
				a0 = 33
				invoke proc.exit
			end

			a0 = cfd
			invoke net.socket_error
			if rv ~= 0 then
				a0 = 34
				invoke proc.exit
			end

			// 4. tcp_accept_peer -> verify peer IP == 127.0.0.1 and peer port != 0
			t0 = 0
			mem64[stack + frame.peer + 0] = t0
			mem64[stack + frame.peer + 8] = t0
			a0 = lfd
			a1 = 0
			addr_stack @a2, frame.peer
			invoke net.tcp_accept_peer
			if rv <s 0 then
				a0 = 40
				invoke proc.exit
			end
			sfd = rv

			t0:32 = mem32[stack + frame.peer + sys.SockAddrIn.sin_addr]
			movi @t1, 0x0100007f
			if t0:32 ~= t1:32 then
				a0 = 41
				invoke proc.exit
			end
			t0:32 = mem16[stack + frame.peer + sys.SockAddrIn.sin_port]
			if t0:32 == 0 then
				a0 = 42
				invoke proc.exit
			end

			// 5. send_some + recv_some over non-blocking connected socket
			a0 = cfd
			addr.near @a1, s_ping
			a2 = 4
			invoke net.send_some
			if rv ~= 4 then
				a0 = 50
				invoke proc.exit
			end

			a0 = sfd
			addr_stack @a1, frame.rx
			a2 = 4
			invoke net.recv_some
			if rv ~= 4 then
				a0 = 51
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.rx]
			movi @t1, 0x474e4950                // "PING"
			if t0:32 ~= t1:32 then
				a0 = 52
				invoke proc.exit
			end

			// 5b. udp_socket + udp_bind + local_port + udp_connect + send_some + recv_some loopback
			invoke net.udp_socket
			if rv <s 0 then
				a0 = 53
				invoke proc.exit
			end
			port = rv
			a0 = port
			movi @a1, 0x0100007f
			a2 = 0
			invoke net.udp_bind
			if rv <s 0 then
				a0 = 54
				invoke proc.exit
			end
			a0 = port
			invoke net.local_port
			if rv <=s 0 then
				a0 = 55
				invoke proc.exit
			end
			a2 = rv
			a0 = port
			movi @a1, 0x0100007f
			invoke net.udp_connect
			if rv <s 0 then
				a0 = 56
				invoke proc.exit
			end
			a0 = port
			addr.near @a1, s_ping
			a2 = 4
			invoke net.send_some
			if rv ~= 4 then
				a0 = 57
				invoke proc.exit
			end
			a0 = port
			addr_stack @a1, frame.rx
			a2 = 4
			invoke net.recv_some
			if rv ~= 4 then
				a0 = 58
				invoke proc.exit
			end
			a0 = port
			invoke net.close
			// Reuse send_all on cfd as well
			a0 = cfd
			addr.near @a1, s_ping
			a2 = 4
			invoke net.send_all
			if rv ~= 4 then
				a0 = 59
				invoke proc.exit
			end
			a0 = sfd
			addr_stack @a1, frame.rx
			a2 = 4
			invoke net.recv_some
			if rv ~= 4 then
				a0 = 60
				invoke proc.exit
			end

			// 6. set_nonblock(sfd, 1) and set_nonblock(sfd, 0)
			a0 = sfd
			a1 = 1
			invoke net.set_nonblock
			if rv ~= 0 then
				a0 = 60
				invoke proc.exit
			end
			a0 = sfd
			a1 = 0
			invoke net.set_nonblock
			if rv ~= 0 then
				a0 = 61
				invoke proc.exit
			end

			// 7. set_sockopt / get_sockopt (SO_KEEPALIVE + SO_SNDBUF + null check)
			a0 = sfd
			a1 = net.SOL_SOCKET
			a2 = net.SO_KEEPALIVE
			a3 = 1
			invoke net.set_sockopt
			if rv ~= 0 then
				a0 = 70
				invoke proc.exit
			end
			t0 = 0
			mem32[stack + frame.optv] = t0:32
			a0 = sfd
			a1 = net.SOL_SOCKET
			a2 = net.SO_KEEPALIVE
			addr_stack @a3, frame.optv
			invoke net.get_sockopt
			if rv ~= 0 then
				a0 = 71
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.optv]
			if t0:32 == 0 then
				a0 = 72
				invoke proc.exit
			end

			a0 = sfd
			a1 = net.SOL_SOCKET
			a2 = net.SO_SNDBUF
			movi @a3, 65536
			invoke net.set_sockopt
			if rv ~= 0 then
				a0 = 73
				invoke proc.exit
			end
			t0 = 0
			mem32[stack + frame.optv] = t0:32
			a0 = sfd
			a1 = net.SOL_SOCKET
			a2 = net.SO_SNDBUF
			addr_stack @a3, frame.optv
			invoke net.get_sockopt
			if rv ~= 0 then
				a0 = 74
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.optv]
			if t0:32 == 0 then
				a0 = 75
				invoke proc.exit
			end

			// Null out_i32 check
			a0 = sfd
			a1 = net.SOL_SOCKET
			a2 = net.SO_KEEPALIVE
			a3 = 0
			invoke net.get_sockopt
			if rv >=s 0 then
				a0 = 76
				invoke proc.exit
			end

			// Clean up sockets & poller
			addr_stack @a0, frame.poller
			invoke poll.close
			a0 = sfd
			invoke net.close
			a0 = cfd
			invoke net.close
			a0 = lfd
			invoke net.close

			a0 = 0
			invoke proc.exit
		end
	end

text_end:
align 0x1000
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/net_ext_live.asm" -o "$TMP/net_ext_x64"
chmod +x "$TMP/net_ext_x64"
run_x64 "$TMP/net_ext_x64"
echo "PASS: sysv_x64 live loopback runtime test passed (exit 0)."

"$SAPPHIRE" build --target aapcs64 "$TMP/net_ext_live.asm" -o "$TMP/net_ext_a64"
chmod +x "$TMP/net_ext_a64"
run_a64 "$TMP/net_ext_a64"
echo "PASS: aapcs64 live loopback runtime test passed (exit 0)."

# Redirect only the DNS destination in a temporary backend. Keep the real
# socket, ppoll, parsing, timeout and close paths; never use the host's DNS.
cat > "$TMP/dns_wait.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/os/proc.asm" as proc
import "dns_loopback.asm" as net
org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit net.text
emit proc.text
test_host: cstr "timeout.invalid"
align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0
		addr.near @a0, test_host
		a1 = 45
		invoke net.resolve_ipv4_timeout
		t0 = -110
		if rv ~= t0 then
			a0 = 1
			invoke proc.exit
		end
		addr.near @a0, test_host
		movi @a1, 0xffffffff
		invoke net.resolve_ipv4_timeout
		movi @t0, 0x0100007f
		if rv ~= t0 then
			a0 = 2
			invoke proc.exit
		end
		a0 = 0
		invoke proc.exit
	end
text_end:
align 0x1000
mem_end:
EOF
python3 - "$ROOT" "$TMP" "$SAPPHIRE" "$X64_QEMU" "$A64_QEMU" <<'PY'
from pathlib import Path
import socket, subprocess, sys, time

root, tmp, sapphire, x64, a64 = sys.argv[1:]
tmp = Path(tmp)
source = (Path(root) / 'std/os/net_linux.asm').read_text()
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as server:
    server.bind(('127.0.0.1', 0))
    server.settimeout(1.5)
    for old, new in [('"../abi/linux.asm"', '"std/abi/linux.asm"'),
                     ('invoke _read_resolv_ns', 'movi @rv, 0x0100007f'),
                     ('movi @t1, 0x3500', f'movi @t1, {socket.htons(server.getsockname()[1])}')]:
        assert source.count(old) == 1, old
        source = source.replace(old, new)
    (tmp / 'dns_loopback.asm').write_text(source)
    for target, runner in [('sysv_x64', x64), ('aapcs64', a64)]:
        exe = tmp / target
        subprocess.run([sapphire, 'build', '--target', target, tmp / 'dns_wait.asm', '-o', exe], check=True)
        exe.chmod(0o700)
        child = subprocess.Popen(([runner] if runner else []) + [exe])
        try:
            start = time.monotonic()
            server.recvfrom(512)  # Deliberately drop the first query.
            query, peer = server.recvfrom(512)
            assert time.monotonic() - start >= 0.040, 'timeout returned too early'
            answer = query[:2] + bytes.fromhex('8180 0001 0001 0000 0000') + query[12:]
            server.sendto(answer + bytes.fromhex('c00c 0001 0001 00000001 0004 7f000001'), peer)
            assert child.wait(timeout=2) == 0, child.returncode
        finally:
            child.kill()
            child.wait()
        print(f'PASS: {target} finite DNS timeout and synthetic A record.')
PY

for target in win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$ROOT/tests/windows/net_dns.asm" -o "$TMP/dns_$target.exe"
done

echo "=== 6. XNU svc 0x80 Behavioral Check (Darwin SO_NOSIGPIPE + TCP_NODELAY) ==="
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	cat > "$TMP/darwin_net_payload.asm" <<'EOF'
import "std/os/net_darwin.asm" as dnet
org 0x402000
qword dnet.tcp_connect
qword dnet.tcp_accept_peer
emit dnet.text
EOF
	"$SAPPHIRE" build --target darwin_a64 "$TMP/darwin_net_payload.asm" -o "$TMP/darwin_net_payload.bin"

	python3 - "$TMP/darwin_net_payload.bin" "$TMP/darwin_net_patched.bin" <<'PYEOF'
import struct, sys
data = bytearray(open(sys.argv[1], "rb").read())
BASE = 0x402000
SHIM = 0x401000
orig_len = len(data)
stubs = bytearray()
for off in range(16, orig_len, 4):
    insn, = struct.unpack_from("<I", data, off)
    if insn == 0xd4001001:  # svc #0x80
        pc = BASE + off
        stub_addr = BASE + orig_len + len(stubs)
        b_disp = (stub_addr - pc) >> 2
        struct.pack_into("<I", data, off, 0x14000000 | (b_disp & 0x03ffffff))
        bl_disp = (SHIM - (stub_addr + 4)) >> 2
        ret_disp = ((pc + 4) - (stub_addr + 12)) >> 2
        stubs += struct.pack("<IIII",
            0xa9bf7bfd,
            0x94000000 | (bl_disp & 0x03ffffff),
            0xa8c17bfd,
            0x14000000 | (ret_disp & 0x03ffffff),
        )
open(sys.argv[2], "wb").write(data + stubs)
PYEOF

	cat > "$TMP/xnu_opt_harness.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/darwin.asm" as dar
import "std/os/proc.asm" as proc

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 0x1000
xnu_shim:
assert xnu_shim == 0x401000
	stp x9, x10, [sp, -32]!
	str x11, [sp, 16]
	cmp x16, dar.SYS_SOCKET
	b.eq .s_sock
	cmp x16, dar.SYS_CONNECT
	b.eq .s_zero
	cmp x16, dar.SYS_ACCEPT
	b.eq .s_acc
	cmp x16, dar.SYS_SETSOCKOPT
	b.eq .s_opt
	cmp x16, dar.SYS_CLOSE
	b.eq .s_zero
	mov x0, dar.EINVAL
	b .ret_err
.s_sock:
	mov x0, 42
	b .ret_ok
.s_acc:
	mov x0, 43
	b .ret_ok
.s_opt:
	// Track SO_NOSIGPIPE (level=0xffff, opt=0x1022) and TCP_NODELAY (level=6, opt=1)
	addr x9, g_mask
	ldr w10, [x9]
	mov w11, 0xffff
	cmp w1, w11
	b.ne .chk_tcp
	mov w11, 0x1022
	cmp w2, w11
	b.ne .s_zero
	ldr w11, [x3]
	cmp w11, 1
	b.ne .s_zero
	orr w10, w10, 1
	str w10, [x9]
	b .s_zero
.chk_tcp:
	cmp w1, 6
	b.ne .s_zero
	cmp w2, 1
	b.ne .s_zero
	ldr w11, [x3]
	cmp w11, 1
	b.ne .s_zero
	orr w10, w10, 2
	str w10, [x9]
.s_zero:
	mov x0, 0
.ret_ok:
	mov x1, 0
	msr nzcv, xzr
	ldr x11, [sp, 16]
	ldp x9, x10, [sp], 32
	ret
.ret_err:
	mov x1, 0
	mov x9, 0x20000000
	msr nzcv, x9
	ldr x11, [sp, 16]
	ldp x9, x10, [sp], 32
	ret

align 0x1000
darwin_code:
assert darwin_code == 0x402000
incbin "$TMP/darwin_net_patched.bin"

align 16
emit proc.text

align 16
_start:
	// 1. Test tcp_connect sets BOTH SO_NOSIGPIPE (bit 0) and TCP_NODELAY (bit 1)
	addr x9, g_mask
	str wzr, [x9]
	movi w0, 0x0100007f
	mov w1, 8080
	addr x9, darwin_code
	ldr x10, [x9, 0]
	blr x10
	cmp x0, 42
	b.ne .fail_1
	addr x9, g_mask
	ldr w10, [x9]
	cmp w10, 3
	b.ne .fail_2

	// 2. Test tcp_accept_peer sets BOTH SO_NOSIGPIPE (bit 0) and TCP_NODELAY (bit 1)
	str wzr, [x9]
	mov x0, 10
	mov x1, 0
	mov x2, 0
	addr x9, darwin_code
	ldr x10, [x9, 8]
	blr x10
	cmp x0, 43
	b.ne .fail_3
	addr x9, g_mask
	ldr w10, [x9]
	cmp w10, 3
	b.ne .fail_4

	mov x0, 0
	b proc.exit
.fail_1:
	mov x0, 1
	b proc.exit
.fail_2:
	mov x0, 2
	b proc.exit
.fail_3:
	mov x0, 3
	b proc.exit
.fail_4:
	mov x0, 4
	b proc.exit

text_end:
align 0x1000
region bss, nobits
g_mask: reserve u64
end
emit bss
mem_end:
EOF
	"$SAPPHIRE" build --target aapcs64 "$TMP/xnu_opt_harness.asm" -o "$TMP/xnu_opt_harness"
	chmod +x "$TMP/xnu_opt_harness"
	run_a64 "$TMP/xnu_opt_harness"
	echo "PASS: XNU svc 0x80 harness verified SO_NOSIGPIPE (0x1022) + TCP_NODELAY (1) on Darwin tcp_connect & tcp_accept_peer."
fi

echo "=== ALL Issue #141 std/os/net EXTENDED TESTS PASSED ==="
