#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" check --profile stdlib --std-pin --pin-safe --check-unemitted --target "$target" std/os/window.hydro | grep '0 violated, 0 unproven, 0 findings'
	"$SAPPHIRE" check --profile stdlib --std-pin --pin-safe --check-unemitted --target "$target" std/os/window.asm | grep '0 violated, 0 unproven, 0 findings'
done
printf 'import "std/os/window.hydro" as window\n' > "$TMP/import.asm"
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/import.asm" -o "$TMP/import-$target"
	test ! -s "$TMP/import-$target"
done
printf 'import "std/os/window.hydro" as window\nemit window.text\nif_abi win64\nemit window.iat\nemit window.idt\nemit window.rdata\nend\n' > "$TMP/emit.asm"
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/emit.asm" -o "$TMP/emit-$target"
	test -s "$TMP/emit-$target"
done

cat > "$TMP/main.hydro" <<'EOF'
import "std/os/window.hydro" as window
import "std/os/thread.hydro" as thread
import "std/os/time.asm" as clock

region text

function pipe(pair: *i32): i64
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

function close(fd: i32): i64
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

function transfer(fd: i32, data: *u8, read: bool): i64
	local result: i64
	asm portable (in(fd = fd @ abi.arg0, data = data @ abi.arg1, length = 1 @ abi.arg2, read = read @ abi.arg3), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			test @read, @read
			jz .write
			sys_trap 0
			jmp .done
		.write:
			sys_trap 1
		elseif_abi aapcs64
			cbz @read, .write
			sys_trap 63
			b .done
		.write:
			sys_trap 64
		end
		.done:
	]=]
	return result
end

function set_fd(win: *window.Window, storage: *u8, queue: *window.Queue, fd: i32, backend: u32)
	window.init(win, storage, 32768, queue)
	win.backend_id = backend
	local address = storage as usize + 16
	local target = address as *i32
	target[0] = fd
end

function delayed(arg: *u8): u64
	clock.sleep_ns(40000000)
	local fd = (arg as *i32)[0]
	local byte: u8 = 88
	return transfer(fd, &byte, false) as u64
end

function id(kind: u64): i64
	local result: i64
	asm portable (in(kind = kind @ abi.arg0), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			mov rax, @kind
			syscall
		elseif_abi aapcs64
			mov x8, @kind
			svc 0
		end
	]=]
	return result
end

function handler(number: i32, info: *u8, context: *u8)
end

function restorer()
	asm portable (clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			sys_trap 15
		elseif_abi aapcs64
			sys_trap 139
		end
	]=]
end

function install(): i64
	local action: [4]u64
	action[0] = handler as usize as u64
	action[1] = 0x04000000
	action[2] = restorer as usize as u64
	action[3] = 0
	local result: i64
	asm portable (in(signal = 10 @ abi.arg0, action = &action[0] @ abi.arg1, old = 0 @ abi.arg2, size = 8 @ abi.arg3), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			sys_trap 13
		elseif_abi aapcs64
			sys_trap 134
		end
	]=]
	return result
end

function interrupt(arg: *u8): u64
	clock.sleep_ns(40000000)
	local ids = arg as *i32
	local result: i64
	asm portable (in(process = ids[0] @ abi.arg0, target = ids[1] @ abi.arg1, signal = 10 @ abi.arg2), out(value = result @ abi.ret0), clobber(abi.volatile, flags)) [=[
		if_abi sysv_x64
			sys_trap 234
		elseif_abi aapcs64
			sys_trap 131
		end
	]=]
	return result as u64
end

export function main(): i64
	local backend1: [4096]u64
	local backend2: [4096]u64
	local q1: window.Queue
	local q2: window.Queue
	local w1: window.Window
	local w2: window.Window
	local pair: window.Pair
	local event: window.Event
	local got: window.Event
	local a: [2]i32
	local b: [2]i32
	if pipe(&a[0]) ~= 0 or pipe(&b[0]) ~= 0 then return 1 end
	if window.queue_init(&q1) ~= 0 or window.queue_init(&q2) ~= 0 then return 2 end
	set_fd(&w1, &backend1 as *u8, &q1, a[0], 1)
	set_fd(&w2, &backend2 as *u8, &q2, b[0], 2)
	if window.poll_fd(&w1) ~= a[0] as i64 or window.poll_fd(&w2) ~= b[0] as i64 then return 3 end
	w2.backend_storage = 0
	if window.poll_fd(&w2) ~= window.INVALID or window.pending(&w2) ~= window.INVALID then return 3 end
	w2.backend_storage = &backend2 as u64
	if window.pending(&w1) ~= 0 or window.pair_init(&pair, &w1, &w2) ~= 0 then return 4 end
	if window.wait_pair(0 as *window.Pair, 0) ~= window.INVALID then return 5 end
	if window.wait(0 as *window.Window, 0) ~= window.INVALID then return 6 end
	if window.earlier(0, 42) ~= 42 or window.earlier(42, 0) ~= 42 or window.earlier(42, 41) ~= 41 then return 7 end
	if window.after(~0 as u64) ~= (~0 as u64) then return 8 end
	if window.wait_pair(&pair, 1) ~= 0 then return 9 end
	local start = window.now()
	if window.wait_pair(&pair, window.earlier(window.after(45000000), window.after(400000000))) ~= 0 then return 10 end
	local elapsed = window.now() - start
	if elapsed < 35000000 or elapsed > 1000000000 then return 11 end
	event.kind = 7
	if window.queue_push(&q1, &event) ~= 1 then return 12 end
	if window.pending(&w1) ~= 1 or window.wait_pair(&pair, 1) ~= window.FIRST then return 13 end
	if window.next_event(&w1, &got) ~= 1 or got.kind ~= 7 then return 14 end
	if window.next_event(&w1, &got) ~= 0 then return 15 end
	if window.queue_push(&q2, &event) ~= 1 then return 16 end
	if window.wait_pair(&pair, 0) ~= window.SECOND then return 17 end
	if window.next_event(&w2, &got) ~= 1 then return 18 end
	local byte: u8 = 88
	if transfer(b[1], &byte, false) ~= 1 then return 19 end
	start = window.now()
	if window.wait_pair(&pair, window.after(500000000)) ~= window.SECOND then return 20 end
	if window.now() - start > 100000000 then return 21 end
	if transfer(b[0], &byte, true) ~= 1 or byte ~= 88 then return 22 end
	if transfer(a[1], &byte, false) ~= 1 or transfer(b[1], &byte, false) ~= 1 then return 23 end
	if window.wait_pair(&pair, 1) ~= window.BOTH then return 24 end
	if transfer(a[0], &byte, true) ~= 1 or transfer(b[0], &byte, true) ~= 1 then return 25 end
	local worker: thread.Thread
	local stack: thread.ThreadStack
	local memory: [4096]u64
	thread.thread_init(&worker)
	thread.stack_init(&stack, &memory[0] as *u8, 32768)
	if thread.spawn(&worker, delayed, &a[1] as *u8, &stack) ~= 0 then return 26 end
	start = window.now()
	if window.wait_pair(&pair, 0) ~= window.FIRST then return 27 end
	if window.now() - start < 30000000 or window.now() - start > 1000000000 then return 28 end
	if thread.join(&worker) ~= 0 then return 29 end
	if transfer(a[0], &byte, true) ~= 1 then return 30 end
	if close(a[1]) ~= 0 then return 31 end
	if window.wait(&w1, 0) ~= window.CLOSED then return 32 end
	if close(a[0]) ~= 0 then return 33 end
	if pipe(&a[0]) ~= 0 then return 33 end
	set_fd(&w1, &backend1 as *u8, &q1, a[0], 1)
	if install() ~= 0 then return 34 end
	local ids: [2]i32
	local process: u64 = 39
	local target: u64 = 186
	asm portable (out(process = process @ abi.t0, target = target @ abi.t1), clobber()) [=[
		if_abi sysv_x64
			movi @process, 39
			movi @target, 186
		elseif_abi aapcs64
			movi @process, 172
			movi @target, 178
		end
	]=]
	ids[0] = id(process) as i32
	ids[1] = id(target) as i32
	if ids[0] <= 0 or ids[1] <= 0 then return 35 end
	thread.thread_init(&worker)
	thread.stack_init(&stack, &memory[0] as *u8, 32768)
	if thread.spawn(&worker, interrupt, &ids[0] as *u8, &stack) ~= 0 then return 36 end
	if window.wait_pair(&pair, 0) ~= window.INTERRUPTED then return 37 end
	if thread.join(&worker) ~= 0 then return 38 end
	if close(a[0]) ~= 0 or close(a[1]) ~= 0 or close(b[0]) ~= 0 or close(b[1]) ~= 0 then return 39 end
	return 0
end
end
EOF

for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$target" "$TMP/main.hydro" -o "$TMP/$target"
	chmod +x "$TMP/$target"
	if [[ $target == sysv_x64 ]]; then run_x64 "$TMP/$target"; else
		if [[ $HOST_ARCH != aarch64 && -z $A64_QEMU ]]; then echo 'SKIP: aapcs64 runtime (no qemu-aarch64)'; continue; fi
		run_a64 "$TMP/$target"
	fi
	echo "PASS: $target window deadlines"
done
