// tests/fixtures/async_file_win64.asm — Native Win64 PE fixture for std/os/async_file.asm (#292)
// Build (win64_x64): ./sapphire build --target win64_x64 tests/fixtures/async_file_win64.asm -o async_file_win64.exe
// Build (win64_a64): ./sapphire build --target win64_a64 tests/fixtures/async_file_win64.asm -o async_file_win64_a64.exe
// Run: async_file_win64.exe --src C:\temp\af_src.bin --dst C:\temp\af_dst.bin --copy C:\temp\af_copy.bin
//      [--pipe \\.\pipe\sapphire_async_292]   (server supplied by run_async_file_win64.ps1)
// Exit code 0 prints ASYNC_FILE_WIN64_OK; non-zero codes identify the failed check.

org 0

import "std/abi/pe64.asm" as pe
import "std/pe64_exe.asm" as peexe
import "std/cli.asm" as cli
import "std/os/win32_io.asm" as wio
import "std/os/async_file.asm" as af
import "std/os/vm.asm" as vm
import "std/os/time.asm" as tm

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
	emit cli.text
	emit wio.text
	emit af.all_text

contract fail_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
	noreturn
end

contract main_entry
	inputs    none
	outputs   none
	clobbers  abi.volatile, abi.callee_saved_gp, abi.lr, flags
	stack_max 16384
	stack_net 0
	noreturn
end

align 16
fail_exit:
	do
		tail_invoke wio.exit_process
	end

align 16
main_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, srcp @ abi.s1, dstp @ abi.s2, copyp @ abi.s3, has_pipe @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(con: wio.WinConsole, j: af.AsyncFileJob, srcb: u8[260], dstb: u8[260], copyb: u8[260], pipeb: u8[260], pathpage: u64, paypage: u64, jobpage: u64, bigp: u64, fdpage: u64), align 16
			addr_stack @a0, frame.con
			invoke wio.con_init
			invoke wio.get_cmdline
			idx = res

			a0 = idx
			addr.near @a1, s_f_src
			addr_stack @a2, frame.srcb
			movi @a3, 260
			invoke cli.cmdline_find_flag
			if res == 0 then
				a0 = 1
				invoke fail_exit
			end
			addr_stack @a0, frame.srcb
			srcp = a0
			a0 = idx
			addr.near @a1, s_f_dst
			addr_stack @a2, frame.dstb
			movi @a3, 260
			invoke cli.cmdline_find_flag
			if res == 0 then
				a0 = 2
				invoke fail_exit
			end
			addr_stack @a0, frame.dstb
			dstp = a0
			a0 = idx
			addr.near @a1, s_f_copy
			addr_stack @a2, frame.copyb
			movi @a3, 260
			invoke cli.cmdline_find_flag
			if res == 0 then
				a0 = 3
				invoke fail_exit
			end
			addr_stack @a0, frame.copyb
			copyp = a0
			has_pipe = 0
			a0 = idx
			addr.near @a1, s_f_pipe
			addr_stack @a2, frame.pipeb
			movi @a3, 260
			invoke cli.cmdline_find_flag
			if res ~= 0 then
				has_pipe = 1
			end

			// ---- negative validation ----
			a0 = 0
			invoke af.init
			a0 = 0
			a1 = srcp
			a2 = 0
			invoke af.read_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 10
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = 0
			a2 = 0
			invoke af.read_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 11
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			addr.near @a1, s_empty
			a2 = 0
			invoke af.read_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 12
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			a1 = srcp
			a2 = 0
			a3 = 5
			invoke af.write_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 13
				invoke fail_exit
			end
			a0 = 0
			invoke af.poll
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 14
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.poll
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 15
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			a1 = 0
			invoke af.wait
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 16
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release
			if res ~= 0 then
				a0 = 17
				invoke fail_exit
			end

			// ---- write job with caller path/payload pages protected immediately ----
			movi @a0, 4096
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 20
				invoke fail_exit
			end
			mem64[stack + frame.pathpage] = res
			movi @a0, 4096
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 20
				invoke fail_exit
			end
			mem64[stack + frame.paypage] = res
			// copy srcp into pathpage
			a3 = mem64[stack + frame.pathpage]
			idx = 0
			repeat
				t0 = mem8[srcp + idx]
				mem8[a3 + idx] = t0
				idx += 1
			until t0 == 0
			// copy payload into paypage
			addr.near @t1, s_payload
			a3 = mem64[stack + frame.paypage]
			idx = 0
			repeat
				a0 = mem8[t1 + idx]
				mem8[a3 + idx] = a0
				idx += 1
			until a0 == 0
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = mem64[stack + frame.pathpage]
			a2 = mem64[stack + frame.paypage]
			movi @a3, 17
			invoke af.write_start
			if res ~= 0 then
				a0 = 21
				invoke fail_exit
			end
			a0 = mem64[stack + frame.pathpage]
			movi @a1, 4096
			a2 = vm.PROT_NONE
			invoke vm.protect
			a0 = mem64[stack + frame.paypage]
			movi @a1, 4096
			a2 = vm.PROT_NONE
			invoke vm.protect
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 22
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 23
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release
			if res ~= 0 then
				a0 = 24
				invoke fail_exit
			end
			a0 = mem64[stack + frame.pathpage]
			movi @a1, 4096
			a2 = vm.PROT_READ | vm.PROT_WRITE
			invoke vm.protect
			a0 = mem64[stack + frame.pathpage]
			movi @a1, 4096
			invoke vm.free
			a0 = mem64[stack + frame.paypage]
			movi @a1, 4096
			a2 = vm.PROT_READ | vm.PROT_WRITE
			invoke vm.protect
			a0 = mem64[stack + frame.paypage]
			movi @a1, 4096
			invoke vm.free

			// ---- read job ----
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = srcp
			a2 = 0
			invoke af.read_start
			if res ~= 0 then
				a0 = 30
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 31
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 32
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.length]
			if t0 ~= 17 then
				a0 = 33
				invoke fail_exit
			end
			t1 = mem64[stack + frame.j + af.AsyncFileJob.data]
			if t1 == 0 then
				a0 = 34
				invoke fail_exit
			end
			addr.near @a3, s_payload
			idx = 0
			while idx <u 17 do
				t0 = mem8[t1 + idx]
				a0 = mem8[a3 + idx]
				if t0 ~= a0 then
					a0 = 35
					invoke fail_exit
				end
				idx += 1
			end
			addr_stack @a0, frame.j
			invoke af.poll
			if res ~= 1 then
				a0 = 36
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// ---- copy job ----
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = srcp
			a2 = dstp
			invoke af.copy_start
			if res ~= 0 then
				a0 = 40
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 41
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 42
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// ---- same-file copy preserves source (temp sibling + replace) ----
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = srcp
			a2 = srcp
			invoke af.copy_start
			if res ~= 0 then
				a0 = 43
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 44
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 45
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// ---- large write (150000 bytes), free caller payload immediately after start ----
			movi @a0, 150000
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 50
				invoke fail_exit
			end
			mem64[stack + frame.bigp] = res
			movi @a3, 150000
			idx = 0
			while idx <u a3 do
				t0 = idx
				t0 &= 255
				t1 = mem64[stack + frame.bigp]
				mem8[t1 + idx] = t0
				idx += 1
			end
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = copyp
			a2 = mem64[stack + frame.bigp]
			movi @a3, 150000
			invoke af.write_start
			if res ~= 0 then
				a0 = 51
				invoke fail_exit
			end
			// caller payload no longer needed; release immediately
			a0 = mem64[stack + frame.bigp]
			movi @a1, 150000
			invoke vm.free
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 52
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			movi @t1, 150000
			if t0 ~= t1 then
				a0 = 53
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// read large from copyp (exercises result buffer growth/remap)
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = copyp
			a2 = 0
			invoke af.read_start
			if res ~= 0 then
				a0 = 54
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 55
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			movi @t1, 150000
			if t0 ~= t1 then
				a0 = 56
				invoke fail_exit
			end
			t1 = mem64[stack + frame.j + af.AsyncFileJob.data]
			movi @a3, 150000
			idx = 0
			while idx <u a3 do
				t0 = idx
				t0 &= 255
				a0 = mem8[t1 + idx]
				if a0 ~= t0 then
					a0 = 57
					invoke fail_exit
				end
				idx += 997
			end
			addr_stack @a0, frame.j
			invoke af.release

			// The large payload was written to copyp; replace the small dstp.
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = copyp
			a2 = dstp
			invoke af.copy_start
			if res ~= 0 then
				a0 = 58
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 59
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			movi @t1, 150000
			if t0 ~= t1 then
				a0 = 60
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// ---- max_bytes truncation error ----
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = srcp
			a2 = 4
			invoke af.read_start
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 70
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			movi @t1, af.ERR_NOSPACE
			if t0 ~= t1 then
				a0 = 71
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// ---- missing file error ----
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_missing
			a2 = 0
			invoke af.read_start
			addr_stack @a0, frame.j
			movi @a1, 5000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 72
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 >=s 0 then
				a0 = 73
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// ---- optional named-pipe stuck/abandon late-completion race ----
			if has_pipe ~= 0 then
				movi @a0, 4096
				invoke vm.alloc_rw
				if res == 0 then
					a0 = 80
					invoke fail_exit
				end
				mem64[stack + frame.jobpage] = res
				movi @a0, 4096
				invoke vm.alloc_rw
				if res == 0 then
					a0 = 81
					invoke fail_exit
				end
				mem64[stack + frame.fdpage] = res
				addr_stack @t1, frame.pipeb
				a3 = mem64[stack + frame.fdpage]
				idx = 0
				repeat
					t0 = mem8[t1 + idx]
					mem8[a3 + idx] = t0
					idx += 1
				until t0 == 0
				a0 = mem64[stack + frame.jobpage]
				invoke af.init
				a0 = mem64[stack + frame.jobpage]
				a1 = mem64[stack + frame.fdpage]
				a2 = 0
				invoke af.read_start
				if res ~= 0 then
					a0 = 82
					invoke fail_exit
				end
				a0 = mem64[stack + frame.fdpage]
				movi @a1, 4096
				a2 = vm.PROT_NONE
				invoke vm.protect
				a0 = mem64[stack + frame.jobpage]
				invoke af.poll
				if res ~= 0 then
					a0 = 83
					invoke fail_exit
				end
				a0 = mem64[stack + frame.jobpage]
				movi @a1, 20000000
				invoke af.wait
				if res ~= 0 then
					a0 = 84
					invoke fail_exit
				end
				// busy job check
				a0 = mem64[stack + frame.jobpage]
				a1 = srcp
				a2 = 0
				invoke af.read_start
				movi @t0, af.ERR_BUSY
				if res ~= t0 then
					a0 = 85
					invoke fail_exit
				end
				a0 = mem64[stack + frame.jobpage]
				invoke af.abandon
				if res ~= 0 then
					a0 = 86
					invoke fail_exit
				end
				a0 = mem64[stack + frame.jobpage]
				movi @a1, 4096
				a2 = vm.PROT_NONE
				invoke vm.protect
				// server writes late (~400ms); allow late worker self-cleanup to finish
				movi @a0, 900000000
				invoke tm.sleep_ns
				// process must still be healthy
				addr_stack @a0, frame.j
				invoke af.init
				addr_stack @a0, frame.j
				a1 = srcp
				a2 = 0
				invoke af.read_start
				if res ~= 0 then
					a0 = 87
					invoke fail_exit
				end
				addr_stack @a0, frame.j
				movi @a1, 5000000000
				invoke af.wait
				if res ~= 1 then
					a0 = 88
					invoke fail_exit
				end
				t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
				if t0 ~= 17 then
					a0 = 89
					invoke fail_exit
				end
				addr_stack @a0, frame.j
				invoke af.release
			end

			addr_stack @a0, frame.con
			addr.near @a1, s_pass
			invoke wio.con_puts
			a0 = 0
			invoke wio.exit_process
		end
	end

align 0x1000
text_end:

rdata_start:
iat_start:
	emit wio.iat
	emit af.pe_iat
iat_end:

idt_start:
	emit wio.idt
	emit af.pe_idt
	fill 20, 0
idt_end:

emit wio.rdata
emit af.pe_rdata

s_f_src: cstr "--src"
s_f_dst: cstr "--dst"
s_f_copy: cstr "--copy"
s_f_pipe: cstr "--pipe"
s_empty: cstr ""
s_missing: cstr "C:\\sapphire_async_file_missing_292.bin"
s_payload: byte "hello async file", 10, 0
s_pass: cstr "ASYNC_FILE_WIN64_OK\n"
align 0x1000
rdata_end:

data_start:
	fill 0x200, 0
