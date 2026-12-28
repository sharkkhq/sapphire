// Every target enters wb.cli_main with a table of linked capabilities.
// Use runtime addresses so the table is valid for position-independent hosts.
import "defogger/wb/image.asm" as wb
if_const cli_defined(DEFOGGER_COMMIT)
	BUILD_REVISION = DEFOGGER_COMMIT
else
	BUILD_REVISION = -1
end
if_abi sysv_x64
	import "defogger/live.asm" as live
end
if_abi win64
	import "std/os/proc.asm" as osproc
	import "defogger/target/windows/wb_host.hydro" as args
	dll_import console, "KERNEL32.dll"
		GetCommandLineA
	end
	contract iat_GetCommandLineA
		callback
		inputs none
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	if_abi win64_x64
		import "defogger/target/windows/process.asm" as proc
		import "defogger/target/windows/maps.hydro" as mapinfo
		import "defogger/target/windows/service.asm" as service
		import "defogger/target/windows/session.hydro" as observer
		import "defogger/target/windows/debug_abi.asm" as debug_api
		import "std/ds/hashmap.hydro" as index
		import "defogger/target/windows/allocation.hydro" as tracking
		import "defogger/target/windows/debug.hydro" as debugger
	end
else
	import "defogger/hardware.asm" as hardware
	if_const cli_defined(DEFOGGER_STUDIO)
		import "defogger/studio/app.asm" as studio
	end
end

// Fill the table without consuming argc, argv or envp.
contract _bind
	inputs abi.arg3
	outputs none
	clobbers abi.t0, flags
	stack_net 0
end

region text, align=16
run:
	if_abi win64
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3, res @ abi.ret0, t0 @ abi.t0
			frame save abi.lr, outargs 32, locals(commands: wb.HostCommands), align 16
				addr_stack @a3, frame.commands
				invoke _bind
				addr @t0, iat_GetCommandLineA
				t0 = mem64[t0]
				invoke_ind @t0 // advise:contract iat_GetCommandLineA
				a0 := res
				addr_stack @a1, frame.commands
				invoke args.run
				// Returning from the primary thread can leave OS workers alive.
				a0 := res
				invoke osproc.exit
			end
			ret
		end
	else
		do
			let a3 @ abi.arg3
			frame save abi.lr, locals(commands: wb.HostCommands), align 16
				addr_stack @a3, frame.commands
				invoke _bind
				invoke wb.cli_main
			end
			ret
		end
	end

_bind:
		do
			let a3 @ abi.arg3, t0 @ abi.t0
			movi @t0, BUILD_REVISION
			mem64[a3 + wb.HostCommands.revision] = t0
			t0 = 0
			mem64[a3 + wb.HostCommands.observer] = t0
			mem64[a3 + wb.HostCommands.live] = t0
			mem64[a3 + wb.HostCommands.hardware] = t0
			mem64[a3 + wb.HostCommands.studio] = t0
			mem64[a3 + wb.HostCommands.tui] = t0
			t0 = wb.HAS_PROCFS
			mem64[a3 + wb.HostCommands.procfs] = t0
		end
		if_abi sysv_x64
			do
				let table @ abi.arg3, t0 @ abi.t0
				addr @t0, live.run
				mem64[table + wb.HostCommands.live] = t0
			end
		end
		if_abi win64
			if_abi win64_x64
				do
					let table @ abi.arg3, t0 @ abi.t0
					addr @t0, debugger.run
					mem64[table + wb.HostCommands.observer] = t0
				end
			end
		else
			if_const cli_defined(DEFOGGER_STUDIO)
				do
					let table @ abi.arg3, t0 @ abi.t0
					addr @t0, studio.run
					mem64[table + wb.HostCommands.studio] = t0
				end
			end
			do
				let table @ abi.arg3, t0 @ abi.t0
				addr @t0, wb.run_tui
				mem64[table + wb.HostCommands.tui] = t0
				addr @t0, hardware.remote_main
				mem64[table + wb.HostCommands.hardware] = t0
			end
		end
	ret

	emit wb.text
	if_abi sysv_x64
		emit live.text
	end
	if_abi win64
		emit args.text
		if_abi win64_x64
			emit proc.text
			emit mapinfo.text
			emit service.text
			emit observer.text
			emit debug_api.text
			emit_once index.text
		emit tracking.text
		emit debugger.text
		end
	else
		emit hardware.text
		if_const cli_defined(DEFOGGER_STUDIO)
			emit studio.text
			emit studio.rodata
		end
	end
end

region data, align=8
	if_abi win64_x64
		emit service.data
	elseif_abi win64_a64
	else
		emit wb.data
		if_abi sysv_x64
			emit live.data
		end
	end
end

region bss, nobits, align=16
	if_abi win64
	else
		emit hardware.bss_data
		if_abi sysv_x64
			emit live.bss
		end
	end
end

if_abi win64
	region iat, align=8
		emit wb.iat
		emit console_iat
		if_abi win64_x64
			emit proc.kernel_iat
			emit proc.ntdll_iat
			emit service.kernel_iat
			emit debug_api.debug_kernel_iat
		end
	end
	region idt, align=4
		emit wb.idt
		emit console_idt
		if_abi win64_x64
			emit proc.kernel_idt
			emit proc.ntdll_idt
			emit service.kernel_idt
			emit debug_api.debug_kernel_idt
		end
	end
	region rdata, align=8
		emit wb.rdata
		emit console_rdata
		if_abi win64_x64
			emit proc.kernel_rdata
			emit proc.ntdll_rdata
			emit service.kernel_rdata
			emit debug_api.debug_kernel_rdata
			emit mapinfo.rodata
			emit observer.rodata
			emit tracking.rodata
		emit debugger.rodata
		end
		emit args.rodata
	end
end
