// Component test harness: isolate workbench code for performance measurements.
import "std/host_exe.asm" as exe
import "defogger/wb/image.asm" as app

org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit exe.start_main(entry_fn=_enter)
_enter:
	do
		let a3 @ abi.arg3, t0 @ abi.t0
		frame save abi.lr, locals(commands: app.HostCommands), align 16
			addr_stack @a3, frame.commands
			t0 = -1
			mem64[a3 + app.HostCommands.revision] = t0
			t0 = 0
			mem64[a3 + app.HostCommands.observer] = t0
			mem64[a3 + app.HostCommands.live] = t0
			mem64[a3 + app.HostCommands.hardware] = t0
			mem64[a3 + app.HostCommands.studio] = t0
			t0 = app.HAS_PROCFS
			mem64[a3 + app.HostCommands.procfs] = t0
			addr @t0, app.run_tui
			mem64[a3 + app.HostCommands.tui] = t0
			invoke app.cli_main
		end
		ret
	end
emit app.text
align exe.PAGE_SIZE
text_end:
data_start:
	qword 0
	emit app.data
	align exe.PAGE_SIZE
data_end:
mem_end:
	emit exe.footer
