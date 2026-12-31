import "std/host_exe.asm" as host
import "std/os/fs.asm" as raw
import "std/os/fs.hydro" as files
import "metadata_cases.hydro" as fixture

pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15, win64_x64:r15, win64_a64:x28
org host.ORG_BASE
if_abi win64
	emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end, rdata_start=text_end, rdata_end=mem_end, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)
else
	emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
end
if_abi win64
	dll_import process, "KERNEL32.dll"
		ExitProcess
	end
	emit host.start_main(entry_fn=run_windows)
run_windows:
	do
		let status @ abi.ret0, code @ abi.arg0, call_ptr @ abi.t0
		frame save abi.lr, outargs 32, align 16
			invoke fixture.run
			code := status
			addr @call_ptr, iat_ExitProcess
			call_ptr = mem64[call_ptr]
			invoke_ind @call_ptr
		end
		ret
	end
else
	emit host.start_main(entry_fn=fixture.run)
end
emit fixture.text
emit fixture.rodata
emit files.text
emit raw.text
align host.PAGE_SIZE
text_end:
if_abi win64
	iat_start:
	emit raw.iat
	emit process_iat
	iat_end:
	idt_start:
	emit raw.idt
	emit process_idt
	fill 20, 0
	idt_end:
	emit raw.rdata
	emit process_rdata
	align host.PAGE_SIZE
else
	emit host.footer
end
mem_end:
