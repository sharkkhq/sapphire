// tests/windows/lock.asm — Native Windows PE32+ x64 fixture for std/os/lock.asm
// Run with no arguments: spawns brief-holder and hold-forever children of itself, then
// verifies negative API/state errors, timed contention/timeout, holder diagnostics (PID+label),
// graceful handoff, and stale-metadata release after TerminateProcess (owner death).
// Child modes (internal): --mode brief|hold --path <file> --label <text>

org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/cli.hydro" as cli
import "std/os/win32_io.asm" as wio
import "std/os/win32_proc.asm" as wproc
import "std/os/time.asm" as os_time
import "std/os/lock.asm" as lock

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x4000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
	emit cli.text
	emit wio.text
	emit wproc.text
	emit lock.text

contract _zero_lock
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 0
	stack_net 0
end

contract _str_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 0
	stack_net 0
end

contract _str_len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 0
	stack_net 0
end

contract _label_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

contract _append_str
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 0
	stack_net 0
end

contract _get_exe_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _build_lock_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 112
	stack_net 0
end

contract _build_cmd
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

contract _fail
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, abi.callee_saved_gp, abi.lr, flags
	stack_max 368
	stack_net 0
	noreturn
end

contract _child_hold
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1232
	stack_net 0
end

contract _child_brief
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1232
	stack_net 0
end

contract _run_parent
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 2992
	stack_net 0
end

_zero_lock:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		if a0 == 0 then
			res = -22
			ret
		end
		t0 = 0
		mem64[a0 + 0] = t0
		mem64[a0 + 8] = t0
		mem64[a0 + 16] = t0
		mem64[a0 + 24] = t0
		res = 0
		ret
	end

_str_eq:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = 0
			ret
		end
		.se_lp:
		t0 = mem8[a0]
		t1 = mem8[a1]
		if t0 ~= t1 then
			res = 0
			ret
		end
		if t0 == 0 then
			res = 1
			ret
		end
		a0 += 1
		a1 += 1
		goto .se_lp
	end

_str_len:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		if a0 == 0 then
			res = 0
			ret
		end
		.sl_lp:
		t1 = a0
		t1 += t0
		t1 = mem8[t1]
		if t1 == 0 then
			res = t0
			ret
		end
		t0 += 1
		goto .sl_lp
	end

// _label_eq(info: *LockHolder, cstr: *const u8) -> 1/0
_label_eq:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2
		if a0 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(i: u64), align 16
			m0 = a0
			m1 = a1
			a0 = m1
			invoke _str_len
			m2 = res
			t0 = mem32[m0 + lock.LockHolder.label_len]
			if t0 ~= m2 then
				res = 0
				goto .le_done
			end
			t0 = 0
			mem64[stack + frame.i] = t0
			.le_lp:
			t0 = mem64[stack + frame.i]
			if t0 >=u m2 then
				goto .le_ok
			end
			a0 = m1
			a0 += t0
			a1 = m0
			a1 += lock.LockHolder.label
			a1 += t0
			t0 = mem8[a0]
			t1 = mem8[a1]
			if t0 ~= t1 then
				res = 0
				goto .le_done
			end
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .le_lp
			.le_ok:
			res = 1
			.le_done:
		end
		ret
	end

// _append_str(dst, pos, src) -> new_pos (always NUL-terminates)
_append_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			res = 0
			ret
		end
		if a2 == 0 then
			t1 = a0
			t1 += a1
			t0 = 0
			mem8[t1] = t0
			res = a1
			ret
		end
		.as_lp:
		t0 = mem8[a2]
		if t0 == 0 then
			t1 = a0
			t1 += a1
			t0 = 0
			mem8[t1] = t0
			res = a1
			ret
		end
		t1 = a0
		t1 += a1
		mem8[t1] = t0
		a1 += 1
		a2 += 1
		goto .as_lp
	end

// _get_exe_path(dst, cap) -> len or 0 (first token of GetCommandLineA, unquoted)
_get_exe_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3
		if a0 == 0 then
			res = 0
			ret
		end
		if a1 <u 2 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			m0 = a0
			m1 = a1
			invoke wio.get_cmdline
			m2 = res
			if m2 == 0 then
				res = 0
				goto .ge_done
			end
			m3 = 0
			t0 = mem8[m2]
			if t0 == '"' then
				m2 += 1
				.ge_q:
				t0 = mem8[m2]
				if t0 == 0 then
					res = 0
					goto .ge_done
				end
				if t0 == '"' then
					goto .ge_finish
				end
				t1 = m1
				t1 -= 1
				if m3 >=u t1 then
					res = 0
					goto .ge_done
				end
				t1 = m0
				t1 += m3
				mem8[t1] = t0
				m3 += 1
				m2 += 1
				goto .ge_q
			end
			.ge_copy:
			t0 = mem8[m2]
			if t0 == 0 then
				goto .ge_finish
			end
			if t0 == ' ' then
				goto .ge_finish
			end
			if t0 == 9 then
				goto .ge_finish
			end
			t1 = m1
			t1 -= 1
			if m3 >=u t1 then
				res = 0
				goto .ge_done
			end
			t1 = m0
			t1 += m3
			mem8[t1] = t0
			m3 += 1
			m2 += 1
			goto .ge_copy
			.ge_finish:
			t1 = m0
			t1 += m3
			t0 = 0
			mem8[t1] = t0
			res = m3
			.ge_done:
		end
		ret
	end

_build_lock_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2
		if a0 == 0 then
			res = 0
			ret
		end
		if a1 <u 64 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			m0 = a0
			m1 = a1
			addr.near @a0, s_temp
			a1 = m0
			a2 = m1
			invoke wproc.env_get
			m2 = res
			if m2 == 0 then
				goto .bl_fallback
			end
			t0 = m1
			t0 -= 48
			if m2 >=u t0 then
				goto .bl_fallback
			end
			// strip trailing slash/backslash if present
			t0 = m2
			t0 -= 1
			t1 = m0
			t1 += t0
			t1 = mem8[t1]
			if t1 == 92 then
				m2 = t0
			elseif t1 == '/' then
				m2 = t0
			end
			t0 = m2
			t1 = m0
			t1 += t0
			t0 = 92
			mem8[t1] = t0
			m2 += 1
			a0 = m0
			a1 = m2
			addr.near @a2, s_lock_name
			invoke _append_str
			goto .bl_done
			.bl_fallback:
			a0 = m0
			a1 = 0
			addr.near @a2, s_lock_name
			invoke _append_str
			.bl_done:
		end
		ret
	end

// _build_cmd(cmd, exe, mode, path) -> pos after " --label "
_build_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			m0 = a0
			m1 = a1
			m2 = a2
			m3 = a3
			// open quote
			m4 = 0
			a0 = m0
			a1 = 0
			addr.near @a2, s_quote
			invoke _append_str
			m4 = res
			a0 = m0
			a1 = m4
			a2 = m1
			invoke _append_str
			m4 = res
			a0 = m0
			a1 = m4
			addr.near @a2, s_quote
			invoke _append_str
			m4 = res
			a0 = m0
			a1 = m4
			addr.near @a2, s_opt_mode
			invoke _append_str
			m4 = res
			a0 = m0
			a1 = m4
			a2 = m2
			invoke _append_str
			m4 = res
			a0 = m0
			a1 = m4
			addr.near @a2, s_opt_path_q
			invoke _append_str
			m4 = res
			a0 = m0
			a1 = m4
			a2 = m3
			invoke _append_str
			m4 = res
			a0 = m0
			a1 = m4
			addr.near @a2, s_quote
			invoke _append_str
			m4 = res
			a0 = m0
			a1 = m4
			addr.near @a2, s_opt_label
			invoke _append_str
		end
		ret
	end

_fail:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		frame save abi.lr, align 16
			a3 = a1
			addr.near @a1, s_fail_pfx
			addr.near @a2, s_fail_step
			invoke wio.con_fail
		end
	end

_child_hold:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0, m1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(lk: lock.Lock), align 16
			m0 = a0
			m1 = a1
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				a0 = 3
				invoke wio.exit_process
			end
			a0 = m1
			invoke _str_len
			m0 = res
			addr_stack @a0, frame.lk
			movi @a1, 2000000000
			a2 = m1
			a3 = m0
			invoke lock.acquire_labeled
			if res ~= 0 then
				a0 = 4
				invoke wio.exit_process
			end
			repeat
				movi @a0, 1000000000
				invoke os_time.sleep_ns
			until res ~= 0
			res = 0
		end
		ret
	end

_child_brief:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0, m1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(lk: lock.Lock), align 16
			m0 = a0
			m1 = a1
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				a0 = 5
				invoke wio.exit_process
			end
			a0 = m1
			invoke _str_len
			m0 = res
			addr_stack @a0, frame.lk
			movi @a1, 2000000000
			a2 = m1
			a3 = m0
			invoke lock.acquire_labeled
			if res ~= 0 then
				a0 = 6
				invoke wio.exit_process
			end
			movi @a0, 600000000
			invoke os_time.sleep_ns
			addr_stack @a0, frame.lk
			invoke lock.release
			if res ~= 0 then
				a0 = 7
				invoke wio.exit_process
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				a0 = 8
				invoke wio.exit_process
			end
			res = 0
		end
		ret
	end

// Poll until lock.try reports BUSY; returns 0 on busy, negative on timeout/error.
_run_parent:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(con: wio.WinConsole, lk: lock.Lock, info: lock.LockHolder, proc: wproc.WinProcess, path: u8[260], exe: u8[260], label: u8[64], cmd: u8[1024], poll: u64, start: u64), align 16
			addr_stack @m0, frame.con
			a0 = m0
			invoke wio.con_init
			addr_stack @a0, frame.path
			a1 = 260
			invoke _build_lock_path
			if res == 0 then
				a0 = m0
				a1 = 1
				invoke _fail
			end
			addr_stack @m1, frame.path
			addr_stack @a0, frame.exe
			a1 = 260
			invoke _get_exe_path
			if res == 0 then
				a0 = m0
				a1 = 2
				invoke _fail
			end

			// ---- 1. Negative API/state checks ----
			a0 = 0
			a1 = m1
			invoke lock.open
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				a0 = m0
				a1 = 10
				invoke _fail
			end
			addr_stack @a0, frame.lk
			a1 = 0
			invoke lock.open
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				a0 = m0
				a1 = 11
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m1
			invoke lock.open
			if res ~= 0 then
				a0 = m0
				a1 = 12
				invoke _fail
			end
			// repeated open on live handle rejected without leaking
			addr_stack @a0, frame.lk
			a1 = m1
			invoke lock.open
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				a0 = m0
				a1 = 55
				invoke _fail
			end
			// label length > LABEL_MAX rejected, null label with nonzero length rejected
			addr_stack @a0, frame.lk
			addr.near @a1, s_label_grace
			movi @a2, 64
			invoke lock.try_labeled
			movi @t0, lock.ERR_LABEL
			if res ~= t0 then
				a0 = m0
				a1 = 56
				invoke _fail
			end
			addr_stack @a0, frame.lk
			a1 = 0
			a2 = 1
			invoke lock.try_labeled
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				a0 = m0
				a1 = 57
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			if res ~= 0 then
				a0 = m0
				a1 = 13
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				a0 = m0
				a1 = 14
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			if res ~= 0 then
				a0 = m0
				a1 = 15
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				a0 = m0
				a1 = 16
				invoke _fail
			end
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 0 then
				a0 = m0
				a1 = 17
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				a0 = m0
				a1 = 18
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				a0 = m0
				a1 = 19
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				a0 = m0
				a1 = 20
				invoke _fail
			end
			// close failure propagates first error and invalidates handle
			addr_stack @a0, frame.lk
			a1 = m1
			invoke lock.open
			if res ~= 0 then
				a0 = m0
				a1 = 58
				invoke _fail
			end
			movi @t0, 1234567
			mem64[stack + frame.lk + lock.Lock.handle] = t0
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			movi @t0, lock.ERR_IO
			if res ~= t0 then
				a0 = m0
				a1 = 70
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res >=s 0 then
				a0 = m0
				a1 = 59
				invoke _fail
			end
			t0 = mem32[stack + frame.lk + lock.Lock.state]
			if t0 ~= 0 then
				a0 = m0
				a1 = 59
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				a0 = m0
				a1 = 60
				invoke _fail
			end
			// release failure propagates error and marks STATE_INVALID until close
			addr_stack @a0, frame.lk
			a1 = m1
			invoke lock.open
			if res ~= 0 then
				a0 = m0
				a1 = 61
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			if res ~= 0 then
				a0 = m0
				a1 = 62
				invoke _fail
			end
			movi @t0, 1234567
			mem64[stack + frame.lk + lock.Lock.handle] = t0
			addr_stack @a0, frame.lk
			invoke lock.release
			if res >=s 0 then
				a0 = m0
				a1 = 63
				invoke _fail
			end
			t0 = mem32[stack + frame.lk + lock.Lock.state]
			movi @t1, lock.STATE_INVALID
			if t0:32 ~= t1:32 then
				a0 = m0
				a1 = 63
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				a0 = m0
				a1 = 64
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res >=s 0 then
				a0 = m0
				a1 = 65
				invoke _fail
			end
			t0 = mem32[stack + frame.lk + lock.Lock.state]
			if t0 ~= 0 then
				a0 = m0
				a1 = 65
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				a0 = m0
				a1 = 66
				invoke _fail
			end

			// ---- 2. Graceful multi-process contention + timeout + wait ----
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.exe
			addr.near @a2, s_mode_brief
			addr_stack @a3, frame.path
			invoke _build_cmd
			m4 = res
			addr_stack @a0, frame.cmd
			a1 = m4
			addr.near @a2, s_label_grace
			invoke _append_str
			addr_stack @a0, frame.cmd
			a1 = 0
			addr_stack @a2, frame.proc
			invoke wproc.spawn
			if res == 0 then
				a0 = m0
				a1 = 21
				invoke _fail
			end
			m2 = mem32[stack + frame.proc + wproc.WinProcess.pid]
			addr_stack @a0, frame.lk
			a1 = m1
			invoke lock.open
			if res ~= 0 then
				a0 = m0
				a1 = 22
				invoke _fail
			end
			// wait until child holds the lock
			t0 = 0
			mem64[stack + frame.poll] = t0
			.gr_wait:
			addr_stack @a0, frame.lk
			invoke lock.try
			if res == lock.BUSY then
				goto .gr_busy
			end
			if res ~= 0 then
				a0 = m0
				a1 = 23
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			movi @a0, 5000000
			invoke os_time.sleep_ns
			t0 = mem64[stack + frame.poll]
			t0 += 1
			mem64[stack + frame.poll] = t0
			movi @t1, 400
			if t0 <u t1 then
				goto .gr_wait
			end
			a0 = m0
			a1 = 24
			invoke _fail
			.gr_busy:
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 1 then
				a0 = m0
				a1 = 25
				invoke _fail
			end
			t0 = mem32[stack + frame.info + lock.LockHolder.pid]
			if t0:32 ~= m2:32 then
				a0 = m0
				a1 = 26
				invoke _fail
			end
			addr_stack @a0, frame.info
			addr.near @a1, s_label_grace
			invoke _label_eq
			if res == 0 then
				a0 = m0
				a1 = 27
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			if res ~= lock.BUSY then
				a0 = m0
				a1 = 28
				invoke _fail
			end
			invoke os_time.clock_monotonic_ns
			mem64[stack + frame.start] = res
			addr_stack @a0, frame.lk
			movi @a1, 80000000
			invoke lock.acquire
			if res ~= lock.BUSY then
				a0 = m0
				a1 = 29
				invoke _fail
			end
			invoke os_time.clock_monotonic_ns
			t0 = res
			t1 = mem64[stack + frame.start]
			t0 -= t1
			movi @t1, 20000000
			if t0 <u t1 then
				a0 = m0
				a1 = 30
				invoke _fail
			end
			invoke os_time.clock_monotonic_ns
			mem64[stack + frame.start] = res
			addr_stack @a0, frame.lk
			movi @a1, 3000000000
			addr.near @a2, s_label_parent
			movi @a3, 12
			invoke lock.acquire_labeled
			if res ~= 0 then
				a0 = m0
				a1 = 31
				invoke _fail
			end
			invoke os_time.clock_monotonic_ns
			t0 = res
			t1 = mem64[stack + frame.start]
			t0 -= t1
			movi @t1, 100000000
			if t0 <u t1 then
				a0 = m0
				a1 = 32
				invoke _fail
			end
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 1 then
				a0 = m0
				a1 = 33
				invoke _fail
			end
			addr_stack @a0, frame.info
			addr.near @a1, s_label_parent
			invoke _label_eq
			if res == 0 then
				a0 = m0
				a1 = 34
				invoke _fail
			end
			invoke wio.get_pid
			t0 = mem32[stack + frame.info + lock.LockHolder.pid]
			if t0:32 ~= res:32 then
				a0 = m0
				a1 = 35
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			if res ~= 0 then
				a0 = m0
				a1 = 36
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				a0 = m0
				a1 = 37
				invoke _fail
			end
			addr_stack @a0, frame.proc
			movi @a1, 5000
			invoke wproc.wait
			if res ~= w32.WAIT_OBJECT_0 then
				a0 = m0
				a1 = 38
				invoke _fail
			end
			addr_stack @a0, frame.proc
			invoke wproc.close

			// ---- 3. Owner death (TerminateProcess) releases OS lock; stale bytes ignored ----
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.exe
			addr.near @a2, s_mode_hold
			addr_stack @a3, frame.path
			invoke _build_cmd
			m4 = res
			addr_stack @a0, frame.cmd
			a1 = m4
			addr.near @a2, s_label_doomed
			invoke _append_str
			addr_stack @a0, frame.cmd
			a1 = 0
			addr_stack @a2, frame.proc
			invoke wproc.spawn
			if res == 0 then
				a0 = m0
				a1 = 40
				invoke _fail
			end
			m2 = mem32[stack + frame.proc + wproc.WinProcess.pid]
			addr_stack @a0, frame.lk
			a1 = m1
			invoke lock.open
			if res ~= 0 then
				a0 = m0
				a1 = 41
				invoke _fail
			end
			t0 = 0
			mem64[stack + frame.poll] = t0
			.dh_wait:
			addr_stack @a0, frame.lk
			invoke lock.try
			if res == lock.BUSY then
				goto .dh_busy
			end
			if res ~= 0 then
				a0 = m0
				a1 = 42
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			movi @a0, 5000000
			invoke os_time.sleep_ns
			t0 = mem64[stack + frame.poll]
			t0 += 1
			mem64[stack + frame.poll] = t0
			movi @t1, 400
			if t0 <u t1 then
				goto .dh_wait
			end
			a0 = m0
			a1 = 43
			invoke _fail
			.dh_busy:
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 1 then
				a0 = m0
				a1 = 44
				invoke _fail
			end
			t0 = mem32[stack + frame.info + lock.LockHolder.pid]
			if t0:32 ~= m2:32 then
				a0 = m0
				a1 = 45
				invoke _fail
			end
			addr_stack @a0, frame.info
			addr.near @a1, s_label_doomed
			invoke _label_eq
			if res == 0 then
				a0 = m0
				a1 = 46
				invoke _fail
			end
			addr_stack @a0, frame.proc
			movi @a1, 9
			invoke wproc.terminate
			if res == 0 then
				a0 = m0
				a1 = 47
				invoke _fail
			end
			addr_stack @a0, frame.proc
			movi @a1, 5000
			invoke wproc.wait
			if res ~= w32.WAIT_OBJECT_0 then
				a0 = m0
				a1 = 48
				invoke _fail
			end
			addr_stack @a0, frame.proc
			invoke wproc.close
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 0 then
				a0 = m0
				a1 = 49
				invoke _fail
			end
			addr_stack @a0, frame.lk
			addr.near @a1, s_label_after
			movi @a2, 11
			invoke lock.try_labeled
			if res ~= 0 then
				a0 = m0
				a1 = 50
				invoke _fail
			end
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 1 then
				a0 = m0
				a1 = 51
				invoke _fail
			end
			addr_stack @a0, frame.info
			addr.near @a1, s_label_after
			invoke _label_eq
			if res == 0 then
				a0 = m0
				a1 = 52
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			if res ~= 0 then
				a0 = m0
				a1 = 53
				invoke _fail
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				a0 = m0
				a1 = 54
				invoke _fail
			end
			res = 0
		end
		ret
	end

main_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0, m1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(con: wio.WinConsole, mode_buf: u8[16], path_buf: u8[260], label_buf: u8[64]), align 16
			addr_stack @m0, frame.con
			a0 = m0
			invoke wio.con_init
			invoke wio.get_cmdline
			m1 = res
			a0 = m1
			addr.near @a1, s_flag_mode
			addr_stack @a2, frame.mode_buf
			a3 = 16
			invoke cli.cmdline_find_flag
			if res == 0 then
				// Parent self-test mode
				invoke _run_parent
				if res ~= 0 then
					a1 = res
					a0 = m0
					invoke _fail
				end
				a0 = m0
				addr.near @a1, s_pass
				invoke wio.con_puts
				a0 = 0
				invoke wio.exit_process
			end
			// Child mode: parse --path and --label
			a0 = m1
			addr.near @a1, s_flag_path
			addr_stack @a2, frame.path_buf
			a3 = 260
			invoke cli.cmdline_find_flag
			if res == 0 then
				a0 = 9
				invoke wio.exit_process
			end
			a0 = m1
			addr.near @a1, s_flag_label
			addr_stack @a2, frame.label_buf
			a3 = 64
			invoke cli.cmdline_find_flag
			if res == 0 then
				a0 = 10
				invoke wio.exit_process
			end
			addr_stack @a0, frame.mode_buf
			addr.near @a1, s_mode_brief
			invoke _str_eq
			if res ~= 0 then
				addr_stack @a0, frame.path_buf
				addr_stack @a1, frame.label_buf
				invoke _child_brief
				a0 = res
				invoke wio.exit_process
			end
			addr_stack @a0, frame.mode_buf
			addr.near @a1, s_mode_hold
			invoke _str_eq
			if res ~= 0 then
				addr_stack @a0, frame.path_buf
				addr_stack @a1, frame.label_buf
				invoke _child_hold
				a0 = res
				invoke wio.exit_process
			end
			a0 = 11
			invoke wio.exit_process
		end
		ret
	end

align 0x1000
text_end:

rdata_start:
iat_start:
	emit wio.iat
	emit wproc.iat
	emit lock.iat
iat_end:

idt_start:
	emit wio.idt
	emit wproc.idt
	emit lock.idt
	fill 20, 0
idt_end:

emit wio.rdata
emit wproc.rdata
emit lock.rdata

s_temp:        cstr "TEMP"
s_lock_name:   cstr "sapphire_lock_win64_fixture.lock"
s_flag_mode:   cstr "--mode"
s_flag_path:   cstr "--path"
s_flag_label:  cstr "--label"
s_mode_brief:  cstr "brief"
s_mode_hold:   cstr "hold"
s_label_grace: cstr "grace-child"
s_label_parent: cstr "grace-parent"
s_label_doomed: cstr "doomed-child"
s_label_after: cstr "after-death"
s_opt_mode:    cstr " --mode "
s_opt_path_q:  cstr " --path \""
s_opt_label:   cstr " --label "
s_quote:       byte 34, 0
s_fail_pfx:    cstr "LOCK_WIN64_FAIL "
s_fail_step:   cstr ""
s_pass:        cstr "LOCK_WIN64_OK\n"
align 0x1000
rdata_end:

data_start:
	fill 0x400, 0
