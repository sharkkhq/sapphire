// Single native W^X PE for the shared workbench and WOW64 commands.
import "std/host_exe.asm" as host
import "std/os/proc.asm" as osproc
import "defogger/wb/image.asm" as image
import "defogger/target/windows/wb_host.asm" as wbhost
import "defogger/target/windows/process.asm" as proc
import "defogger/target/windows/maps.asm" as mapinfo
import "defogger/target/windows/service.asm" as service
import "defogger/target/windows/session.asm" as session

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end, rdata_start=rdata_start, rdata_end=data_start, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)
emit host.start_main(entry_fn=_enter)
// Returning from the primary thread can leave OS worker threads alive. End
// the process with the command result once the host has closed its handles.
_enter:
	frame outargs 32 align 16
		call wbhost.run
		mov ecx, eax
		call osproc.exit
	end
	ret
	emit image.text
	emit wbhost.text
	emit proc.text
	emit mapinfo.text
	emit service.text
	emit session.text
	align host.PAGE_SIZE
text_end:
rdata_start:
iat_start:
	emit image.iat
	emit proc.kernel_iat
	emit proc.ntdll_iat
	emit service.kernel_iat
iat_end:
idt_start:
	emit image.idt
	emit proc.kernel_idt
	emit proc.ntdll_idt
	emit service.kernel_idt
	fill 20, 0
idt_end:
	emit image.rdata
	emit proc.kernel_rdata
	emit proc.ntdll_rdata
	emit service.kernel_rdata
	emit wbhost.rodata
	emit mapinfo.rodata
	emit session.rodata
	align host.PAGE_SIZE
data_start:
	emit service.data
	align host.PAGE_SIZE
data_end:
