// tools/defogger/main.asm — Unified Portable W^X Host Entrypoint for `defogger`
// Builds natively on sysv_x64, aapcs64, and darwin_a64 with zero libc!
// Handles all static analysis, 5-ISA disas/CFG/decomp, SemIR diff, Kscript, PM4,
// Perfetto, remote RSP/KDP, TUI, and resident `serve --mcp` natively in-process,
// and transparently execve-dispatches live Linux x86-64 debugging (`live`, `run`,
// `-e`/`-x`/`-g`/`--mcp`/`--`) to sibling `defogger-linux-live` and GUI (`gui`/`studio`)
// to sibling `defogger-studio`.

import "std/host_exe.asm" as exe
import "std/ir/semir.asm" as semir
import "std/os/vm.asm" as vm
import "std/os/fs.asm" as osfs
import "std/os/time.asm" as ostime
import "std/os/proc.asm" as osproc
import "std/os/net.asm" as osnet
import "std/compress/lz4.asm" as lz4
import "std/tui/ansi.asm" as ansi
import "std/tui/term.asm" as term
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
import "defogger/wb/tui_term.asm" as tterm
import "defogger/wb/tui.asm" as tui
import "defogger/wb/config.asm" as wbcfg
import "defogger/memory.asm" as memory
import "defogger/wb/session.asm" as sess

org exe.ORG_BASE

emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=sess.cli_main)

emit semir.text
emit vm.text
emit osfs.text
emit ostime.text
emit osproc.text
emit osnet.text
emit lz4.text
emit ansi.text
emit term.text
emit tterm.text
emit wb.text
emit ldr.text
emit dec.text
emit anal.text
emit doc.text
emit proj.text
emit corr.text
emit rw.text
emit rem.text
emit ks.text
emit tdec.text
emit gpud.text
emit remc.text
emit tui.text
emit wbcfg.text
emit memory.text
emit sess.text

emit semir.rodata
emit tterm.rodata
emit ldr.rodata
emit dec.rodata
emit anal.rodata
emit doc.rodata
emit proj.rodata
emit corr.rodata
emit rw.rodata
emit rem.rodata
emit ks.rodata
emit tdec.rodata
emit gpud.rodata
emit remc.rodata
emit tui.rodata
emit wbcfg.rodata
emit memory.rodata
emit sess.rodata
_text_end:

align exe.PAGE_SIZE
_data_start:
	qword 0
emit tterm.data
_data_end:
_mem_end:
emit exe.footer
