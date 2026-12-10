// Shared WP10 reference AArch64 test harness (exposes preserved pre-WP10 native AArch64 core_emit)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp10_env.asm" as sapphire
include once "tests/difftest/fixtures/wp10/sys.asm" as sys
include once "tests/difftest/fixtures/wp10/shdr.asm" as shdr
include once "tests/difftest/fixtures/wp10/core.asm" as core
include once "tests/difftest/fixtures/wp10/core_abi.asm" as core_abi
include once "tests/difftest/fixtures/wp10/core_decl.asm" as core_decl
include once "tests/difftest/fixtures/wp10/core_gc.asm" as core_gc
include once "tests/difftest/fixtures/wp10/debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp10/elf64_obj.asm" as elf64_obj
include once "tests/difftest/fixtures/wp10/expr.asm" as expr
include once "tests/difftest/fixtures/wp10/ext.asm" as ext
include once "tests/difftest/fixtures/wp10/a64_enc.asm" as a64_enc
include once "tests/difftest/fixtures/wp10/x86_enc.asm" as x86_enc
include once "tests/difftest/fixtures/wp10/a64_dis.asm" as a64_dis
include once "tests/difftest/fixtures/wp10/x86_dis.asm" as x86_dis
include once "tests/difftest/ref/core_emit_a64.asm" as core_emit

assemble_file        = w_assemble_file
apply_exports        = core_emit.apply_exports
layout_and_emit_obj  = core_emit.layout_and_emit_obj
next_match_id        = core_emit.next_match_id
validate_match_cases = core_emit.validate_match_cases
out_cpu_features     = core_emit.out_cpu_features
write_map_file       = core_emit.write_map_file
out_dep_escaped      = core_emit.out_dep_escaped
write_depfile        = core_emit.write_depfile
out_origin           = core_emit.out_origin
out_src_line         = core_emit.out_src_line
out_pad_to           = core_emit.out_pad_to
we_emit_one_stmt     = core_emit.we_emit_one_stmt
write_expand_stdout  = core_emit.write_expand_stdout
write_list_file      = core_emit.write_list_file

// ref_wrap adapter: unpack RmcArgs* (x0) into pre-WP10 7-arg signature (x0..x6)
align 4
record_match_case:
    mov x9, x0
    ldr x0, [x9, sapphire.MC_MID]
    ldr x1, [x9, sapphire.MC_MOD]
    ldr x2, [x9, sapphire.MC_SCOPE]
    ldr x3, [x9, sapphire.MC_IS_ZERO]
    ldr x4, [x9, sapphire.MC_EXPR]
    ldr x5, [x9, sapphire.MC_LINE]
    ldr x6, [x9, sapphire.MC_FILE]
    b core_emit.record_match_case

align 4
w_assemble_file:
    adr x9, _wp10_big_arena
    str x9, [x28, sapphire.ST_ARENA_CUR]
    movi x10, 262144
    add x9, x9, x10
    str x9, [x28, sapphire.ST_ARENA_END]
    b core_emit.assemble_file
align 8
_wp10_big_arena: fill 262144, 0
