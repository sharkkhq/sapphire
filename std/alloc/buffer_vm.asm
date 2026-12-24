// VM-backed contiguous storage. Growth can move the mapping; only indices survive.
// Emit growth.text, mem.text, vm.text and this module's text region.
module_version 1, 0, 0

import "std/alloc/layout.asm" as lay
import "std/alloc/growth.asm" as growth
import "std/mem.asm" as mem
import "std/os/vm.asm" as vm

// ---- Status Codes ----
OK           = 0
ERR_INVALID  = -1
ERR_OOM      = -2
ERR_OVERFLOW = -3
ERR_RANGE    = -4

alias VmBuffer = lay.VmBuffer

contract _map_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function init(b: *VmBuffer, element_bytes: usize, initial_capacity: usize): i64
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.syscall_clobbers, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function destroy(b: *VmBuffer): i64
contract destroy
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.syscall_clobbers, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function reset(b: *VmBuffer): i64
contract reset
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function len(b: *const VmBuffer): usize
contract len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function capacity(b: *const VmBuffer): usize
contract capacity
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function data(b: *const VmBuffer): *u8
contract data
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function element_bytes(b: *const VmBuffer): usize
contract element_bytes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function mapped_bytes(b: *const VmBuffer): usize
contract mapped_bytes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function ensure_capacity(b: *VmBuffer, required: usize): i64
contract ensure_capacity
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.syscall_clobbers, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function append(b: *VmBuffer, src: *const u8, count: usize): i64
contract append
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.syscall_clobbers, abi.lr, flags
	stack_max 384
	stack_net 0
end

// hydro: function resize(b: *VmBuffer, new_len: usize): i64
contract resize
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.syscall_clobbers, abi.lr, flags
	stack_net 0
end

// hydro: function truncate(b: *VmBuffer, new_len: usize): i64
contract truncate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function get(b: *const VmBuffer, index: usize, dst: *u8): i64
contract get
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function put(b: *VmBuffer, index: usize, src: *const u8): i64
contract put
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function remove(b: *VmBuffer, index: usize): i64
contract remove
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Code
// ============================================================================

region text, align=16

_map_size:
	do
		let bytes @ abi.arg0, res @ abi.ret0, t0 @ abi.t0

		if bytes == 0 then
			res = 0
			ret
		end
		t0 = bytes
		t0 += 4095
		if t0 <u bytes then
			res = 0
			ret
		end
		t0 &= -4096
		if t0 == 0 then
			res = 0
			ret
		end
		res = t0
		ret
	end

init:
	do
		let b @ abi.arg0, stride @ abi.arg1, initial @ abi.arg2
		let res @ abi.ret0, zero @ abi.t0
		if b == 0 then
			res = ERR_INVALID
			ret
		end
		if stride == 0 then
			res = ERR_INVALID
			ret
		end
		zero = 0
		mem64[b + VmBuffer.data] = zero
		mem64[b + VmBuffer.len] = zero
		mem64[b + VmBuffer.capacity] = zero
		mem64[b + VmBuffer.mapped_bytes] = zero
		mem64[b + VmBuffer.element_bytes] = stride
		stride = initial
		tail_invoke ensure_capacity
	end

destroy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b @ abi.arg0, res @ abi.ret0, t0 @ abi.t0
		let b_s @ abi.s0, data_s @ abi.s1

		if b == 0 then
			res = ERR_INVALID
			ret
		end

		t0 = mem64[b + VmBuffer.data]
		if t0 == 0 then
			// Idempotent on an already-empty header.
			t0 = 0
			mem64[b + VmBuffer.len] = t0
			mem64[b + VmBuffer.capacity] = t0
			mem64[b + VmBuffer.mapped_bytes] = t0
			mem64[b + VmBuffer.element_bytes] = t0
			res = OK
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			b_s = b
			data_s = t0
			a0 = data_s
			a1 = mem64[b_s + VmBuffer.mapped_bytes]
			invoke vm.free
			if res <s 0 then
				goto .destroy_done
			end
			t0 = 0
			mem64[b_s + VmBuffer.data] = t0
			mem64[b_s + VmBuffer.len] = t0
			mem64[b_s + VmBuffer.capacity] = t0
			mem64[b_s + VmBuffer.mapped_bytes] = t0
			mem64[b_s + VmBuffer.element_bytes] = t0
			res = OK
			.destroy_done:
		end
		ret
	end

reset:
	do
		let b @ abi.arg0, res @ abi.ret0, t0 @ abi.t0

		if b == 0 then
			res = ERR_INVALID
			ret
		end
		t0 = 0
		mem64[b + VmBuffer.len] = t0
		res = OK
		ret
	end

len:
	do
		let b @ abi.arg0, res @ abi.ret0

		if b == 0 then
			res = 0
			ret
		end
		res = mem64[b + VmBuffer.len]
		ret
	end

capacity:
	do
		let b @ abi.arg0, res @ abi.ret0

		if b == 0 then
			res = 0
			ret
		end
		res = mem64[b + VmBuffer.capacity]
		ret
	end

data:
	do
		let b @ abi.arg0, res @ abi.ret0

		if b == 0 then
			res = 0
			ret
		end
		res = mem64[b + VmBuffer.data]
		ret
	end

element_bytes:
	do
		let b @ abi.arg0, res @ abi.ret0, t0 @ abi.t0

		if b == 0 then
			res = 0
			ret
		end
		t0 = mem64[b + VmBuffer.element_bytes]
		res = t0
		ret
	end

mapped_bytes:
	do
		let b @ abi.arg0, res @ abi.ret0

		if b == 0 then
			res = 0
			ret
		end
		res = mem64[b + VmBuffer.mapped_bytes]
		ret
	end

ensure_capacity:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b @ abi.arg0, required @ abi.arg1
		let res @ abi.ret0, t0 @ abi.t0
		let b_s @ abi.s0, elem_s @ abi.s1, cap_s @ abi.s2
		let mapped_s @ abi.s3, req_s @ abi.s4

		if b == 0 then
			res = ERR_INVALID
			ret
		end

		t0 = mem64[b + VmBuffer.element_bytes]
		if t0 == 0 then
			res = ERR_INVALID
			ret
		end
		t0 = mem64[b + VmBuffer.capacity]
		if required <=u t0 then
			res = OK
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			b_s = b
			req_s = required
			elem_s = mem64[b_s + VmBuffer.element_bytes]

			a0 = t0
			a1 = req_s
			a2 = elem_s
			invoke growth.next_capacity
			if res == 0 then
				res = ERR_OVERFLOW
				goto .ensure_done
			end
			cap_s = res

			t0 = cap_s
			t0 *= elem_s
			a0 = t0
			invoke _map_size
			if res == 0 then
				cap_s = req_s
				a0 = req_s
				a0 *= elem_s
				invoke _map_size
				if res == 0 then
					res = ERR_OVERFLOW
					goto .ensure_done
				end
			end
			mapped_s = res

			t0 = mem64[b_s + VmBuffer.data]
			if t0 == 0 then
				a0 = mapped_s
				invoke vm.alloc_rw
				if res == 0 then
					res = ERR_OOM
					goto .ensure_done
				end
			else
				a0 = t0
				a1 = mem64[b_s + VmBuffer.mapped_bytes]
				if mapped_s == a1 then
					mem64[b_s + VmBuffer.capacity] = cap_s
					res = OK
					goto .ensure_done
				end
				a2 = mapped_s
				invoke vm.remap
				if res == 0 then
					res = ERR_OOM
					goto .ensure_done
				end
			end

			mem64[b_s + VmBuffer.data] = res
			mem64[b_s + VmBuffer.capacity] = cap_s
			mem64[b_s + VmBuffer.mapped_bytes] = mapped_s
			res = OK
			.ensure_done:
		end
		ret
	end

append:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b @ abi.arg0, src @ abi.arg1, count @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let b_s @ abi.s0, src_s @ abi.s1, count_s @ abi.s2
		let need_s @ abi.s3

		if b == 0 then
			res = ERR_INVALID
			ret
		end
		t0 = mem64[b + VmBuffer.element_bytes]
		if t0 == 0 then
			res = ERR_INVALID
			ret
		end
		if count == 0 then
			res = OK
			ret
		end
		if src == 0 then
			res = ERR_INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(source_offset: u64), align 16
			b_s = b
			src_s = src
			count_s = count

			t0 = mem64[b_s + VmBuffer.len]
			movi @t1, -1
			t1 -= t0
			if count_s >u t1 then
				res = ERR_OVERFLOW
				goto .append_done
			end
			need_s = t0
			need_s += count_s

			// Remember the byte offset of a self-append across possible relocation.
			a0 = mem64[b_s + VmBuffer.data]
			t1 = src_s
			t1 -= a0
			a1 = mem64[b_s + VmBuffer.mapped_bytes]
			if t1 <u a1 then
				a2 = mem64[b_s + VmBuffer.element_bytes]
				a0 = count_s
				if a0 >u t0 then
					res = ERR_RANGE
					goto .append_done
				end
				t0 -= a0
				t0 *= a2
				if t1 >u t0 then
					res = ERR_RANGE
					goto .append_done
				end
			else
				t1 = -1
			end
			mem64[stack + frame.source_offset] = t1
			a0 = b_s
			a1 = need_s
			invoke ensure_capacity
			if res ~= 0 then
				goto .append_done
			end

			t0 = mem64[b_s + VmBuffer.element_bytes]
			t1 = mem64[b_s + VmBuffer.len]
			a2 = count_s
			a2 *= t0
			t1 *= t0
			a0 = mem64[b_s + VmBuffer.data]
			a1 = src_s
			t0 = mem64[stack + frame.source_offset]
			t0 += 1
			if t0 ~= 0 then
				t0 -= 1
				a1 = a0
				a1 += t0
			end
			a0 += t1
			invoke mem.copy
			mem64[b_s + VmBuffer.len] = need_s
			res = OK
			.append_done:
		end
		ret
	end

// Newly exposed bytes are zero, including after truncate or reset.
resize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let header @ abi.s0, requested @ abi.s1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, align 16
			header = a0
			requested = a1
			invoke ensure_capacity
			if res == OK then
				t0 = mem64[header + VmBuffer.len]
				if requested >u t0 then
					t1 = mem64[header + VmBuffer.element_bytes]
					a2 = requested
					a2 -= t0
					a2 *= t1
					t0 *= t1
					a0 = mem64[header + VmBuffer.data]
					a0 += t0
					a1 = 0
					invoke mem.set
				end
				mem64[header + VmBuffer.len] = requested
				res = OK
			end
		end
		ret
	end

truncate:
	do
		let b @ abi.arg0, new_len @ abi.arg1
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		if b == 0 then
			res = ERR_INVALID
			ret
		end
		t1 = mem64[b + VmBuffer.len]
		if new_len >u t1 then
			res = ERR_RANGE
			ret
		end
		t0 = new_len
		mem64[b + VmBuffer.len] = t0
		res = OK
		ret
	end

get:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b @ abi.arg0, index @ abi.arg1, dst @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let b_s @ abi.s0, dst_s @ abi.s1

		if b == 0 then
			res = ERR_INVALID
			ret
		end
		if dst == 0 then
			res = ERR_INVALID
			ret
		end
		t0 = mem64[b + VmBuffer.element_bytes]
		if t0 == 0 then
			res = ERR_INVALID
			ret
		end
		t1 = mem64[b + VmBuffer.len]
		if index >=u t1 then
			res = ERR_RANGE
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			b_s = b
			dst_s = dst
			t1 = index
			t1 *= t0
			a2 = mem64[b_s + VmBuffer.data]
			t1 += a2
			a0 = dst_s
			a1 = t1
			a2 = t0
			invoke mem.move
			res = OK
		end
		ret
	end

put:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b @ abi.arg0, index @ abi.arg1, src @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let b_s @ abi.s0, src_s @ abi.s1, idx_s @ abi.s2

		if b == 0 then
			res = ERR_INVALID
			ret
		end
		if src == 0 then
			res = ERR_INVALID
			ret
		end
		t0 = mem64[b + VmBuffer.element_bytes]
		if t0 == 0 then
			res = ERR_INVALID
			ret
		end
		t1 = mem64[b + VmBuffer.len]
		if index >=u t1 then
			res = ERR_RANGE
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			b_s = b
			src_s = src
			idx_s = index
			t1 = idx_s
			t1 *= t0
			a0 = mem64[b_s + VmBuffer.data]
			t1 += a0
			a0 = t1
			a1 = src_s
			a2 = t0
			invoke mem.move
			res = OK
		end
		ret
	end

remove:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let b @ abi.arg0, index @ abi.arg1
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let b_s @ abi.s0, idx_s @ abi.s1

		if b == 0 then
			res = ERR_INVALID
			ret
		end
		t0 = mem64[b + VmBuffer.element_bytes]
		if t0 == 0 then
			res = ERR_INVALID
			ret
		end
		t1 = mem64[b + VmBuffer.len]
		if index >=u t1 then
			res = ERR_RANGE
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			b_s = b
			idx_s = index
			t0 = mem64[b_s + VmBuffer.element_bytes]
			t1 = mem64[b_s + VmBuffer.len]
			t1 -= 1
			mem64[b_s + VmBuffer.len] = t1
			// Shift trailing elements down by one only when index < new len.
			if idx_s <u t1 then
				t1 -= idx_s
				t1 *= t0
				a0 = mem64[b_s + VmBuffer.data]
				a1 = idx_s
				a1 *= t0
				a0 += a1
				a1 = a0
				a1 += t0
				a2 = t1
				invoke mem.move
			end
			res = OK
		end
		ret
	end

end
