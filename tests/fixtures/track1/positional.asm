import "std/host_exe.asm" as host
import "std/os/fs.asm" as files
import "std/abi/linux.asm" as sys

pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
callback:
	do
		let handle @ abi.arg0, data @ abi.arg1, length @ abi.arg2, offset @ abi.arg3, r @ abi.ret0, value @ abi.t0, mode @ abi.t1
		value = mem64[handle]
		value += 1
		mem64[handle] = value
		mode = mem64[handle + 8]
		if mode == 1 then
			if value == 1 then
				if offset ~= 0 then
					r = -22
					ret
				end
				if length ~= 5 then
					r = -22
					ret
				end
				addr @mode, data
				if data ~= mode then
					r = -22
					ret
				end
				r = 2
				ret
			end
			if value == 2 then
				if offset ~= 2 then
					r = -22
					ret
				end
				if length ~= 3 then
					r = -22
					ret
				end
				addr @mode, data
				mode += 2
				if data ~= mode then
					r = -22
					ret
				end
				r = -4
				ret
			end
			if value == 3 then
				if offset ~= 2 then
					r = -22
					ret
				end
				if length ~= 3 then
					r = -22
					ret
				end
				addr @mode, data
				mode += 2
				if data ~= mode then
					r = -22
					ret
				end
				r = 3
				ret
			end
		end
		if mode == 2 then
			if value == 1 then
				r = 2
				ret
			end
			r = 0
			ret
		end
		if mode == 3 then
			if value == 1 then
				r = 2
				ret
			end
			r = -5
			ret
		end
		if mode == 4 then
			r = 0
			ret
		end
		if mode == 5 then
			if offset ~= 0 then
				r = -22
				ret
			end
			r = 2
			ret
		end
		r = length
		ret
	end

main:
	do
		let argc @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r @ abi.ret0, t0 @ abi.t0
		let mode @ abi.s0
		frame save abi.lr, abi.s0, locals(request: files.Transfer, span: files.Span, count: u64, fd: i64, loop: u64, iteration: u64, child: i64, wstatus: u64), align 16
			mode := argc
			if mode >u 3 then
				goto .concurrent
			end
			if mode >u 1 then
				goto .bench
			end
			addr_stack @a0, frame.request
			addr @a1, state
			mem64[a0 + files.Transfer.handle] = a1
			addr @a1, data
			mem64[a0 + files.Transfer.span + files.Span.data] = a1
			a1 = 5
			mem64[a0 + files.Transfer.span + files.Span.len] = a1
			a1 = 0
			mem64[a0 + files.Transfer.offset] = a1
			mem64[a0 + files.Transfer.transferred] = a1
			addr @a1, callback
			mem64[a0 + files.Transfer.callback] = a1
			a1 = 0
			mem64[a0 + files.Transfer.limit] = a1
			mem64[a0 + files.Transfer.writing] = a1
			addr @a1, state
			t0 = 0
			mem64[a1] = t0
			t0 = 1
			mem64[a1 + 8] = t0
			invoke files.transfer
			if r ~= 0 then
				r = 1
				goto .done
			end
			addr @a0, state
			t0 = mem64[a0]
			if t0 ~= 3 then
				r = 2
				goto .done
			end
			t0 = mem64[stack + frame.request + files.Transfer.transferred]
			if t0 ~= 5 then
				r = 3
				goto .done
			end
			addr @a0, state
			t0 = 0
			mem64[a0] = t0
			t0 = 2
			mem64[a0 + 8] = t0
			addr_stack @a0, frame.request
			invoke files.transfer
			t0 = files.ERR_EOF
			if r ~= t0 then
				r = 4
				goto .done
			end
			t0 = mem64[stack + frame.request + files.Transfer.transferred]
			if t0 ~= 2 then
				r = 5
				goto .done
			end
			addr @a0, state
			t0 = 0
			mem64[a0] = t0
			t0 = 1
			mem64[stack + frame.request + files.Transfer.writing] = t0
			t0 = 2
			mem64[a0 + 8] = t0
			addr_stack @a0, frame.request
			invoke files.transfer
			t0 = files.ERR_ZERO
			if r ~= t0 then
				r = 6
				goto .done
			end
			addr @a0, state
			t0 = 0
			mem64[a0] = t0
			t0 = 3
			mem64[a0 + 8] = t0
			addr_stack @a0, frame.request
			invoke files.transfer
			t0 = files.ERR_OS
			t0 -= 5
			if r ~= t0 then
				r = 7
				goto .done
			end
			t0 = mem64[stack + frame.request + files.Transfer.transferred]
			if t0 ~= 2 then
				r = 8
				goto .done
			end
			addr @a0, state
			t0 = 0
			mem64[a0] = t0
			movi @t0, 0x7fffffffffffffff
			mem64[stack + frame.request + files.Transfer.offset] = t0
			addr_stack @a0, frame.request
			invoke files.transfer
			t0 = files.ERR_RANGE
			if r ~= t0 then
				r = 9
				goto .done
			end
			addr @a0, state
			t0 = mem64[a0]
			if t0 ~= 0 then
				r = 10
				goto .done
			end
			addr @a0, path
			invoke files.open_rw_create
			if r <s 0 then
				r = 11
				goto .done
			end
			mem64[stack + frame.fd] = r
			addr @a1, data
			mem64[stack + frame.span + files.Span.data] = a1
			a1 = 5
			mem64[stack + frame.span + files.Span.len] = a1
			a0 = mem64[stack + frame.fd]
			addr_stack @a1, frame.span
			movi @a2, 0x100000005
			addr_stack @a3, frame.count
			invoke files.write_all_at
			if r ~= 0 then
				r = 12
				goto .done
			end
			addr @a1, read_buf
			mem64[stack + frame.span + files.Span.data] = a1
			a0 = mem64[stack + frame.fd]
			addr_stack @a1, frame.span
			movi @a2, 0x100000005
			addr_stack @a3, frame.count
			invoke files.read_exact_at
			if r ~= 0 then
				r = 13
				goto .done
			end
			t0 = mem64[stack + frame.count]
			if t0 ~= 5 then
				r = 23
				goto .done
			end
			addr @a0, read_buf
			a1 = 0
			while a1 <u 5 do
				t0 = mem8[a0 + a1]
				a2 := a1
				a2 += 1
				if t0 ~= a2 then
					r = 24
					goto .done
				end
				a1 += 1
			end
			a1 = 0
			mem64[stack + frame.span + files.Span.len] = a1
			a0 = mem64[stack + frame.fd]
			addr_stack @a1, frame.span
			a2 = 0
			addr_stack @a3, frame.count
			invoke files.write_all_at
			if r ~= 0 then
				r = 25
				goto .done
			end
			t0 = mem64[stack + frame.count]
			if t0 ~= 0 then
				r = 26
				goto .done
			end
			a0 = mem64[stack + frame.fd]
			addr_stack @a1, frame.span
			a2 = 0
			addr_stack @a3, frame.count
			invoke files.read_exact_at
			if r ~= 0 then
				r = 27
				goto .done
			end
			t0 = mem64[stack + frame.count]
			if t0 ~= 0 then
				r = 28
				goto .done
			end
			a1 = 5
			mem64[stack + frame.span + files.Span.len] = a1
			a0 = mem64[stack + frame.fd]
			addr_stack @a1, frame.span
			movi @a2, 0x10000000a
			addr_stack @a3, frame.count
			invoke files.read_exact_at
			t0 = files.ERR_EOF
			if r ~= t0 then
				r = 14
				goto .done
			end
			t0 = mem64[stack + frame.count]
			if t0 ~= 0 then
				r = 15
				goto .done
			end
			a0 = mem64[stack + frame.fd]
			invoke files.close
			a0 = sys.AT_FDCWD
			addr @a1, path
			movi @a2, sys.O_RDWR | sys.O_APPEND
			a3 = 0
			if_arch x86
				mov r10, 0
			elseif_arch aarch64
			end
			sys_trap sys.SYS_OPENAT
			if r <s 0 then
				r = 29
				goto .done
			end
			mem64[stack + frame.fd] = r
			addr @a1, data
			mem64[stack + frame.span + files.Span.data] = a1
			a1 = 5
			mem64[stack + frame.span + files.Span.len] = a1
			a0 = mem64[stack + frame.fd]
			addr_stack @a1, frame.span
			a2 = 0
			addr_stack @a3, frame.count
			invoke files.write_all_at
			t0 = files.ERR_APPEND
			if r ~= t0 then
				r = 30
				goto .done
			end
			a0 = mem64[stack + frame.fd]
			invoke files.close
			r = 0
			goto .done
			.concurrent:
			addr @a0, path
			invoke files.open_rw_create
			if r <s 0 then
				r = 31
				goto .done
			end
			mem64[stack + frame.fd] = r
			a0 := r
			a1 = 17
			a2 = files.SEEK_SET
			invoke files.seek
			if r ~= 17 then
				r = 32
				goto .done
			end
			a0 = 17
			a1 = 0
			a2 = 0
			a3 = 0
			if_arch x86
				mov r10, 0
				mov r8, 0
			elseif_arch aarch64
				mov x4, 0
			end
			sys_trap sys.SYS_CLONE
			if r <s 0 then
				r = 33
				goto .done
			end
			mem64[stack + frame.child] = r
			if r == 0 then
				addr @a0, data2
				mem64[stack + frame.span + files.Span.data] = a0
				movi @a0, 0x200
			else
				addr @a0, data
				mem64[stack + frame.span + files.Span.data] = a0
				movi @a0, 0x100
			end
			mem64[stack + frame.loop] = a0
			a0 = 5
			mem64[stack + frame.span + files.Span.len] = a0
			a0 = 0
			while a0 <u 100 do
				mem64[stack + frame.iteration] = a0
				a0 = mem64[stack + frame.fd]
				addr_stack @a1, frame.span
				a2 = mem64[stack + frame.loop]
				addr_stack @a3, frame.count
				invoke files.write_all_at
				if r ~= 0 then
					r = 20
					goto .done
				end
				a0 = mem64[stack + frame.iteration]
				a0 += 1
			end
			a0 = mem64[stack + frame.child]
			if a0 == 0 then
				r = 0
				goto .done
			end
			addr_stack @a1, frame.wstatus
			a2 = 0
			a3 = 0
			if_arch x86
				mov r10, 0
			elseif_arch aarch64
			end
			sys_trap sys.SYS_WAIT4
			t0 = mem64[stack + frame.child]
			if r ~= t0 then
				r = 34
				goto .done
			end
			t0 = mem32[stack + frame.wstatus]
			if t0 ~= 0 then
				r = 35
				goto .done
			end
			a0 = mem64[stack + frame.fd]
			a1 = 0
			a2 = files.SEEK_CUR
			invoke files.seek
			if r ~= 17 then
				r = 21
				goto .done
			end
			a0 = mem64[stack + frame.fd]
			invoke files.close
			r = 0
			goto .done
			.bench:
			addr @a0, path
			invoke files.open_rw_create
			mem64[stack + frame.fd] = r
			a0 = 0
			mem64[stack + frame.loop] = a0
			while a0 <u 32 do
				a0 = mem64[stack + frame.fd]
				addr @a1, large
				movi @a2, 1048576
				a3 = 0
				if mode == 2 then
					invoke files.pwrite
				else
					addr_stack @a1, frame.span
					addr @t0, large
					mem64[stack + frame.span + files.Span.data] = t0
					movi @t0, 1048576
					mem64[stack + frame.span + files.Span.len] = t0
					a2 = 0
					addr_stack @a3, frame.count
					invoke files.write_all_at
				end
				a0 = mem64[stack + frame.loop]
				a0 += 1
				mem64[stack + frame.loop] = a0
			end
			a0 = mem64[stack + frame.fd]
			invoke files.close
			r = 0
			.done:
		end
		ret
	end

emit files.text
path: cstr "positional.bin"
data: byte 1, 2, 3, 4, 5
data2: byte 6, 7, 8, 9, 10
align 4096
large: fill 1048576, 0x41
align 4096
text_end:
region bss, address=text_end
state: reserve 16
read_buf: reserve 16
end
mem_end = text_end + 0x1000
