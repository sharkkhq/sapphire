// Shared WP10 portable test harness (exposes all 16 routines in src/core_emit.asm)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp10_env.asm" as sapphire
include once "tests/difftest/fixtures/wp10/sys.asm" as sys
include once "std/os/vm.asm" as vm
import "std/alloc/growth.hydro" as growth
include once "std/alloc/growth.hydro" as growth
emit vm.text
emit growth.text
include once "src/storage.asm" as storage
include once "tests/difftest/fixtures/wp10/lexer.asm" as lexer
include once "tests/difftest/fixtures/wp10/shdr.asm" as shdr
include once "tests/difftest/fixtures/wp10/core.asm" as core
include once "tests/difftest/fixtures/wp10/core_abi.asm" as core_abi
include once "tests/difftest/fixtures/wp10/core_decl.asm" as core_decl
include once "tests/difftest/fixtures/wp10/core_gc.asm" as core_gc
include once "tests/difftest/fixtures/wp10/core_opt.asm" as core_opt
include once "tests/difftest/fixtures/wp10/debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp10/elf64_obj.asm" as elf64_obj
include once "tests/difftest/fixtures/wp10/macho64_obj.asm" as macho64_obj
include once "tests/difftest/fixtures/wp10/coff64_obj.asm" as coff64_obj
include once "tests/difftest/fixtures/wp10/exe_emit.asm" as exe_emit
include once "tests/difftest/fixtures/wp10/expr.asm" as expr
include once "tests/difftest/fixtures/wp10/ext.asm" as ext
include once "tests/difftest/fixtures/wp10/a64_enc.asm" as a64_enc
include once "tests/difftest/fixtures/wp10/x86_enc.asm" as x86_enc
include once "tests/difftest/fixtures/wp10/a64_dis.asm" as a64_dis
include once "tests/difftest/fixtures/wp10/x86_dis.asm" as x86_dis
include once "tests/difftest/fixtures/wp11/stubs_linkplan.asm" as linkplan
include once "tests/difftest/fixtures/wp10/fragments.asm"
include once "src/core_emit.asm" as core_emit

assemble_file        = w_assemble_file
apply_exports        = core_emit.apply_exports
layout_and_emit_obj  = core_emit.layout_and_emit_obj
next_match_id        = core_emit.next_match_id
record_match_case    = core_emit.record_match_case
validate_match_cases = core_emit.validate_match_cases
out_cpu_features     = core_emit.out_cpu_features
write_map_file       = core_emit.write_map_file
out_dep_escaped      = core_emit.out_dep_escaped
write_depfile        = core_emit.write_depfile
out_origin           = core_emit.out_origin
out_src_line         = w_out_src_line
out_pad_to           = core_emit.out_pad_to
we_emit_one_stmt     = core_emit.emit_stmt
write_expand_stdout  = core_emit.write_expand_stdout
write_list_file      = core_emit.write_list_file

align 4
w_out_src_line:
    do
        let a3 @ abi.arg3
        a3 = 0
        tail_invoke core_emit.out_src_line
    end

align 4
w_assemble_file:
    do
        let t0 @ abi.t0
        addr.near @t0, _wp10_big_arena
        mem64[state + sapphire.ST_ARENA_CUR] = t0
        movi @t0, 262144
        let t1 @ abi.t1
        t1 = mem64[state + sapphire.ST_ARENA_CUR]
        t1 += t0
        mem64[state + sapphire.ST_ARENA_END] = t1
        tail_invoke core_emit.assemble_file
    end
align 8
_wp10_big_arena: fill 262144, 0
