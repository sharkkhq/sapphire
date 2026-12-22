// Standalone test harness for the optional Milotic frontend.
import "std/host_exe.asm" as host
import "defogger/studio/app.asm" as app

org host.ORG_BASE
emit host.header_gui(entry=host._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit host.start_main(entry_fn=app.run)
emit app.text
emit app.rodata
align host.PAGE_SIZE
_text_end:
	emit host.rdata_gui
_data_start:
	emit host.got_gui
	qword 0
	align host.PAGE_SIZE
_data_end:
_mem_end:
	emit host.linkedit_gui
