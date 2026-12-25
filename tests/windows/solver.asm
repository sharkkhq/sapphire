// Protocol fixture: only answer a query after the empty streaming probe.
// An EOF-only invocation or a fresh process per query cannot pass.
org 0
import "std/host_exe.asm" as host
import "std/os/io.asm" as io

emit host.header(entry=main, text_end=iat_start, rdata_start=iat_start, rdata_end=data_start, data_start=data_start, data_end=file_end, mem_end=file_end, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)
emit io.text
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0
		let cursor @ abi.s0, left @ abi.s1, matched @ abi.s2, ready @ abi.s3, marker @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chunk: u8[1024]), align 16
			matched = 0
			ready = 0
			addr.near @marker, echo_line
			.read:
			a0 = 0
			addr_stack @a1, frame.chunk
			a2 = 1024
			invoke io.read
			if result <=s 0 then
				goto .done
			end
			left = result
			addr_stack @cursor, frame.chunk
			while left ~= 0 do
				a0 = mem8[cursor]
				a1 = mem8[marker + matched]
				cursor += 1
				left -= 1
				if a0 ~= a1 then
					matched = 0
					continue
				end
				matched += 1
				a1 = mem8[marker + matched]
				if a1 == 0 then
					matched = 0
					a0 = 1
					if ready == 0 then
						addr.near @a1, sentinel
						movi @a2, reply_end - sentinel
						ready = 1
					else
						addr.near @a1, reply
						movi @a2, reply_end - reply
					end
					invoke io.write_all
				end
			end
			goto .read
		.done:
			result = 0
		end
		ret
	end
echo_line: byte "(echo \"__SAPPHIRE_END__\")\n", 0
reply: byte "unsat\r\n"
sentinel: byte "\"__SAPPHIRE_END__\"\r\n"
reply_end:
align 4096
iat_start:
	emit io.iat
iat_end:
idt_start:
	emit io.idt
	fill 20, 0
idt_end:
	emit io.rdata
align 4096
data_start:
	fill 4096, 0
file_end:
