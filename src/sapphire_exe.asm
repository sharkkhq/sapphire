// src/sapphire_exe.asm — Native Ruby EXE1 Self-Hosted Sapphire Compiler Entrypoint
// Assembles into a 100% PIC, 0-RWX EXE1 executable (--emit exe) on sysv_x64 and aapcs64.
// Entry receives RubySandboxCaps* in abi.arg0; zero ambient filesystem traversal.

pin state @ sysv_x64:r15, aapcs64:x28
export _start

import "std/alloc/growth.asm" as growth
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as gpu_ir3
import "std/gpu/adreno/ir3_v2.asm" as gpu_ir3_2
import "std/gpu/spirv.asm" as gpu_spv
import "std/gpu/spirv_v2.asm" as gpu_spv2
import "std/gpu/amd/rdna.asm" as gpu_rdna
import "std/gpu/amd/rdna_v2.asm" as gpu_rdna2
import "std/gpu/apple/msl.asm" as gpu_msl
import "std/gpu/apple/msl_v2.asm" as gpu_msl2
import "std/gpu/dxil.asm" as gpu_dxil
import "std/gpu/cpu/a64_neon.asm" as gpu_cpu_neon
import "std/gpu/cpu/x64_sse2.asm" as gpu_cpu_sse2
import "std/gpu/cpu/x64_avx2.asm" as gpu_cpu_avx2
import "std/gpu/intel/eu.asm" as gpu_eu
import "std/gpu/intel/eu_v2.asm" as gpu_eu2
import "std/gpu/nvidia/sass.asm" as gpu_sass
import "std/gpu/nvidia/sass64.asm" as gpu_sass64
import "std/crypto/blake3.asm" as blake3
import "std/enc/codec.asm" as codec
import "std/abi/exe.asm" as exe
import "std/compress/lz4.asm" as lz4
import "std/ir/semir.asm" as semir
import "src/compiler/ir/builder.asm" as ir_builder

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

align 4
include once "os_ruby.asm" as sys
include once "os_ruby.asm" as sapphire
include once "os_ruby.asm" as vm
include once "storage.asm"
align 4
include once "cli.asm"
align 4
include once "toml.asm"

include once "host/plan.asm" as plan

include once "tools/hydro/defs.asm" as defs
include once "host/hydro_rt.asm" as hsys
include once "host/hydro_rt.asm" as graph
include once "host/hydro_rt.asm" as fmt
include once "tools/hydro/fmt.asm" as hydro_fmt
include once "tools/hydro/lexer.asm" as hlex
include once "tools/hydro/parser.asm" as parser
include once "tools/hydro/sema.asm" as sema
include once "tools/hydro/interop.asm" as interop
include once "tools/hydro/shader.asm" as sh
include once "tools/hydro/emit.asm" as codegen
include once "tools/hydro/frontend.asm" as hydro_fe
include once "host/hydro_bridge.asm" as hydro_bridge
include once "compiler/ir/mod_iface.asm" as mod_iface
include once "compiler/ir/verify.asm" as ir_verify
include once "compiler/ir/regalloc.asm" as ir_regalloc
include once "compiler/ir/machine_rewrite.asm" as ir_rewrite
include once "compiler/ir/direct_shader.asm" as direct_shader
include once "compiler/ir/direct_expr.asm" as direct_expr
include once "compiler/ir/direct_stmt.asm" as direct_stmt
include once "compiler/ir/direct_lower.asm" as direct_lower
include once "host/cache.asm" as cache
include once "host/frag_cache.asm" as frag_cache
include once "compiler/machine/parallel.asm" as parallel
align 4
include once "lexer.asm"
align 4
include once "expr.asm"
align 4
include once "core.asm"
align 4
include once "core_emit.asm"
align 4
include once "core_gc.asm"
align 4
include once "core_decl.asm"
align 4
include once "core_abi.asm"
align 4
include once "linkplan.asm"
align 4
include once "shader.asm" as shdr
emit growth.text
emit shir.text
emit gpu_ir3.text
emit gpu_ir3_2.text
emit gpu_spv.text
emit gpu_spv2.text
emit gpu_rdna.text
emit gpu_rdna2.text
emit gpu_msl.text
emit gpu_msl2.text
emit gpu_dxil.text
emit gpu_cpu_neon.text
emit gpu_cpu_sse2.text
emit gpu_cpu_avx2.text
emit gpu_eu.text
emit gpu_eu2.text
emit gpu_sass.text
emit gpu_sass64.text
emit blake3.text
emit codec.text
emit codec.rodata
emit lz4.text
emit ir_builder.text
align 4
include once "macho_sign.asm"
include once "ext.asm"
align 4
include once "frames.asm"
align 4
include once "ieee.asm"
align 4
include once "a64_enc.asm"
align 4
include once "a64_simd.asm"
align 4
include once "a64_dis.asm"
align 4
include once "x86_enc.asm"
align 4
include once "x86_simd.asm"
align 4
include once "x86_x87.asm"
align 4
include once "x86_dis.asm"
align 4
include once "elf64_obj.asm"
align 4
include once "macho64_obj.asm"
align 4
include once "coff64_obj.asm"
align 4
include once "exe_emit.asm"
align 4
include once "debug_info.asm"
align 4
include once "advise.asm"
align 4
include once "core_opt.asm"
align 4
include once "advise_contracts.asm"
align 4
include once "advise_rules.asm"
align 4
include once "advise_intent.asm"
align 4
include once "advise_fix.asm"
align 4
include once "advise_fmt.asm"
align 4
include once "advise_lint.asm"
include once "advise_alias.asm"
align 4
include once "api.asm"
align 4
include once "query.asm"
align 4
include once "scaffold.asm"
align 4
include once "fix.asm"
align 4
include once "serve.asm"
align 4
include once "compiler/verify/unown_solver.asm" as unown_solver
align 4
include once "verify_expr.asm"
align 4
include once "verify_isa.asm"
align 4
include once "verify.asm"
align 4
include once "verify_equiv.asm"
align 4
include once "verify_ct.asm"
align 4
include once "export.asm" as export_lib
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
