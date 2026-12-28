// tests/fixtures/lock/linux.asm — Linux dual-arch fixture for std/os/lock.asm
// Modes: H=hold forever, h=hold 150ms then release, T=try+holder(sig), d=holder free,
//        A=acquire after stale, W=timed timeout, w=timed wait success, N=negative API,
//        C=50-iteration shared counter worker, V=verify counter == 200,
//        s=paused timed waiter regression (prints WAIT then TIMEOUT/ACQUIRED).

import "std/host_exe.asm" as host
import "std/os/fs.asm" as os_fs
import "std/os/proc.asm" as os_proc
import "std/os/time.asm" as os_time
import "std/os/lock.asm" as lock
import "std/fmt.hydro" as fmt

pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
emit lock.text
emit fmt.text

contract _zero_lock
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 0
	stack_net 0
end

contract _cstr_len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 0
	stack_net 0
end

contract _write_str
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 16
	stack_net 0
end

contract _write_u64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 112
	stack_net 0
end

contract _label_eq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

contract main
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1328
	stack_net 0
end

contract mode_hold
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1200
	stack_net 0
end

contract mode_contend
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1280
	stack_net 0
end

contract mode_diag_free
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1264
	stack_net 0
end

contract mode_acquire_after
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1280
	stack_net 0
end

contract mode_wait_timeout
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1232
	stack_net 0
end

contract mode_wait_success
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1200
	stack_net 0
end

contract mode_negative
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1264
	stack_net 0
end

contract mode_worker
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1232
	stack_net 0
end

contract mode_late_wait
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1200
	stack_net 0
end

contract mode_verify
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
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

_cstr_len:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		if a0 == 0 then
			res = 0
			ret
		end
		.cl_lp:
		t1 = a0
		t1 += t0
		t1 = mem8[t1]
		if t1 == 0 then
			res = t0
			ret
		end
		t0 += 1
		goto .cl_lp
	end

_write_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		frame save abi.lr, align 16
			a2 = a1
			a1 = a0
			a0 = 1
			invoke os_fs.write
		end
		ret
	end

_write_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, r1 @ abi.ret1
		let m0 @ abi.s0
		frame save abi.lr, abi.s0, locals(buf: u8[32]), align 16
			a2 = a0
			addr_stack @a0, frame.buf
			a1 = 32
			invoke fmt.u64_dec
			m0 = res
			addr_stack @a0, frame.buf
			a1 = m0
			invoke _write_str
			addr.near @a0, s_nl
			a1 = 1
			invoke _write_str
			res = 0
		end
		ret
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(limit: u64), align 16
			m0 = a0
			m1 = a1
			a0 = m1
			invoke _cstr_len
			m2 = res
			t0 = mem32[m0 + lock.LockHolder.label_len]
			if t0 ~= m2 then
				res = 0
				goto .le_done
			end
			t0 = 0
			mem64[stack + frame.limit] = t0
			.le_loop:
			t0 = mem64[stack + frame.limit]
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
			t0 = mem64[stack + frame.limit]
			t0 += 1
			mem64[stack + frame.limit] = t0
			goto .le_loop
			.le_ok:
			res = 1
			.le_done:
		end
		ret
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		if a0 <u 3 then
			res = 99
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			m4 = a0
			t0 = mem64[a1 + 8]
			m0 = mem8[t0]
			m1 = mem64[a1 + 16]
			m2 = 0
			m3 = 0
			if m4 >=u 4 then
				m2 = mem64[a1 + 24]
			end
			if m4 >=u 5 then
				m3 = mem64[a1 + 32]
			end
			if m0 == 'H' then
				a0 = m1
				a1 = m2
				a2 = 0
				invoke mode_hold
				goto .m_done
			elseif m0 == 'h' then
				a0 = m1
				a1 = m2
				movi @a2, 150000000
				invoke mode_hold
				goto .m_done
			elseif m0 == 'T' then
				a0 = m1
				a1 = m2
				invoke mode_contend
				goto .m_done
			elseif m0 == 'd' then
				a0 = m1
				invoke mode_diag_free
				goto .m_done
			elseif m0 == 'A' then
				a0 = m1
				a1 = m2
				invoke mode_acquire_after
				goto .m_done
			elseif m0 == 'W' then
				a0 = m1
				invoke mode_wait_timeout
				goto .m_done
			elseif m0 == 'w' then
				a0 = m1
				a1 = m2
				invoke mode_wait_success
				goto .m_done
			elseif m0 == 'N' then
				a0 = m1
				invoke mode_negative
				goto .m_done
			elseif m0 == 'C' then
				a0 = m1
				a1 = m2
				a2 = m3
				invoke mode_worker
				goto .m_done
			elseif m0 == 's' then
				a0 = m1
				a1 = m2
				invoke mode_late_wait
				goto .m_done
			elseif m0 == 'V' then
				a0 = m1
				invoke mode_verify
				goto .m_done
			else
				res = 98
			end
			.m_done:
		end
		ret
	end

// mode_hold(path, label, duration_ns; 0 = forever) -> 0 or negative
mode_hold:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(lk: lock.Lock), align 16
			m0 = a0
			m1 = a1
			m2 = a2
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				goto .hold_done
			end
			a0 = m1
			invoke _cstr_len
			m0 = res
			addr_stack @a0, frame.lk
			movi @a1, 2000000000
			a2 = m1
			a3 = m0
			invoke lock.acquire_labeled
			if res ~= 0 then
				goto .hold_done
			end
			addr.near @a0, s_ready
			a1 = 6
			invoke _write_str
			if m2 == 0 then
				repeat
					movi @a0, 1000000000
					invoke os_time.sleep_ns
				until res ~= 0
			else
				a0 = m2
				invoke os_time.sleep_ns
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			addr_stack @a0, frame.lk
			invoke lock.close
			res = 0
			.hold_done:
		end
		ret
	end

// mode_contend(path, expected_label): lock busy + known holder + label matches; prints holder pid
mode_contend:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, locals(lk: lock.Lock, info: lock.LockHolder), align 16
			m0 = a0
			m1 = a1
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				goto .ct_done
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			if res ~= lock.BUSY then
				res = 2
				goto .ct_done
			end
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 1 then
				res = 3
				goto .ct_done
			end
			addr_stack @a0, frame.info
			a1 = m1
			invoke _label_eq
			if res == 0 then
				res = 4
				goto .ct_done
			end
			t0 = mem32[stack + frame.info + lock.LockHolder.pid]
			if t0 == 0 then
				res = 5
				goto .ct_done
			end
			a0 = t0
			invoke _write_u64
			res = 0
			.ct_done:
		end
		ret
	end

// mode_diag_free(path): holder reports free (0)
mode_diag_free:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, locals(lk: lock.Lock, info: lock.LockHolder), align 16
			m0 = a0
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				goto .df_done
			end
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 0 then
				res = 2
				goto .df_done
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			.df_done:
		end
		ret
	end

// mode_acquire_after(path, label): try after stale metadata, verify own holder label, release+close
mode_acquire_after:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, locals(lk: lock.Lock, info: lock.LockHolder), align 16
			m0 = a0
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				goto .aa_done
			end
			a0 = m1
			invoke _cstr_len
			m0 = res
			addr_stack @a0, frame.lk
			a1 = m1
			a2 = m0
			invoke lock.try_labeled
			if res ~= 0 then
				res = 2
				goto .aa_done
			end
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 1 then
				res = 3
				goto .aa_done
			end
			addr_stack @a0, frame.info
			a1 = m1
			invoke _label_eq
			if res == 0 then
				res = 4
				goto .aa_done
			end
			invoke os_proc.getpid
			t0 = mem32[stack + frame.info + lock.LockHolder.pid]
			if t0:32 ~= res:32 then
				res = 7
				goto .aa_done
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			if res ~= 0 then
				res = 5
				goto .aa_done
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				res = 6
			end
			.aa_done:
		end
		ret
	end

// mode_wait_timeout(path): timed acquire times out while own other handle holds lock
mode_wait_timeout:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, locals(l1: lock.Lock, l2: lock.Lock), align 16
			m0 = a0
			m1 = 0
			addr_stack @a0, frame.l1
			invoke _zero_lock
			addr_stack @a0, frame.l1
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				goto .wt_done
			end
			addr_stack @a0, frame.l1
			invoke lock.try
			if res ~= 0 then
				res = 2
				goto .wt_done
			end
			addr_stack @a0, frame.l2
			invoke _zero_lock
			addr_stack @a0, frame.l2
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				res = 3
				goto .wt_done
			end
			invoke os_time.clock_monotonic_ns
			m1 = res
			addr_stack @a0, frame.l2
			movi @a1, 5000000
			invoke lock.acquire
			if res ~= lock.BUSY then
				res = 4
				goto .wt_done
			end
			invoke os_time.clock_monotonic_ns
			t0 = res
			t0 -= m1
			movi @t1, 1000000
			if t0 <u t1 then
				res = 5
				goto .wt_done
			end
			addr_stack @a0, frame.l1
			invoke lock.release
			addr_stack @a0, frame.l1
			invoke lock.close
			addr_stack @a0, frame.l2
			invoke lock.close
			res = 0
			.wt_done:
		end
		ret
	end

// mode_wait_success(path, label): blocks until other holder releases (must wait >= 50ms)
mode_wait_success:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(lk: lock.Lock), align 16
			m0 = a0
			m1 = a1
			a0 = m1
			invoke _cstr_len
			m2 = res
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				goto .ws_done
			end
			invoke os_time.clock_monotonic_ns
			m0 = res
			addr_stack @a0, frame.lk
			movi @a1, 2000000000
			a2 = m1
			a3 = m2
			invoke lock.acquire_labeled
			if res ~= 0 then
				res = 2
				goto .ws_done
			end
			invoke os_time.clock_monotonic_ns
			t0 = res
			t0 -= m0
			movi @t1, 50000000
			if t0 <u t1 then
				res = 3
				goto .ws_done
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			if res ~= 0 then
				res = 4
				goto .ws_done
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			addr.near @a0, s_acquired
			a1 = 9
			invoke _write_str
			res = 0
			.ws_done:
		end
		ret
	end

// mode_negative(path): invalid args, states, repeated open, label limits, close-on-exec, close/unlock errors
mode_negative:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, locals(lk: lock.Lock, info: lock.LockHolder), align 16
			m0 = a0
			// null lock / null path
			a0 = 0
			a1 = m0
			invoke lock.open
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				res = 2
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			a1 = 0
			invoke lock.open
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				res = 3
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				res = 4
				goto .ng_done
			end
			// repeated open on live handle must fail without leaking/closing
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				res = 5
				goto .ng_done
			end
			// close-on-exec flag present on Linux descriptor
			t0 = mem64[stack + frame.lk + lock.Lock.handle]
			a0 = t0
			a1 = 1
			a2 = 0
			invoke os_proc.fcntl
			if res <s 0 then
				res = 6
				goto .ng_done
			end
			t0 = res
			t0 &= 1
			if t0 == 0 then
				res = 6
				goto .ng_done
			end
			// too-long label rejected (never truncated) and invalid null+len label
			addr_stack @a0, frame.lk
			addr.near @a1, s_small_label
			a2 = 64
			invoke lock.try_labeled
			movi @t0, lock.ERR_LABEL
			if res ~= t0 then
				res = 7
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			a1 = 0
			a2 = 1
			invoke lock.try_labeled
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				res = 7
				goto .ng_done
			end
			// null lock try/holder
			a0 = 0
			invoke lock.try
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				res = 8
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			if res ~= 0 then
				res = 9
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				res = 10
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			if res ~= 0 then
				res = 11
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				res = 12
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			addr_stack @a1, frame.info
			invoke lock.holder
			if res ~= 0 then
				res = 13
				goto .ng_done
			end
			a0 = 0
			addr_stack @a1, frame.info
			invoke lock.holder
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				res = 14
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			a1 = 0
			invoke lock.holder
			movi @t0, lock.ERR_INVAL
			if res ~= t0 then
				res = 15
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				res = 16
				goto .ng_done
			end
			// double close idempotent
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				res = 17
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				res = 18
				goto .ng_done
			end
			// bad path returns negative
			addr_stack @a0, frame.lk
			addr.near @a1, s_badpath
			invoke lock.open
			if res >=s 0 then
				res = 19
				goto .ng_done
			end
			// close failure propagates, invalidates state, double close succeeds
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				res = 20
				goto .ng_done
			end
			movi @t0, 1234567
			mem64[stack + frame.lk + lock.Lock.handle] = t0
			addr_stack @a0, frame.lk
			invoke lock.close
			if res >=s 0 then
				res = 21
				goto .ng_done
			end
			t0 = mem32[stack + frame.lk + lock.Lock.state]
			if t0 ~= 0 then
				res = 21
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				res = 22
				goto .ng_done
			end
			// release failure propagates, marks STATE_INVALID, blocks reuse until close
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				res = 23
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			if res ~= 0 then
				res = 24
				goto .ng_done
			end
			movi @t0, 1234567
			mem64[stack + frame.lk + lock.Lock.handle] = t0
			addr_stack @a0, frame.lk
			invoke lock.release
			if res >=s 0 then
				res = 25
				goto .ng_done
			end
			t0 = mem32[stack + frame.lk + lock.Lock.state]
			// expected STATE_INVALID == 3
			if t0:32 ~= 3 then
				res = 25
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			movi @t0, lock.ERR_STATE
			if res ~= t0 then
				res = 26
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res >=s 0 then
				res = 27
				goto .ng_done
			end
			t0 = mem32[stack + frame.lk + lock.Lock.state]
			if t0 ~= 0 then
				res = 27
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				res = 28
				goto .ng_done
			end
			// close on a held handle whose release/unlock fails propagates error and closes
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				res = 29
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.try
			if res ~= 0 then
				res = 30
				goto .ng_done
			end
			movi @t0, 1234567
			mem64[stack + frame.lk + lock.Lock.handle] = t0
			addr_stack @a0, frame.lk
			invoke lock.close
			if res >=s 0 then
				res = 31
				goto .ng_done
			end
			t0 = mem32[stack + frame.lk + lock.Lock.state]
			if t0 ~= 0 then
				res = 31
				goto .ng_done
			end
			addr_stack @a0, frame.lk
			invoke lock.close
			if res ~= 0 then
				res = 32
				goto .ng_done
			end
			res = 0
			.ng_done:
		end
		ret
	end

// mode_late_wait(path, label): prints WAIT, enters 200ms timed acquire; expects BUSY if resumed late
mode_late_wait:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(lk: lock.Lock), align 16
			m0 = a0
			m1 = a1
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				res = 2
				goto .lw_done
			end
			a0 = m1
			invoke _cstr_len
			m2 = res
			addr.near @a0, s_wait
			a1 = 5
			invoke _write_str
			addr_stack @a0, frame.lk
			movi @a1, 400000000
			a2 = m1
			a3 = m2
			invoke lock.acquire_labeled
			if res == lock.BUSY then
				addr.near @a0, s_timeout
				a1 = 8
				invoke _write_str
				addr_stack @a0, frame.lk
				invoke lock.close
				res = 0
				goto .lw_done
			end
			if res == 0 then
				addr.near @a0, s_acquired
				a1 = 9
				invoke _write_str
				addr_stack @a0, frame.lk
				invoke lock.release
				addr_stack @a0, frame.lk
				invoke lock.close
				res = 3
				goto .lw_done
			end
			m2 = res
			addr_stack @a0, frame.lk
			invoke lock.close
			res = m2
			.lw_done:
		end
		ret
	end

// mode_worker(lock_path, label, data_path): 50 locked read-modify-write increments
mode_worker:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1, m2 @ abi.s2, m3 @ abi.s3, m4 @ abi.s4
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lk: lock.Lock, buf: u64, i: u64), align 16
			m0 = a0
			m1 = a1
			m2 = a2
			a0 = m1
			invoke _cstr_len
			m3 = res
			addr_stack @a0, frame.lk
			invoke _zero_lock
			addr_stack @a0, frame.lk
			a1 = m0
			invoke lock.open
			if res ~= 0 then
				goto .wk_done
			end
			a0 = m2
			invoke os_fs.open_rw_create
			if res <s 0 then
				res = 2
				goto .wk_close_lk
			end
			m4 = res
			t0 = 0
			mem64[stack + frame.i] = t0
			.wk_loop:
			t0 = mem64[stack + frame.i]
			if t0 >=u 50 then
				goto .wk_ok
			end
			addr_stack @a0, frame.lk
			movi @a1, 2000000000
			a2 = m1
			a3 = m3
			invoke lock.acquire_labeled
			if res ~= 0 then
				res = 3
				goto .wk_close_all
			end
			a0 = m4
			addr_stack @a1, frame.buf
			a2 = 8
			a3 = 0
			invoke os_fs.pread
			if res ~= 8 then
				res = 4
				goto .wk_close_all
			end
			t0 = mem64[stack + frame.buf]
			t0 += 1
			mem64[stack + frame.buf] = t0
			a0 = m4
			addr_stack @a1, frame.buf
			a2 = 8
			a3 = 0
			invoke os_fs.pwrite
			if res ~= 8 then
				res = 5
				goto .wk_close_all
			end
			addr_stack @a0, frame.lk
			invoke lock.release
			if res ~= 0 then
				res = 6
				goto .wk_close_all
			end
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .wk_loop
			.wk_ok:
			res = 0
			.wk_close_all:
			m3 = res
			a0 = m4
			invoke os_fs.close
			res = m3
			.wk_close_lk:
			m3 = res
			addr_stack @a0, frame.lk
			invoke lock.close
			res = m3
			.wk_done:
		end
		ret
	end

// mode_verify(data_path): counter file must contain 200
mode_verify:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let m0 @ abi.s0, m1 @ abi.s1
		if a0 == 0 then
			res = -22
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, locals(buf: u64), align 16
			m0 = a0
			a0 = m0
			invoke os_fs.open_rw_create
			if res <s 0 then
				res = 2
				goto .vf_done
			end
			m0 = res
			a0 = m0
			addr_stack @a1, frame.buf
			a2 = 8
			a3 = 0
			invoke os_fs.pread
			if res ~= 8 then
				res = 3
				goto .vf_close
			end
			t0 = mem64[stack + frame.buf]
			if t0 ~= 200 then
				res = 4
				goto .vf_close
			end
			res = 0
			.vf_close:
			m1 = res
			a0 = m0
			invoke os_fs.close
			res = m1
			.vf_done:
		end
		ret
	end

align 8
s_ready:       byte "READY", 10, 0
s_wait:        byte "WAIT", 10, 0
s_timeout:     byte "TIMEOUT", 10, 0
s_acquired:    byte "ACQUIRED", 10, 0
s_nl:          byte 10, 0
s_small_label: cstr "x"
s_badpath:     cstr "/tmp/opencode/no_such_lock_dir_290/lock"
align 4096
text_end:
	emit host.footer
mem_end:
