// tools/hydro/hydro.asm — Hydro Compiler (Pure Portable Sapphire Assembly)
// Builds natively on AArch64 (--target aapcs64 / darwin_a64) and x86-64 (--target sysv_x64) with zero libc.

if_abi darwin_a64
	org 0x200000000
else
	org 0x400000
end

include once "defs.asm"
include once "spine.asm"
import "std/crypto/blake3.hydro" as blake3
import "std/enc/codec.hydro" as codec
import "std/alloc/growth.hydro" as growth
if_abi sysv_x64
	import "std/arch/cpu.asm" as cpu
end
include once "sys.asm"
include once "sys.asm" as hsys
include once "lexer.asm"
include once "lexer.asm" as hlex
include once "parser.asm"
include once "sema.asm"
include once "interop.asm"
include once "shader.asm" as sh
include once "fmt.asm"
include once "emit.asm" as codegen
include once "frontend.asm"
include once "graph.asm"
include once "main.asm"
emit growth.text
emit codec.text
emit codec.rodata
emit blake3.text
if_abi sysv_x64
	emit cpu.text
	emit blake3.text_avx2
end

if_abi darwin_a64
	align 0x4000
end
file_end:
