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
	position: u64
	stride: u64
	limit: u64
	order: ptr
	reverse: u64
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

contract run_serial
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

contract run_jobs
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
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
run_serial:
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

// A fork inherits its own copy of the cursor. Both sides walk the same
// strided slice of the dispatch permutation, so no command pipe is needed.
contract _take
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_take:
	do
		let slot @ abi.arg0, idx @ abi.ret0, pos @ abi.t0, temp @ abi.t1
		pos = mem64[slot + Slot.position]
		temp = mem64[slot + Slot.stride]
		temp += pos
		mem64[slot + Slot.position] = temp
		temp = mem64[slot + Slot.reverse]
		if temp ~= 0 then
			temp = mem64[slot + Slot.limit]
			temp -= pos
			pos = temp
			pos -= 1
		end
		temp = mem64[slot + Slot.order]
		if temp ~= 0 then
			pos = mem64[temp + pos * 8]
		end
		idx = pos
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
				r0 = 0
				while r0 == 0 do
					a0 = slot
					invoke _take
					a1 = r0
					a0 = jobs
					a2 = result
					invoke _execute
					a0 = writer
					a1 = result
					a2 = Result.data
					invoke sys.write_fd
					if r0 ~= 0 then
						break
					end
					a0 = writer
					a1 = mem64[result + Result.data]
					a2 = mem64[result + Result.length]
					invoke sys.write_fd
					t0 = mem64[slot + Slot.position]
					a1 = mem64[slot + Slot.limit]
					if t0 >=u a1 then
						break
					end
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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(value: u8[Result.SIZE], index: u64), align 16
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
			a0 = slot
			invoke _take
			mem64[stack + frame.index] = r0
			t0 = mem64[slot + Slot.position]
			a1 = mem64[slot + Slot.limit]
			if t0 >=u a1 then
				a0 = reader
				invoke sys.fd_close
				a0 = mem64[slot + Slot.pid]
				invoke sys.wait_worker
				status |= r0
			end
			a0 = jobs
			a1 = mem64[stack + frame.index]
			a2 = result
			if status ~= 0 then
				invoke _defer_job
			else
				invoke _publish
			end
		end
		ret
	end

// Stable descending LSD radix passes over little-endian weights preserve
// ascending source indices within ties, including full-width unsigned weights.
contract _dispatch_order
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_dispatch_order:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let count @ abi.s0, weights @ abi.s1, src @ abi.s2, dest @ abi.s3, buckets @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hist: u64[256]), align 16
			count = a0
			weights = a1
			a0 <<= 4
			invoke sys.alloc
			src = r0
			dest = count
			dest <<= 3
			dest += src
			addr_stack @buckets, frame.hist
			a1 = 0
			while a1 <u count do
				mem64[src + a1 * 8] = a1
				a1 += 1
			end
			a3 = 8
			while a3 ~= 0 do
				a1 = 0
				t0 = 0
				while a1 <u 256 do
					mem64[buckets + a1 * 8] = t0
					a1 += 1
				end
				a1 = 0
				while a1 <u count do
					t0 = a1
					t0 <<= 3
					t0 = mem8[weights + t0]
					t1 = mem64[buckets + t0 * 8]
					t1 += 1
					mem64[buckets + t0 * 8] = t1
					a1 += 1
				end
				a1 = 256
				a2 = 0
				while a1 ~= 0 do
					a1 -= 1
					t0 = mem64[buckets + a1 * 8]
					mem64[buckets + a1 * 8] = a2
					a2 += t0
				end
				a1 = 0
				while a1 <u count do
					a2 = mem64[src + a1 * 8]
					t0 = a2
					t0 <<= 3
					t0 = mem8[weights + t0]
					t1 = mem64[buckets + t0 * 8]
					mem64[dest + t1 * 8] = a2
					t1 += 1
					mem64[buckets + t0 * 8] = t1
					a1 += 1
				end
				t0 = src
				src = dest
				dest = t0
				weights += 1
				a3 -= 1
			end
			r0 = src
		end
		ret
	end

contract _defer_job
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_defer_job:
	do
		let result @ abi.arg2, value @ abi.t0
		value = -1
		mem64[result + Result.code] = value
		value = 0
		mem64[result + Result.length] = value
		mem64[result + Result.data] = value
		tail_invoke _publish
	end

align 4
run_jobs:
	do
		let weights @ abi.arg4, threshold @ abi.arg5
		weights = 0
		threshold = 0
		tail_invoke run_jobs_weighted
	end

// Weighted function jobs require process isolation. Leave undispatched work
// for the caller's ordered lowering/emission path, never invoke it in the parent.
// Unweighted target jobs support synchronous execution and automatic -j 0.
contract run_jobs_weighted
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
run_jobs_weighted:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let jobs @ abi.s0, count @ abi.s1, sent @ abi.s2, active @ abi.s3, lane @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slots: u8[MAX_WORKERS * Slot.SIZE], reverse: u64, workers: u64, order: ptr, requested: u64, caller: ptr, pending: Jobs, value: Result), align 16
			count = a0
			jobs = a3
			a2 &= sapphire.CACHEF_SCHED_REVERSE
			mem64[stack + frame.reverse] = a2
			if count == 0 then
				r0 = 0
				goto .rj_done
			end
			let weights @ abi.arg4, remaining @ abi.arg5
			sent = 0
			mem64[stack + frame.order] = sent
			if weights ~= 0 then
				if count <u 2 then
					goto .defer_all
				end
				if a1 <=u 1 then
					goto .defer_all
				end
				if a2 == 0 then
					t0 = 0
					while remaining ~= 0 do
						if t0 == count then
							goto .defer_all
						end
						t1 = mem64[weights + t0 * 8]
						if t1 >=u remaining then
							break
						end
						remaining -= t1
						t0 += 1
					end
				end
				mem64[stack + frame.requested] = a1
				a1 = weights
				invoke _dispatch_order
				mem64[stack + frame.order] = r0
				// Keep caller-visible arrays untouched until all workers have drained.
				mem64[stack + frame.caller] = jobs
				a0 = Result.SIZE
				a0 *= count
				invoke sys.alloc
				t0 = mem64[jobs + Jobs.worker]
				t1 = mem64[jobs + Jobs.context]
				addr_stack @jobs, frame.pending
				mem64[jobs + Jobs.worker] = t0
				mem64[jobs + Jobs.context] = t1
				t0 = count
				t0 <<= 3
				mem64[jobs + Jobs.codes] = r0
				r0 += t0
				mem64[jobs + Jobs.buffers] = r0
				r0 += t0
				mem64[jobs + Jobs.lengths] = r0
				a0 = count
				a1 = mem64[stack + frame.requested]
			end
			invoke effective_workers
			mem64[stack + frame.workers] = r0
			if r0 == 1 then
				goto .rj_serial
			end
			active = 0
			lane = 0
			while lane <u r0 do
				a1 = Slot.SIZE
				a1 *= lane
				addr_stack @t0, frame.slots
				a1 += t0
				mem64[a1 + Slot.position] = lane
				mem64[a1 + Slot.stride] = r0
				mem64[a1 + Slot.limit] = count
				t0 = mem64[stack + frame.order]
				mem64[a1 + Slot.order] = t0
				t0 = mem64[stack + frame.reverse]
				mem64[a1 + Slot.reverse] = t0
				if lane == active then
					a0 = jobs
					invoke _start_worker
					if r0 == 0 then
						active += 1
					end
				end
				lane += 1
				r0 = mem64[stack + frame.workers]
			end
			t0 = mem64[stack + frame.order]
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_PAR_FN_WORKERS]
				if active >u t0 then
					mem64[state + sapphire.ST_PAR_FN_WORKERS] = active
				end
			end
			// Drain one result per lane per round, including after a partial launch.
			lane = 0
			while sent <u count do
				a1 = Slot.SIZE
				a1 *= lane
				addr_stack @t0, frame.slots
				a1 += t0
				if lane <u active then
					a0 = jobs
					invoke _collect
				else
					a0 = a1
					invoke _take
					a1 = r0
					a0 = jobs
					t0 = mem64[stack + frame.order]
					if t0 ~= 0 then
						addr_stack @a2, frame.value
						invoke _defer_job
					else
						a2 = a1
						a2 += 1
						invoke run_serial
					end
				end
				sent += 1
				lane += 1
				t0 = mem64[stack + frame.workers]
				if lane == t0 then
					lane = 0
				end
			end
			goto .publish
			.defer_all:
			while sent <u count do
				a0 = jobs
				a1 = sent
				addr_stack @a2, frame.value
				invoke _defer_job
				sent += 1
			end
			r0 = -1
			goto .rj_done
			.rj_serial:
			a0 = jobs
			a1 = 0
			a2 = count
			invoke run_serial
			.publish:
			t0 = mem64[stack + frame.order]
			if t0 ~= 0 then
				lane = 0
				while lane <u count do
					addr_stack @a2, frame.value
					t0 = mem64[jobs + Jobs.codes]
					t0 = mem64[t0 + lane * 8]
					mem64[a2 + Result.code] = t0
					t0 = mem64[jobs + Jobs.buffers]
					t0 = mem64[t0 + lane * 8]
					mem64[a2 + Result.data] = t0
					t0 = mem64[jobs + Jobs.lengths]
					t0 = mem64[t0 + lane * 8]
					mem64[a2 + Result.length] = t0
					a0 = mem64[stack + frame.caller]
					a1 = lane
					invoke _publish
					lane += 1
				end
				jobs = mem64[stack + frame.caller]
			end
			t0 = mem64[jobs + Jobs.codes]
			t1 = 0
			r0 = 0
			while t1 <u count do
				a1 = mem64[t0 + t1 * 8]
				r0 |= a1
				t1 += 1
			end
			.rj_done:
		end
		ret
	end
