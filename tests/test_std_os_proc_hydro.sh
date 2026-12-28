#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_os_proc_hydro.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_os_proc_hydro.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

"$HYDRO" check std/os/proc.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted std/os/proc.hydro
"$HYDRO" api std/os/proc.hydro | grep -E 'export (enum|struct|function) (Stdio|Group|WaitKind|SpawnOptions|Child|WaitResult|spawn|wait|try_wait|signal_group|kill_group)'

cat > "$TMP/import.asm" <<'EOF'
import "std/os/proc.hydro" as proc
EOF
for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$target" "$TMP/import.asm" -o "$TMP/import-$target"
	[ ! -s "$TMP/import-$target" ]
done

cat > "$TMP/integration.hydro" <<'EOF'
module_version 1, 0, 0
import "std/os/proc.hydro" as proc
import "std/os/fs.hydro" as osfs
import "std/os/time.asm" as clock

region text

function number(data: *const u8, length: usize): i32
	local n: i32 = 0
	local i: usize = 0
	while i < length do
		if data[i] >= 48 and data[i] <= 57 then n = n * 10 + (data[i] - 48) as i32 end
		if data[i] == 10 then break end
		i += 1
	end
	return n
end

function read_line(fd: i32, data: *u8, cap: usize): usize
	local length: usize = 0
	local tries: u32 = 0
	while length < cap and tries < 1000 do
		local n = proc.read(fd, &data[length], 1)
		if n == proc.EINTR then continue end
		if n == proc.EAGAIN then
			local ignored = clock.sleep_ns(1000000)
			tries += 1
			continue
		end
		if n <= 0 then break end
		length += 1
		if data[length - 1] == 10 then break end
	end
	return length
end

function shell(argv: **const u8, script: *const u8)
	argv[0] = "/bin/sh"
	argv[1] = "-c"
	argv[2] = script
	argv[3] = 0 as *const u8
end

function capture(argv: **const u8, envp: **const u8): i64
	local opts: proc.CaptureOptions
	opts.stdin_ptr = "input\n"
	opts.stdin_len = 6
	local out: [64]u8
	local err: [64]u8
	opts.stdout_buf = &out[0]
	opts.stdout_cap = 64
	opts.stderr_buf = &err[0]
	opts.stderr_cap = 64
	opts.flags = 0
	shell(argv, "read x; printf 'out:%s' \"$x\"; printf 'err:%s' \"$x\" >&2; exit 17")
	if proc.spawn_io("/bin/sh", argv, envp, &opts) ~= 0 then return 10 end
	if opts.exit_code ~= 17 or opts.stdout_len ~= 9 or opts.stderr_len ~= 9 then return 11 end
	if out[0] ~= 111 or out[4] ~= 105 or err[0] ~= 101 or err[4] ~= 105 then return 12 end
	opts.flags = 1
	if proc.spawn_io("/bin/sh", argv, envp, &opts) ~= 0 then return 13 end
	if opts.stderr_len ~= 0 or opts.stdout_len ~= 18 then return 14 end
	return 0
end

export function main(argc: u64, argv: **const u8, envp: **const u8): i64
	if argc < 3 then return 1 end
	local shell_args: [4]*const u8
	local opts: proc.SpawnOptions
	proc.options_init(&opts)
	local cap = capture(&shell_args[0], envp)
	if cap ~= 0 then return cap end

	local baseline = osfs.open_ro("/dev/null")
	if baseline < 0 then return 3 end
	local ignored = osfs.close(baseline)
	opts.stdin = proc.Stdio.PIPE
	opts.stdout = proc.Stdio.PIPE
	opts.stderr = proc.Stdio.PIPE
	local failed: proc.Child
	shell(&shell_args[0], "exit 0")
	if proc.spawn(argv[2], &shell_args[0], envp, &opts, &failed) ~= proc.ENOENT then return 4 end
	if failed.pid ~= 0 or failed.stdin ~= -1 or failed.stdout ~= -1 or failed.stderr ~= -1 then return 5 end
	local after = osfs.open_ro("/dev/null")
	if after ~= baseline then return 6 end
	ignored = osfs.close(after)
	opts.cwd = argv[2]
	if proc.spawn("/bin/sh", &shell_args[0], envp, &opts, &failed) ~= proc.ENOENT then return 7 end
	if failed.pid ~= 0 or failed.stdin ~= -1 or failed.stdout ~= -1 or failed.stderr ~= -1 then return 8 end
	opts.cwd = argv[1]

	local override: [2]*const u8
	override[0] = "SAPPHIRE_PROC_TEST=override"
	override[1] = 0 as *const u8
	local storage: [512]*const u8
	opts.env = &override[0]
	opts.env_merge = true
	opts.env_storage = &storage[0]
	opts.env_capacity = 512
	local child: proc.Child
	shell(&shell_args[0], "test \"$SAPPHIRE_PROC_BASE\" = base || exit 71; test \"$SAPPHIRE_PROC_TEST\" = override || exit 72; pwd; read line || exit 73; printf 'out:%s\\n' \"$line\"; printf 'err:%s\\n' \"$line\" >&2; exit 23")
	local launched = proc.spawn("/bin/sh", &shell_args[0], envp, &opts, &child)
	if launched ~= 0 then return 100 - launched end
	if child.pid <= 0 or child.stdin < 3 or child.stdout < 3 or child.stderr < 3 then return 16 end
	if proc.kill_group(&child) ~= proc.UNSUPPORTED then return 17 end
	local status: proc.WaitResult
	if proc.try_wait(&child, &status) ~= proc.WaitKind.RUNNING or status.kind ~= proc.WaitKind.RUNNING then return 18 end
	if proc.write(child.stdin, "ping\n", 5) ~= 5 then return 19 end
	proc.close_stdin(&child)
	if child.stdin ~= -1 then return 20 end
	local out: [256]u8
	local err: [256]u8
	local out_len: usize = 0
	local err_len: usize = 0
	local out_eof = false
	local err_eof = false
	local tries: u32 = 0
	while not out_eof or not err_eof do
		if tries > 1000 then return 21 end
		if not out_eof then
			local n = proc.read(child.stdout, &out[out_len], 256 - out_len)
			if n == 0 then out_eof = true end
			if n > 0 then out_len += n as usize end
			if n < 0 and n ~= proc.EAGAIN and n ~= proc.EINTR then return 22 end
		end
		if not err_eof then
			local n = proc.read(child.stderr, &err[err_len], 256 - err_len)
			if n == 0 then err_eof = true end
			if n > 0 then err_len += n as usize end
			if n < 0 and n ~= proc.EAGAIN and n ~= proc.EINTR then return 24 end
		end
		if not out_eof or not err_eof then ignored = clock.sleep_ns(1000000) end
		tries += 1
	end
	if out_len < 10 or err_len ~= 9 then return 25 end
	local i: usize = 0
	while argv[1][i] ~= 0 do
		if i >= out_len or out[i] ~= argv[1][i] then return 26 end
		i += 1
	end
	if out[i] ~= 10 or out[i + 1] ~= 111 or out[i + 5] ~= 112 then return 27 end
	if err[0] ~= 101 or err[4] ~= 112 or err[8] ~= 10 then return 28 end
	if proc.wait(&child, &status) ~= proc.WaitKind.EXITED or status.code ~= 23 or status.signal ~= 0 then return 29 end
	if proc.try_wait(&child, &status) ~= proc.WaitKind.EXITED or status.code ~= 23 then return 30 end
	proc.close(&child)
	if child.stdout ~= -1 or child.stderr ~= -1 then return 31 end

	// Explicit replacement: no inherited environment is passed.
	proc.options_init(&opts)
	opts.env = &override[0]
	local empty: [1]*const u8
	empty[0] = 0 as *const u8
	opts.env = &empty[0]
	shell(&shell_args[0], "test -z \"$SAPPHIRE_PROC_BASE\" && test -z \"$SAPPHIRE_PROC_TEST\" || exit 74; exit 0")
	if proc.spawn("/bin/sh", &shell_args[0], envp, &opts, &child) ~= 0 then return 32 end
	if proc.wait(&child, &status) ~= proc.WaitKind.EXITED or status.code ~= 0 then return 33 end
	proc.close(&child)

	// An unrelated parent fd, even without CLOEXEC, must not enter the next child.
	local leak = osfs.open_ro("/dev/null")
	if leak < 3 then return 34 end
	proc.options_init(&opts)
	opts.stdout = proc.Stdio.PIPE
	if leak ~= 3 then return 53 end
	shell(&shell_args[0], "if test -e /proc/self/fd/3; then exit 75; fi; exit 0")
	if proc.spawn("/bin/sh", &shell_args[0], envp, &opts, &child) ~= 0 then return 35 end
	if proc.wait(&child, &status) ~= proc.WaitKind.EXITED or status.code ~= 0 then return 36 end
	proc.close(&child)
	ignored = osfs.close(leak)

	// A separate, ungrouped child must not be reaped or signalled by group operations.
	proc.options_init(&opts)
	opts.stdin = proc.Stdio.PIPE
	local unrelated: proc.Child
	shell(&shell_args[0], "read line; exit 31")
	if proc.spawn("/bin/sh", &shell_args[0], envp, &opts, &unrelated) ~= 0 then return 37 end
	proc.options_init(&opts)
	opts.stdout = proc.Stdio.PIPE
	opts.group = proc.Group.PROCESS_GROUP
	local grouped: proc.Child
	shell(&shell_args[0], "sleep 30 & echo $!; wait")
	if proc.spawn("/bin/sh", &shell_args[0], envp, &opts, &grouped) ~= 0 then return 38 end
	if grouped.group ~= grouped.pid then return 39 end
	local line: [32]u8
	local line_len = read_line(grouped.stdout, &line[0], 32)
	local grandchild = number(&line[0], line_len)
	if grandchild <= 0 or grandchild == grouped.pid then return 40 end
	if proc.write(1, &line[0], line_len) ~= (line_len as i64) then return 41 end
	if proc.signal_group(&unrelated, 0) ~= proc.UNSUPPORTED then return 42 end
	if proc.signal_group(&grouped, 0) ~= 0 then return 43 end
	if proc.kill_group(&grouped) ~= 0 then return 44 end
	if proc.wait(&grouped, &status) ~= proc.WaitKind.SIGNALED or status.signal ~= 9 or status.code ~= 0 then return 45 end
	if proc.try_wait(&grouped, &status) ~= proc.WaitKind.SIGNALED or status.signal ~= 9 then return 46 end
	proc.close(&grouped)
	if proc.try_wait(&unrelated, &status) ~= proc.WaitKind.RUNNING then return 47 end
	if proc.write(unrelated.stdin, "x\n", 2) ~= 2 then return 48 end
	proc.close_stdin(&unrelated)
	if proc.wait(&unrelated, &status) ~= proc.WaitKind.EXITED or status.code ~= 31 then return 49 end
	proc.close(&unrelated)

	// Session creation is distinct from an ordinary process group.
	proc.options_init(&opts)
	opts.group = proc.Group.SESSION
	shell(&shell_args[0], "test \"$$\" = \"$(ps -o sid= -p $$ | tr -d ' ')\"; exit $?")
	if proc.spawn("/bin/sh", &shell_args[0], envp, &opts, &child) ~= 0 then return 50 end
	if child.group ~= child.pid then return 51 end
	if proc.wait(&child, &status) ~= proc.WaitKind.EXITED or status.code ~= 0 then return 52 end
	proc.close(&child)
	return 0
end
end
EOF

cat > "$TMP/driver.asm" <<EOF
import "std/host_exe.asm" as host
import "std/os/proc.hydro" as proc
import "std/os/fs.hydro" as osfs
import "std/os/fs.asm" as rawfs
import "std/os/time.asm" as clock
import "$TMP/integration.hydro" as fixture
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=fixture.main)
emit fixture.text
emit fixture.rodata
emit proc.text
emit osfs.text
emit rawfs.text
emit clock.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

for target in sysv_x64 aapcs64; do
	if [ "$target" = aapcs64 ] && [ -z "$A64_QEMU" ] && [ "$HOST_ARCH" != aarch64 ]; then
		echo "SKIP: aapcs64 runner unavailable"
		continue
	fi
	if [ "$target" = sysv_x64 ] && [ "$X64_CAN_RUN" -eq 0 ]; then
		echo "SKIP: sysv_x64 runner unavailable"
		continue
	fi
	"$SAPPHIRE" build --target "$target" "$TMP/driver.asm" -o "$TMP/test-$target"
	chmod +x "$TMP/test-$target"
	if [ "$target" = sysv_x64 ]; then
		SAPPHIRE_PROC_BASE=base run_x64 "$TMP/test-$target" "$TMP" "$TMP/missing" >"$TMP/result-$target"
	else
		SAPPHIRE_PROC_BASE=base run_a64 "$TMP/test-$target" "$TMP" "$TMP/missing" >"$TMP/result-$target"
	fi
	grandchild="$(cat "$TMP/result-$target")"
	[[ "$grandchild" =~ ^[0-9]+$ ]]
	for _ in {1..200}; do
		if [ ! -e "/proc/$grandchild/stat" ]; then break; fi
		state="$(awk '{print $3}' "/proc/$grandchild/stat" 2>/dev/null || true)"
		if [ -z "$state" ] || [ "$state" = Z ] || [ "$state" = X ]; then break; fi
		sleep 0.01
	done
	if [ -e "/proc/$grandchild/stat" ]; then
		state="$(awk '{print $3}' "/proc/$grandchild/stat" 2>/dev/null || true)"
		[ -z "$state" ] || [ "$state" = Z ] || [ "$state" = X ]
	fi
	echo "PASS: $target capture, pipes, EOF, cwd/env, failures, groups and unrelated reaping"
done
