// One native image; the host module emits the supported command engines.
import "std/host_exe.asm" as exe
import "defogger/host.asm" as app

org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit exe.start_main(entry_fn=_enter)
_enter:
	do
		let a3 @ abi.arg3
		a3 = 0
		tail_invoke app.run
	end
emit app.text
align exe.PAGE_SIZE
text_end:
data_start:
	qword 0
	emit app.data
	align exe.PAGE_SIZE
data_end:
	emit app.bss
mem_end:
	emit exe.footer
