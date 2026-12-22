org 0
import "std/abi/pe64.asm" as pe
import "std/pe64_exe.asm" as peexe
import "std/storage/atomic_file.asm" as atomic
import "std/os/fs.asm" as files
import "std/os/time.asm" as clock
import "std/os/win32_io.asm" as wio

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
	emit wio.text
	emit atomic.all_text

align 16
main_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, rv @ abi.ret0
		let delay @ abi.s0, deleting @ abi.s1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, outargs 32, align 16
			addr.near @a0, remove_flag
			invoke files.exists
			deleting := rv
			addr.near @a0, wait_flag
			invoke files.exists
			movi @delay, 150000000
			if rv ~= 0 then
				movi @delay, 3000000000
			end
			invoke clock.clock_monotonic_ns
			delay += rv
			addr.near @a0, target_path
			if deleting == 0 then
				addr.near @a1, payload
				a2 = 18
				a3 := delay
				invoke atomic.replace_file
			else
				a1 := delay
				invoke atomic.delete_file
			end
			t0 := rv
			a0 = 0
			a0 -= t0
			invoke wio.exit_process
		end
		ret
	end

target_path: cstr "status.bin"
remove_flag: cstr "delete.flag"
wait_flag: cstr "wait.flag"
payload: cstr "new-content-longer"

align 0x1000
text_end:
rdata_start:
iat_start:
	emit wio.iat
	emit atomic.pe_iat
iat_end:
idt_start:
	emit wio.idt
	emit atomic.pe_idt
	fill 20, 0
idt_end:
	emit wio.rdata
	emit atomic.pe_rdata

align 0x1000
rdata_end:
data_start:
	fill 0x200, 0
