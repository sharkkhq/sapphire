// Small arrays stay in the bump pool. Larger ones own a slab, so all
// outstanding mappings (including parse failures) share normal teardown.
POOLED_BYTES = 16384

if_const cli_defined(SAP_WINDOWS_X64)
	alias _remap = wx.remap
elseif_abi win64_a64
	contract _remap
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
	_remap:
		adr x8, vm.remap
		b sys._host_call
else
	alias _remap = vm.remap
end

contract release_array
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract grow_array
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// release_array(data, capacity, stride). Pooled allocations expire with the arena.
release_array:
	do
		let data @ abi.arg0, bytes @ abi.arg1, stride @ abi.arg2
		let prev @ abi.t0, next @ abi.t1
		bytes *= stride
		movi @prev, POOLED_BYTES
		if bytes <=u prev then
			ret
		end
		data -= sapphire.SLAB_HDR_SIZE
		next = mem64[data]
		prev = mem64[data + 16]
		if prev == 0 then
			mem64[state + sapphire.ST_SLAB_HEAD] = next
		else
			mem64[prev] = next
		end
		if next ~= 0 then
			mem64[next + 16] = prev
		end
		bytes = mem64[data + 8]
		tail_invoke sys.munmap_anon
	end

// grow_array(data, capacity, stride, required) -> (data, capacity).
// Only for full arrays of whole words. Growth invalidates interior pointers.
grow_array:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let result @ abi.ret0, count @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let old @ abi.s0, used @ abi.s1, stride @ abi.s2, target @ abi.s3, bytes @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fresh: u64), align 16
			old = a0
			used = a1
			stride = a2
			a0 = used
			a1 = a3
			invoke growth.next_capacity
			target = result
			if target == 0 then
				goto .overflow
			end
			bytes = target
			bytes *= stride
			movi @t0, POOLED_BYTES
			if bytes <=u t0 then
				a0 = bytes
				invoke sys.alloc
				goto .copy
			end
			movi @t0, sapphire.SLAB_HDR_SIZE + 0x3fff
			t0 += bytes
			if t0 <u bytes then
				goto .overflow
			end
			movi @bytes, ~0x3fff
			bytes &= t0
			t0 = used
			t0 *= stride
			movi @t1, POOLED_BYTES
			if t0 >u t1 then
				a0 = old
				a0 -= sapphire.SLAB_HDR_SIZE
				a1 = mem64[a0 + 8]
				a2 = bytes
				invoke _remap
				if result ~= 0 then
					t0 = mem64[result + 16]
					if t0 == 0 then
						mem64[state + sapphire.ST_SLAB_HEAD] = result
					else
						mem64[t0] = result
					end
					t0 = mem64[result]
					if t0 ~= 0 then
						mem64[t0 + 16] = result
					end
					mem64[result + 8] = bytes
					result += sapphire.SLAB_HDR_SIZE
					goto .done
				end
			end
			a0 = bytes
			invoke sys.mmap_anon
			t0 = mem64[state + sapphire.ST_SLAB_HEAD]
			if t0 ~= 0 then
				mem64[t0 + 16] = result
			end
			mem64[result] = t0
			mem64[result + 8] = bytes
			mem64[state + sapphire.ST_SLAB_HEAD] = result
			result += sapphire.SLAB_HDR_SIZE
		.copy:
			if used ~= 0 then
				mem64[stack + frame.fresh] = result
				bytes = used
				bytes *= stride
				t0 = 0
				while t0 <u bytes do
					t1 = mem64[old + t0]
					mem64[result + t0] = t1
					t0 += 8
				end
				a0 = old
				a1 = used
				a2 = stride
				invoke release_array
				result = mem64[stack + frame.fresh]
			end
		.done:
			count = target
			goto .ret
		.overflow:
			a0 = 2
			addr.near @a1, .message
			invoke sys.write_cstr
			a0 = 2
			invoke sys.exit
		.ret:
		end
		ret
	end
.message: byte "fatal: array capacity overflow\n", 0
align 4

contract recycle_scratch
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract release_scratch
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract release_compilation
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// Retain one idle mapping per role, irrespective of live import depth.
recycle_scratch:
	do
		let data @ abi.arg0, bytes @ abi.arg1, slot @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		slot += state
		t0 = mem64[slot + 8]
		if bytes >u t0 then
			t1 = mem64[slot]
			mem64[slot] = data
			mem64[slot + 8] = bytes
			if t1 == 0 then
				ret
			end
			data = t1
			bytes = t0
		end
		tail_invoke sys.munmap_anon
	end

// The lexer slots and portable block scratch are consecutive (pointer, bytes) pairs.
assert sapphire.ST_DO_SCRATCH == sapphire.ST_LEX_SCRATCH + 32
assert sapphire.ST_DO_SCRATCH_CAP == sapphire.ST_DO_SCRATCH + 8
release_scratch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let slot @ abi.s0, stop @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			movi @slot, sapphire.ST_LEX_SCRATCH
			slot += state
			stop = slot
			stop += 48
			while slot <u stop do
				a0 = mem64[slot]
				if a0 ~= 0 then
					a1 = mem64[slot + 8]
					t0 = 0
					mem64[slot] = t0
					mem64[slot + 8] = t0
					invoke sys.munmap_anon
				end
				slot += 16
			end
		end
		ret
	end

// Called before restoring the enclosing State for a target, trial or RPC.
release_compilation:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, slab @ abi.s0
		frame save abi.lr, abi.s0, align 16
			invoke release_scratch
			slab = mem64[state + sapphire.ST_SLAB_HEAD]
			t0 = 0
			mem64[state + sapphire.ST_SLAB_HEAD] = t0
			mem64[state + sapphire.ST_ARENA_CUR] = t0
			mem64[state + sapphire.ST_ARENA_END] = t0
			while slab ~= 0 do
				a0 = slab
				a1 = mem64[slab + 8]
				slab = mem64[slab]
				invoke sys.munmap_anon
			end
		end
		ret
	end
