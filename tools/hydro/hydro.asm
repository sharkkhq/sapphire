// tools/hydro/hydro.asm — Hydro Compiler (Pure Portable Kyogre Assembly)
// Builds natively on AArch64 (--abi aapcs64) and x86-64 (--abi sysv_x64) with zero libc.

org 0x400000

include once "defs.asm"
include once "spine.asm"
include once "sys.asm"
include once "lexer.asm"
include once "parser.asm"
include once "sema.asm"
include once "interop.asm"
include once "shader.asm" as sh
include once "emit.asm" as codegen
include once "main.asm"

file_end:
