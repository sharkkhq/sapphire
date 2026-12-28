// tools/hydro/hydro_exe.asm — Native Ruby EXE1 Hydro Compiler Entrypoint
// Assembles into a 100% PIC, 0-RWX EXE1 executable (--emit exe) on sysv_x64 and aapcs64.
// Entry receives RubySandboxCaps* in abi.arg0; zero ambient filesystem traversal.

pin state @ sysv_x64:r15, aapcs64:x28
export _start

include once "defs.asm"
import "std/crypto/blake3.hydro" as blake3
import "std/enc/codec.hydro" as codec
import "std/alloc/growth.hydro" as growth
if_abi sysv_x64
	import "std/arch/cpu.asm" as cpu
end

region text, exec, align=16
_start:
	do
		let caps @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_caps @ abi.s0
		s_caps := caps
		addr @t0, g_ruby_caps
		mem64[t0] = s_caps

		// Allocate initial zeroed bump slab via Ruby VM_MAP capability
		movi @a0, defs.ARENA_SLAB_INIT
		invoke sys.mmap_anon

		// Pin State at base of initial slab
		if_arch aarch64
			mov x28, @r0		// advise:ignore pin-clobber
		elseif_arch x86
			mov r15, @r0		// advise:ignore pin-clobber
		end
		movi @t0, ((defs.State.SIZE + 15) & ~15)
		t0 += r0
		mem64[state + defs.State.arena_cur] = t0
		movi @t1, defs.ARENA_SLAB_INIT
		t1 += r0
		mem64[state + defs.State.arena_end] = t1

		invoke sys.init_tables

		// Dispatch host_main(caps->argc, caps->argv_ptr) -> exit code
		a0 = mem64[s_caps + sys.RubySandboxCaps.argc]
		a1 = mem64[s_caps + sys.RubySandboxCaps.argv_ptr]
		invoke main.host_main
		a0 := r0
		tail_invoke sys.exit
	end

align 4
include once "os_ruby.asm" as sys
include once "os_ruby.asm" as hsys
align 4
include once "lexer.asm"
include once "lexer.asm" as hlex
align 4
include once "parser.asm"
align 4
include once "sema.asm"
align 4
include once "interop.asm"
align 4
include once "shader.asm" as sh
align 4
include once "fmt.asm"
align 4
include once "emit.asm" as codegen
align 4
include once "frontend.asm"
align 4
include once "graph_exe.asm" as graph
include once "main.asm"
emit growth.text
emit codec.text
emit codec.rodata
emit blake3.text
if_abi sysv_x64
	emit cpu.text
	emit blake3.text_avx2
end
end

region bss, write, nobits, align=16
g_ruby_caps:
	reserve u64[1], align=8
end

if_arch x86
region isa_tag, exec, requires=sse2, align=4
_ruby_isa_anchor:
	nop
end
elseif_arch aarch64
region isa_tag, exec, requires=asimd, align=4
_ruby_isa_anchor:
	nop
end
end
