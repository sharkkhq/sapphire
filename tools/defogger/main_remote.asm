// Standalone harness for portable hardware and transport tests.
import "std/host_exe.asm" as host
import "defogger/hardware.asm" as hardware

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=hardware.remote_main)
emit hardware.text
align host.PAGE_SIZE
text_end:
	emit hardware.bss_data
mem_end:
	emit host.footer
