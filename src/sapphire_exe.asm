// src/sapphire_exe.asm — Native Ruby EXE1 Self-Hosted Sapphire Compiler Entrypoint
// Assembles into a 100% PIC, 0-RWX EXE1 executable (--emit exe) on sysv_x64 and aapcs64.
// Entry receives RubySandboxCaps* in abi.arg0; zero ambient filesystem traversal.
// The shared compiler core is emitted in text; only capability state and the ISA tag are separate.

pin state @ sysv_x64:r15, aapcs64:x28
export _start
include once "state.asm" as st
// Order the main RX region before imported Hydro text so its literals in RO
// remain in ADR range after EXE1 groups regions by segment.
region text, exec, align=16
end
include once "state_aliases.asm" as sapphire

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
		movi @a0, sapphire.ARENA_SLAB_INIT
		invoke sys.mmap_anon

		// Pin State at base of initial slab
		if_arch aarch64
			mov x28, @r0		// advise:ignore pin-clobber
		elseif_arch x86
			mov r15, @r0		// advise:ignore pin-clobber
		end
		movi @t0, sapphire.ST_SIZE
		t0 += r0
		mem64[state + sapphire.ST_ARENA_CUR] = t0
		movi @t1, sapphire.ARENA_SLAB_INIT
		t1 += r0
		mem64[state + sapphire.ST_ARENA_END] = t1
		t0 = -1
		mem64[state + sapphire.ST_EVAL_REGION] = t0

		// Allocate growable output buffer via Ruby VM_MAP and tmp buffer from arena
		movi @a0, sapphire.OUT_INIT_CAP
		invoke sys.mmap_anon
		mem64[state + sapphire.ST_OUT_BUF] = r0
		mem64[state + sapphire.ST_OUT_MMAP] = r0
		movi @t0, sapphire.OUT_INIT_CAP
		mem64[state + sapphire.ST_OUT_CAP] = t0
		movi @a0, 4096
		invoke sys.alloc
		mem64[state + sapphire.ST_TMP_BUF] = r0

		// Dispatch host_main(caps->argc, caps->argv_ptr)
		a0 = mem64[s_caps + sys.RubySandboxCaps.argc]
		a1 = mem64[s_caps + sys.RubySandboxCaps.argv_ptr]
		invoke sapphire.host_main
		a0 = 0
		tail_invoke sys.exit
	end


include once "os_ruby.asm" as sys
include once "os_ruby.asm" as platform
include once "os_ruby.asm" as vm
include once "tools/hydro/defs.asm" as defs
include once "host/hydro_rt.asm" as hsys
include once "host/hydro_rt.asm" as graph
include once "host/hydro_rt.asm" as fmt
include once "tools/hydro/shader.asm" as sh
include once "tools/hydro/emit.asm" as codegen
include once "export.asm" as export_lib
include once "compiler_core.asm"
include once "shader.asm" as shdr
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
