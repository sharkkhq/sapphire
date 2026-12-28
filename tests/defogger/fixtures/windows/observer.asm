// Link the production read-only observer alone to audit its OS imports.
// Native x64 W^X PE entry for the read-only WOW64 observer.
import "std/host_exe.asm" as host
import "std/os/io.asm" as io
import "std/storage/atomic_file.asm" as atomic
import "defogger/wb/buf.hydro" as wb
import "defogger/memory.hydro" as memory
import "defogger/target/windows/process.asm" as proc
import "defogger/target/windows/maps.hydro" as mapinfo
import "defogger/target/windows/service.asm" as service
import "defogger/target/windows/session.hydro" as session

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end, rdata_start=rdata_start, rdata_end=data_start, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)
emit host.start_main(entry_fn=session.run)
emit io.text
emit atomic.all_text
emit wb.text
emit memory.text
emit proc.text
emit mapinfo.text
emit service.text
emit session.text
align host.PAGE_SIZE
text_end:
rdata_start:
iat_start:
	emit io.iat
	emit atomic.pe_iat
	emit proc.kernel_iat
	emit proc.ntdll_iat
	emit service.kernel_iat
iat_end:
idt_start:
	emit io.idt
	emit atomic.pe_idt
	emit proc.kernel_idt
	emit proc.ntdll_idt
	emit service.kernel_idt
	fill 20, 0
idt_end:
	emit io.rdata
	emit atomic.pe_rdata
	emit proc.kernel_rdata
	emit proc.ntdll_rdata
	emit service.kernel_rdata
	emit memory.rodata
	emit mapinfo.rodata
	emit session.rodata
	align host.PAGE_SIZE
data_start:
	emit service.data
	align host.PAGE_SIZE
data_end:
