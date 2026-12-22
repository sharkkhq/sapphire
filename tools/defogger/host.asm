// Shared W^X image for the portable workbench and native host commands.
import "defogger/wb/image.asm" as wb
if_abi sysv_x64
	import "defogger/live.asm" as live
end
import "defogger/hardware.asm" as hardware

contract _live_entry
	inputs none
	outputs abi.ret0
	clobbers flags
	stack_net 0
end

// The root supplies an optional Studio entry address in arg3. Build this
// table at runtime so it also works in position-independent host images.
region text, align=16
	run:
		do
			let a0 @ abi.arg0, a3 @ abi.arg3, t0 @ abi.t0, result @ abi.ret0
			frame save abi.lr, locals(commands: wb.HostCommands, argc: i64), align 16
				mem64[stack + frame.commands + wb.HostCommands.studio] = a3
				addr.near @t0, hardware.remote_main
				mem64[stack + frame.commands + wb.HostCommands.hardware] = t0
				mem64[stack + frame.argc] = a0
				invoke _live_entry
				mem64[stack + frame.commands + wb.HostCommands.live] = result
				a0 = mem64[stack + frame.argc]
				addr_stack @a3, frame.commands
				t0 = wb.HAS_PROCFS
				mem64[a3 + wb.HostCommands.procfs] = t0
				addr @t0, wb.run_tui
				mem64[a3 + wb.HostCommands.tui] = t0
				invoke wb.cli_main
			end
			ret
		end

	_live_entry:
		if_abi sysv_x64
			lea rax, [rel live.run]
		else
			do
				let result @ abi.ret0
				result = 0
			end
		end
		ret

	emit wb.text
	emit hardware.text
	if_abi sysv_x64
		emit live.text
	end
end

region data, align=8
	emit wb.data
	if_abi sysv_x64
		emit live.data
	end
end

region bss, nobits, align=16
	emit hardware.bss_data
	if_abi sysv_x64
		emit live.bss
	end
end
