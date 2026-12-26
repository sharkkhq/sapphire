// Indexed jobs share read-only input. Only the return code and output bytes
// cross the worker boundary. All three caller-owned arrays have 64-bit entries.
MAX_WORKERS = 16

struct Jobs, layout=c
	worker: ptr
	context: ptr
	codes: ptr
	buffers: ptr
	lengths: ptr
end

struct Slot, layout=c
	index: u64
	pid: u64
	reader: u64
end

struct Result, layout=c
	code: u64
	length: u64
	data: ptr
end
assert Result.data == 16

contract effective_workers
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg1, flags
	stack_net 0
end

contract _worker
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _execute
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _publish
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.t0, abi.t1, flags
	stack_net 0
end

contract _serial
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _start_worker
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _read_exact
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _collect
	inputs abi.arg0, abi.arg1, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

if_arch aarch64
	contract run_indexed_jobs
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.arg6, abi.arg7, state
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
else
	contract run_indexed_jobs
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
end

align 4
effective_workers:
	do
		let count @ abi.arg0, jobs @ abi.arg1, result @ abi.ret0
		if count <u 2 then
			result = 1
			ret
		end
		if jobs == 0 then
			jobs = 4
		elseif jobs >u MAX_WORKERS then
			jobs = MAX_WORKERS
		end
		if jobs >u count then
			jobs = count
		end
		result = jobs
		ret
	end

align 4
_execute:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let result @ abi.s0
		frame save abi.lr, abi.s0, align 16
			result = a2
			t1 = mem64[a0 + Jobs.worker]
			t0 = mem64[a0 + Jobs.context]
			a0 = a1
			a1 = t0
			a2 = state
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			invoke_ind @t1 // advise:contract _worker
			mem64[result + Result.code] = r0
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[result + Result.length] = t0
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			mem64[result + Result.data] = t0
		end
		ret
	end

align 4
_publish:
	do
		let jobs @ abi.arg0, idx @ abi.arg1, result @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[jobs + Jobs.codes]
		t1 = mem64[result + Result.code]
		mem64[t0 + idx * 8] = t1
		t0 = mem64[jobs + Jobs.buffers]
		t1 = mem64[result + Result.data]
		mem64[t0 + idx * 8] = t1
		t0 = mem64[jobs + Jobs.lengths]
		t1 = mem64[result + Result.length]
		mem64[t0 + idx * 8] = t1
		ret
	end

// Run the undispatched interval [first, end) with one reusable output mapping.
align 4
_serial:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let jobs @ abi.s0, idx @ abi.s1, limit @ abi.s2, result @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(saved_data: ptr, saved_len: u64, saved_capacity: u64, saved_mapping: ptr, value: u8[Result.SIZE]), align 16
			jobs = a0
			idx = a1
			limit = a2
			addr_stack @result, frame.value
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			mem64[stack + frame.saved_data] = t0
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.saved_len] = t0
			t0 = mem64[state + sapphire.ST_OUT_CAP]
			mem64[stack + frame.saved_capacity] = t0
			t0 = mem64[state + sapphire.ST_OUT_MMAP]
			mem64[stack + frame.saved_mapping] = t0
			t0 = 0
			mem64[state + sapphire.ST_OUT_BUF] = t0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[state + sapphire.ST_OUT_CAP] = t0
			mem64[state + sapphire.ST_OUT_MMAP] = t0
			a0 = 1
			invoke sys.out_ensure
			while idx <u limit do
				a0 = jobs
				a1 = idx
				a2 = result
				invoke _execute
				a0 = mem64[result + Result.length]
				invoke sys.alloc
				a1 = mem64[result + Result.data]
				mem64[result + Result.data] = r0
				a2 = mem64[result + Result.length]
				while a2 >=u 8 do
					t0 = mem64[a1]
					mem64[r0] = t0
					r0 += 8
					a1 += 8
					a2 -= 8
				end
				while a2 ~= 0 do
					t0 = mem8[a1]
					mem8[r0] = t0
					r0 += 1
					a1 += 1
					a2 -= 1
				end
				a0 = jobs
				a1 = idx
				a2 = result
				invoke _publish
				idx += 1
			end
			a0 = mem64[state + sapphire.ST_OUT_MMAP]
			a1 = mem64[state + sapphire.ST_OUT_CAP]
			invoke sys.munmap_anon
			t0 = mem64[stack + frame.saved_data]
			mem64[state + sapphire.ST_OUT_BUF] = t0
			t0 = mem64[stack + frame.saved_len]
			mem64[state + sapphire.ST_OUT_LEN] = t0
			t0 = mem64[stack + frame.saved_capacity]
			mem64[state + sapphire.ST_OUT_CAP] = t0
			t0 = mem64[stack + frame.saved_mapping]
			mem64[state + sapphire.ST_OUT_MMAP] = t0
		end
		ret
	end

align 4
_start_worker:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let jobs @ abi.s0, slot @ abi.s1, writer @ abi.s2, result @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fds: i32[2], value: u8[Result.SIZE]), align 16
			jobs = a0
			slot = a1
			addr_stack @a0, frame.fds
			invoke sys.pipe_open
			if r0 ~= 0 then
				goto .failed
			end
			t0:32 = mem32[stack + frame.fds]
			mem64[slot + Slot.reader] = t0
			writer:32 = mem32[stack + frame.fds + 4]
			invoke sys.fork_worker
			if r0 <s 0 then
				a0 = writer
				invoke sys.fd_close
				a0 = mem64[slot + Slot.reader]
				invoke sys.fd_close
				.failed:
				r0 = -1
			elseif r0 == 0 then
				a0 = mem64[slot + Slot.reader]
				invoke sys.fd_close
				addr_stack @result, frame.value
				a0 = jobs
				a1 = mem64[slot + Slot.index]
				a2 = result
				invoke _execute
				a0 = writer
				a1 = result
				a2 = Result.data
				invoke sys.write_fd
				if r0 == 0 then
					a0 = writer
					a1 = mem64[result + Result.data]
					a2 = mem64[result + Result.length]
					invoke sys.write_fd
				end
				a0 := r0
				invoke sys.exit
			else
				mem64[slot + Slot.pid] = r0
				a0 = writer
				invoke sys.fd_close
				r0 = 0
			end
		end
		ret
	end

align 4
_read_exact:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let reader @ abi.s0, dest @ abi.s1, left @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			reader = a0
			dest = a1
			left = a2
			while left ~= 0 do
				a0 = reader
				a1 = dest
				a2 = left
				invoke sys.fd_read
				t0 = -4
				if r0 == t0 then
					continue
				end
				if r0 <=s 0 then
					r0 = -1
					goto .done
				end
				dest += r0
				left -= r0
			end
			r0 = 0
			.done:
		end
		ret
	end

// Drain before waiting: the payload can exceed the pipe capacity.
align 4
_collect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let jobs @ abi.s0, slot @ abi.s1, reader @ abi.s2, result @ abi.s3, status @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(value: u8[Result.SIZE]), align 16
			jobs = a0
			slot = a1
			reader = mem64[slot + Slot.reader]
			addr_stack @result, frame.value
			a0 = reader
			a1 = result
			a2 = Result.data
			invoke _read_exact
			if r0 == 0 then
				a0 = mem64[result + Result.length]
				invoke sys.alloc
				mem64[result + Result.data] = r0
				a1 = r0
				a0 = reader
				a2 = mem64[result + Result.length]
				invoke _read_exact
			end
			status = r0
			a0 = reader
			invoke sys.fd_close
			a0 = mem64[slot + Slot.pid]
			invoke sys.wait_worker
			status |= r0
			if status ~= 0 then
				t0 = -1
				mem64[result + Result.code] = t0
				t0 = 0
				mem64[result + Result.length] = t0
				mem64[result + Result.data] = t0
			end
			a0 = jobs
			a1 = mem64[slot + Slot.index]
			a2 = result
			invoke _publish
		end
		ret
	end

// (count, requested_jobs, flags, worker, context, codes, buffers, lengths)
// Return the first nonzero code in index order, independent of dispatch order.
align 4
run_indexed_jobs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let jobs @ abi.s0, count @ abi.s1, sent @ abi.s2, active @ abi.s3, slot @ abi.s4
		if_arch x86
			t0 = mem64[stack + 8]
			t1 = mem64[stack + 16]
		else
			let a6 @ abi.arg6, a7 @ abi.arg7
			t0 = a6
			t1 = a7
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(batch: u8[Jobs.SIZE], slots: u8[MAX_WORKERS * Slot.SIZE], reverse: u64, workers: u64, head: ptr), align 16
			addr_stack @jobs, frame.batch
			mem64[jobs + Jobs.buffers] = t0
			mem64[jobs + Jobs.lengths] = t1
			mem64[jobs + Jobs.codes] = a5
			mem64[jobs + Jobs.context] = a4
			mem64[jobs + Jobs.worker] = a3
			count = a0
			a2 &= sapphire.CACHEF_SCHED_REVERSE
			mem64[stack + frame.reverse] = a2
			if count == 0 then
				r0 = 0
				goto .done
			end
			invoke effective_workers
			mem64[stack + frame.workers] = r0
			sent = 0
			if r0 == 1 then
				goto .serial
			end
			active = 0
			addr_stack @slot, frame.slots
			mem64[stack + frame.head] = slot
			while sent <u count do
				t0 = mem64[stack + frame.workers]
				if active == t0 then
					slot = mem64[stack + frame.head]
					a0 = jobs
					a1 = slot
					invoke _collect
					active -= 1
					t0 = slot
					t0 += Slot.SIZE
					mem64[stack + frame.head] = t0
				end
				t0 = mem64[stack + frame.reverse]
				t1 = sent
				if t0 ~= 0 then
					t1 = count
					t1 -= sent
					t1 -= 1
				end
				mem64[slot + Slot.index] = t1
				a0 = jobs
				a1 = slot
				invoke _start_worker
				if r0 ~= 0 then
					break
				end
				active += 1
				sent += 1
				slot += Slot.SIZE
				t0 = mem64[stack + frame.workers]
				t1 = Slot.SIZE
				t0 *= t1
				addr_stack @t1, frame.slots
				t0 += t1
				if slot == t0 then
					mem64[stack + frame.head] = t1
				end
			end
			while active ~= 0 do
				slot = mem64[stack + frame.head]
				a0 = jobs
				a1 = slot
				invoke _collect
				active -= 1
				slot += Slot.SIZE
				t0 = mem64[stack + frame.workers]
				t1 = Slot.SIZE
				t0 *= t1
				addr_stack @t1, frame.slots
				t0 += t1
				if slot == t0 then
					slot = t1
				end
				mem64[stack + frame.head] = slot
			end
			if sent <u count then
				.serial:
				a0 = jobs
				a1 = sent
				a2 = count
				t0 = mem64[stack + frame.reverse]
				if t0 ~= 0 then
					a1 = 0
					a2 -= sent
				end
				invoke _serial
			end
			t0 = mem64[jobs + Jobs.codes]
			t1 = 0
			while t1 <u count do
				r0 = mem64[t0 + t1 * 8]
				if r0 ~= 0 then
					break
				end
				t1 += 1
			end
			.done:
		end
		ret
	end
