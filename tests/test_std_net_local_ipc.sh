#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
sap=${SAPPHIRE:-./sapphire}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf keep > "$tmp/other"
cat > "$tmp/ipc.hydro" <<EOF
import "std/os/net.hydro" as net
import "std/os/linux_proc.asm" as proc
import "std/os/poll.asm" as poll
import "std/os/time.asm" as clock
region text
function peer(fd: i64, pid: i64): bool
	local p: net.PeerCred
	return proc.fcntl(fd as i32, 1, 0) == 1 and net.local_peer_cred(fd, &p) == 0 and p.valid == 7 and p.pid == pid as i32 and p.uid == proc.geteuid() as u32 and p.gid == proc.getegid() as u32
end
export function run(): i64
	local path: *const u8 = "$tmp/socket"
	local other: *const u8 = "$tmp/other"
	if net.local_connect(path) ~= -2 or net.local_connect("") ~= -22 then return 1 end
	if net.local_listen("$(printf '%0108d' 0)", 1) ~= -36 then return 2 end
	if net.local_listen(other, 1) ~= -98 or net.local_unlink(other) ~= -22 then return 3 end
	local server = net.local_listen(path, 2)
	if server < 0 or proc.fcntl(server as i32, 1, 0) ~= 1 or net.local_listen(path, 1) ~= net.ERR_ADDR_IN_USE then return 4 end
	local watcher: poll.Poller
	local event: poll.PollEvent
	if poll.open(&watcher) ~= 0 or poll.add(&watcher, server, poll.POLL_READ, 42) ~= 0 then return 5 end
	defer poll.close(&watcher)
	local until_ns = clock.clock_monotonic_ns() + 5000000
	if poll.wait(&watcher, &event, 1, net.local_timeout_ms(until_ns, clock.clock_monotonic_ns())) ~= 0 then return 6 end
	if net.local_timeout_ms(until_ns, clock.clock_monotonic_ns()) ~= 0 or net.local_timeout_ms(2, 1) ~= 1 then return 7 end
	local parent = proc.getpid()
	local child = proc.fork()
	local byte: u8
	if child < 0 then return 8 end
	if child == 0 then
		net.local_close(server)
		local client = net.local_connect(path)
		if client < 0 or not peer(client, parent) then return 9 end
		if net.send(client, "a", 1) ~= 1 or net.recv(client, &byte, 1) ~= 1 or byte ~= 98 then return 10 end
		return net.local_close(client)
	end
	if poll.wait(&watcher, &event, 1, 2000) ~= 1 or event.user_data ~= 42 then return 11 end
	local conn = net.local_accept(server)
	if conn < 0 or not peer(conn, child) then return 12 end
	if net.recv(conn, &byte, 1) ~= 1 or byte ~= 97 or net.send(conn, "b", 1) ~= 1 then return 13 end
	if net.recv(conn, &byte, 1) ~= 0 or net.local_close(conn) ~= 0 then return 14 end
	local status: i32
	if proc.wait4(child as i32, &status, 0, 0 as *u8) ~= child or status ~= 0 then return 15 end
	if net.local_close(server) ~= 0 or net.local_listen(path, 1) ~= -98 or net.local_unlink(path) ~= 0 then return 16 end
	local again = net.local_listen(path, 1)
	if again < 0 or net.local_close(again) ~= 0 or net.local_unlink(path) ~= 0 then return 17 end
	return 0
end
end
EOF
cat > "$tmp/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/os/net.asm" as raw
import "std/os/net.hydro" as net
import "std/os/poll.asm" as poll
import "std/os/linux_proc.asm" as proc
import "std/os/time.asm" as clock
import "ipc.hydro" as app
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=app.run)
emit raw.text
emit net.text
emit poll.text
emit proc.text
emit clock.text
emit app.text
emit app.rodata
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
for abi in sysv_x64 aapcs64; do
	"$sap" build -t "$abi" "$tmp/main.asm" -o "$tmp/$abi"
	chmod +x "$tmp/$abi"
	if [[ $abi == sysv_x64 ]]; then run_x64 "$tmp/$abi"; else run_a64 "$tmp/$abi"; fi
	[[ $(cat "$tmp/other") == keep && ! -e $tmp/socket ]]
	echo "PASS: $abi local IPC"
done
cat > "$tmp/windows.hydro" <<'EOF'
import "std/os/net_local.hydro" as ipc
region text
emit ipc.text
export function main(): i64
	local p: ipc.PeerCred
	local path = 0 as *const u8
	if ipc.local_connect(path) ~= -95 or ipc.local_listen(path, 1) ~= -95 or ipc.local_accept(0) ~= -95 then return 1 end
	if ipc.local_peer_cred(0, &p) ~= -95 or ipc.local_close(0) ~= -95 or ipc.local_unlink(path) ~= -95 then return 2 end
	return 0
end
end
EOF
cat > "$tmp/windows.asm" <<'EOF'
import "std/host_exe.asm" as host
import "windows.hydro" as app
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=app.main)
emit app.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
"$sap" build -t win64_x64 "$tmp/windows.asm" -o "$tmp/windows.exe"
if command -v wine >/dev/null; then WINEDEBUG=-all wine "$tmp/windows.exe"; else echo 'SKIP: Wine unavailable'; fi
