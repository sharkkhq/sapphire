#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted std/os/poll.hydro
printf 'import "std/os/poll.hydro" as poll\n' > "$TMP/import.asm"
for abi in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import.asm" -o "$TMP/import.bin"
	test ! -s "$TMP/import.bin"
done

cat > "$TMP/main.hydro" <<'EOF'
import "std/os/poll.hydro" as poll
import "std/os/thread.hydro" as thr

region text

function _pipe(pair: *i32): i64
	local result: i64
	asm portable (in(dest = pair @ abi.arg0, options = 0 @ abi.arg1), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			sys_trap 293
		elseif_abi aapcs64
			sys_trap 59
		end
	]=]
	return result
end

function _close(fd: i64): i64
	local result: i64
	asm portable (in(fd = fd @ abi.arg0), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			sys_trap 3
		elseif_abi aapcs64
			sys_trap 57
		end
	]=]
	return result
end

function _write(fd: i64, data: *const u8, length: usize): i64
	local result: i64
	asm portable (in(fd = fd @ abi.arg0, data = data @ abi.arg1, length = length @ abi.arg2), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			sys_trap 1
		elseif_abi aapcs64
			sys_trap 64
		end
	]=]
	return result
end

function _read(fd: i64, data: *u8, length: usize): i64
	local result: i64
	asm portable (in(fd = fd @ abi.arg0, data = data @ abi.arg1, length = length @ abi.arg2), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			sys_trap 0
		elseif_abi aapcs64
			sys_trap 63
		end
	]=]
	return result
end

function _now(): u64
	local duration: [2]u64
	local result: u64
	asm portable (in(clock = 1 @ abi.arg0, data = &duration[0] @ abi.arg1), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			sys_trap 228
		elseif_abi aapcs64
			sys_trap 113
		end
	]=]
	if result ~= 0 then return 0 end
	return duration[0] * 1000000000 + duration[1]
end

function _wake_worker(arg: *u8): u64
	local watcher = arg as *poll.Poller
	poll.wakeup(watcher)
	return 0
end

function _set(item: *poll.PollItem, fd: i64, flags: u32, tag: u64)
	item.handle = fd
	item.user_data = tag
	item.interests = flags
	item.events = 0
	item.kind = poll.HandleKind.Fd
end

function _many(): i64
	local pairs: [24][2]i32
	local items: [24]poll.PollItem
	local scratch: [24]poll.PollFd
	local events: [24]poll.PollEvent
	local watcher: poll.Poller
	if poll.init(&watcher) ~= 0 then return 10 end
	defer poll.close(&watcher)
	local i: usize = 0
	while i < 24 do
		if _pipe(&pairs[i][0]) ~= 0 then return 11 end
		_set(&items[i], pairs[i][0] as i64, poll.READ, 0x1000 + i as u64)
		if poll.add(&watcher, pairs[i][0] as i64, poll.READ, 0x1000 + i as u64) ~= 0 then return 12 end
		if _write(pairs[i][1] as i64, "x", 1) ~= 1 then return 13 end
		if _close(pairs[i][1] as i64) ~= 0 then return 14 end
		i = i + 1
	end
	if poll.wait_once(&items[0], 24, 0, &scratch[0] as *u8) ~= 24 then return 15 end
	i = 0
	while i < 24 do
		if items[i].events ~= (poll.READ | poll.HUP) or items[i].user_data ~= 0x1000 + i as u64 then return 16 end
		i = i + 1
	end
	local ready = poll.wait(&watcher, &events[0], 24, 0)
	if ready ~= 24 then return 17 end
	local seen: [24]u8
	i = 0
	while i < 24 do
		local tag = events[i].user_data
		if tag < 0x1000 or tag >= 0x1018 then return 18 end
		local index = (tag - 0x1000) as usize
		if seen[index] ~= 0 or events[i].fd ~= -1 or events[i].events ~= (poll.READ | poll.HUP) then return 19 end
		seen[index] = 1
		i = i + 1
	end
	local fd = pairs[23][0] as i64
	if poll.remove(&watcher, fd) ~= 0 then return 20 end
	if poll.add(&watcher, fd, poll.READ, 0xeeee) ~= 0 then return 21 end
	if poll.modify(&watcher, fd, poll.READ, 0xffff) ~= 0 then return 22 end
	if poll.wait(&watcher, &events[0], 24, 0) ~= 24 then return 23 end
	i = 0
	local found = false
	while i < 24 do
		if events[i].user_data == 0xeeee then return 24 end
		if events[i].user_data == 0xffff then found = true end
		i = i + 1
	end
	if not found then return 25 end
	if poll.remove(&watcher, fd) ~= 0 or _close(fd) ~= 0 then return 26 end
	local reused: [2]i32
	if _pipe(&reused[0]) ~= 0 or reused[0] as i64 ~= fd then return 27 end
	if poll.add(&watcher, fd, poll.READ, 0xaaaa) ~= 0 then return 28 end
	if _write(reused[1] as i64, "y", 1) ~= 1 then return 29 end
	if poll.wait(&watcher, &events[0], 24, 0) ~= 24 then return 30 end
	i = 0
	found = false
	while i < 24 do
		if events[i].user_data == 0xffff then return 31 end
		if events[i].user_data == 0xaaaa then found = true end
		i = i + 1
	end
	if not found then return 32 end
	i = 0
	while i < 23 do
		if _close(pairs[i][0] as i64) ~= 0 then return 33 end
		i = i + 1
	end
	if _close(reused[0] as i64) ~= 0 or _close(reused[1] as i64) ~= 0 then return 34 end
	return 0
end

function _mixed(): i64
	local pair: [2]i32
	local items: [4]poll.PollItem
	local scratch: [4]poll.PollFd
	if _pipe(&pair[0]) ~= 0 then return 40 end
	_set(&items[0], pair[0] as i64, poll.READ, 0x111)
	_set(&items[1], pair[1] as i64, poll.WRITE, 0x222)
	if poll.wait_once(&items[0], 2, 0, &scratch[0] as *u8) ~= 1 then return 41 end
	if items[0].events ~= 0 or items[1].events ~= poll.WRITE then return 42 end
	if _write(pair[1] as i64, "z", 1) ~= 1 then return 43 end
	if poll.wait_once(&items[0], 2, 0, &scratch[0] as *u8) ~= 2 then return 44 end
	if items[0].events ~= poll.READ or items[1].events ~= poll.WRITE then return 45 end
	if _close(pair[1] as i64) ~= 0 then return 46 end
	if poll.wait_once(&items[0], 1, 0, &scratch[0] as *u8) ~= 1 then return 47 end
	if items[0].events ~= (poll.READ | poll.HUP) then return 48 end
	local data: u8 = 0
	if _read(pair[0] as i64, &data, 1) ~= 1 or data ~= 122 then return 49 end
	if poll.poll_once(&items[0], 1, 0, &scratch[0] as *u8) ~= 1 or items[0].events ~= poll.HUP then return 50 end
	_set(&items[0], 99999, poll.READ, 0x333)
	if poll.wait_once(&items[0], 1, 0, &scratch[0] as *u8) ~= 1 or items[0].events ~= poll.ERR then return 51 end
	_set(&items[0], pair[0] as i64, poll.READ, 0x444)
	items[0].kind = poll.HandleKind.Handle
	if poll.wait_once(&items[0], 1, 0, &scratch[0] as *u8) ~= poll.UNSUPPORTED then return 52 end
	if _close(pair[0] as i64) ~= 0 then return 53 end
	return 0
end

function _empty(): i64
	local start = _now()
	if poll.wait_once(0 as *poll.PollItem, 0, 0, 0 as *u8) ~= 0 then return 60 end
	if poll.wait_once(0 as *poll.PollItem, 0, 45, 0 as *u8) ~= 0 then return 61 end
	local elapsed = _now() - start
	if elapsed < 35000000 or elapsed > 1000000000 then return 62 end
	local pair: [2]i32
	local item: poll.PollItem
	local scratch: poll.PollFd
	if _pipe(&pair[0]) ~= 0 then return 63 end
	_set(&item, pair[0] as i64, poll.READ, 7)
	start = _now()
	if poll.wait_once(&item, 1, 45, &scratch as *u8) ~= 0 then return 64 end
	elapsed = _now() - start
	if elapsed < 35000000 or elapsed > 1000000000 then return 65 end
	if _close(pair[0] as i64) ~= 0 or _close(pair[1] as i64) ~= 0 then return 66 end
	return 0
end

function _wakeup(): i64
	local watcher: poll.Poller
	local event: poll.PollEvent
	local stack_mem: [4096]u64
	local t: thr.Thread
	local ts: thr.ThreadStack
	if poll.init(&watcher) ~= 0 then return 70 end
	defer poll.close(&watcher)
	thr.thread_init(&t)
	thr.stack_init(&ts, &stack_mem[0] as *u8, 32768)
	if thr.spawn(&t, _wake_worker, &watcher as *u8, &ts) ~= 0 then return 71 end
	local start = _now()
	if poll.wait(&watcher, &event, 1, 2000) ~= 1 then return 72 end
	if event.events ~= poll.WAKEUP or event.fd ~= -1 or event.user_data ~= 0 then return 73 end
	if _now() - start > 1000000000 then return 74 end
	if thr.join(&t) ~= 0 then return 75 end
	return 0
end

export function main(): i64
	local status = _many()
	if status ~= 0 then return status end
	status = _mixed()
	if status ~= 0 then return status end
	status = _empty()
	if status ~= 0 then return status end
	return _wakeup()
end
end
EOF

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/main.hydro" -o "$TMP/$abi"
	chmod +x "$TMP/$abi"
	if [[ $abi == sysv_x64 ]]; then
		run_x64 "$TMP/$abi"
	elif [[ $HOST_ARCH == aarch64 || -n $A64_QEMU ]]; then
		run_a64 "$TMP/$abi"
	else
		echo 'SKIP: aapcs64 runtime (no qemu-aarch64)'
		continue
	fi
	echo "PASS: $abi Hydro poll facade"
done
