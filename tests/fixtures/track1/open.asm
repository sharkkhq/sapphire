import "std/host_exe.asm" as host
import "std/os/fs.asm" as files
import "std/storage/atomic_file.asm" as atomic
import "std/abi/linux.asm" as sys
if_arch x86
	_LINKAT = 265
elseif_arch aarch64
	_LINKAT = 37
end

pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract failed_sync
	inputs abi.arg0
	outputs abi.ret0
	clobbers flags
	stack_max 0
	stack_net 0
end
failed_sync:
	do
		let r @ abi.ret0
		r = -95
		ret
	end

main:
	do
		let argc @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r @ abi.ret0, t0 @ abi.t0
		let mode @ abi.s0, parent @ abi.s1, handle @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(info: files.FileInfo, options: atomic.AtomicOptions), align 16
			mode := argc
			addr @a0, directory
			invoke files.open_directory
			if r <s 0 then
				r = 1
				goto .done
			end
			parent := r
			if mode == 2 then
				a0 := parent
				addr @a1, race
				invoke files.create_new
				if r <s 0 then
					t0 = files.EXISTS
					if r ~= t0 then
						r = 2
					else
						r = 17
					end
					goto .done
				end
				a0 := r
				invoke files.close
				r = 0
				goto .done
			end
			a0 := parent
			addr @a1, missing
			invoke files.open_existing
			t0 = files.MISSING
			if r ~= t0 then
				r = 3
				goto .done
			end
			a0 := parent
			addr @a1, child
			invoke files.create_new
			if r <s 0 then
				r = 4
				goto .done
			end
			handle := r
			a0 := handle
			a1 = sys.F_GETFD
			a2 = 0
			sys_trap sys.SYS_FCNTL
			if r ~= sys.FD_CLOEXEC then
				r = 22
				goto .done
			end
			a0 := handle
			addr @a1, data
			a2 = 3
			invoke files.write
			if r ~= 3 then
				r = 5
				goto .done
			end
			a0 := handle
			invoke files.close
			a0 := parent
			addr @a1, child
			a2 := parent
			addr @a3, link
			if_arch x86
				mov r10, @a3
				mov r8, 0
			elseif_arch aarch64
				mov x4, 0
			end
			sys_trap _LINKAT
			if r ~= 0 then
				r = 23
				goto .done
			end
			a0 := parent
			addr @a1, child
			invoke files.open_existing
			if r <s 0 then
				r = 6
				goto .done
			end
			handle := r
			a0 := handle
			a1 = sys.F_GETFD
			a2 = 0
			sys_trap sys.SYS_FCNTL
			if r ~= sys.FD_CLOEXEC then
				r = 24
				goto .done
			end
			a0 := handle
			addr_stack @a1, frame.info
			invoke files.file_info
			if r ~= 0 then
				r = 7
				goto .done
			end
			t0 = mem64[stack + frame.info + files.FileInfo.kind]
			if t0 ~= files.KIND_FILE then
				r = 8
				goto .done
			end
			t0 = mem64[stack + frame.info + files.FileInfo.size]
			if t0 ~= 3 then
				r = 9
				goto .done
			end
			a0 := parent
			addr @a1, link
			invoke files.open_existing
			if r <s 0 then
				r = 10
				goto .done
			end
			t0 := r
			a0 := handle
			a1 := t0
			invoke files.identity_equal
			if r ~= 1 then
				r = 11
				goto .done
			end
			a0 := parent
			addr @a1, distinct
			invoke files.open_existing
			if r <s 0 then
				r = 12
				goto .done
			end
			t0 := r
			a0 := handle
			a1 := t0
			invoke files.identity_equal
			if r ~= 0 then
				r = 13
				goto .done
			end
			a0 := parent
			addr @a1, invalid
			invoke files.open_existing
			t0 = files.ERR_INVALID
			if r ~= t0 then
				r = 14
				goto .done
			end
			a0 := parent
			addr @a1, traversal
			invoke files.open_existing
			t0 = files.ERR_INVALID
			if r ~= t0 then
				r = 15
				goto .done
			end
			a0 := parent
			addr @a1, dot
			invoke files.open_existing
			t0 = files.ERR_INVALID
			if r ~= t0 then
				r = 25
				goto .done
			end
			a0 := handle
			invoke files.sync_directory
			t0 = files.ERR_INVALID
			if r ~= t0 then
				r = 16
				goto .done
			end
			a0 := parent
			invoke files.sync_directory
			if r ~= 0 then
				r = 18
				goto .done
			end
			addr @a0, atomic_path
			addr @a1, data
			a2 = 3
			addr_stack @a3, frame.options
			t0 = 0
			mem64[a3 + atomic.AtomicOptions.deadline] = t0
			addr @t0, failed_sync
			mem64[a3 + atomic.AtomicOptions.sync] = t0
			invoke atomic.replace_file_with_sync
			t0 = atomic.ERR_DURABILITY
			if r ~= t0 then
				r = 19
				goto .done
			end
			a0 := handle
			invoke files.close
			a0 := parent
			invoke files.close
			r = 0
			.done:
		end
		ret
	end

emit atomic.all_text
directory: cstr "held"
child: cstr "child"
missing: cstr "missing"
link: cstr "link"
distinct: cstr "distinct"
invalid: cstr "a/b"
traversal: cstr ".."
dot: cstr "."
race: cstr "race"
atomic_path: cstr "held/atomic"
data: byte 65, 66, 67
align 4096
text_end:
	mem_end = text_end + 0x1000
