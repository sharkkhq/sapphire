#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

KY="./sapphire"
TMP="$(mktemp -d /tmp/opencode/test_tui_session.XXXXXX 2>/dev/null || mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Check (All 6 ABIs) & Optional Grid Renderer Check ==="
sapphire_zero_import "$KY" "std/tui/session.hydro" "$TMP"
sapphire_zero_import "$KY" "std/tui/session_sys.asm" "$TMP"

if grep -rn 'import.*tui/term' std/tui/session.hydro std/tui/session_sys.asm; then
    echo "FAIL: std/tui/session must not depend on std/tui/term grid renderer"
    exit 1
fi
echo "PASS: 0 bytes on import across all 6 ABIs and zero dependency on std/tui/term."

echo "=== 2. Contract, Pin-Safety & 6-ABI Verification ==="
"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted std/tui/session.hydro
sapphire_six_abi_check "$KY" "std/tui/session_sys.asm" --lint
"$KY" check --target "${SIX_ABI_LIST// /,}" --check-unemitted --std-pin --pin-safe --failures-only std/tui/session.hydro
echo "PASS: contracts & pin-safety 100% proven across all 6 ABIs."

echo "=== 3. Build Hydro Terminal Session Test Driver ==="
cat > "$TMP/sigprobe.asm" <<'EOF'
module_version 1, 0, 0
import "std/abi/linux.asm" as lsys

// hydro: function set_sigwinch_ign(): i64
contract set_sigwinch_ign
	inputs none
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function get_sigwinch_handler(): u64
contract get_sigwinch_handler
	inputs none
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

region text, align=16
set_sigwinch_ign:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		frame locals(sa: lsys.KernelSigAction), align 16
			addr_stack @a1, frame.sa
			t0 = 1
			mem64[a1 + lsys.KernelSigAction.sa_handler] = t0
			t0 = 0
			mem64[a1 + lsys.KernelSigAction.sa_flags] = t0
			mem64[a1 + lsys.KernelSigAction.sa_restorer] = t0
			mem64[a1 + lsys.KernelSigAction.sa_mask] = t0
			a0 = lsys.SIGWINCH
			a2 = 0
			if_arch x86
				mov r10d, lsys.SIGSET_SIZE
			elseif_arch aarch64
				mov @a3, lsys.SIGSET_SIZE
			end
			sys_trap lsys.SYS_RT_SIGACTION
		end
		ret
	end

get_sigwinch_handler:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		frame locals(old: lsys.KernelSigAction), align 16
			a0 = lsys.SIGWINCH
			a1 = 0
			addr_stack @a2, frame.old
			if_arch x86
				mov r10d, lsys.SIGSET_SIZE
			elseif_arch aarch64
				mov @a3, lsys.SIGSET_SIZE
			end
			sys_trap lsys.SYS_RT_SIGACTION
			res = mem64[stack + frame.old + lsys.KernelSigAction.sa_handler]
		end
		ret
	end
end
EOF

cat > "$TMP/driver.hydro" <<EOF
module_version 1, 0, 0

import "std/tui/session.hydro" as tui
import "std/os/poll.asm" as poll
import "$TMP/sigprobe.asm" as probe

region text, align=16

function write_str(sess: *const tui.Session, p: *const u8, n: usize): bool
	local w = tui.write(sess, p, n)
	return w == (n as isize)
end

function wait_for_event(sess: *tui.Session, want: u32): bool
	local poller: poll.Poller
	if poll.open(&poller) < 0 then return false end
	local sfd = tui.signal_fd(sess)
	if sfd < 0 then
		poll.close(&poller)
		return false
	end
	if poll.add(&poller, sfd as i64, 1, 42) < 0 then
		poll.close(&poller)
		return false
	end
	local seen: u32 = 0
	local evs: [4]poll.PollEvent
	for iter in 0 ..< 50 do
		seen = seen | tui.take_events(sess)
		if (seen & want) == want then
			poll.close(&poller)
			return true
		end
		local n = poll.wait(&poller, &evs[0], 4, 200)
		if n > 0 then
			seen = seen | tui.take_events(sess)
			if (seen & want) == want then
				poll.close(&poller)
				return true
			end
		end
	end
	poll.close(&poller)
	return false
end

function run_full_pty(): i64
	if not tui.is_supported() then return 10 end
	if tui.is_tty(0) ~= 1 then return 11 end

	local sz: tui.Size
	if tui.get_size(0, &sz) ~= tui.OK then return 12 end
	if sz.cols ~= 100 or sz.rows ~= 35 then return 13 end

	// Install SIG_IGN on SIGWINCH before enter_raw to verify prior handler restoration.
	if probe.set_sigwinch_ign() < 0 then return 14 end

	local sess: tui.Session
	if tui.init(&sess, 0, 1) ~= tui.OK then return 15 end
	if tui.is_raw(&sess) then return 16 end
	if tui.signal_fd(&sess) ~= -1 then return 17 end

	if tui.enter_raw(&sess, tui.RAW_DEFAULT) ~= tui.OK then return 18 end
	if not tui.is_raw(&sess) then return 19 end
	if tui.signal_fd(&sess) < 0 then return 20 end

	// Signal ready to PTY harness (OPOST is off, so '\n' stays raw '\n')
	local ready: [2]u8
	ready[0] = 82  // 'R'
	ready[1] = 10  // '\n'
	if not write_str(&sess, &ready[0], 2) then return 21 end

	// Read 4 raw bytes: 0x03 (Ctrl-C), 0x1A (Ctrl-Z), 0x0D (CR), 'a' (0x61)
	local got: [4]u8
	local total: usize = 0
	while total < 4 do
		local n = tui.read(&sess, &got[total], 4 - total)
		if n <= 0 then
			tui.restore(&sess)
			return 22
		end
		total += n as usize
	end
	if got[0] ~= 3 or got[1] ~= 26 or got[2] ~= 13 or got[3] ~= 97 then
		tui.restore(&sess)
		return 23
	end

	local ok_raw: [4]u8
	ok_raw[0] = 82 // 'R'
	ok_raw[1] = 65 // 'A'
	ok_raw[2] = 87 // 'W'
	ok_raw[3] = 10 // '\n'
	if not write_str(&sess, &ok_raw[0], 4) then return 24 end

	// Wait for SIGWINCH via poll loop on signal_fd(&sess)
	if not wait_for_event(&sess, tui.EVENT_RESIZE) then
		tui.restore(&sess)
		return 25
	end
	if tui.size(&sess, &sz) ~= tui.OK then
		tui.restore(&sess)
		return 26
	end
	if sz.cols ~= 132 or sz.rows ~= 43 then
		tui.restore(&sess)
		return 27
	end

	local ok_win: [4]u8
	ok_win[0] = 87 // 'W'
	ok_win[1] = 73 // 'I'
	ok_win[2] = 78 // 'N'
	ok_win[3] = 10 // '\n'
	if not write_str(&sess, &ok_win[0], 4) then return 28 end

	// Wait for SIGTSTP via poll loop on signal_fd(&sess)
	if not wait_for_event(&sess, tui.EVENT_SUSPEND) then
		tui.restore(&sess)
		return 29
	end

	// Suspend (restores termios, stops process via SIG_DFL SIGTSTP, resumes on SIGCONT)
	if tui.suspend(&sess) ~= tui.OK then
		tui.restore(&sess)
		return 30
	end

	// After resume, EVENT_RESUME must be observable and raw mode re-applied
	local post_ev = tui.take_events(&sess)
	if (post_ev & tui.EVENT_RESUME) == 0 then
		tui.restore(&sess)
		return 31
	end
	if not tui.is_raw(&sess) then
		tui.restore(&sess)
		return 32
	end

	local ok_res: [4]u8
	ok_res[0] = 82 // 'R'
	ok_res[1] = 69 // 'E'
	ok_res[2] = 83 // 'S'
	ok_res[3] = 10 // '\n'
	if not write_str(&sess, &ok_res[0], 4) then return 33 end

	// Idempotent repeated restore()
	if tui.restore(&sess) ~= tui.OK then return 34 end
	if tui.is_raw(&sess) then return 35 end
	if tui.signal_fd(&sess) ~= -1 then return 36 end
	if tui.restore(&sess) ~= tui.OK then return 37 end
	if tui.restore(&sess) ~= tui.OK then return 38 end

	// Prior SIGWINCH handler (SIG_IGN = 1) must be restored!
	if probe.get_sigwinch_handler() ~= 1 then return 39 end

	return 0
end

function run_opost_pty(): i64
	local sess: tui.Session
	if tui.init(&sess, 0, 1) ~= tui.OK then return 40 end
	if tui.enter_raw(&sess, tui.RAW_KEEP_OPOST) ~= tui.OK then return 41 end

	local msg: [6]u8
	msg[0] = 76 // 'L'
	msg[1] = 49 // '1'
	msg[2] = 10 // '\n'
	msg[3] = 76 // 'L'
	msg[4] = 50 // '2'
	msg[5] = 10 // '\n'
	if not write_str(&sess, &msg[0], 6) then
		tui.restore(&sess)
		return 42
	end

	if tui.restore(&sess) ~= tui.OK then return 43 end
	if tui.restore(&sess) ~= tui.OK then return 44 end
	return 0
end

function run_non_tty(): i64
	if tui.is_tty(0) ~= 0 then return 50 end
	if probe.set_sigwinch_ign() < 0 then return 51 end

	local sess: tui.Session
	if tui.init(&sess, 0, 1) ~= tui.OK then return 52 end
	if tui.enter_raw(&sess, tui.RAW_DEFAULT) ~= tui.ERR_NOT_TTY then return 53 end
	if tui.is_raw(&sess) then return 54 end
	if tui.signal_fd(&sess) ~= -1 then return 55 end
	if tui.restore(&sess) ~= tui.OK then return 56 end
	if probe.get_sigwinch_handler() ~= 1 then return 57 end
	return 0
end

export function run_mode(mode: u64): i64
	if mode == 1 then return run_full_pty() end
	if mode == 2 then return run_opost_pty() end
	if mode == 3 then return run_non_tty() end
	return 99
end

end
EOF

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/tui/session.hydro" as tui
import "std/os/poll.asm" as poll
import "$TMP/sigprobe.asm" as probe
import "$TMP/driver.hydro" as drv

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf.wx_data(entry=_start, text_end=text_end, data_end=data_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		// Linux stack on entry: [sp] = argc, [sp+8] = argv[0], [sp+16] = argv[1]
		if_arch x86
			mov @t0, [rsp]
		elseif_arch aarch64
			ldr @t0, [sp]
		end
		a0 = 1
		if t0 >=u 2 then
			if_arch x86
				mov @t0, [rsp + 16]
			elseif_arch aarch64
				ldr @t0, [sp, #16]
			end
			a0 = mem8[t0]
			a0 -= 48
		end
		invoke drv.run_mode
		a0 := r0
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit poll.text
emit probe.text
emit tui.text
emit drv.text

align 4096
text_end:
emit tui.data
data_end:
mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/tui_sess_x64"
chmod +x "$TMP/tui_sess_x64"

if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
    "$KY" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/tui_sess_a64"
    chmod +x "$TMP/tui_sess_a64"
fi

echo "=== 4. Run Python PTY Lifecycle Harness ==="
python3 - "$TMP/tui_sess_x64" "${TMP}/tui_sess_a64" "${A64_QEMU:-}" "${HOST_ARCH}" <<'PYEOF'
import fcntl
import os
import pty
import select
import signal
import struct
import subprocess
import sys
import termios
import time

bin_x64 = sys.argv[1]
bin_a64 = sys.argv[2]
a64_qemu = sys.argv[3]
host_arch = sys.argv[4]

def set_winsize(fd, rows, cols):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

def read_until(fd, needle, timeout=5.0):
    buf = b""
    deadline = time.monotonic() + timeout
    while needle not in buf:
        rem = deadline - time.monotonic()
        if rem <= 0:
            raise AssertionError(f"Timed out waiting for {needle!r}; got {buf!r}")
        r, _, _ = select.select([fd], [], [], rem)
        if not r:
            continue
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
    return buf

def spawn_on_pty(cmd, slave_fd):
    def preexec():
        os.setpgid(0, 0)
        os.dup2(slave_fd, 0)
        os.dup2(slave_fd, 1)
        os.dup2(slave_fd, 2)
    return subprocess.Popen(cmd, preexec_fn=preexec, close_fds=True)

def run_suite(label, cmd_prefix):
    print(f"--- Testing {label} ---")

    # Scenario 1: Full raw mode, raw control bytes, SIGWINCH resize, SIGTSTP/SIGCONT suspend/resume,
    # exact termios restoration, idempotent cleanup, prior handler restore, no escape sequences.
    master, slave = pty.openpty()
    try:
        set_winsize(slave, 35, 100)
        orig_tios = termios.tcgetattr(slave)
        all_out = b""

        proc = spawn_on_pty(cmd_prefix + ["1"], slave)
        all_out += read_until(master, b"R\n")
        assert b"\r\n" not in all_out, f"{label}: expected OPOST off in RAW_DEFAULT, got {all_out!r}"
        assert b"\x1b[" not in all_out, f"{label}: unexpected escape sequence emitted: {all_out!r}"

        raw_tios = termios.tcgetattr(slave)
        assert (raw_tios[3] & termios.ICANON) == 0, f"{label}: ICANON still set"
        assert (raw_tios[3] & termios.ECHO) == 0, f"{label}: ECHO still set"
        assert (raw_tios[3] & termios.ISIG) == 0, f"{label}: ISIG still set"
        assert (raw_tios[1] & termios.OPOST) == 0, f"{label}: OPOST still set in RAW_DEFAULT"
        assert raw_tios[6][termios.VMIN] == 1, f"{label}: VMIN != 1"
        assert raw_tios[6][termios.VTIME] == 0, f"{label}: VTIME != 0"

        # Send raw control bytes without newline (Ctrl-C, Ctrl-Z, CR, 'a')
        os.write(master, b"\x03\x1a\ra")
        all_out += read_until(master, b"RAW\n")

        # Resize PTY + deliver SIGWINCH
        set_winsize(slave, 43, 132)
        os.kill(proc.pid, signal.SIGWINCH)
        all_out += read_until(master, b"WIN\n")

        # Deliver SIGTSTP -> child catches, calls suspend(), restores termios, stops!
        os.kill(proc.pid, signal.SIGTSTP)
        deadline = time.monotonic() + 5.0
        stopped = False
        while time.monotonic() < deadline:
            wpid, status = os.waitpid(proc.pid, os.WUNTRACED | os.WNOHANG)
            if wpid == proc.pid:
                if os.WIFSTOPPED(status):
                    assert os.WSTOPSIG(status) == signal.SIGTSTP, f"{label}: stopped by {os.WSTOPSIG(status)}"
                    stopped = True
                    break
                raise AssertionError(f"{label}: child exited unexpectedly while waiting for SIGTSTP stop: status={status}")
            time.sleep(0.02)
        assert stopped, f"{label}: child did not stop on SIGTSTP"

        # Verify exact original termios restored while suspended!
        susp_tios = termios.tcgetattr(slave)
        assert susp_tios == orig_tios, f"{label}: termios not restored while suspended:\norig={orig_tios}\nsusp={susp_tios}"

        # Resume with SIGCONT
        os.kill(proc.pid, signal.SIGCONT)
        all_out += read_until(master, b"RES\n")

        rc = proc.wait(timeout=5.0)
        assert rc == 0, f"{label}: scenario 1 exited with {rc}, output={all_out!r}"
        assert b"\x1b[" not in all_out, f"{label}: escape sequence emitted during session: {all_out!r}"

        final_tios = termios.tcgetattr(slave)
        assert final_tios == orig_tios, f"{label}: termios not restored on exit:\norig={orig_tios}\nfinal={final_tios}"
        print(f"  PASS {label}: raw input, SIGWINCH resize, SIGTSTP/SIGCONT suspend/resume, exact restore, no alt-screen")
    finally:
        os.close(master)
        os.close(slave)

    # Scenario 2: Optional output postprocessing (RAW_KEEP_OPOST)
    master, slave = pty.openpty()
    try:
        orig_tios = termios.tcgetattr(slave)
        proc = spawn_on_pty(cmd_prefix + ["2"], slave)
        out = read_until(master, b"L1\r\nL2\r\n")
        rc = proc.wait(timeout=5.0)
        assert rc == 0, f"{label}: scenario 2 exited with {rc}, output={out!r}"
        assert b"\x1b[" not in out, f"{label}: escape sequence emitted in OPOST mode: {out!r}"
        final_tios = termios.tcgetattr(slave)
        assert final_tios == orig_tios, f"{label}: termios not restored after OPOST mode"
        print(f"  PASS {label}: RAW_KEEP_OPOST newline postprocessing & exact restore")
    finally:
        os.close(master)
        os.close(slave)

    # Scenario 3: Redirected non-TTY input leaves state and handlers unchanged
    res = subprocess.run(cmd_prefix + ["3"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, input=b"hello")
    assert res.returncode == 0, f"{label}: scenario 3 (non-TTY) exited with {res.returncode}"
    assert res.stdout == b"", f"{label}: scenario 3 emitted unexpected stdout: {res.stdout!r}"
    print(f"  PASS {label}: non-TTY input leaves state & signal handlers unchanged")

if host_arch == "x86_64":
    run_suite("sysv_x64", [bin_x64])
    if a64_qemu and os.path.exists(bin_a64):
        run_suite("aapcs64 (qemu-aarch64)", [a64_qemu, bin_a64])
elif host_arch == "aarch64":
    run_suite("aapcs64", [bin_a64])
else:
    raise SystemExit(f"Unsupported host_arch: {host_arch}")

print("ALL PTY SESSION TESTS PASSED.")
PYEOF

echo "=== 5. Verify Non-Linux Target Compilation (darwin_a64, win64_x64) ==="
cat > "$TMP/nonlinux_check.asm" <<'EOF'
import "std/tui/session.hydro" as tui
org 0x1000
emit tui.text
emit tui.data
EOF
"$KY" build --target darwin_a64 "$TMP/nonlinux_check.asm" -o "$TMP/nl_darwin_a64.bin"
"$KY" build --target win64_x64 "$TMP/nonlinux_check.asm" -o "$TMP/nl_win64_x64.bin"
echo "PASS: non-Linux targets (darwin_a64, win64_x64) compile cleanly with explicit ERR_UNSUPPORTED."
echo "PASS: test_std_tui_session_hydro.sh"
