// Standalone test harness for the Linux live command engine.
import "std/host_exe.asm" as host
import "defogger/live.asm" as live

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit host.start_main(entry_fn=live.run)
emit live.text
align host.PAGE_SIZE
text_end:
data_start:
	emit live.data
data_end:
	emit live.bss
mem_end:
	emit host.footer
