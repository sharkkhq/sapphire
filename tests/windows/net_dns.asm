// Offline Winsock worker smoke test. Exit 1=startup, 2=zero, 3=worker, 4=legacy.
org 0
import "std/abi/pe64.asm" as pe
import "std/pe64_exe.asm" as peexe
import "std/os/net.asm" as net
import "std/os/win32_io.asm" as wio

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
	emit wio.text
	emit net.text

align 16
main_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0
		let status @ abi.s0
		frame save abi.lr, abi.s0, outargs 32, align 16
			status = 1
			invoke net.init
			if rv ~= 0 then
				goto .done
			end
			status = 2
			addr @a0, loop_ip
			a1 = 0
			invoke net.resolve_ipv4_timeout
			t0 = -110
			if rv ~= t0 then
				goto .cleanup
			end
			status = 3
			addr @a0, loop_ip
			a1 = 2000
			invoke net.resolve_ipv4_timeout
			movi @t0, 0x0100007f
			if rv ~= t0 then
				goto .cleanup
			end
			status = 4
			addr @a0, loop_ip
			invoke net.resolve_ipv4
			movi @t0, 0x0100007f
			if rv == t0 then
				status = 0
			end
			.cleanup:
			invoke net.cleanup
			.done:
			a0 = status
			invoke wio.exit_process
		end
		ret
	end

align 0x1000
text_end:
rdata_start:
iat_start:
	emit wio.iat
	emit net.iat
iat_end:
idt_start:
	emit wio.idt
	emit net.idt
	fill 20, 0
idt_end:
	emit wio.rdata
	emit net.rdata
loop_ip: cstr "127.0.0.1"
align 0x1000
rdata_end:
data_start:
	fill 0x200, 0
