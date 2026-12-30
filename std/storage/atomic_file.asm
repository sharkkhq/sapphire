// Publish a complete sibling file or delete a name in a stable, trusted directory.
// deadline_ns is an absolute std/os/time monotonic value for Windows sharing retries.
module_version 1, 0, 0

import "std/os/fs.asm" as files
import "std/os/time.asm" as clock
import "std/os/vm.asm" as vm
import "std/fmt.hydro" as fmt
if_abi win64
	import "std/abi/win32.asm" as win
	import "std/os/win32_fs.asm" as native
end

if_abi linux
	_SYNC_SUPPORTED = 1
elseif_abi darwin
	_SYNC_SUPPORTED = 1
else
	_SYNC_SUPPORTED = 0
end

if_abi win64
	_SUCCESS = 1
	_OTHER_SEPARATOR = 92
	_DRIVE_SEPARATOR = ':'
else
	_SUCCESS = 0
	_OTHER_SEPARATOR = '/'
	_DRIVE_SEPARATOR = 0
end

OK = 0
ERR_IO = -1
ERR_INVALID = -2
ERR_TIMEOUT = -3
ERR_DURABILITY = -4 // name changed, but the directory flush failed
_ABSENT = 1 // no change, skip the parent-directory flush

struct AtomicOptions, layout=c
	deadline: u64
	sync: u64
end
assert AtomicOptions.SIZE == 16

// hydro: function replace_file_with_sync(path: *const u8, data: *const u8, len: usize, options: *const AtomicOptions): i64
contract replace_file_with_sync
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end
contract _sync_callback
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function replace_file(path: *const u8, data: *const u8, len: usize, deadline_ns: u64): i64
contract replace_file
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

// hydro: function delete_file(path: *const u8, deadline_ns: u64): i64
contract delete_file
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

contract _change
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

contract _write_new
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

contract _operate
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

contract _create
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

contract _directory_sync
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_net 0
end

region text, align=16
replace_file:
	do
		let path @ abi.arg0, data @ abi.arg1, length @ abi.arg2, deadline @ abi.arg3, result @ abi.ret0
		frame save abi.lr, locals(options: AtomicOptions), outargs 32, align 16
			mem64[stack + frame.options + AtomicOptions.deadline] = deadline
			deadline = 0
			mem64[stack + frame.options + AtomicOptions.sync] = deadline
			addr_stack @deadline, frame.options
			invoke replace_file_with_sync
		end
		ret
	end

replace_file_with_sync:
	do
		let path @ abi.arg0, data @ abi.arg1, length @ abi.arg2, result @ abi.ret0
		if data == 0 then
			if length ~= 0 then
				result = ERR_INVALID
				ret
			end
			data = path
		end
		tail_invoke _operate
	end

delete_file:
	do
		let data @ abi.arg1, length @ abi.arg2, deadline @ abi.arg3
		frame save abi.lr, locals(options: AtomicOptions), outargs 32, align 16
			mem64[stack + frame.options + AtomicOptions.deadline] = data
			deadline = 0
			mem64[stack + frame.options + AtomicOptions.sync] = deadline
			addr_stack @deadline, frame.options
			data = 0
			length = 0
			invoke _operate
		end
		ret
	end

// _change(temp or 0, target, deadline). Missing targets count as successful deletes.
_create:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		a1 := a0
		a0 = files.CWD
		tail_invoke files.create_new
	end

if_abi win64
	_change:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0
			let temp @ abi.s0, path @ abi.s1, deadline @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, outargs 32, align 16
				temp := a0
				path := a1
				deadline := a2
				.again:
				if temp == 0 then
					a0 := path
					invoke files.remove
				else
					a0 := temp
					a1 := path
					invoke files.rename
				end
				if result ~= 0 then
					result = OK
					goto .done
				end
				addr @t0, native.iat_GetLastError
				t0 = mem64[t0]
				invoke_ind @t0 // advise:contract native.iat_GetLastError
				if temp == 0 then
					if result == win.ERROR_FILE_NOT_FOUND then
						result = OK
						goto .done
					end
				end
				if result ~= win.ERROR_SHARING_VIOLATION then
					if result ~= win.ERROR_ACCESS_DENIED then
						result = ERR_IO
						goto .done
					end
				end
				invoke clock.clock_monotonic_ns
				if result <u deadline then
					t0 := deadline
					t0 -= result
					movi @a0, 10000000
					if t0 <u a0 then
						a0 := t0
					end
					invoke clock.sleep_ns
					invoke clock.clock_monotonic_ns
					if result <u deadline then
						goto .again
					end
				end
				result = ERR_TIMEOUT
				.done:
			end
			ret
		end
else
	_change:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0
			frame save abi.lr, align 16
				if a0 == 0 then
					a0 := a1
					invoke files.remove
					t0 = -2 // ENOENT
					if result == t0 then
						result = _ABSENT
					end
				else
					invoke files.rename
				end
				if result <s 0 then
					result = ERR_IO
				end
			end
			ret
		end
end

_directory_sync:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0
		let parent @ abi.s0, status @ abi.s1, callback @ abi.s2
		t0 = _SYNC_SUPPORTED
		if t0 == 0 then
			if a2 == 0 then
				result = OK
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, outargs 32, align 16
			callback := a2
			a1 += a0
			t0 = '.'
			mem8[a1] = t0
			t0 = 0
			mem8[a1 + 1] = t0
			invoke files.open_directory
			status = ERR_DURABILITY
			if result <s 0 then
				goto .done
			end
			parent := result
			a0 := parent
			if callback ~= 0 then
				invoke_ind @callback // advise:contract _sync_callback
			else
				invoke files.sync_directory
			end
			if result == 0 then
				status = OK
			end
			a0 := parent
			invoke files.close
			.done:
			result := status
		end
		ret
	end

// The basename starts with a digit different from the destination's first
// byte, then the unique candidate. Never unlink a name we failed to create.
_write_new:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let temp @ abi.s0, digits @ abi.s1, data @ abi.s2, remaining @ abi.s3, handle @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, outargs 32, align 16
			temp := a0
			digits := a1
			data := a2
			remaining := a3
			invoke clock.clock_monotonic_ns
			handle := result
			.candidate:
			a0 := digits
			a1 = 16
			a2 := handle
			invoke fmt.u64_hex
			t0 = 0
			mem8[digits + result] = t0
			a0 := temp
			invoke _create
			if result <s 0 then
				t0 = -17 // EEXIST
				if result ~= t0 then
					goto .error
				end
				handle += 1
				goto .candidate
			end
			handle := result
			while remaining ~= 0 do
				a0 := handle
				a1 := data
				movi @a2, 0x40000000
				if remaining <u a2 then
					a2 := remaining
				end
				invoke files.write
				t1 = -4 // EINTR
				if result == t1 then
					continue
				end
				if result <=s 0 then
					goto .fail
				end
				remaining -= result
				data += result
			end
			a0 := handle
			invoke files.flush
			if result ~= _SUCCESS then
				goto .fail
			end
			a0 := handle
			invoke files.close
			if result ~= _SUCCESS then
				goto .unlink
			end
			result = OK
			goto .done
			.fail:
			a0 := handle
			invoke files.close
			.unlink:
			a0 := temp
			invoke files.remove
			.error:
			result = ERR_IO
			.done:
		end
		ret
	end

_operate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, data @ abi.s1, length @ abi.s2, base @ abi.s3, temp @ abi.s4
		if a0 == 0 then
			result = ERR_INVALID
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(deadline: u64, status: i64, sync: u64), align 16
			path := a0
			data := a1
			length := a2
			t0 = 0
			mem64[stack + frame.sync] = t0
			if a3 == 0 then
				mem64[stack + frame.deadline] = t0
			else
				t0 = mem64[a3 + AtomicOptions.deadline]
				mem64[stack + frame.deadline] = t0
				t0 = mem64[a3 + AtomicOptions.sync]
				mem64[stack + frame.sync] = t0
			end
			base = 0
			t0 = 0
			repeat
				t1 = mem8[path + t0]
				if t1 == 0 then
					break
				end
				t0 += 1
				if t1 == '/' then
					base := t0
				end
				if t1 == _OTHER_SEPARATOR then
					base := t0
				end
				if t1 == _DRIVE_SEPARATOR then
					if t0 ~= 2 then
						result = ERR_INVALID
						goto .done
					end
					base := t0
				end
			until t1 == 0
			if base == t0 then
				result = ERR_INVALID
				goto .done
			end
			a0 := base
			a0 += 18
			invoke vm.alloc_rw
			if result == 0 then
				result = ERR_IO
				goto .done
			end
			temp := result
			t0 = 0
			while t0 <u base do
				t1 = mem8[path + t0]
				mem8[temp + t0] = t1
				t0 += 1
			end
			if data ~= 0 then
				t0 = mem8[path + base]
				t1 = '0'
				if t0 == '0' then
					t1 = '1'
				end
				mem8[temp + base] = t1
				a0 := temp
				a1 := temp
				a1 += base
				a1 += 1
				a2 := data
				a3 := length
				invoke _write_new
				if result ~= OK then
					mem64[stack + frame.status] = result
					goto .free
				end
				a0 := temp
			else
				a0 = 0
			end
			a1 := path
			a2 = mem64[stack + frame.deadline]
			invoke _change
			mem64[stack + frame.status] = result
			if result == _ABSENT then
				t0 = OK
				mem64[stack + frame.status] = t0
			elseif result ~= OK then
				if data ~= 0 then
					a0 := temp
					invoke files.remove
				end
			else
				a0 := temp
				a1 := base
				a2 = mem64[stack + frame.sync]
				invoke _directory_sync
				mem64[stack + frame.status] = result
			end
			.free:
			a0 := temp
			a1 := base
			a1 += 18
			invoke vm.free
			result = mem64[stack + frame.status]
			.done:
		end
		ret
	end
end

region all_text, align=16
	emit_once fmt.text
	emit_once files.text
	emit_once vm.text
	emit_once clock.text
	emit_once text
end

if_abi win64
	region pe_iat, align=8
		emit_once files.iat
		emit_once vm.iat
		emit_once clock.iat
	end
	region pe_idt, align=4
		emit_once files.idt
		emit_once vm.idt
		emit_once clock.idt
	end
	region pe_rdata, align=8
		emit_once files.rdata
		emit_once vm.rdata
		emit_once clock.rdata
	end
end
