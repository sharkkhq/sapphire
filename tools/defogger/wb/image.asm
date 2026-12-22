// Portable workbench regions shared by the CLI, Studio and component tests.
import "std/ir/semir.asm" as semir
import "std/storage/atomic_file.asm" as atomic
import "std/os/proc.asm" as osproc
import "std/os/net.asm" as osnet
import "std/compress/lz4.asm" as lz4
import "defogger/wb/buf.asm" as wb
import "defogger/wb/loader.asm" as ldr
import "defogger/wb/decode.asm" as dec
import "defogger/wb/analysis.asm" as anal
import "defogger/wb/doctor.asm" as doc
import "defogger/wb/project.asm" as proj
import "defogger/wb/correlate.asm" as corr
import "defogger/wb/rewrite.asm" as rw
import "defogger/wb/remediate.asm" as rem
import "defogger/wb/kscript.asm" as ks
import "defogger/wb/types_dec.asm" as tdec
import "defogger/wb/gpu_decode.asm" as gpud
import "defogger/wb/remote.asm" as remc
import "defogger/wb/config.asm" as wbcfg
import "defogger/memory.asm" as memory
import "defogger/wb/session.asm" as sess

if_abi win64
	import "std/os/io.asm" as stdio
else
	import "std/tui/ansi.asm" as ansi
	import "std/tui/term.asm" as term
	import "defogger/wb/tui_term.asm" as tterm
	import "defogger/wb/tui.asm" as tui
	alias run_tui = tui.run_tui
end

if_abi linux
	HAS_PROCFS = 1
else
	HAS_PROCFS = 0
end

alias HostCommands = sess.HostCommands
alias cli_main = sess.cli_main

region text, align=16
	emit_once semir.text
	emit_once atomic.all_text
	emit_once osproc.text
	emit_once osnet.text
	emit_once lz4.text
	if_abi win64
		emit_once stdio.text
	else
		emit_once ansi.text
		emit_once term.text
		emit_once tterm.text
		emit_once tui.text
		emit_once tterm.rodata
		emit_once tui.rodata
	end
	emit_once wb.text
	emit_once ldr.text
	emit_once dec.text
	emit_once anal.text
	emit_once doc.text
	emit_once proj.text
	emit_once corr.text
	emit_once rw.text
	emit_once rem.text
	emit_once ks.text
	emit_once tdec.text
	emit_once gpud.text
	emit_once remc.text
	emit_once wbcfg.text
	emit_once memory.text
	emit_once sess.text

	emit_once semir.rodata
	emit_once ldr.rodata
	emit_once dec.rodata
	emit_once anal.rodata
	emit_once doc.rodata
	emit_once proj.rodata
	emit_once corr.rodata
	emit_once rw.rodata
	emit_once rem.rodata
	emit_once ks.rodata
	emit_once tdec.rodata
	emit_once gpud.rodata
	emit_once remc.rodata
	emit_once wbcfg.rodata
	emit_once memory.rodata
	emit_once sess.rodata
end

if_abi win64
	region iat, align=8
		emit stdio.iat
		emit atomic.pe_iat
		emit osnet.iat
		emit osproc.iat
	end
	region idt, align=4
		emit stdio.idt
		emit atomic.pe_idt
		emit osnet.idt
		emit osproc.idt
	end
	region rdata, align=8
		emit stdio.rdata
		emit atomic.pe_rdata
		emit osnet.rdata
		emit osproc.rdata
	end
else
	region data, align=8
		emit tterm.data
	end
end
