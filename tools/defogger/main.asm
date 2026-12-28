// Defogger's only executable root. Sapphire selects the native image and
// command engines from the requested ABI. The CLI and workbench are shared.
import "std/host_exe.asm" as exe
import "defogger/host.asm" as app

org exe.ORG_BASE
if_abi win64
	emit exe.header(entry=exe._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end, rdata_start=rdata_start, rdata_end=data_start, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)
else
	emit exe.header(entry=exe._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
end
emit exe.start_main(entry_fn=app.run)
emit app.text
align exe.PAGE_SIZE
text_end:
	if_abi win64
	rdata_start:
	iat_start:
		emit app.iat
	iat_end:
	idt_start:
		emit app.idt
		fill 20, 0
	idt_end:
		emit app.rdata
		align exe.PAGE_SIZE
	end
data_start:
	qword 0
	emit app.data
	align exe.PAGE_SIZE
data_end:
	if_abi darwin
		emit exe.footer
	end
region storage, nobits, address=data_end
	emit app.bss
mem_end:
end
