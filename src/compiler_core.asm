// Freestanding compiler composition: shared imports, regions and include units.
// Platform roots provide sys, vm and the native/Ruby host flag.
include once "state_aliases.asm"
include once "driver.asm"
align 4
emit growth.text
include once "storage.asm"
align 4
include once "cli.asm"
align 4
include once "toml.asm"
align 4
include once "host/plan.asm" as plan
align 4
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
include once "host/hydro_paths.asm" as hydro_paths
include once "compiler/ir/mod_iface.asm" as mod_iface
include once "compiler/ir/verify.asm" as ir_verify
include once "src/compiler/syntax/ext_policy.hydro" as ext_policy
include once "src/compiler/ir/regalloc_policy.hydro" as regalloc_policy
include once "src/compiler/verify/alias_policy.hydro" as alias_policy
emit ext_policy.rodata
emit alias_policy.rodata
align 4
emit ext_policy.text
emit regalloc_policy.text
emit alias_policy.text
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
align 4
include once "macho_sign.asm"
align 4
include once "exe_sign_cli.asm"
align 4
include once "exe_ops.asm"
include once "test_runner.asm"
align 4
include once "api.asm"
include once "query.asm"
include once "scaffold.asm"
include once "fix.asm"
include once "serve.asm"
include once "ext.asm"
align 4
include once "frames.asm"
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

// Keep large backend regions outside the span of cross-unit addr.near references.
align 4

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
if_abi sysv_x64
	emit cpu.text
	emit blake3.text_avx2
end
emit codec.text
emit codec.rodata
emit lz4.text
emit crc.rodata
emit crc.text
emit fe.text
emit s512.rodata
emit s512.text
emit ed25519.rodata
emit ed25519.text
emit exefmt.text
emit exefmt.text_dep0
emit exefmt.text_sig0
emit exe_sign.text
emit ir_builder.text
emit ieee.text
align 8

if_abi darwin_a64
	align 0x4000
end
file_end:
