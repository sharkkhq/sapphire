// Minimal core_abi stub for WP20a standalone verification

PIN_NAME = 0
PIN_REGS = 8
PIN_LINE = PIN_REGS + 8 * sapphire.ABI_COUNT
PIN_SIZE = PIN_LINE + 8

contract abi_phys_reg_name
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 32
	stack_net 0
end

contract pin_active_reg
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, flags
	stack_max 0
	stack_net 0
end
align 4
pin_active_reg:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end


align 4
abi_phys_reg_name:
	do
		let cur_abi @ abi.arg0, rnum @ abi.arg1
		let tbl @ abi.arg2, res @ abi.ret0
		frame save abi.lr, align 16
			invoke sapphire.abi_profile
			tbl = mem64[res + sapphire.AP_ARCH]
			if tbl == sapphire.ARCH_X86 then
				tbl = mem64[res + sapphire.AP_WORD]
				if tbl == 4 then
					if rnum <u 8 then
						addr.near @tbl, .aprn_x86_tbl
						res = mem64[tbl + rnum * 8]
						res += tbl
					else
						addr.near @res, .aprn_q
					end
					goto .done
				end
				if rnum <u 16 then
					addr.near @tbl, .aprn_x64_tbl
					res = mem64[tbl + rnum * 8]
					res += tbl
				else
					addr.near @res, .aprn_q
				end
				goto .done
			end
			if rnum <u 31 then
				addr.near @tbl, .aprn_a64_tbl
				res = mem64[tbl + rnum * 8]
				res += tbl
			else
				addr.near @res, .aprn_q
			end
			.done:
		end
		ret
	end
align 8
.aprn_x86_tbl:
	qword .er0 - .aprn_x86_tbl, .er1 - .aprn_x86_tbl, .er2 - .aprn_x86_tbl, .er3 - .aprn_x86_tbl
	qword .er4 - .aprn_x86_tbl, .er5 - .aprn_x86_tbl, .er6 - .aprn_x86_tbl, .er7 - .aprn_x86_tbl
.er0: byte "eax", 0
.er1: byte "ecx", 0
.er2: byte "edx", 0
.er3: byte "ebx", 0
.er4: byte "esp", 0
.er5: byte "ebp", 0
.er6: byte "esi", 0
.er7: byte "edi", 0
.aprn_q: byte "?", 0
.xr0:  byte "rax", 0
.xr1:  byte "rcx", 0
.xr2:  byte "rdx", 0
.xr3:  byte "rbx", 0
.xr4:  byte "rsp", 0
.xr5:  byte "rbp", 0
.xr6:  byte "rsi", 0
.xr7:  byte "rdi", 0
.xr8:  byte "r8", 0
.xr9:  byte "r9", 0
.xr10: byte "r10", 0
.xr11: byte "r11", 0
.xr12: byte "r12", 0
.xr13: byte "r13", 0
.xr14: byte "r14", 0
.xr15: byte "r15", 0
.aprn_x64_tbl:
	qword .xr0 - .aprn_x64_tbl, .xr1 - .aprn_x64_tbl, .xr2 - .aprn_x64_tbl, .xr3 - .aprn_x64_tbl, .xr4 - .aprn_x64_tbl, .xr5 - .aprn_x64_tbl, .xr6 - .aprn_x64_tbl, .xr7 - .aprn_x64_tbl
	qword .xr8 - .aprn_x64_tbl, .xr9 - .aprn_x64_tbl, .xr10 - .aprn_x64_tbl, .xr11 - .aprn_x64_tbl, .xr12 - .aprn_x64_tbl, .xr13 - .aprn_x64_tbl, .xr14 - .aprn_x64_tbl, .xr15 - .aprn_x64_tbl
.ar0:  byte "x0", 0
.ar1:  byte "x1", 0
.ar2:  byte "x2", 0
.ar3:  byte "x3", 0
.ar4:  byte "x4", 0
.ar5:  byte "x5", 0
.ar6:  byte "x6", 0
.ar7:  byte "x7", 0
.ar8:  byte "x8", 0
.ar9:  byte "x9", 0
.ar10: byte "x10", 0
.ar11: byte "x11", 0
.ar12: byte "x12", 0
.ar13: byte "x13", 0
.ar14: byte "x14", 0
.ar15: byte "x15", 0
.ar16: byte "x16", 0
.ar17: byte "x17", 0
.ar18: byte "x18", 0
.ar19: byte "x19", 0
.ar20: byte "x20", 0
.ar21: byte "x21", 0
.ar22: byte "x22", 0
.ar23: byte "x23", 0
.ar24: byte "x24", 0
.ar25: byte "x25", 0
.ar26: byte "x26", 0
.ar27: byte "x27", 0
.ar28: byte "x28", 0
.ar29: byte "x29", 0
.ar30: byte "x30", 0
align 8
.aprn_a64_tbl:
	qword .ar0 - .aprn_a64_tbl, .ar1 - .aprn_a64_tbl, .ar2 - .aprn_a64_tbl, .ar3 - .aprn_a64_tbl, .ar4 - .aprn_a64_tbl, .ar5 - .aprn_a64_tbl, .ar6 - .aprn_a64_tbl, .ar7 - .aprn_a64_tbl
	qword .ar8 - .aprn_a64_tbl, .ar9 - .aprn_a64_tbl, .ar10 - .aprn_a64_tbl, .ar11 - .aprn_a64_tbl, .ar12 - .aprn_a64_tbl, .ar13 - .aprn_a64_tbl, .ar14 - .aprn_a64_tbl, .ar15 - .aprn_a64_tbl
	qword .ar16 - .aprn_a64_tbl, .ar17 - .aprn_a64_tbl, .ar18 - .aprn_a64_tbl, .ar19 - .aprn_a64_tbl, .ar20 - .aprn_a64_tbl, .ar21 - .aprn_a64_tbl, .ar22 - .aprn_a64_tbl, .ar23 - .aprn_a64_tbl
	qword .ar24 - .aprn_a64_tbl, .ar25 - .aprn_a64_tbl, .ar26 - .aprn_a64_tbl, .ar27 - .aprn_a64_tbl, .ar28 - .aprn_a64_tbl, .ar29 - .aprn_a64_tbl, .ar30 - .aprn_a64_tbl
