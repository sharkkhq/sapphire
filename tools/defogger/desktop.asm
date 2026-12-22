// One native image; the host module emits the supported command engines.
import "std/host_exe.asm" as exe
import "defogger/host.asm" as app
import "defogger/studio/app.asm" as studio

org exe.ORG_BASE
emit exe.header_gui(entry=exe._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit exe.start_main(entry_fn=_enter)
_enter:
	do
		let a3 @ abi.arg3
		addr.near @a3, studio.run
		tail_invoke app.run
	end
emit app.text
emit studio.text
emit studio.rodata
align exe.PAGE_SIZE
text_end:
	emit exe.rdata_gui
data_start:
	emit exe.got_gui
	qword 0
	emit app.data
	align exe.PAGE_SIZE
data_end:
	emit exe.linkedit_gui
region storage, nobits, address=data_end
	emit app.bss
mem_end:
end
