// Sapphire Assembly Toolchain (Self-Hosting Linux ELF64 / macOS Mach-O ARM64)
// Platform composition: headers, native provider, and the shared compiler core.
// spine emits the ELF/Mach-O header and initializes the pinned State allocation.
// The shared sapphire namespace exposes layout, driver and file-end symbols to it.
if_abi darwin_a64
	org 0x100000000
else
	org 0x400000
end
include once "spine.asm"
include once "state.asm" as st
include once "state_aliases.asm" as sapphire
include once "state_aliases.asm" as platform
// Native OS services are supplied here; Ruby binds these aliases to its capability provider.
include once "sys.asm" as sys
import "std/os/vm.asm" as vm
emit vm.text
include once "tools/hydro/defs.asm" as defs
include once "host/hydro_rt.asm" as hsys
include once "host/hydro_rt.asm" as graph
include once "host/hydro_rt.asm" as fmt
include once "tools/hydro/shader.asm" as sh
include once "tools/hydro/emit.asm" as codegen
include once "export.asm" as export_lib
include once "compiler_core.asm"
include once "shader.asm" as shdr
