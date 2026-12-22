import "std/host_exe.asm" as host
import "std/storage/atomic_file.asm" as atomic
import "std/os/fs.asm" as files

pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(bytes_read: u8[64]), align 16
			addr @a0, old_path
			a1 = 0
			a2 = 1
			a3 = 0
			invoke atomic.replace_file
			t0 = atomic.ERR_INVALID
			if r ~= t0 then
				r = 9
				goto .out
			end
			addr @a0, old_path
			addr @a1, old_data
			a2 = 11
			invoke files.write_file_all
			if r ~= 0 then
				r = 11
				goto .out
			end

			addr @a0, old_path
			addr @a1, new_data
			a2 = 18
			a3 = 0
			invoke atomic.replace_file
			if r ~= atomic.OK then
				r = 12
				goto .out
			end
			addr @a0, old_path
			addr_stack @a1, frame.bytes_read
			a2 = 64
			invoke files.read_file_buf
			if r ~= 18 then
				r = 13
				goto .out
			end
			a0 = mem8[stack + frame.bytes_read]
			if a0 ~= 'n' then
				r = 14
				goto .out
			end
			a0 = mem8[stack + frame.bytes_read + 17]
			if a0 ~= 'r' then
				r = 14
				goto .out
			end

			addr @a0, old_path
			a1 = 0
			invoke atomic.delete_file
			if r ~= atomic.OK then
				r = 15
				goto .out
			end
			addr @a0, old_path
			a1 = 0
			invoke atomic.delete_file
			if r ~= atomic.OK then
				r = 16
				goto .out
			end

			addr @a0, blocked_path
			a1 = 448
			invoke files.mkdir
			if r ~= 0 then
				r = 17
				goto .out
			end
			addr @a0, blocked_path
			addr @a1, new_data
			a2 = 18
			a3 = 0
			invoke atomic.replace_file
			if r == atomic.OK then
				r = 18
				goto .out
			end
			addr @a0, blocked_path
			invoke files.rmdir
			if r ~= 0 then
				r = 19
				goto .out
			end
			addr @a0, empty_path
			a1 = 0
			a2 = 0
			a3 = 0
			invoke atomic.replace_file
			.out:
		end
		ret
	end

emit atomic.all_text
old_path: cstr "nested/atomic-file-test.bin"
empty_path: cstr "nested/empty"
blocked_path: byte "atomic-file-blocked", 0
old_data: byte "old-content"
new_data: byte "new-content-longer"
align 4096
text_end:
	mem_end = text_end + 0x1000
