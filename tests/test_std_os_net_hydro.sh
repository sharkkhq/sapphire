#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
SAPPHIRE=${SAPPHIRE:-./sapphire}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted --std-pin --pin-safe std/os/net.hydro
printf 'import "std/os/net.hydro" as net\n' > "$tmp/import.asm"
for abi in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$abi" "$tmp/import.asm" -o "$tmp/import.bin"
	test ! -s "$tmp/import.bin"
done

cat > "$tmp/loopback.hydro" <<'EOF'
import "std/os/net.hydro" as net
import "std/os/net.asm" as raw
import "std/os/poll.asm" as poll

region text

function _option(fd: i64, level: u32, key: u32, expected: i32): bool
	local value: i32 = -1
	return raw.get_sockopt(fd, level, key, &value) == 0 and value == expected
end

function _options(fd: i64): bool
	if net.set_nodelay(fd, false) ~= 0 or not _option(fd, 6, 1, 0) then return false end
	if net.set_nodelay(fd, true) ~= 0 or not _option(fd, 6, 1, 1) then return false end
	if net.set_reuseaddr(fd, true) ~= 0 or not _option(fd, 1, 2, 1) then return false end
	if net.set_keepalive(fd, 37, 9, 4) ~= 0 then return false end
	if not _option(fd, 1, 9, 1) or not _option(fd, 6, 4, 37) then return false end
	return _option(fd, 6, 5, 9) and _option(fd, 6, 6, 4)
end

function _ready(fd: i64, flags: u32): bool
	local watcher: poll.Poller
	local event: poll.PollEvent
	if poll.open(&watcher) ~= 0 then return false end
	defer poll.close(&watcher)
	if poll.add(&watcher, fd, flags, 17) ~= 0 then return false end
	return poll.wait(&watcher, &event, 1, 3000) == 1 and event.user_data == 17
end

function _exchange(listener: i64, server: *const net.Address, nonblock: bool): i64
	local client = net.open()
	if client < 0 then return 30 end
	defer net.close(client)
	if not _options(client) then return 31 end
	if nonblock then
		if net.connect_nonblock(client, server) ~= net.INPROGRESS then return 32 end
		if not _ready(client, poll.POLL_WRITE) or net.connect_check(client) ~= 0 then return 33 end
	else
		if net.connect(client, server) ~= 0 then return 34 end
	end
	local accepted = net.accept(listener, false)
	if accepted < 0 then return 35 end
	defer net.close(accepted)
	if not _options(accepted) then return 36 end
	local source: net.Address
	local peer: net.Address
	if net.local_addr(client, &source) ~= 0 or source.port == 0 then return 37 end
	if net.peer_addr(accepted, &peer) ~= 0 or peer.port ~= source.port or peer.ipv4 ~= source.ipv4 then return 38 end
	if net.peer_addr(client, &peer) ~= 0 or peer.port ~= server.port or peer.ipv4 ~= server.ipv4 then return 39 end
	local data: [8]u8
	if nonblock and net.recv(client, &data[0], 8) ~= net.EAGAIN then return 40 end
	if net.send(client, "abc", 3) ~= 3 or net.shutdown(client, net.WRITE) ~= 0 then return 41 end
	if net.recv(accepted, &data[0], 2) ~= 2 or data[0] ~= 97 or data[1] ~= 98 then return 42 end
	if net.recv(accepted, &data[0], 8) ~= 1 or data[0] ~= 99 then return 43 end
	if net.recv(accepted, &data[0], 8) ~= 0 then return 44 end
	if net.send(accepted, "z", 1) ~= 1 or net.shutdown(accepted, net.WRITE) ~= 0 then return 45 end
	if nonblock and not _ready(client, poll.POLL_READ) then return 48 end
	if net.recv(client, &data[0], 8) ~= 1 or data[0] ~= 122 then return 46 end
	if nonblock and not _ready(client, poll.POLL_READ) then return 49 end
	if net.recv(client, &data[0], 8) ~= 0 then return 47 end
	return 0
end

export function run_tests(): i64
	local listener = net.open()
	if listener < 0 then return 10 end
	defer net.close(listener)
	if net.listen(listener, -1) ~= net.INVALID or net.shutdown(listener, 3) ~= net.INVALID then return 11 end
	if net.set_keepalive(listener, 0, 2, 3) ~= net.INVALID then return 12 end
	if net.set_keepalive(listener, 1, -1, 3) ~= net.INVALID then return 13 end
	if net.set_keepalive(listener, 1, 2, 128) ~= net.INVALID then return 14 end
	local restricted = net.open()
	if restricted < 0 then return 15 end
	if net.bind_device(restricted, "lo", 0) ~= net.INVALID then return 16 end
	if net.bind_device(restricted, "lo", 3) ~= net.INVALID then return 17 end
	if net.bind_device(restricted, "0123456789abcdef", 16) ~= net.INVALID then return 18 end
	local failed = net.bind_device(restricted, "no-such-if-360", 14)
	// ENODEV, or a kernel policy rejecting the option before lookup.
	if failed ~= -19 and failed ~= -1 and failed ~= -13 and failed ~= -92 then return 19 end
	if net.close(restricted) ~= 0 then return 20 end
	local server: net.Address
	server.ipv4 = 0x0100007f
	server.port = 0
	if net.set_reuseaddr(listener, true) ~= 0 or net.bind(listener, &server) ~= 0 then return 21 end
	if net.local_addr(listener, &server) ~= 0 or server.port == 0 or server.ipv4 ~= 0x0100007f then return 22 end
	// Keep the port reserved but not listening for a deterministic refusal.
	local refused = net.open()
	if refused < 0 then return 23 end
	if net.connect_nonblock(refused, &server) ~= net.INPROGRESS then return 24 end
	if not _ready(refused, poll.POLL_WRITE) or net.connect_check(refused) ~= -111 then return 25 end
	if net.close(refused) ~= 0 then return 26 end
	local blocking = net.open()
	if blocking < 0 or net.connect(blocking, &server) ~= -111 then return 28 end
	if net.close(blocking) ~= 0 then return 29 end
	if net.listen(listener, 4) ~= 0 then return 27 end
	local status = _exchange(listener, &server, false)
	if status ~= 0 then return status end
	return _exchange(listener, &server, true)
end

end
EOF

# Only executable layout and region emission live outside Hydro.
cat > "$tmp/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/os/net.asm" as raw
import "std/os/net.hydro" as net
import "std/os/poll.asm" as poll
import "loopback.hydro" as app
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=app.run_tests)
emit raw.text
emit net.text
emit poll.text
emit app.text
emit app.rodata
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$abi" "$tmp/main.asm" -o "$tmp/$abi"
	chmod +x "$tmp/$abi"
	if [[ $abi == sysv_x64 ]]; then
		run_x64 "$tmp/$abi"
	elif [[ $HOST_ARCH == aarch64 || -n $A64_QEMU ]]; then
		run_a64 "$tmp/$abi"
	else
		echo 'SKIP: aapcs64 runtime (no qemu-aarch64)'
		continue
	fi
	echo "PASS: $abi Hydro TCP loopback"
done
