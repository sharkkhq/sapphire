module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/os/vm.asm" as vm

struct State, layout=c
	ptr: u64
	cap: u32
	count: u32
end
struct Record, layout=c
	gpu: u64
	host: u64
	count: u32
	_pad: u32
end
assert State.SIZE == 16
assert Record.SIZE == 24

// hydro: function register(dev: *const bt.Device, gpu: u64, host: u64, count: u32): i32
contract register
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function extent(cdev: u64, va: u64): u32
contract extent
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract free
	inputs abi.arg0
	outputs none
	clobbers abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

region text, align=16
	emit_once vm.text
if_abi win64
	emit_once vm.flat_imports
end
	align 16

// CPU state places this registry immediately after the 104-byte shader helper table.
	TABLE_OFFSET = 104

register:
	do
		let dev @ abi.s0, gpu @ abi.s1, host @ abi.s2, count @ abi.s3, state @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old: u64, old_bytes: u64, new: u64), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[a0 + bt.Device.kind]
			if t0:32 ~= bt.BackendKind.CPU then
				r0 = bt.Status.OK
				goto .done
			end
			dev := a0
			gpu := a1
			host := a2
			count:32 = a3:32
			if count:32 == 0 then
				r0 = bt.Status.OK
				goto .done
			end
			if gpu == 0 then
				if host == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
			end
			state = mem64[dev + bt.Device.state]
			if state == 0 then
				r0 = bt.Status.OK
				goto .done
			end
			state += TABLE_OFFSET
			t0 = mem64[state + State.ptr]
			t1:32 = mem32[state + State.count]
			while t1:32 >u 0 do
				t1:32 -= 1
				a0 := t1
				movi @a1, 24
				a0 *= a1
				a0 += t0
				a1 = mem64[a0 + Record.gpu]
				if gpu ~= 0 then
					if a1 == gpu then
						goto .found
					end
				end
				a1 = mem64[a0 + Record.host]
				if host ~= 0 then
					if a1 == host then
						goto .found
					end
				end
			end
			t1:32 = mem32[state + State.count]
			a0:32 = mem32[state + State.cap]
			if t1:32 >=u a0:32 then
				mem64[stack + frame.old] = t0
				movi @a1, 24
				a0 *= a1
				mem64[stack + frame.old_bytes] = a0
				a0:32 = mem32[state + State.cap]
				if a0:32 == 0 then
					a0:32 = 8
				else
					a0:32 <<= 1
				end
				if a0:32 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				mem32[state + State.cap] = a0:32
				movi @a1, 24
				a0 *= a1
				invoke vm.alloc_rw
				if r0 == 0 then
					a0:32 = mem32[state + State.cap]
					a0:32 >>= 1
					mem32[state + State.cap] = a0:32
					r0 = bt.Status.OOM
					goto .done
				end
				mem64[stack + frame.new] = r0
				a0 = mem64[stack + frame.old_bytes]
				a1 = mem64[stack + frame.old]
				a2 = 0
				while a2 <u a0 do
					t0 = mem64[a1 + a2]
					t1 = mem64[stack + frame.new]
					mem64[t1 + a2] = t0
					a2 += 8
				end
				if a1 ~= 0 then
					a0 := a1
					a1 = mem64[stack + frame.old_bytes]
					invoke vm.free
				end
				t0 = mem64[stack + frame.new]
				mem64[state + State.ptr] = t0
			end
			t1:32 = mem32[state + State.count]
			a0 := t1
			movi @a1, 24
			a0 *= a1
			a0 += t0
			.found:
			if gpu ~= 0 then
				mem64[a0 + Record.gpu] = gpu
			end
			if host ~= 0 then
				mem64[a0 + Record.host] = host
			end
			t0:32 = mem32[a0 + Record.count]
			if t0:32 == 0 then
				t1:32 = mem32[state + State.count]
				t1:32 += 1
				mem32[state + State.count] = t1:32
			end
			if count:32 >u t0:32 then
				mem32[a0 + Record.count] = count:32
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

extent:
	do
		let a0 @ abi.arg0, cdev @ abi.t1, va @ abi.arg1, index @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		cdev := a0
		if cdev == 0 then
			r0 = 0
			ret
		end
		if va == 0 then
			r0 = 0
			ret
		end
		cdev += TABLE_OFFSET
		index:32 = mem32[cdev + State.count]
		while index:32 >u 0 do
			index:32 -= 1
			r0 := index
			movi @t0, 24
			r0 *= t0
			t0 = mem64[cdev + State.ptr]
			r0 += t0
			t0 = mem64[r0 + Record.gpu]
			if va == t0 then
				r0:32 = mem32[r0 + Record.count]
				ret
			end
			t0 = mem64[r0 + Record.host]
			if va == t0 then
				r0:32 = mem32[r0 + Record.count]
				ret
			end
		end
		r0 = 0
	end
	ret

free:
	do
		let cdev @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			if cdev == 0 then
				goto .done
			end
			cdev += TABLE_OFFSET
			t0:32 = mem32[cdev + State.cap]
			a0 = mem64[cdev + State.ptr]
			if a0 ~= 0 then
				movi @t1, 24
				t0 *= t1
				a1 := t0
				invoke vm.free
			end
			.done:
		end
		ret
	end
end
