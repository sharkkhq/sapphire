// Native x64 W^X PE entry for the read-only WOW64 observer.
import "std/host_exe.asm" as host
import "std/os/vm.asm" as vm
import "std/os/io.asm" as io
import "defogger/wb/buf.asm" as wb
import "defogger/target/windows/process.asm" as proc
import "defogger/target/windows/session.asm" as session

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end, rdata_start=rdata_start, rdata_end=data_start, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)
emit host.start_main(entry_fn=session.run)
emit io.text
emit vm.text
emit wb.text
emit proc.text
emit session.text
align host.PAGE_SIZE
text_end:
rdata_start:
iat_start:
	emit io.iat
	emit vm.iat
	emit proc.kernel_iat
iat_end:
idt_start:
	emit io.idt
	emit vm.idt
	emit proc.kernel_idt
	fill 20, 0
idt_end:
	emit io.rdata
	emit vm.rdata
	emit proc.kernel_rdata
	emit session.rodata
	align host.PAGE_SIZE
data_start:
	fill host.PAGE_SIZE, 0
data_end:
